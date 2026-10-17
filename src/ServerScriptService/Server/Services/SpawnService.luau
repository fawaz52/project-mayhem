--!nonstrict
-- SpawnService (OWNER Bot 1). UNTESTED in Studio. Selection logic unit-tested via Logic/SpawnSelector.
-- Players.CharacterAutoLoads is set to false; SpawnService is the only caller of LoadCharacter.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Signal = require(Shared.Signal)
local Remotes = require(Shared.Remotes)
local SpawnSelector = require(script.Parent.Parent.Logic.SpawnSelector)

local SpawnService = { Name = "SpawnService" }
SpawnService.CharacterSpawned = Signal.new() -- (player, character, markerId)
SpawnService.CharacterDied = Signal.new() -- (player, character)

local lastUsed: { [string]: number } = {}
local respawnToken: { [Player]: number } = {}
local deathConn: { [Player]: RBXScriptConnection } = {}
local respawnEnabled = true -- [APPROVED v1.2.0] enabled in every state except Results (MatchService drives it)
local lifeIds: { [Player]: number } = {}

local function now()
	return Workspace:GetServerTimeNow()
end

local function markerFolder(): Instance?
	local node: Instance? = Workspace
	for _, name in Config.Spawn.MarkerFolderPath do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function collectMarkers()
	local out = {}
	local folder = markerFolder()
	if not folder then
		return out
	end
	for _, inst in folder:GetChildren() do
		if inst:IsA("BasePart") then
			local team = string.match(inst.Name, Config.Spawn.MarkerNamePattern)
			if team == "Red" or team == "Blue" or team == "Lobby" then
				table.insert(out, { Id = inst:GetFullName(), Position = inst.Position, Team = team, Part = inst })
			end
		end
	end
	return out
end

function SpawnService:Init(services)
	self.services = services
	Players.CharacterAutoLoads = false
end

function SpawnService:Start()
	Players.PlayerRemoving:Connect(function(p)
		respawnToken[p] = nil
		lifeIds[p] = nil
		if deathConn[p] then
			deathConn[p]:Disconnect()
			deathConn[p] = nil
		end
	end)
end

local function livingEnemyPositions(team: string, services): { Vector3 }
	local out = {}
	for _, p in Players:GetPlayers() do
		local t = services.TeamService.GetTeam(p)
		if t and t ~= team and t ~= "Spectator" then
			local char = p.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if hum and hum.Health > 0 and root then
				table.insert(out, (root :: BasePart).Position)
			end
		end
	end
	return out
end

-- Pick marker for a team ("Red"|"Blue"|"Lobby"). Returns marker table or nil if none authored.
function SpawnService:GetLifeId(player: Player): number
	return lifeIds[player] or 0
end

function SpawnService:SelectMarker(team: string, excluded: { [string]: boolean }?)
	local markers = collectMarkers()
	local enemies = if team == "Lobby" then {} else livingEnemyPositions(team, self.services)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local chars = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(chars, p.Character)
		end
	end
	params.FilterDescendantsInstances = chars
	local isExposed = nil
	if Config.Spawn.CheckLineOfSight then
		isExposed = function(m, enemyPos)
			local origin = m.Position + Vector3.new(0, 3, 0)
			local hit = Workspace:Raycast(origin, (enemyPos + Vector3.new(0, 2, 0)) - origin, params)
			return hit == nil -- nothing blocking => exposed
		end
	end
	local marker = SpawnSelector.select(markers, team, enemies, lastUsed, now(), Config.Spawn, function(n)
		return math.random(1, n)
	end, isExposed, excluded)
	if marker then
		lastUsed[marker.Id] = now() -- claim immediately (LoadCharacter yields; concurrent spawns must see it)
		if excluded then
			excluded[marker.Id] = true
		end
	end
	return marker
end

local function watchDeath(self, player: Player, character: Model)
	if deathConn[player] then
		deathConn[player]:Disconnect()
	end
	local hum = character:WaitForChild("Humanoid", 5)
	if not hum then
		return
	end
	deathConn[player] = hum.Died:Connect(function()
		character:SetAttribute(Config.Attributes.Alive, false)
		self.CharacterDied:Fire(player, character)
		if respawnEnabled then
			self:ScheduleRespawn(player)
		end
	end)
end

-- kind: "Match" (team marker) or "Lobby".
-- reserved (optional): shared marker-id set for one spawn pass (SpawnEveryone) so no marker is reused while free ones exist.
function SpawnService:SpawnPlayer(player: Player, kind: string?, reserved: { [string]: boolean }?)
	if player.Parent ~= Players then
		return
	end
	local team = if kind == "Lobby" then "Lobby" else self.services.TeamService.GetTeam(player)
	if team == nil or team == "Spectator" then
		team = "Lobby"
	end
	local marker = self:SelectMarker(team, reserved)
	lifeIds[player] = (lifeIds[player] or 0) + 1 -- new life => new deathId for this player
	player:LoadCharacter()
	local char = player.Character
	if not char then
		return
	end
	local markerId = nil
	if marker then
		markerId = marker.Id
		-- Face away from marker's back; PivotTo on character after load
		char:PivotTo(marker.Part.CFrame + Vector3.new(0, 4, 0))
	else
		-- never fall through to the engine default (0,0,0): use the configurable fallback and say so
		warn(("[SpawnService] no '%s' spawn marker authored under Workspace.%s; using Config.Spawn.FallbackPosition %s"):format(
			team, table.concat(Config.Spawn.MarkerFolderPath, "."), tostring(Config.Spawn.FallbackPosition)))
		char:PivotTo(CFrame.new(Config.Spawn.FallbackPosition))
	end
	char:SetAttribute(Config.Attributes.Alive, true)
	if team ~= "Lobby" then
		self:_protect(player, char)
	end
	task.spawn(watchDeath, self, player, char)
	self.CharacterSpawned:Fire(player, char, markerId)
end

-- [APPROVED] 3 s ForceField; ends early when Bot 2 calls EndProtection on first fire/melee.
function SpawnService:_protect(player: Player, char: Model)
	local old = char:FindFirstChildOfClass("ForceField")
	if old then
		old:Destroy()
	end
	local ff = Instance.new("ForceField")
	ff.Visible = true
	ff.Parent = char
	char:SetAttribute(Config.Attributes.SpawnProtectedUntil, now() + Config.Spawn.ProtectionSeconds)
	task.delay(Config.Spawn.ProtectionSeconds, function()
		if ff.Parent then
			ff:Destroy()
		end
	end)
end

function SpawnService:EndProtection(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local ff = char:FindFirstChildOfClass("ForceField")
	if ff then
		ff:Destroy()
	end
	char:SetAttribute(Config.Attributes.SpawnProtectedUntil, nil)
end

function SpawnService:SetRespawnEnabled(enabled: boolean)
	respawnEnabled = enabled
	if not enabled then
		table.clear(respawnToken)
	end
end

function SpawnService:IsRespawnEnabled(): boolean
	return respawnEnabled
end

function SpawnService:ScheduleRespawn(player: Player)
	local token = (respawnToken[player] or 0) + 1
	respawnToken[player] = token
	local delay = Config.Spawn.RespawnDelaySeconds
	Remotes.Get(Constants.Remotes.RespawnTimer):FireClient(player, { seconds = delay, serverTime = now() })
	task.delay(delay, function()
		if respawnToken[player] ~= token or not respawnEnabled or player.Parent ~= Players then
			return -- cancelled (match ended, left, or died again)
		end
		self:SpawnPlayer(player)
	end)
end

function SpawnService:CancelAllRespawns()
	table.clear(respawnToken)
end

function SpawnService:SpawnEveryone(kind: string?)
	local reserved: { [string]: boolean } = {} -- one pass => one marker per player while enough markers exist
	for _, p in Players:GetPlayers() do
		task.spawn(self.SpawnPlayer, self, p, kind, reserved) -- marker selection runs synchronously before the first yield
	end
end

function SpawnService:Destroy()
	for _, c in deathConn do
		c:Disconnect()
	end
	table.clear(deathConn)
end

return SpawnService
