--!nonstrict
-- UNTESTED. LocalScript: StarterPlayerScripts/Client/Combat/WeaponController
-- Presentation + request sending only. The server decides everything; local ammo is a prediction that AmmoSync overwrites.
-- Swap is NOT predicted: the server's AmmoSync is the only thing that changes the equipped weapon (C-03).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Combat = ReplicatedStorage:WaitForChild("Combat")
local Contract = require(Combat:WaitForChild("Contract"))
local WeaponConfig = require(Combat:WaitForChild("WeaponConfig"))
local Spread = require(Combat:WaitForChild("Spread"))
local Internal = require(script.Parent:WaitForChild("CombatStateInternal"))
local InputActions = require(script.Parent:WaitForChild("InputActions"))

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local S = Internal.state
local E = Internal.Events

-- ── remotes (server creates them via Remotes.Init; warn if they are late) [C-19] ──
local remoteFolder = ReplicatedStorage:WaitForChild(Contract.RemoteFolderName, 10)
if not remoteFolder then
	warn("[WeaponController] ReplicatedStorage/" .. Contract.RemoteFolderName .. " not found after 10 s; is Remotes.Init() running?")
	remoteFolder = ReplicatedStorage:WaitForChild(Contract.RemoteFolderName)
end
local R = {} :: { [string]: RemoteEvent }
for key, name in pairs(Contract.Remotes) do
	local r = remoteFolder:WaitForChild(name, 10)
	if not r then
		warn("[WeaponController] remote " .. name .. " missing after 10 s")
		r = remoteFolder:WaitForChild(name)
	end
	R[key] = r :: RemoteEvent
end

-- ── client-only presentation events (Bot 3) ──
local presFolder = Instance.new("Folder")
presFolder.Name = Contract.PresentationFolderName
presFolder.Parent = ReplicatedStorage
local Presentation: { [string]: BindableEvent } = {}
for _, name in ipairs({
	"Fired",       -- (weaponId, muzzleCFrame)
	"MeleeSwing",  -- (weaponId)
	"Recoil",      -- (pitchDeg, yawDeg)            CR extra
	"DryFire",     -- (weaponId)                    CR extra
	"AimChanged",  -- (isAiming)                    CR extra
	-- TODO: Impact(position, normal, material) needs server hit data; AbilityTelegraph is next milestone
}) do
	local be = Instance.new("BindableEvent")
	be.Name = name
	be.Parent = presFolder
	Presentation[name] = be
end

-- ── local state ──
local seqs = { Fire = 0, Reload = 0, Swap = 0, Melee = 0 } -- one counter per remote (CR-1)
local seeds: { [string]: { seed: number, firstSeq: number } } = {}
local firing, aiming = false, false
local nextFireAt, nextMeleeAt = 0, 0
local pendingFires: { [number]: boolean } = {}
local reloadToken = 0
local reloadRequestedAt = 0
local reloadStartMag = 0
local conns: { RBXScriptConnection } = {}
local RELOAD_GRACE = 0.5      -- ignore "server not reloading" for this long after requesting (round-trip)
local RELOAD_MARGIN = 0.75    -- backstop: clear local reload this long after reloadTime [C-02]

S.equippedWeaponId = Contract.DefaultWeaponId

local function nextSeq(key: string): number
	seqs[key] += 1
	return seqs[key]
end

local function resetAmmo()
	for id, cfg in pairs(WeaponConfig.Weapons) do
		if cfg.kind == "gun" then S.ammo[id] = { mag = cfg.magSize, reserve = cfg.reserve } end
	end
end
resetAmmo()

local function character(): Model?
	return player.Character
end

local function alive(): boolean
	local c = character()
	local h = c and c:FindFirstChildOfClass("Humanoid")
	return h ~= nil and h.Health > 0
end

local function fireAmmoChanged()
	local a = S.ammo[S.equippedWeaponId]
	E.AmmoChanged:Fire(S.equippedWeaponId, a and a.mag or 0, a and a.reserve or 0)
end

local function endLocalReload(completed: boolean)
	if S.reloading then
		S.reloading = false
		reloadToken += 1
		E.ReloadEnded:Fire(S.equippedWeaponId, completed)
	end
end

-- ── aim / origin ──
local function shotParams(c: Model): RaycastParams
	local list: { Instance } = { c }
	for _, inst in ipairs(CollectionService:GetTagged(Contract.NoShotBlockTag)) do table.insert(list, inst) end
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = list
	return rp
end

-- returns origin, aimDir (pre-spread, sent), predictedDir (seeded spread, cosmetic), aiming, claimedPart
local function computeShot(cfg: any, seed: { seed: number, firstSeq: number }, seq: number)
	local c = character()
	local head = c and c:FindFirstChild("Head")
	local root = c and c:FindFirstChild("HumanoidRootPart")
	if not c or not head or not head:IsA("BasePart") or not root or not root:IsA("BasePart") then return nil end
	local origin = head.Position
	local rp = shotParams(c)
	-- camera ray starts at the head's depth along the look vector so walls behind the shoulder cannot flip the aim [C-17]
	local camCF = camera.CFrame
	local look = camCF.LookVector
	local startDist = math.max(0, (origin - camCF.Position):Dot(look))
	local rayStart = camCF.Position + look * startDist
	local camHit = workspace:Raycast(rayStart, look * cfg.range, rp)
	local aimPoint = camHit and camHit.Position or (rayStart + look * cfg.range)
	local aimDir = aimPoint - origin
	if aimDir.Magnitude < 1e-3 or aimDir:Dot(look) <= 0 then aimDir = look end
	aimDir = aimDir.Unit
	local hv = root.AssemblyLinearVelocity
	local moving = Vector3.new(hv.X, 0, hv.Z).Magnitude > WeaponConfig.MovingSpeedThreshold
	local dir = Spread.Apply(aimDir, Spread.Degrees(cfg, aiming, moving), seed.seed, seq - seed.firstSeq)
	local claimedRes = workspace:Raycast(origin, dir * cfg.range, rp)
	local claimed = claimedRes and claimedRes.Instance
	return origin, aimDir, dir, aiming, ((claimed and claimed:IsA("BasePart")) and claimed or nil)
end

-- ── actions ──
local function tryFire()
	local id = S.equippedWeaponId
	local cfg = WeaponConfig.Weapons[id]
	if not cfg or cfg.kind ~= "gun" or not alive() or S.reloading then return end
	local t = os.clock()
	if t < nextFireAt then return end
	local a = S.ammo[id]
	if a.mag <= 0 then
		nextFireAt = t + 0.25
		Presentation.DryFire:Fire(id)
		return
	end
	local seed = seeds[id]
	if not seed then return end -- no SpreadSeed yet
	local seq = seqs.Fire + 1
	if seq - seed.firstSeq < 0 then return end
	local origin, aimDir, dir, aimingNow, claimed = computeShot(cfg, seed, seq)
	if not origin then return end
	nextSeq("Fire")
	nextFireAt = t + cfg.fireInterval
	a.mag -= 1
	pendingFires[seq] = true
	R.Fire:FireServer(seq, origin, aimDir, aimingNow, claimed)
	Presentation.Fired:Fire(id, CFrame.lookAt(origin, origin + dir))
	Presentation.Recoil:Fire(cfg.recoil.pitch, (math.random() * 2 - 1) * cfg.recoil.yawRandom)
	fireAmmoChanged()
end

local function tryReload()
	local id = S.equippedWeaponId
	local cfg = WeaponConfig.Weapons[id]
	if not cfg or cfg.kind ~= "gun" or S.reloading or not alive() then return end
	local a = S.ammo[id]
	if a.mag >= cfg.magSize or a.reserve <= 0 then return end
	S.reloading = true
	reloadToken += 1
	local token = reloadToken
	reloadRequestedAt = os.clock()
	reloadStartMag = a.mag
	R.Reload:FireServer(nextSeq("Reload"))
	E.ReloadStarted:Fire(id, cfg.reloadTime)
	task.delay(cfg.reloadTime + RELOAD_MARGIN, function() -- backstop so the client cannot stay stuck
		if S.reloading and reloadToken == token then endLocalReload(false) end
	end)
end

local function requestSwap(id: string)
	if id == S.equippedWeaponId or not alive() then return end
	firing = false
	R.Swap:FireServer(nextSeq("Swap"), id) -- no local prediction: AmmoSync from the server applies it
end

local function tryMelee()
	local id = S.equippedWeaponId
	local cfg = WeaponConfig.Weapons[id]
	if not cfg or cfg.kind ~= "melee" or not alive() then return end
	local t = os.clock()
	if t < nextMeleeAt then return end
	local c = character()
	local root = c and (c:FindFirstChild("HumanoidRootPart") :: BasePart?)
	if not root then return end
	nextMeleeAt = t + cfg.cooldown
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	local dir = flat.Magnitude > 1e-3 and flat.Unit or root.CFrame.LookVector
	R.Melee:FireServer(nextSeq("Melee"), dir)
	Presentation.MeleeSwing:Fire(id)
end

local A = Contract.Actions
local function onAction(name: string, state: Enum.UserInputState, input: InputObject?): Enum.ContextActionResult
	local began = state == Enum.UserInputState.Begin
	local ended = state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel
	if name == A.Fire then
		if began then
			firing = true
			if WeaponConfig.Weapons[S.equippedWeaponId].kind == "melee" then tryMelee() end
		elseif ended then
			firing = false
		end
	elseif name == A.Aim then
		if began then aiming = true elseif ended then aiming = false end
		Presentation.AimChanged:Fire(aiming)
	elseif name == A.Reload then
		if began then tryReload() end
	elseif name == A.SwapWeapon then
		if began then
			local kc = input and input.KeyCode
			if kc == Enum.KeyCode.One then requestSwap(Contract.WeaponIds.Rifle)
			elseif kc == Enum.KeyCode.Two then requestSwap(Contract.WeaponIds.Sword)
			else requestSwap(S.equippedWeaponId == Contract.WeaponIds.Rifle and Contract.WeaponIds.Sword or Contract.WeaponIds.Rifle) end
		end
	elseif name == A.Melee then
		if began then tryMelee() end
	end
	return Enum.ContextActionResult.Sink
end

-- createTouchButton=false: Bot 4 draws touch buttons and calls InputActions.Trigger(name, state).
for _, name in pairs(A) do InputActions.Register(name, onAction) end
ContextActionService:BindAction(A.Fire, onAction, false, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
ContextActionService:BindAction(A.Aim, onAction, false, Enum.UserInputType.MouseButton2, Enum.KeyCode.ButtonL2)
ContextActionService:BindAction(A.Reload, onAction, false, Enum.KeyCode.R, Enum.KeyCode.ButtonX)
ContextActionService:BindAction(A.SwapWeapon, onAction, false, Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.ButtonY)
ContextActionService:BindAction(A.Melee, onAction, false, Enum.KeyCode.F, Enum.KeyCode.ButtonR1)

table.insert(conns, RunService.RenderStepped:Connect(function()
	if firing and WeaponConfig.Weapons[S.equippedWeaponId].kind == "gun" then tryFire() end
end))

-- ── server messages ──
table.insert(conns, R.SpreadSeed.OnClientEvent:Connect(function(weaponId, seed, firstSeq)
	if type(weaponId) == "string" and WeaponConfig.Weapons[weaponId] and type(seed) == "number" and type(firstSeq) == "number"
		and seed == seed and firstSeq == firstSeq then
		seeds[weaponId] = { seed = seed, firstSeq = firstSeq }
	end
end))

-- EquipSync(weaponId): sent by the server on every confirmed equip; the only thing (besides AmmoSync's weaponId) that changes equipped.
table.insert(conns, R.EquipSync.OnClientEvent:Connect(function(weaponId)
	if type(weaponId) ~= "string" or WeaponConfig.Weapons[weaponId] == nil then return end
	if weaponId ~= S.equippedWeaponId then
		endLocalReload(false)
		S.equippedWeaponId = weaponId
		firing = firing and WeaponConfig.Weapons[weaponId].kind == "gun"
		E.WeaponEquipped:Fire(weaponId)
		fireAmmoChanged()
	end
end))

table.insert(conns, R.AmmoSync.OnClientEvent:Connect(function(weaponId, mag, reserve, serverReloading, ackSeq)
	if type(weaponId) ~= "string" or type(mag) ~= "number" or type(reserve) ~= "number" or type(serverReloading) ~= "boolean" then return end
	if WeaponConfig.Weapons[weaponId] == nil then return end
	if type(ackSeq) == "number" then
		for s in pairs(pendingFires) do if s <= ackSeq then pendingFires[s] = nil end end
	end
	if weaponId ~= S.equippedWeaponId then -- server is truth for the equipped weapon
		endLocalReload(false)
		S.equippedWeaponId = weaponId
		firing = firing and WeaponConfig.Weapons[weaponId].kind == "gun"
		E.WeaponEquipped:Fire(weaponId)
	end
	local pending = 0
	for _ in pairs(pendingFires) do pending += 1 end
	local a = S.ammo[weaponId]
	if a then
		a.mag = math.max(0, mag - pending)
		a.reserve = reserve
	end
	if S.reloading and not serverReloading and os.clock() - reloadRequestedAt > RELOAD_GRACE then
		endLocalReload(a ~= nil and a.mag > reloadStartMag)
	elseif serverReloading and not S.reloading then
		S.reloading = true
		reloadToken += 1
		reloadRequestedAt = os.clock()
		reloadStartMag = a and a.mag or 0
		local token = reloadToken
		local dur = WeaponConfig.Weapons[weaponId].reloadTime or 0
		E.ReloadStarted:Fire(weaponId, dur)
		task.delay(dur + RELOAD_MARGIN, function()
			if S.reloading and reloadToken == token then endLocalReload(false) end
		end)
	end
	fireAmmoChanged()
end))

table.insert(conns, R.HitConfirm.OnClientEvent:Connect(function(damage, headshot, eliminated)
	if type(damage) == "number" and type(headshot) == "boolean" and type(eliminated) == "boolean" then
		E.HitConfirmed:Fire(damage, headshot, eliminated)
	end
end))
-- TODO (deferred): DamageTaken and CooldownSync handlers.

-- ── respawn/death: reset local state (server resets its own and re-sends seeds + AmmoSync) ──
local function onCharacter(char: Model)
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	firing, aiming = false, false
	endLocalReload(false)
	table.clear(pendingFires)
	S.equippedWeaponId = Contract.DefaultWeaponId
	resetAmmo()
	nextFireAt, nextMeleeAt = 0, 0
	E.WeaponEquipped:Fire(S.equippedWeaponId)
	fireAmmoChanged()
	hum.Died:Connect(function()
		firing, aiming = false, false
		endLocalReload(false)
	end)
end
table.insert(conns, player.CharacterAdded:Connect(onCharacter))
if player.Character then task.spawn(onCharacter, player.Character) end

script.Destroying:Connect(function()
	for _, c in ipairs(conns) do c:Disconnect() end
	for _, a in pairs(A) do ContextActionService:UnbindAction(a) end
	presFolder:Destroy()
end)
