--!nonstrict
-- TeamService (OWNER Bot 1). UNTESTED in Studio. Pure balancing logic is unit-tested (tests/run.luau).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Signal = require(Shared.Signal)
local Remotes = require(Shared.Remotes)
local TeamBalancer = require(script.Parent.Parent.Logic.TeamBalancer)

local TeamService = { Name = "TeamService" }
TeamService.TeamChanged = Signal.new() -- (player, newTeam, oldTeam)

local teams: { [Player]: string } = {}

local function setTeam(player: Player, team: string?)
	local old = teams[player]
	teams[player] = team
	player:SetAttribute(Config.Attributes.Team, team)
	if old ~= team then
		TeamService.TeamChanged:Fire(player, team, old)
		if team then
			Remotes.Get(Constants.Remotes.TeamAssigned):FireClient(player, { team = team })
		end
	end
end

local function counts()
	local c = { Red = 0, Blue = 0 }
	for _, t in teams do
		if c[t] then
			c[t] += 1
		end
	end
	return c
end

-- [APPROVED] MaxPlayers (12) enforced here: per-team cap = min(TeamSize, MaxPlayers/2); overflow => Spectator.
local function teamCap(): number
	return TeamBalancer.teamCap(Config.Match.TeamSize, Config.Match.MaxPlayers)
end

function TeamService:Init(services)
	self.services = services
end

function TeamService:Start()
	Players.PlayerRemoving:Connect(function(p)
		teams[p] = nil
	end)
end

-- [APPROVED] returns "Red" | "Blue" | nil (Spectator/unassigned => nil).
-- PLAIN FUNCTION, canonical call style is the DOT call: TeamService.GetTeam(player) (this is what CombatService.SetTeamProvider receives).
-- A colon call TeamService:GetTeam(player) is also tolerated (self is detected and skipped).
function TeamService.GetTeam(a: any, b: any?): string?
	local player = if a == TeamService then b else a
	local t = teams[player]
	if t == "Red" or t == "Blue" then
		return t
	end
	return nil
end

function TeamService:GetPlayers(team: string): { Player }
	local out = {}
	for p, t in teams do
		if t == team and p.Parent == Players then
			table.insert(out, p)
		end
	end
	return out
end

-- Rebalance everybody (called at Countdown start).
function TeamService:AssignAll()
	local list = Players:GetPlayers()
	local byId, ids = {}, {}
	for _, p in list do
		local id = tostring(p.UserId)
		byId[id] = p
		table.insert(ids, id)
	end
	local result = TeamBalancer.assignAll(ids, teamCap(), function(n)
		return math.random(1, n)
	end)
	for id, team in result do
		setTeam(byId[id], team)
	end
end

-- Late join during a match: smaller team. Returns assigned team.
function TeamService:AssignLate(player: Player): string
	local team = TeamBalancer.pickTeam(counts(), teamCap())
	setTeam(player, team)
	return team
end

function TeamService:Clear()
	for p in teams do
		setTeam(p, nil)
	end
end

function TeamService:AreEnemies(a: Player, b: Player): boolean
	local ta, tb = teams[a], teams[b]
	return ta ~= nil and tb ~= nil and ta ~= tb and ta ~= "Spectator" and tb ~= "Spectator"
end

return TeamService
