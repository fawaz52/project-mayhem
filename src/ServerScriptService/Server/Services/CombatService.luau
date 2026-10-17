--!nonstrict
-- UNTESTED. ModuleScript: ServerScriptService/Server/Services/CombatService (dot-call API, NOT a lifecycle table; contract §3)
-- Server is authoritative: client timestamps are never read; all timing uses os.clock(). Never creates remotes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local CollectionService = game:GetService("CollectionService")

local Combat = ReplicatedStorage:WaitForChild("Combat")
local Contract = require(Combat:WaitForChild("Contract"))
local WeaponConfig = require(Combat:WaitForChild("WeaponConfig"))
local Spread = require(Combat:WaitForChild("Spread"))
local Tuning = require(script.Parent.Parent:WaitForChild("Combat"):WaitForChild("CombatTuning"))
local V = Tuning.Validation

local CombatService = {}
-- Bootstrap: CombatService.PlayerEliminated.Event:Connect(function(victim, killer, weaponId) end)
-- Fired exactly once per death while combat is ENABLED. killer/weaponId are nil for environment deaths/suicides.
-- Never fired for deaths while disabled (round reset / forced kills), contract v1.2.0.
CombatService.PlayerEliminated = Instance.new("BindableEvent")

local SEQ_KEYS = { "Fire", "Reload", "Swap", "Melee" }

type AmmoState = { mag: number, reserve: number }
type PState = {
	player: Player,
	lastSeq: { [string]: number },
	bucket: number,
	bucketT: number,
	equipped: string,
	ammo: { [string]: AmmoState },
	seeds: { [string]: { seed: number, firstSeq: number } },
	fireCredit: number,
	fireCreditT: number,
	nextMeleeAt: number,
	busyUntil: number,
	reloading: boolean,
	reloadToken: number,
	history: { { t: number, pos: Vector3 } },
	lastHistoryT: number,
	lastAttacker: { player: Player, weaponId: string, t: number }?,
	deathHandled: boolean,
	conns: { RBXScriptConnection },
	alive: boolean,
	charConn: RBXScriptConnection?,
	lastSyncT: number,
	shotsSinceSync: number,
	violations: number,
	fallbackHits: number,
	shots: number,
	ready: boolean, -- N-02: character state fully initialised (seeds stored); resync allowed
}

local states: { [Player]: PState } = {}
local serviceConns: { RBXScriptConnection } = {}
local remotes: { [string]: RemoteEvent } = {}
local started = false
local studioSolo = Tuning.StudioSoloTest == true and RunService:IsStudio()
-- DISABLED by default; MatchService calls SetEnabled(true) in Active only. Studio solo flag starts enabled.
local enabled = studioSolo
local teamProvider: ((Player) -> any)? = nil
local teamResolveFailed = false
local spawnService: any = nil
local seedRng = Random.new()
local noBlock: { Instance } = {}
local noBlockConns: { RBXScriptConnection } = {}

-- ───────────── validation helpers ─────────────
local function finite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function validVector(v: any): boolean
	if typeof(v) ~= "Vector3" then return false end
	local m = V.maxCoordinate
	return finite(v.X) and finite(v.Y) and finite(v.Z)
		and math.abs(v.X) < m and math.abs(v.Y) < m and math.abs(v.Z) < m
end

local function validUnit(v: any): boolean
	if not validVector(v) then return false end
	return math.abs((v :: Vector3).Magnitude - 1) <= V.directionUnitTolerance
end

local function validWeaponId(id: any): boolean
	return type(id) == "string" and #id > 0 and #id <= V.maxWeaponIdLength and WeaponConfig.Weapons[id] ~= nil
end

local function now(): number
	return os.clock()
end

-- telemetry (C-20): counted per player, warn every N
local function violation(st: PState, reason: string)
	st.violations += 1
	if st.violations % V.violationWarnEvery == 0 then
		warn(("[CombatService] %s: %d rejected requests (last: %s)"):format(st.player.Name, st.violations, reason))
	end
end

-- ───────────── player/character helpers ─────────────
local function getHumanoid(char: Model?): Humanoid?
	if not char then return nil end
	return char:FindFirstChildOfClass("Humanoid")
end

local function getRoot(char: Model?): BasePart?
	if not char then return nil end
	local r = char:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then return r end
	return nil
end

local function getHead(char: Model?): BasePart?
	if not char then return nil end
	local h = char:FindFirstChild("Head")
	if h and h:IsA("BasePart") then return h end
	return nil
end

local function isAlive(p: Player): boolean
	local st = states[p]
	if not st or not st.alive then return false end
	local hum = getHumanoid(p.Character)
	return hum ~= nil and hum.Health > 0 and getRoot(p.Character) ~= nil
end

-- TeamService.GetTeam(player) -> "Red" | "Blue" | nil (plain function, DOT call, contract v1.2.0). Anything else = nil.
-- Bootstrap normally injects it via SetTeamProvider(TeamService.GetTeam); the path lookup is only a fallback.
local function resolveTeamProvider(): ((Player) -> any)?
	if teamProvider then return teamProvider end
	local node: Instance? = ServerScriptService
	for _, name in ipairs(Tuning.TeamServicePath) do
		node = node and node:FindFirstChild(name)
	end
	if node and node:IsA("ModuleScript") then
		local ok, mod = pcall(require, node)
		if ok and type(mod) == "table" and type(mod.GetTeam) == "function" then
			teamProvider = function(p: Player) return mod.GetTeam(p) end
			return teamProvider
		end
	end
	if not teamResolveFailed then
		teamResolveFailed = true
		warn("[CombatService] TeamService not found at ServerScriptService/" .. table.concat(Tuning.TeamServicePath, "/")
			.. "; teams are nil (no damage unless StudioSoloTest). Call CombatService.SetTeamProvider.")
	end
	return nil
end

local function getTeam(p: Player): string?
	local f = resolveTeamProvider()
	if not f then return nil end
	local ok, t = pcall(f, p)
	if ok and (t == "Red" or t == "Blue") then return t end
	return nil
end

local function areEnemies(a: Player, b: Player): boolean
	if a == b then return false end
	local ta, tb = getTeam(a), getTeam(b)
	if ta == nil or tb == nil then
		-- unassigned players only fight in Studio solo tests / when the flag is explicitly on
		return (studioSolo or Tuning.AllowDamageWhenTeamsUnassigned) and ta == nil and tb == nil
	end
	return ta ~= tb
end

-- Spawn protection = ForceField child OR SpawnProtectedUntil attribute still in the future (server time).
local function isProtected(p: Player): boolean
	local c = p.Character
	if not c then return false end
	if c:FindFirstChildOfClass("ForceField") then return true end
	local until_ = c:GetAttribute(Contract.SpawnProtectedAttribute)
	return type(until_) == "number" and until_ > workspace:GetServerTimeNow()
end

-- Contract v1.2.0: protection ends ONLY via SpawnService:EndProtection(player). Combat never destroys the ForceField.
-- If no SpawnService was injected, nothing happens (warned once).
local warnedNoSpawn = false
local function endProtection(p: Player)
	if not isProtected(p) then return end -- N-09: skip the call when nothing to end
	if spawnService and type(spawnService.EndProtection) == "function" then
		local ok, err = pcall(spawnService.EndProtection, spawnService, p) -- colon-style call
		if not ok then warn("[CombatService] EndProtection failed: " .. tostring(err)) end
	elseif not warnedNoSpawn then
		warnedNoSpawn = true
		warn("[CombatService] no SpawnService injected (CombatService.SetSpawnService); spawn protection will not end early")
	end
end

-- ───────────── raycasts (errata v1.1.1) ─────────────
-- Hits only on the invisible Hitbox_Head / Hitbox_Body that are direct children of a player's character.
-- Other parts of a player's character (standard R15 parts, accessories) are skipped. Any other queryable part blocks.
-- CanQuery=false parts are ignored by the engine; NoShotBlock-tagged instances are excluded explicitly.
local function characterOf(inst: Instance): (Model?, Player?)
	local model = inst:FindFirstAncestorOfClass("Model")
	while model do
		local plr = Players:GetPlayerFromCharacter(model)
		if plr then return model, plr end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil, nil
end

local function isHitbox(inst: Instance, char: Model): boolean
	return inst.Parent == char and (inst.Name == Contract.HitboxHead or inst.Name == Contract.HitboxBody)
end

local function castShot(origin: Vector3, vec: Vector3, shooterChar: Model, worldOnly: boolean?): RaycastResult?
	local list: { Instance } = { shooterChar }
	for _, inst in ipairs(noBlock) do table.insert(list, inst) end
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.IgnoreWater = true
	for _ = 1, 8 do
		rp.FilterDescendantsInstances = list
		local res = workspace:Raycast(origin, vec, rp)
		if not res then return nil end
		local inst = res.Instance
		local char, plr = characterOf(inst)
		if plr and char and (worldOnly or not isHitbox(inst, char)) then
			table.insert(list, inst) -- not a hitbox: skip and recast
		else
			return res
		end
	end
	return nil -- too many skips: treat as clear (cosmetics should be CanQuery=false)
end

-- ───────────── ammo / sync / seeds ─────────────
local function freshAmmo(): { [string]: AmmoState }
	local t = {}
	for id, cfg in pairs(WeaponConfig.Weapons) do
		if cfg.kind == "gun" then
			t[id] = { mag = cfg.magSize, reserve = cfg.reserve }
		end
	end
	return t
end

local function sync(st: PState)
	st.lastSyncT = now()
	st.shotsSinceSync = 0
	local a = st.ammo[st.equipped]
	remotes.AmmoSync:FireClient(st.player, st.equipped, a and a.mag or 0, a and a.reserve or 0, st.reloading, st.lastSeq.Fire)
end

-- Throttled sync used on every rejected state-changing request so the client can never stay desynced (C-02/C-03).
local function trySync(st: PState)
	if now() - st.lastSyncT >= V.rejectSyncInterval then sync(st) end
end

-- New seed for one weapon. Shot with Fire seq s uses index s - firstSeq.
local function newSeed(st: PState, weaponId: string, firstSeq: number)
	local cfg = WeaponConfig.Weapons[weaponId]
	if not cfg or cfg.kind ~= "gun" then return end
	local seed = seedRng:NextInteger(1, 2 ^ 30)
	st.seeds[weaponId] = { seed = seed, firstSeq = firstSeq }
	if enabled then -- N-02: while disabled the seed is only stored; SetEnabled(true) resends it
		remotes.SpreadSeed:FireClient(st.player, weaponId, seed, firstSeq)
	end
end

-- Sent on every server-confirmed equip (spawn/respawn default, accepted swap). Contract v1.2.0.
local function equipSync(st: PState)
	if not enabled then return end -- N-02
	remotes.EquipSync:FireClient(st.player, st.equipped)
end

local function cancelReload(st: PState)
	st.reloadToken += 1
	st.reloading = false
end

-- N-02: resend current server state (stored seeds, equipped weapon, ammo) to one client. Idempotent: reuses stored
-- seeds (no new RNG), uses only existing remotes. No-op while disabled, not started, or when the character is not ready/alive.
local function resync(st: PState)
	if not (enabled and started and st.ready and st.alive) or states[st.player] ~= st then return end
	for id, e in pairs(st.seeds) do
		remotes.SpreadSeed:FireClient(st.player, id, e.seed, e.firstSeq)
	end
	equipSync(st)
	sync(st)
end

-- ───────────── damage ─────────────
local function applyDamage(attacker: PState, victim: Player, amount: number, weaponId: string, headshot: boolean)
	local hum = getHumanoid(victim.Character)
	if not hum or hum.Health <= 0 then return end
	if isProtected(victim) then return end -- spawn protection: no damage, no credit, no hit confirm (C-06)
	local vst = states[victim]
	if not vst or vst.deathHandled then return end
	local prev = vst.lastAttacker
	vst.lastAttacker = { player = attacker.player, weaponId = weaponId, t = now() } -- set BEFORE: Died can fire inside TakeDamage
	local before = hum.Health
	hum:TakeDamage(amount)
	local applied = before - hum.Health
	if applied <= 0 then
		vst.lastAttacker = prev -- nothing applied: no credit
		return
	end
	remotes.HitConfirm:FireClient(attacker.player, applied, headshot, hum.Health <= 0)
	-- TODO (next milestone, errata v1.1.1): DamageTaken(amount, sourceDirection, attackerUserId?) to the victim.
end

local function handleDeath(st: PState)
	if st.deathHandled then return end
	st.deathHandled = true
	st.alive = false
	cancelReload(st)
	local la = st.lastAttacker
	st.lastAttacker = nil
	-- Forced/reset kills never signal: while combat is disabled no PlayerEliminated is fired at all (contract v1.2.0).
	if not enabled then return end
	local killer, weaponId = nil, nil
	if la and now() - la.t <= V.attackerCreditSeconds and la.player.Parent == Players then
		killer, weaponId = la.player, la.weaponId
	end
	CombatService.PlayerEliminated:Fire(st.player, killer, weaponId) -- once per death (deathHandled guard)
end

-- ───────────── per-character lifecycle ─────────────
local function clearCharacterConns(st: PState)
	for _, c in ipairs(st.conns) do c:Disconnect() end
	table.clear(st.conns)
end

local function resetForCharacter(st: PState, char: Model)
	st.ready = false
	clearCharacterConns(st)
	cancelReload(st)
	st.ammo = freshAmmo()
	st.equipped = Contract.DefaultWeaponId
	st.nextMeleeAt, st.busyUntil = 0, 0
	st.fireCredit, st.fireCreditT = 0.1, now()
	st.history = {}
	st.lastAttacker = nil
	st.deathHandled = false
	st.alive = true
	table.clear(st.seeds)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum or states[st.player] ~= st or st.player.Character ~= char then
		if states[st.player] == st and st.player.Character == char then st.alive = false end -- humanoid never appeared
		return
	end
	-- Rig contract: R15 with Head + HumanoidRootPart + invisible Hitbox_Head / Hitbox_Body (errata v1.1.1)
	if hum.RigType ~= Enum.HumanoidRigType.R15 or not getHead(char) or not getRoot(char) then
		warn("[CombatService] " .. st.player.Name .. ": character is not R15 with Head/HumanoidRootPart")
	end
	if not (char:FindFirstChild(Contract.HitboxHead) and char:FindFirstChild(Contract.HitboxBody)) then
		warn("[CombatService] " .. st.player.Name .. ": missing Hitbox_Head/Hitbox_Body; shots cannot hit this character")
	end
	table.insert(st.conns, hum.Died:Connect(function() handleDeath(st) end))
	table.insert(st.conns, char.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			st.alive = false
			cancelReload(st)
		end
	end))
	for id, cfg in pairs(WeaponConfig.Weapons) do
		if cfg.kind == "gun" then newSeed(st, id, st.lastSeq.Fire + 1) end
	end
	st.ready = true
	-- N-02: seeds are stored even while disabled; they reach the client now (enabled) or on SetEnabled(true)
	equipSync(st)
	if enabled then sync(st) end
end

local function onPlayerAdded(p: Player)
	if states[p] then return end
	local seqs = {}
	for _, k in ipairs(SEQ_KEYS) do seqs[k] = 0 end
	local st: PState = {
		player = p, lastSeq = seqs,
		bucket = V.rateLimit.capacity, bucketT = now(),
		equipped = Contract.DefaultWeaponId, ammo = freshAmmo(), seeds = {},
		fireCredit = 0.1, fireCreditT = now(), nextMeleeAt = 0, busyUntil = 0,
		reloading = false, reloadToken = 0,
		history = {}, lastHistoryT = 0,
		lastAttacker = nil, deathHandled = false, conns = {}, alive = false,
		lastSyncT = 0, shotsSinceSync = 0, violations = 0, fallbackHits = 0, shots = 0, ready = false,
	}
	states[p] = st
	local charConn = p.CharacterAdded:Connect(function(char) resetForCharacter(st, char) end)
	table.insert(serviceConns, charConn)
	st.charConn = charConn
	if p.Character then task.spawn(resetForCharacter, st, p.Character) end
end

local function onPlayerRemoving(p: Player)
	local st = states[p]
	if not st then return end
	cancelReload(st)
	clearCharacterConns(st)
	local cc = st.charConn
	if cc then
		cc:Disconnect()
		local i = table.find(serviceConns, cc)
		if i then table.remove(serviceConns, i) end
	end
	states[p] = nil
	for _, other in pairs(states) do
		if other.lastAttacker and other.lastAttacker.player == p then other.lastAttacker = nil end
	end
end

-- ───────────── gate shared by all C2S remotes ─────────────
local function rateLimited(st: PState): boolean
	local t = now()
	local rl = V.rateLimit
	st.bucket = math.min(rl.capacity, st.bucket + (t - st.bucketT) * rl.refillPerSecond)
	st.bucketT = t
	if st.bucket < 1 then return true end
	st.bucket -= 1
	return false
end

-- Returns (st, jumped). nil = rejected. jumped=true: seq was too far ahead; counter was resynced, request must be dropped.
local function gate(player: Player, key: string, seq: any): (PState?, boolean)
	if not enabled then
		-- combat disabled: reject everything (seq NOT consumed). N-07: throttled resync so the client can correct local ammo/seq.
		local dst = states[player]
		if dst then trySync(dst) end
		return nil, false
	end
	local st = states[player]
	if not st then return nil, false end
	if rateLimited(st) then
		violation(st, "rate")
		trySync(st)
		return nil, false
	end
	local last = st.lastSeq[key]
	if not finite(seq) or (seq :: number) % 1 ~= 0 or (seq :: number) <= last then
		violation(st, "seq")
		return nil, false
	end
	if not isAlive(player) then return nil, false end
	if (seq :: number) - last > V.maxSeqJump[key] then
		st.lastSeq[key] = math.min(seq :: number, last + 64) -- resync after packet loss (N-14: bounded); request dropped
		violation(st, "seqjump")
		return st, true
	end
	st.lastSeq[key] = seq :: number
	return st, false
end

-- ───────────── history for bounded lag tolerance ─────────────
local function recordHistory(_dt: number)
	local t = now()
	for p, st in pairs(states) do
		local root = getRoot(p.Character)
		if root and st.alive and t - st.lastHistoryT >= V.historyInterval then
			st.lastHistoryT = t
			table.insert(st.history, { t = t, pos = root.Position })
			local cutoff = t - (V.lagCompMaxSeconds + 0.1)
			while #st.history > 0 and st.history[1].t < cutoff do table.remove(st.history, 1) end
		end
	end
end

local function distToSegment(p: Vector3, o: Vector3, d: Vector3, len: number): number
	local t = math.clamp((p - o):Dot(d), 0, len)
	return (p - (o + d * t)).Magnitude
end

local function damageAtDistance(cfg: any, dist: number): number
	if dist <= cfg.falloffStart then return cfg.damage end
	local a = math.clamp((dist - cfg.falloffStart) / math.max(1e-3, cfg.falloffEnd - cfg.falloffStart), 0, 1)
	return cfg.damage * (1 - a * (1 - cfg.minDamageMultiplier))
end

local function angleDeg(a: Vector3, b: Vector3): number
	return math.deg(math.acos(math.clamp(a:Dot(b), -1, 1)))
end

-- Aim direction must be plausible relative to where the character faces (bounded, configurable) [C-04]
local function lookPlausible(root: BasePart, aim: Vector3): boolean
	if not V.lookCheckEnabled then return true end
	if math.abs(math.deg(math.asin(math.clamp(aim.Y, -1, 1)))) > V.lookPitchMaxDeg then return false end
	local lv = root.CFrame.LookVector
	local f = Vector3.new(lv.X, 0, lv.Z)
	local a = Vector3.new(aim.X, 0, aim.Z)
	if f.Magnitude < 1e-3 or a.Magnitude < 1e-3 then return true end
	return angleDeg(f.Unit, a.Unit) <= V.lookYawToleranceDeg
end

local function lagWindow(player: Player): number
	local ok, ping = pcall(function() return player:GetNetworkPing() end) -- seconds (verify one-way vs round trip in Studio)
	if not ok or not finite(ping) then ping = 0.1 end
	return math.clamp((ping :: number) + V.lagInterpSeconds, 0, V.lagCompMaxSeconds)
end

-- ───────────── Fire ─────────────
local function resolveShot(st: PState, player: Player, o: Vector3, d: Vector3, cfg: any, claimed: any, t: number)
	local shooterChar = player.Character :: Model
	local res = castShot(o, d * cfg.range, shooterChar)
	local victim: Player? = nil
	local headshot = false
	local dist = cfg.range

	if res then
		dist = (res.Position - o).Magnitude
		local hchar, hp = characterOf(res.Instance)
		if hp and hchar and isHitbox(res.Instance, hchar) and isAlive(hp) and areEnemies(player, hp) then
			victim = hp
			headshot = res.Instance.Name == Contract.HitboxHead -- [C-12]
		end
		-- else: wall/world/teammate/dead: blocked, no damage
	end

	-- Lag-tolerant fallback (tight: ping-scaled, capped, few samples, LOS required, never a headshot) [C-08]
	if not victim and claimed ~= nil then
		local _, cp = characterOf(claimed :: Instance)
		local vst = cp and states[cp]
		if cp and vst and isAlive(cp) and areEnemies(player, cp) then
			local window = lagWindow(player)
			local radius = V.hitRadius + V.hitRadiusSlack
			local tried = 0
			for i = #vst.history, 1, -1 do
				local h = vst.history[i]
				if t - h.t > window or tried >= V.maxFallbackSamples then break end
				tried += 1
				local toP = h.pos - o
				if toP.Magnitude <= cfg.range + V.hitRadius and distToSegment(h.pos, o, d, cfg.range) <= radius then
					local los = castShot(o, toP, shooterChar)
					local ok = los == nil
					if los then
						local lchar = characterOf(los.Instance)
						ok = lchar ~= nil and lchar == cp.Character
					end
					if ok then
						victim, dist, headshot = cp, toP.Magnitude, false
						st.fallbackHits += 1
						break
					end
				end
			end
		end
	end

	if victim then
		local dmg = damageAtDistance(cfg, dist)
		if headshot then dmg *= cfg.headshotMultiplier end
		applyDamage(st, victim, dmg, st.equipped, headshot)
	end
end

local function onFire(player: Player, ...)
	local n = select("#", ...)
	if n < 4 or n > 5 then return end -- exact arg count
	local seq, origin, aimDir, aiming, claimed = ...
	local st, jumped = gate(player, "Fire", seq)
	if not st then return end
	if jumped then
		newSeed(st, st.equipped, st.lastSeq.Fire + 1) -- fresh seed after a seq gap; drop this shot
		trySync(st)
		return
	end
	if not validVector(origin) or not validUnit(aimDir) or type(aiming) ~= "boolean" then violation(st, "payload") return end
	if claimed ~= nil and (typeof(claimed) ~= "Instance" or not (claimed :: Instance):IsA("BasePart")) then violation(st, "payload") return end

	local cfg = WeaponConfig.Weapons[st.equipped]
	if not cfg or cfg.kind ~= "gun" then trySync(st) return end
	local t = now()
	if t < st.busyUntil or st.reloading then trySync(st) return end
	local ammo = st.ammo[st.equipped]
	if ammo.mag <= 0 then sync(st) return end

	-- cadence credit accumulator [C-09]: bursts of up to fireBurstShots, average rate = nominal
	st.fireCredit = math.min(cfg.fireInterval * V.fireBurstShots, st.fireCredit + (t - st.fireCreditT))
	st.fireCreditT = t
	if st.fireCredit < cfg.fireInterval * V.cadenceTolerance then trySync(st) return end

	local char = player.Character :: Model
	local root, head = getRoot(char), getHead(char)
	if not root or not head then return end
	local o, aim = origin :: Vector3, aimDir :: Vector3
	-- origin: near the server Head and not behind geometry relative to the root [C-04]
	if (o - head.Position).Magnitude > V.maxOriginOffset then trySync(st) return end
	local toO = o - root.Position
	if toO.Magnitude > 1e-3 and castShot(root.Position, toO, char, true) ~= nil then trySync(st) return end
	if not lookPlausible(root, aim) then violation(st, "look") trySync(st) return end

	-- seed index from the Fire seq; bounded so the client cannot grind spreads [C-01]
	local entry = st.seeds[st.equipped]
	if not entry then newSeed(st, st.equipped, st.lastSeq.Fire) trySync(st) return end
	local idx = (seq :: number) - entry.firstSeq
	if idx < 0 or idx > V.maxSeedIndex then
		newSeed(st, st.equipped, (seq :: number) + 1)
		trySync(st)
		return
	end

	-- ACCEPTED: consume ammo + credit regardless of hit result; shooter loses spawn protection
	st.fireCredit -= cfg.fireInterval
	ammo.mag -= 1
	st.shots += 1
	endProtection(player)

	-- The server derives the real ray: client aimDir is only the centre; spread comes from the server seed.
	local hv = root.AssemblyLinearVelocity
	local moving = Vector3.new(hv.X, 0, hv.Z).Magnitude > WeaponConfig.MovingSpeedThreshold
	local d = Spread.Apply(aim, Spread.Degrees(cfg, aiming, moving), entry.seed, idx)

	local ok, err = pcall(resolveShot, st, player, o, d, cfg, claimed, t) -- ammo already consumed: always sync after [C-15]
	if not ok then warn("[CombatService] resolveShot error: " .. tostring(err)) end

	if idx >= V.seedRolloverIndex then newSeed(st, st.equipped, (seq :: number) + 1) end
	st.shotsSinceSync += 1
	if ammo.mag <= 0 or st.shotsSinceSync >= V.syncEveryNShots or not ok then sync(st) end
end

-- ───────────── Reload ─────────────
local function onReload(player: Player, ...)
	if select("#", ...) ~= 1 then return end
	local st = gate(player, "Reload", (...))
	if not st then return end
	local cfg = WeaponConfig.Weapons[st.equipped]
	if not cfg or cfg.kind ~= "gun" or st.reloading then trySync(st) return end
	local ammo = st.ammo[st.equipped]
	if ammo.mag >= cfg.magSize or ammo.reserve <= 0 then trySync(st) return end
	if now() < st.busyUntil then trySync(st) return end
	st.reloading = true
	st.reloadToken += 1
	local token, weaponId = st.reloadToken, st.equipped
	sync(st)
	task.delay(cfg.reloadTime, function()
		if states[player] ~= st or st.reloadToken ~= token or not st.reloading
			or st.equipped ~= weaponId or not isAlive(player) then
			return -- cancelled by swap/death/respawn/leave (those paths sync/reset themselves)
		end
		local a = st.ammo[weaponId]
		local take = math.min(cfg.magSize - a.mag, a.reserve)
		a.mag += take
		a.reserve -= take
		st.reloading = false
		newSeed(st, weaponId, st.lastSeq.Fire + 1) -- new seed on reload end
		sync(st)
	end)
end

-- ───────────── Swap ─────────────
local function onSwap(player: Player, ...)
	if select("#", ...) ~= 2 then return end
	local seq, weaponId = ...
	local st = gate(player, "Swap", seq)
	if not st then return end
	if not validWeaponId(weaponId) then violation(st, "payload") return end
	if weaponId == st.equipped then trySync(st) return end
	local t = now()
	if t < st.busyUntil then trySync(st) return end -- equip lock: client is told the truth
	cancelReload(st)
	st.equipped = weaponId :: string
	st.busyUntil = t + WeaponConfig.Weapons[weaponId :: string].equipTime
	newSeed(st, st.equipped, st.lastSeq.Fire + 1) -- no-op for melee
	equipSync(st)
	sync(st)
end

-- ───────────── Melee ─────────────
local function onMelee(player: Player, ...)
	if select("#", ...) ~= 2 then return end
	local seq, dir = ...
	local st = gate(player, "Melee", seq)
	if not st then return end
	if not validUnit(dir) then violation(st, "payload") return end
	local cfg = WeaponConfig.Weapons[st.equipped]
	if not cfg or cfg.kind ~= "melee" then trySync(st) return end
	local t = now()
	if t < st.busyUntil or t < st.nextMeleeAt then trySync(st) return end
	local char = player.Character :: Model
	local root = getRoot(char)
	if not root then return end
	local d = dir :: Vector3
	if not lookPlausible(root, d) then violation(st, "look") return end
	st.nextMeleeAt = t + cfg.cooldown * V.cadenceTolerance
	endProtection(player) -- first melee swing ends the shooter's spawn protection

	local cosHalf = math.cos(math.rad(cfg.arcDegrees / 2))
	local origin = root.Position
	local best: Player? = nil
	local bestDist = math.huge
	for other, ost in pairs(states) do
		if other ~= player and ost.alive and isAlive(other) and areEnemies(player, other) then
			local oroot = getRoot(other.Character)
			if oroot then
				local delta = oroot.Position - origin
				local dist = delta.Magnitude
				if dist <= cfg.range + V.meleeRangeSlack and dist < bestDist
					and math.abs(delta.Y) <= V.meleeMaxVerticalDelta
					and (dist < 1e-3 or delta.Unit:Dot(d) >= cosHalf) then
					local los = castShot(origin, delta, char)
					local clear = los == nil
					if los then
						local lchar = characterOf(los.Instance)
						clear = lchar ~= nil and lchar == other.Character
					end
					if clear then best, bestDist = other, dist end
				end
			end
		end
	end
	if best then
		local ok, err = pcall(applyDamage, st, best, cfg.damage, st.equipped, false)
		if not ok then warn("[CombatService] melee error: " .. tostring(err)) end
	end
end

-- ───────────── lifecycle / public API ─────────────
local function trackNoBlock()
	local tag = Contract.NoShotBlockTag
	table.clear(noBlock)
	for _, inst in ipairs(CollectionService:GetTagged(tag)) do table.insert(noBlock, inst) end
	table.insert(noBlockConns, CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
		if not table.find(noBlock, inst) then table.insert(noBlock, inst) end
	end))
	table.insert(noBlockConns, CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst)
		local i = table.find(noBlock, inst)
		if i then table.remove(noBlock, i) end
	end))
end

-- MatchService: SetEnabled(state == "Active"). While disabled every combat request is rejected.
function CombatService.SetEnabled(value: boolean)
	local was = enabled
	enabled = value == true
	if enabled and not was then
		for _, st in pairs(states) do resync(st) end -- N-02: only on the disabled -> enabled transition (idempotent)
	end
	if not enabled then
		for _, st in pairs(states) do
			cancelReload(st)
		end
		CombatService.ClearAttackers() -- no kill credit may survive a disable / round reset
	end
end

function CombatService.IsEnabled(): boolean
	return enabled
end

-- Explicit credit wipe (e.g. before Bot 1 resets characters while still enabled).
function CombatService.ClearAttackers()
	for _, st in pairs(states) do st.lastAttacker = nil end
end

-- Optional injection: CombatService.SetTeamProvider(TeamService.GetTeam)  -- plain function, dot call
function CombatService.SetTeamProvider(fn: (Player) -> any)
	teamProvider = fn
end

-- Optional injection: bootstrap passes registry.SpawnService so first fire/melee calls SpawnService:EndProtection(player).
function CombatService.SetSpawnService(svc: any)
	spawnService = svc
end

-- Read-only telemetry for Bot 5: { shots, fallbackHits, violations }
function CombatService.GetStats(player: Player)
	local st = states[player]
	if not st then return nil end
	return { shots = st.shots, fallbackHits = st.fallbackHits, violations = st.violations }
end

-- Bot 1 bootstrap calls this ONCE, AFTER Remotes.Init(). This function never creates remotes.
function CombatService.Start()
	if started then return end
	local folder = ReplicatedStorage:FindFirstChild(Contract.RemoteFolderName)
	assert(folder, "CombatService.Start: ReplicatedStorage/" .. Contract.RemoteFolderName .. " missing; call Remotes.Init() first")
	for key, name in pairs(Contract.Remotes) do
		local r = folder:FindFirstChild(name)
		assert(r and r:IsA("RemoteEvent"), "CombatService.Start: missing RemoteEvent " .. name .. " (Remotes.Init must create Contract.Remotes)")
		remotes[key] = r :: RemoteEvent
	end
	started = true
	trackNoBlock()
	table.insert(serviceConns, remotes.Fire.OnServerEvent:Connect(onFire))
	table.insert(serviceConns, remotes.Reload.OnServerEvent:Connect(onReload))
	table.insert(serviceConns, remotes.Swap.OnServerEvent:Connect(onSwap))
	table.insert(serviceConns, remotes.Melee.OnServerEvent:Connect(onMelee))
	table.insert(serviceConns, Players.PlayerAdded:Connect(onPlayerAdded))
	table.insert(serviceConns, Players.PlayerRemoving:Connect(onPlayerRemoving))
	table.insert(serviceConns, RunService.Heartbeat:Connect(recordHistory))
	for _, p in ipairs(Players:GetPlayers()) do onPlayerAdded(p) end
end

function CombatService.Stop()
	if not started then return end
	started = false
	for p in pairs(states) do onPlayerRemoving(p) end
	for _, c in ipairs(serviceConns) do c:Disconnect() end
	table.clear(serviceConns)
	for _, c in ipairs(noBlockConns) do c:Disconnect() end
	table.clear(noBlockConns)
	table.clear(noBlock)
end

return CombatService
