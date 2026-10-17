--!nonstrict
--[[
	ContractAdapter.luau (Bot 4; Rojo: ReplicatedStorage/Shared/UI/ContractAdapter)
	THE ONLY PLACE Bot 4 code learns names owned by other bots. Bound to SHARED_CONTRACT v1.2.1 (+ errata 1.1.1).
	Provenance tags: [CONTRACT §n] taken verbatim from the contract; [CR-n] needs Bot 1 approval first and is
	gated off by Adapter.Approved.*; [ASSUMED] Bot 4 guess where the contract is silent.
	CONFIRMED by Bot 2: presentation events are local BindableEvents; CR-5 (InputActions path, Trigger, Crouch semantics).

	HUD rule: screens subscribe to Adapter.Events.* and never touch remotes, CombatState or Bindables directly.
	No combat rules live here; payloads are normalized, bounds-checked copies for display only.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")

local Shared = script.Parent.Parent
local Constants = require(Shared.Constants)
local Signal = require(Shared.Signal)
local Config = require(Shared.Config)

local Adapter = {}
Adapter.CONTRACT_VERSION = "1.3.2" -- bound against this (integrated by Bot 1)

------------------------------------------------------------------------
-- Approval gates for things NOT in the contract (flip only after Bot 1 ACCEPTS the CR)
------------------------------------------------------------------------
Adapter.Approved = {
	Bot4Remotes = true, -- CR-1 APPROVED by Bot 1: ProfileSync/SettingsUpdate/LoadoutUpdate/EquipUpdate/TutorialDone
	PlayRequest = false, -- CR-2 DEFERRED by Bot 1 (no live Play button in M1; Play Again = automatic next-round countdown). Keep false.
	LiveScoreboard = true, -- CR-4 APPROVED by Bot 1: ScoreboardUpdated, list of {userId, team, kills, deaths}, <= 1/s
	HealthEvent = false, -- not requested; health comes from the local Humanoid
}

------------------------------------------------------------------------
-- Remotes  [CONTRACT §2.1] (all under ReplicatedStorage/Remotes; created only by Shared/Remotes.Init)
------------------------------------------------------------------------
Adapter.RemoteFolderName = Constants.RemotesFolderName -- "Remotes"
Adapter.MatchRemotes = { -- logical -> remote name; every one is in Constants.Remotes
	MatchState = Constants.Remotes.MatchStateChanged,
	Score = Constants.Remotes.ScoreUpdated,
	Feed = Constants.Remotes.EliminationFeed,
	Results = Constants.Remotes.MatchResults,
	Team = Constants.Remotes.TeamAssigned,
	Respawn = Constants.Remotes.RespawnTimer,
}

-- CR-1: Bot 4's own remotes. Names are PROPOSED; they must be added to Constants.Remotes by Bot 1.
Adapter.Bot4Remotes = {
	ProfileSync = "ProfileSync", -- S2C snapshot {status, persistable, settings, loadout, credits, stats, inventory, tutorialDone}
	SettingsUpdate = "SettingsUpdate", -- C2S (partial settings table)
	LoadoutUpdate = "LoadoutUpdate", -- C2S ({hero, primary, melee})
	EquipUpdate = "EquipUpdate", -- C2S (slot:string, cosmeticId:string?)
	TutorialDone = "TutorialDone", -- C2S ()
}
-- CR-4 (approved): S2C "ScoreboardUpdated" list of {userId, team, kills, deaths}, Bot 1 sends it.
Adapter.ProposedRemotes = { Scoreboard = "ScoreboardUpdated" } -- RequestPlay removed: CR-2 deferred (no live Play button in M1)

------------------------------------------------------------------------
-- Match states / teams  [CONTRACT §7, Constants]
------------------------------------------------------------------------
Adapter.MatchStates = Constants.MatchStates -- Lobby, Intermission, Countdown, Active, Results
Adapter.MaxPlayers = Config.Match.MaxPlayers or 12 -- [CONTRACT v1.2.0] 6v6 cap; overflow => Spectator
Adapter.MinPlayersToStart = Config.Match.DevSolo and 1 or Config.Match.MinPlayersToStart or 2 -- mirrors MatchMachine:MinPlayers
Adapter.ScoreLimit = Config.Match.ScoreLimit or 75
Adapter.Teams = { "Red", "Blue" } -- ids [CONTRACT]; "Spectator" is internal (TeamAssigned may send it)
Adapter.TeamAttribute = Config.Attributes.Team -- "MayhemTeam" (player attribute)
Adapter.AliveAttribute = Config.Attributes.Alive -- "MayhemAlive" (character attribute)
Adapter.ProtectedAttribute = Config.Attributes.SpawnProtectedUntil -- server time

------------------------------------------------------------------------
-- Input actions [CONTRACT §4]; names fixed, semantics there. Bot 2 owns handlers.
------------------------------------------------------------------------
Adapter.Actions = {
	Fire = "Mayhem_Fire", -- hold
	Aim = "Mayhem_Aim", -- hold
	Reload = "Mayhem_Reload", -- press
	SwapWeapon = "Mayhem_SwapWeapon", -- press
	Melee = "Mayhem_Melee", -- press
	Sprint = "Mayhem_Sprint", -- hold
	Crouch = "Mayhem_Crouch", -- toggle on mobile, hold on PC/gamepad
	Jump = "Mayhem_Jump", -- press
	ShoulderSwap = "Mayhem_ShoulderSwap", -- press
	Ability1 = "Mayhem_Ability1", -- press (Q / ButtonL1)
	Ability2 = "Mayhem_Ability2", -- press (E / DPadUp)
	Ability3 = "Mayhem_Ability3", -- press ultimate (X / DPadDown)
}
-- semantic used by TouchButtons: "hold" = Begin on touch, End on release; "press" = Begin then End; "toggle" = alternate
Adapter.ActionKind = {
	Fire = "hold", Aim = "hold", Sprint = "hold", Reload = "press", SwapWeapon = "press", Melee = "press",
	Crouch = "toggle", Jump = "press", ShoulderSwap = "press", Ability1 = "press", Ability2 = "press", Ability3 = "press",
}

-- [CONTRACT §4] "Bot 4 draws touch buttons and calls the same action handlers via InputActions.Trigger(name, state)".
-- Module path per Bot 2's slice (not stated in the contract text): PlayerScripts/Client/Combat/InputActions. Trigger no-ops for unregistered names.
-- CR-5 CONFIRMED by Bot 2: path PlayerScripts/Client/Combat/InputActions, Trigger(name, state).
-- Crouch = HOLD on keyboard and controller, TOGGLE on touch. Crouching while sprinting starts the slide.
-- Handlers for Sprint, Crouch, Jump, ShoulderSwap are PENDING (milestone 2): touch buttons for them are disabled until then.
Adapter.InputActionsPath = { "Client", "Combat", "InputActions" }
Adapter.ActionHandlers = { -- flip each to true when Bot 2 ships the handler (milestone 2)
	Sprint = false, Crouch = false, Jump = false, ShoulderSwap = false,
}
Adapter.ActionPendingReason = "Coming in milestone 2"
local inputModule, inputTried = nil, false
function Adapter.triggerAction(logicalName, state) -- state: Enum.UserInputState.Begin/End
	local actionName = Adapter.Actions[logicalName]
	if not actionName or Adapter.ActionHandlers[logicalName] == false then
		return false -- handler not shipped yet (milestone 2): never send
	end
	if not inputModule and not inputTried then
		inputTried = true
		local node = Players.LocalPlayer:FindFirstChild("PlayerScripts")
		for _, n in ipairs(Adapter.InputActionsPath) do
			node = node and node:FindFirstChild(n)
		end
		if node and node:IsA("ModuleScript") then
			local ok, mod = pcall(require, node)
			if ok and type(mod) == "table" and type(mod.Trigger) == "function" then
				inputModule = mod
			end
		end
	end
	if inputModule then
		inputModule.Trigger(actionName, state)
		return true
	end
	return false
end
function Adapter.inputAvailable()
	return inputModule ~= nil
end

------------------------------------------------------------------------
-- Catalog [CONTRACT §5]. Availability flags are Bot 4 UI decisions (honest disabled labels).
------------------------------------------------------------------------
Adapter.Catalog = {
	Heroes = {
		hero_vanguard = {
			id = "hero_vanguard", name = "Vanguard", blurb = "Balanced all-rounder.",
			available = true, starter = true, weapons = { "rifle_r1", "sword_s1" }, abilities = {},
		},
		hero_eclipse_reaper = {
			id = "hero_eclipse_reaper", name = "Eclipse Reaper", blurb = "Fast duelist: Shadow Slash, Phantom Dash, Total Eclipse.",
			available = false, reason = "Abilities arrive in combat milestone 1b", -- [CONTRACT errata 1.1.1]: ability events not built yet
			weapons = { "rifle_r1", "sword_s1" }, abilities = { "reaper_shadow_slash", "reaper_phantom_dash", "reaper_total_eclipse" },
		},
	},
	Weapons = {
		rifle_r1 = { id = "rifle_r1", name = "Rifle", slot = "primary", available = true, starter = true },
		sword_s1 = { id = "sword_s1", name = "Sword", slot = "melee", available = true, starter = true },
	},
	Abilities = {
		reaper_shadow_slash = { id = "reaper_shadow_slash", name = "Shadow Slash", action = "Ability1" },
		reaper_phantom_dash = { id = "reaper_phantom_dash", name = "Phantom Dash", action = "Ability2" },
		reaper_total_eclipse = { id = "reaper_total_eclipse", name = "Total Eclipse", action = "Ability3" },
	},
	-- PLACEHOLDER CATALOG (Bot 1 ruling: placeholders allowed, clearly labelled). NOT final art/names/prices.
	-- COSMETIC ONLY: no entry may carry stats, damage, health, speed, ammo or any combat effect. `placeholder=true` entries are
	-- never purchasable (Commerce.Products is empty and LivePurchasesEnabled=false); they exist so equip/preview/ownership code can be tested.
	-- price is in earned Credits only (provisional, CR-6); robuxProductId stays nil until a real product ID exists.
	Cosmetics = {
		cos_placeholder_trail_spark = { id = "cos_placeholder_trail_spark", name = "[PLACEHOLDER] Spark Trail", slot = "trail", placeholder = true, cosmeticOnly = true, price = 100 },
		cos_placeholder_emote_wave = { id = "cos_placeholder_emote_wave", name = "[PLACEHOLDER] Wave Emote", slot = "emote", placeholder = true, cosmeticOnly = true, price = 100 },
		cos_placeholder_skin_vanguard_alt = { id = "cos_placeholder_skin_vanguard_alt", name = "[PLACEHOLDER] Vanguard Alt Skin", slot = "skin", heroId = "hero_vanguard", placeholder = true, cosmeticOnly = true, price = 250 },
		cos_placeholder_skin_reaper_alt = { id = "cos_placeholder_skin_reaper_alt", name = "[PLACEHOLDER] Eclipse Reaper Alt Skin", slot = "skin", heroId = "hero_eclipse_reaper", placeholder = true, cosmeticOnly = true, price = 250 },
		cos_placeholder_weaponskin_rifle = { id = "cos_placeholder_weaponskin_rifle", name = "[PLACEHOLDER] Rifle Wrap", slot = "weaponskin_primary", placeholder = true, cosmeticOnly = true, price = 150 },
	},
	CosmeticSlots = { "trail", "emote", "skin", "weaponskin_primary" },
	StarterLoadout = { hero = "hero_vanguard", primary = "rifle_r1", melee = "sword_s1" }, -- [CONTRACT §8 default]
}

Adapter.Features = {
	HeroSelect = { enabled = true },
	LoadoutSelect = { enabled = true },
	Shop = { enabled = false, reason = "Shop is closed: placeholder items only, no live purchases yet" },
	Quests = { enabled = false, reason = "Not planned for launch" },
	Abilities = { enabled = false, reason = "Abilities arrive in milestone 1b" }, -- [CONTRACT v1.2.0] CooldownSync/AbilitySync deferred
	Ranked = { enabled = false, reason = "Not planned for launch" },
}

------------------------------------------------------------------------
-- Economy [CR-6]: Config.Economy is Bot 4's section of Config but Bot 1 owns the file. Defaults below are
-- PROPOSED and are used until Config.Economy supplies them.
------------------------------------------------------------------------
local econ = Config.Economy or {}
-- CR-6: Bot 1 approved these ONLY as provisional placeholders; do not tune/announce until playtest data exists.
Adapter.Rewards = {
	CreditsPerElimination = econ.CreditsPerElimination or 10,
	CreditsWinBonus = econ.CreditsWinBonus or 50,
	CreditsLossBonus = econ.CreditsLossBonus or 20,
	CreditsMatchCap = econ.CreditsMatchCap or 400,
}
Adapter.Commerce = {
	LivePurchasesEnabled = false, -- hard gate (server refuses receipts while false)
	Products = {
		-- PLACEHOLDER: no real developer product IDs exist. Real form:
		-- [REAL_PRODUCT_ID] = { id = "prod_x", grant = { cosmetics = { "cos_x" } } }   -- cosmetics ONLY
	},
}

------------------------------------------------------------------------
-- Normalizers: untrusted-ish payloads -> clean display tables (nil = drop)
------------------------------------------------------------------------
local function num(v, default)
	if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then
		return v
	end
	return default
end
local function str(v, maxLen)
	return type(v) == "string" and string.sub(v, 1, maxLen or 64) or nil
end
local function teamOrNil(v)
	return (v == "Red" or v == "Blue") and v or nil
end

Adapter.Normalize = {
	MatchState = function(p) -- [CONTRACT §2.1]
		if type(p) ~= "table" or type(p.state) ~= "string" or not Adapter.MatchStates[p.state] then
			return nil
		end
		return {
			state = p.state, matchId = str(p.matchId) or "", endsAt = num(p.endsAt), serverTime = num(p.serverTime),
			target = num(p.targetEliminations, Config.Match.ScoreLimit), reason = str(p.reason),
			winner = (p.winner == "Red" or p.winner == "Blue" or p.winner == "Draw") and p.winner or nil,
			red = num(p.red), blue = num(p.blue),
		}
	end,
	Score = function(p)
		if type(p) ~= "table" then
			return nil
		end
		return { red = math.max(0, num(p.red, 0)), blue = math.max(0, num(p.blue, 0)), target = math.max(1, num(p.target, Config.Match.ScoreLimit)) }
	end,
	Feed = function(p)
		if type(p) ~= "table" then
			return nil
		end
		-- contract v1.2.1: suicide=true when killer==nil or killer==victim. Derive defensively too, then DROP the killer so the
		-- HUD can never credit one.
		local suicide = p.suicide == true or p.killerUserId == nil and p.killerName == nil or (p.killerUserId ~= nil and p.killerUserId == p.victimUserId)
		if suicide then
			return { suicide = true, scored = false, victimName = str(p.victimName) or "?", victimTeam = teamOrNil(p.victimTeam), victimUserId = num(p.victimUserId), weaponId = str(p.weaponId) }
		end
		return {
			killerName = str(p.killerName), killerTeam = teamOrNil(p.killerTeam), killerUserId = num(p.killerUserId),
			victimName = str(p.victimName) or "?", victimTeam = teamOrNil(p.victimTeam), victimUserId = num(p.victimUserId),
			weaponId = str(p.weaponId), scored = p.scored == true, suicide = false,
		}
	end,
	Results = function(p)
		if type(p) ~= "table" then
			return nil
		end
		local players = {}
		for _, r in ipairs(type(p.players) == "table" and p.players or {}) do
			if type(r) == "table" then
				table.insert(players, { userId = num(r.userId, 0), name = str(r.name) or "?", team = teamOrNil(r.team), kills = num(r.kills, 0), deaths = num(r.deaths, 0) })
			end
		end
		return {
			matchId = str(p.matchId) or "", reason = str(p.reason),
			winner = (p.winner == "Red" or p.winner == "Blue") and p.winner or "Draw",
			red = num(p.red, 0), blue = num(p.blue, 0), players = players,
		}
	end,
	Team = function(p)
		if type(p) ~= "table" then
			return nil
		end
		return { team = (p.team == "Red" or p.team == "Blue") and p.team or "Spectator" }
	end,
	Respawn = function(p)
		if type(p) ~= "table" then
			return nil
		end
		return { seconds = math.max(0, num(p.seconds, 0)), serverTime = num(p.serverTime) }
	end,
	-- CR-4 proposed shape
	-- CR-4 approved: Bot 1 sends a LIST of {userId, team, kills, deaths} (<= 1/s). Accepts a bare list or {rows=list}.
	-- Names are NOT in the payload: client resolves them from Players (or "Player").  Capped at 24 rows.
	Scoreboard = function(p)
		local list = p
		if type(p) == "table" and p.rows ~= nil then
			list = p.rows
		end
		if type(list) ~= "table" then
			return nil
		end
		local rows = {}
		for i, r in ipairs(list) do
			if i > 24 then break end
			if type(r) == "table" then
				local uid = num(r.userId, 0)
				local pl = uid ~= 0 and Players:GetPlayerByUserId(uid) or nil
				table.insert(rows, { userId = uid, name = str(r.name) or (pl and pl.DisplayName) or "Player", team = teamOrNil(r.team), kills = math.max(0, num(r.kills, 0)), deaths = math.max(0, num(r.deaths, 0)) })
			end
		end
		return { rows = rows }
	end,
}

------------------------------------------------------------------------
-- Event bus (screens subscribe here only)
------------------------------------------------------------------------
Adapter.Events = {
	-- match/meta (remotes)
	MatchState = Signal.new(), Score = Signal.new(), Feed = Signal.new(), Results = Signal.new(),
	Team = Signal.new(), Respawn = Signal.new(), Scoreboard = Signal.new(),
	-- combat (read-only mirrors of Bot 2's client state) [CONTRACT §3]
	Ammo = Signal.new(), -- {weaponId, mag, reserve}
	ReloadStarted = Signal.new(), -- {weaponId, duration}
	ReloadEnded = Signal.new(), -- {weaponId, completed}
	WeaponEquipped = Signal.new(), -- {weaponId}
	AbilityCooldown = Signal.new(), -- {abilityId, readyAt, duration}   readyAt = server time
	DamageTaken = Signal.new(), -- {amount, direction:Vector3 world unit, attackerUserId?}  (amount, sourceDirection, attackerUserId?) per v1.2.0
	-- Local client presentation events: BindableEvents (NOT remotes) in ReplicatedStorage/CombatPresentation. CONFIRMED by Bot 2:
	--   Recoil(pitchDeg, yawDeg) degrees   DryFire(weaponId)   AimChanged(isAiming: boolean)
	Recoil = Signal.new(), -- {pitchDeg, yawDeg}  (HUD does not use it; kept for Bot 3 / reticle owners)
	DryFire = Signal.new(), -- {weaponId}
	AimChanged = Signal.new(), -- {aiming}
	HitConfirmed = Signal.new(), -- {damage, headshot, eliminated}
	-- local character
	Health = Signal.new(), -- {current, max}
}
Adapter.ConnectionChanged = Signal.new() -- (status, missingNames)
Adapter._status, Adapter._missing = "Connecting", {}
Adapter.CombatSource = "None" -- "CombatState" | "Presentation" | "None"
Adapter.Latest = {} -- last normalized payload per event (for late-built screens)

function Adapter.getStatus()
	return Adapter._status, Adapter._missing
end
function Adapter.serverNow()
	return Workspace:GetServerTimeNow()
end

local function emit(name, payload)
	Adapter.Latest[name] = payload
	Adapter.Events[name]:Fire(payload)
end

-- Debug/preview/test injection; goes through the same normalizers where one exists.
function Adapter.emit(name, raw)
	local norm = Adapter.Normalize[name]
	local clean = norm and norm(raw) or raw
	if clean == nil or not Adapter.Events[name] then
		return false
	end
	emit(name, clean)
	return true
end

local function setStatus(status, missing)
	Adapter._status, Adapter._missing = status, missing or {}
	Adapter.ConnectionChanged:Fire(status, Adapter._missing)
end

------------------------------------------------------------------------
-- Combat state mirror. Preferred: Bot 2's Client/Combat/CombatState (contract §3).
-- Fallback: the slice's CombatPresentation BindableEvents (ReplicatedStorage/CombatPresentation).
-- Argument orders differ between the two for DamageTaken; both are handled by type.
------------------------------------------------------------------------
local function attachCombatState(cs)
	local function hook(sigName, fn)
		local sig = cs[sigName]
		if sig and sig.Connect then
			sig:Connect(fn)
		end
	end
	hook("AmmoChanged", function(w, mag, reserve) emit("Ammo", { weaponId = str(w, 48), mag = num(mag, 0), reserve = num(reserve, 0) }) end)
	hook("ReloadStarted", function(w, d) emit("ReloadStarted", { weaponId = str(w, 48), duration = num(d, 0) }) end)
	hook("ReloadEnded", function(w, done) emit("ReloadEnded", { weaponId = str(w, 48), completed = done == true }) end)
	hook("WeaponEquipped", function(w) emit("WeaponEquipped", { weaponId = str(w, 48) }) end)
	hook("AbilityCooldown", function(a, readyAt, d) emit("AbilityCooldown", { abilityId = str(a, 48), readyAt = num(readyAt, 0), duration = num(d, 0) }) end)
	hook("DamageTaken", function(amount, dir, attacker) emit("DamageTaken", { amount = num(amount, 0), direction = typeof(dir) == "Vector3" and dir or nil, attackerUserId = num(attacker) }) end)
	hook("HitConfirmed", function(d, h, e) emit("HitConfirmed", { damage = num(d, 0), headshot = h == true, eliminated = e == true }) end)
	local ok, state = pcall(function() return cs.Get() end)
	if ok and type(state) == "table" then
		if state.equippedWeaponId then emit("WeaponEquipped", { weaponId = state.equippedWeaponId }) end
		for w, a in pairs(state.ammo or {}) do emit("Ammo", { weaponId = w, mag = num(a.mag, 0), reserve = num(a.reserve, 0) }) end
		for id, c in pairs(state.abilities or {}) do emit("AbilityCooldown", { abilityId = id, readyAt = num(c.readyAt, 0), duration = num(c.duration, 0) }) end
	end
end

local function attachPresentation(folder)
	local function ev(name, fn)
		local be = folder:FindFirstChild(name)
		if be and be:IsA("BindableEvent") then
			be.Event:Connect(fn)
		end
	end
	-- NOTE contract v1.2.1: server AmmoSync(weaponId, mag, reserve, reloading, ackSeq) is consumed by Bot 2's WeaponController,
	-- which re-publishes AmmoChanged(weaponId, mag, reserve). ackSeq is prediction bookkeeping and is NOT needed by the HUD [ASSUMED].
	ev("AmmoChanged", function(w, mag, reserve) emit("Ammo", { weaponId = str(w, 48), mag = num(mag, 0), reserve = num(reserve, 0) }) end)
	ev("ReloadStarted", function(w, d) emit("ReloadStarted", { weaponId = str(w, 48), duration = num(d, 0) }) end)
	ev("ReloadFinished", function(w) emit("ReloadEnded", { weaponId = str(w, 48), completed = true }) end)
	ev("ReloadCancelled", function(w) emit("ReloadEnded", { weaponId = str(w, 48), completed = false }) end)
	ev("WeaponSwapped", function(w) emit("WeaponEquipped", { weaponId = str(w, 48) }) end)
	ev("HitMarker", function(d, h, e) emit("HitConfirmed", { damage = num(d, 0), headshot = h == true, eliminated = e == true }) end)
	ev("AbilityCooldown", function(a, readyAt, d) emit("AbilityCooldown", { abilityId = str(a, 48), readyAt = num(readyAt, 0), duration = num(d, 0) }) end)
	ev("DamageTaken", function(a, b, c) -- contract v1.2.0: (amount, sourceDirection, attackerUserId?). Old slice fired (direction, amount): tolerate by type.
		if typeof(a) == "Vector3" then
			emit("DamageTaken", { amount = num(b, 0), direction = a })
		else
			emit("DamageTaken", { amount = num(a, 0), direction = typeof(b) == "Vector3" and b or nil, attackerUserId = num(c) })
		end
	end)
end

-- Local presentation BindableEvents (confirmed by Bot 2). Bound independently of CombatSource, once each, nil-safe:
-- a missing folder/event is simply retried later (Adapter.start retry loop); nothing errors if Bot 2's client isn't up yet.
local localBound = { Recoil = false, DryFire = false, AimChanged = false }
local LOCAL_HANDLERS = {
	Recoil = function(pitchDeg, yawDeg) emit("Recoil", { pitchDeg = num(pitchDeg, 0), yawDeg = num(yawDeg, 0) }) end,
	DryFire = function(w) emit("DryFire", { weaponId = str(w, 48) }) end,
	AimChanged = function(isAiming) emit("AimChanged", { aiming = isAiming == true }) end,
}
local function bindLocalEvents()
	local folder = ReplicatedStorage:FindFirstChild("CombatPresentation")
	if not folder then
		return false
	end
	local all = true
	for name, handler in pairs(LOCAL_HANDLERS) do
		if not localBound[name] then
			local be = folder:FindFirstChild(name)
			if be and be:IsA("BindableEvent") then
				be.Event:Connect(handler)
				localBound[name] = true
			else
				all = false
			end
		end
	end
	return all
end
function Adapter.localEventsBound()
	return localBound.Recoil and localBound.DryFire and localBound.AimChanged
end

local function tryAttachCombat()
	bindLocalEvents()
	if Adapter.CombatSource ~= "None" then
		return
	end
	local ps = Players.LocalPlayer:FindFirstChild("PlayerScripts")
	local node = ps
	for _, n in ipairs({ "Client", "Combat", "CombatState" }) do
		node = node and node:FindFirstChild(n)
	end
	if node and node:IsA("ModuleScript") then
		local ok, cs = pcall(require, node)
		if ok and type(cs) == "table" then
			Adapter.CombatSource = "CombatState"
			attachCombatState(cs)
			return
		end
	end
	local pres = ReplicatedStorage:FindFirstChild("CombatPresentation") -- current Bot 2 slice (placeholder name)
	if pres then
		Adapter.CombatSource = "Presentation"
		attachPresentation(pres)
	end
end

local function watchHealth()
	local player = Players.LocalPlayer
	local conns = {}
	local function bind(char)
		for _, c in ipairs(conns) do c:Disconnect() end
		table.clear(conns)
		local hum = char:WaitForChild("Humanoid", 10)
		if not hum then return end
		local function push() emit("Health", { current = math.clamp(hum.Health, 0, hum.MaxHealth), max = math.max(1, hum.MaxHealth) }) end
		table.insert(conns, hum.HealthChanged:Connect(push))
		table.insert(conns, hum:GetPropertyChangedSignal("MaxHealth"):Connect(push))
		push()
	end
	player.CharacterAdded:Connect(bind)
	if player.Character then task.spawn(bind, player.Character) end
end

-- Client only; call once. Never throws if remotes are absent; reports status instead.
function Adapter.start(timeoutSeconds)
	timeoutSeconds = timeoutSeconds or 10
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild(Adapter.RemoteFolderName, timeoutSeconds)
		if not folder then
			setStatus("Unavailable", { Adapter.RemoteFolderName })
			return
		end
		local missing = {}
		for logical, remoteName in pairs(Adapter.MatchRemotes) do
			local r = folder:WaitForChild(remoteName, 3)
			if r and r:IsA("RemoteEvent") then
				r.OnClientEvent:Connect(function(p)
					Adapter.emit(logical, p)
				end)
			else
				table.insert(missing, remoteName)
			end
		end
		if Adapter.Approved.LiveScoreboard then
			local r = folder:WaitForChild(Adapter.ProposedRemotes.Scoreboard, 3)
			if r then r.OnClientEvent:Connect(function(p) Adapter.emit("Scoreboard", p) end) else table.insert(missing, Adapter.ProposedRemotes.Scoreboard) end
		end
		table.sort(missing)
		tryAttachCombat()
		setStatus(#missing == 0 and "Ready" or "Unavailable", missing)
		-- combat client may finish booting later than us: retry for a while
		for _ = 1, 20 do
			if Adapter.CombatSource ~= "None" and Adapter.localEventsBound() then break end
			task.wait(1)
			tryAttachCombat()
		end
	end)
	watchHealth()
end

-- C2S wrapper for Bot 4's own remotes (CR-1) and CR-2. Returns false when not approved/absent.
function Adapter.fireBot4(name, ...)
	if not Adapter.Approved.Bot4Remotes then
		return false
	end
	local folder = ReplicatedStorage:FindFirstChild(Adapter.RemoteFolderName)
	local r = folder and folder:FindFirstChild(Adapter.Bot4Remotes[name] or "")
	if r and r:IsA("RemoteEvent") then
		r:FireServer(...)
		return true
	end
	return false
end

return Adapter
