--!nonstrict
--[[
	DataService.luau (Bot 4; Rojo: ServerScriptService/Server/Services/DataService). UNTESTED in Studio.
	Lifecycle service per contract §3: { Name, Init(self, services), Start(self), Destroy(self) }.
	Bot 1 appends `require(Services.DataService)` to the list in init.server.luau AFTER MatchService/ScoreService.

	Public API (PROPOSED; other services use the registry, dot or colon as noted):
	  DataService:IsReady(player) -> boolean                -- profile loaded & writable
	  DataService:GetLoadout(player) -> {hero, primary, melee}  -- always valid (falls back to contract default)
	  DataService:GetSession(player) -> session|nil
	  DataService:AwardMatchRewards(matchId, results)       -- also run automatically on MatchService Results
	DataStore: "PlayerData_v1", key "Player_<UserId>" [CONTRACT §8].
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Schema = require(Shared.Data.Schema)
local Progression = require(Shared.Data.Progression)
local Adapter = require(Shared.UI.ContractAdapter) -- ok on server: only the Shared/Constants-derived parts are used here
local Remotes = require(Shared.Remotes)
local PlayerData = require(script.Parent.Parent.Data.PlayerData)

local Config = require(Shared.Config)
local DataService = { Name = "DataService" }
DataService.DEFAULT_DATASTORE_NAME = "PlayerData_v1" -- [CONTRACT §8], production store
-- CR-3 (approved): store name is configurable so tests NEVER touch the production store. Resolution order:
--   1. ServerScriptService attribute "MayhemDataStoreName" (set by hand in a test place / via a test script)
--   2. Config.Economy.DataStoreName
--   3. DEFAULT_DATASTORE_NAME
-- Studio sessions with no override use "PlayerData_v1_STUDIO" so a Studio playtest can't write production data by accident.
DataService.resolveStoreName = function(attr, configName, isStudio)
	return PlayerData.resolveStoreName(attr, configName, isStudio, DataService.DEFAULT_DATASTORE_NAME)
end

local pd
local services
local remoteFolder = {} -- name -> RemoteEvent (only when Adapter.Approved.Bot4Remotes)
local buckets = {}
local sync -- forward declaration (defined below)

local function starter()
	return { heroes = {}, weapons = {}, loadout = Schema.deepCopy(Adapter.Catalog.StarterLoadout) }
end

function DataService:Init(reg)
	services = reg
	local ServerScriptService = game:GetService("ServerScriptService")
	local RunService = game:GetService("RunService")
	-- [v1.3.0 CR-3] attribute > Config.Data.StoreName (nil by default) > "PlayerData_v1" (+"_STUDIO" in Studio)
	DataService.DATASTORE_NAME = DataService.resolveStoreName(ServerScriptService:GetAttribute("MayhemDataStoreName"), Config.Data.StoreName, RunService:IsStudio())
	print("[DataService] using DataStore '" .. DataService.DATASTORE_NAME .. "'")
	local store = DataStoreService:GetDataStore(DataService.DATASTORE_NAME)
	pd = PlayerData.new({
		backend = {
			updateAsync = function(key, transform)
				return store:UpdateAsync(key, transform)
			end,
		},
		keyPrefix = Config.Data.KeyPrefix,
		schema = Schema,
		starter = starter(),
		scheduler = { wait = task.wait, spawn = task.spawn, now = os.time },
		budget = function()
			local ok, b = pcall(function()
				return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.UpdateAsync)
			end)
			return ok and b or nil
		end,
		jobId = game.JobId ~= "" and game.JobId or "studio",
		newSessionId = function()
			return HttpService:GenerateGUID(false)
		end,
		log = function(level, msg)
			(level == "error" and warn or print)("[DataService] " .. msg)
		end,
	})
	self.playerData = pd
	pd.onLockLost = function(session)
		-- Never kick (Bot 1 ruling): the player continues read-only as a guest; client shows the banner.
		local p = Players:GetPlayerByUserId(session.userId)
		if p then
			sync(p)
		end
	end
end

------------------------------------------------------------------------
local function allow(player, cost)
	local b = buckets[player]
	if not b then
		return false
	end
	local now = os.clock()
	b.tokens = math.min(b.cap, b.tokens + (now - b.t) * b.rate)
	b.t = now
	if b.tokens < cost then
		return false
	end
	b.tokens -= cost
	return true
end

-- Payload guard for untrusted remote args: plain tables only, bounded key count and depth (rate is handled by allow()).
local smallTable = Schema.isSmallTable

-- snapshot for the owning client only: never lock/transactions/receipts
local function snapshot(session)
	local d = session.data
	return {
		status = session.status, -- Active | Locked | Failed | Incompatible | LockLost
		persistable = session.persistable,
		settings = d.settings,
		loadout = d.loadout,
		credits = d.credits,
		stats = d.stats,
		inventory = d.inventory,
		tutorialDone = d.tutorialDone,
	}
end

function sync(player)
	local r = remoteFolder.ProfileSync
	local s = pd:getSession(player.UserId)
	if r and s and s.data and player.Parent then
		r:FireClient(player, snapshot(s))
	end
end

local function onPlayerAdded(player)
	buckets[player] = { tokens = 10, cap = 10, rate = 1, t = os.clock() }
	if remoteFolder.ProfileSync then
		remoteFolder.ProfileSync:FireClient(player, { status = "Loading", persistable = false })
	end
	-- B4-03: Locked/Failed loads are retried every 30 s for 5 min (quick rejoin, DataStore blip); each result is pushed to the client.
	local s = pd:loadWithRetry(player.UserId, { onResult = function(sess)
		if player.Parent ~= nil and sess.status ~= "Loading" then
			sync(player)
		end
	end }) -- yields
	if player.Parent == nil then
		return -- load() releases automatically when the player already left
	end
	if s.status ~= "Active" then
		warn(("[DataService] %s: profile not loaded (%s: %s). Guest mode, nothing is saved."):format(player.Name, s.status, tostring(s.failReason)))
	end
	sync(player)
end

function DataService:Start()
	-- CR-1 remotes: registered ONLY after Bot 1 approves (contract: no other script creates remotes outside Remotes).
	if Adapter.Approved.Bot4Remotes then
		for key, name in pairs(Adapter.Bot4Remotes) do
			remoteFolder[key] = Remotes.Register(name)
		end
		remoteFolder.SettingsUpdate.OnServerEvent:Connect(function(player, partial, extra)
			if extra ~= nil or not allow(player, 1) or not smallTable(partial, 40, 2) then
				return
			end
			local s = pd:getSession(player.UserId)
			if s and s.persistable then
				local new, changed = Schema.sanitizeSettings(partial, s.data.settings)
				if changed > 0 then
					pd:mutate(s, function(d)
						d.settings = new
					end)
				end
				sync(player)
			end
		end)
		remoteFolder.LoadoutUpdate.OnServerEvent:Connect(function(player, req, extra)
			if extra ~= nil or not allow(player, 2) or not smallTable(req, 6, 0) then
				return
			end
			local s = pd:getSession(player.UserId)
			if s and s.persistable then
				local ok, clean = Schema.validateLoadout(req, s.data.inventory, Adapter.Catalog)
				if ok then
					pd:mutate(s, function(d)
						d.loadout = clean
					end)
				end
				sync(player)
			end
		end)
		remoteFolder.EquipUpdate.OnServerEvent:Connect(function(player, slot, cosmeticId, extra)
			if extra ~= nil or not allow(player, 2) or type(slot) ~= "string" or (cosmeticId ~= nil and type(cosmeticId) ~= "string") then
				return
			end
			local s = pd:getSession(player.UserId)
			if s and s.persistable then
				local ok, id = Schema.validateEquip(slot, cosmeticId, s.data.inventory, Adapter.Catalog)
				if ok then
					pd:mutate(s, function(d)
						d.inventory.equipped[slot] = id
					end)
				end
				sync(player)
			end
		end)
		remoteFolder.TutorialDone.OnServerEvent:Connect(function(player, extra)
			if extra ~= nil or not allow(player, 1) then
				return
			end
			local s = pd:getSession(player.UserId)
			if s and s.persistable and not s.data.tutorialDone then
				pd:mutate(s, function(d)
					d.tutorialDone = true
				end)
				sync(player)
			end
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
		local s = pd:getSession(player.UserId)
		if s then
			task.spawn(function()
				pd:release(s)
			end)
		end
	end)
	pd:startAutosave()

	-- Reward on match end. Idempotent per (matchId, userId). Aborted matches pay nothing.
	local match = services.MatchService
	if match and match.StateChanged then
		match.StateChanged:Connect(function(newState, _old, payload)
			if newState == "Results" and type(payload) == "table" and Progression.paysCredits(payload.reason) then -- whitelist: Aborted/BothTeamsEmpty/EmptyTeam and unknown reasons pay nothing (Bot 1 ruling)
				self:AwardMatchRewards(match:GetMatchId(), payload.winner)
			end
		end)
	else
		warn("[DataService] MatchService.StateChanged missing; match rewards will not be paid")
	end
end

function DataService:IsReady(player)
	local s = pd:getSession(player.UserId)
	return s ~= nil and s.persistable == true
end

function DataService:GetSession(player)
	return pd:getSession(player.UserId)
end

function DataService:GetLoadout(player)
	local s = pd:getSession(player.UserId)
	if s and s.data then
		local ok, clean = Schema.validateLoadout(s.data.loadout, s.data.inventory, Adapter.Catalog)
		if ok then
			return clean
		end
	end
	return Schema.deepCopy(Adapter.Catalog.StarterLoadout)
end

-- matchId: OPAQUE non-empty string from MatchService:GetMatchId() (unique across servers; Bot 1 owns that). winner: "Red"|"Blue"|"Draw".
-- Payout rule (B4-05, see Progression.settleMatch): every player present on Red/Blue at Results with a persistable profile is
-- paid once; kills/deaths come from ScoreService (0 if no row). Key "match:<matchId>:<userId>" => idempotent per match.
function DataService:AwardMatchRewards(matchId, winner)
	local score = services.ScoreService
	if not score then
		return
	end
	local roster = {}
	local teamSvc = services.TeamService
	if teamSvc and teamSvc.GetTeam then
		for _, p in ipairs(Players:GetPlayers()) do
			table.insert(roster, { userId = p.UserId, team = teamSvc.GetTeam(p) })
		end
	else
		for _, row in ipairs(score:GetPlayerStats()) do -- fallback: roster = players with a stat row
			table.insert(roster, { userId = row.userId, team = row.team })
		end
	end
	for _, item in ipairs(Progression.settleMatch(roster, score:GetPlayerStats(), winner, Adapter.Rewards)) do
		local txId = Progression.rewardTxId(matchId, item.userId)
		local s = pd:getSession(item.userId)
		if txId and s and s.persistable then
			pd:grantReward(s, txId, item.reward)
			local p = Players:GetPlayerByUserId(item.userId)
			if p then
				sync(p)
			end
		end
	end
end

function DataService:Destroy()
	if pd then
		pd:shutdown() -- yields up to config.shutdownDeadline (25 s); BindToClose allows 30 s
	end
end

return DataService
