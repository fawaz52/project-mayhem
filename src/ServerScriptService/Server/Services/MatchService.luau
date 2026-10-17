--!nonstrict
-- MatchService (OWNER Bot 1). UNTESTED in Studio. State machine logic unit-tested via Logic/MatchMachine.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Signal = require(Shared.Signal)
local Remotes = require(Shared.Remotes)
local MatchMachine = require(script.Parent.Parent.Logic.MatchMachine)
local MatchIdGenerator = require(script.Parent.Parent.Logic.MatchIdGenerator)

local States = Constants.MatchStates

local MatchService = { Name = "MatchService" }
MatchService.StateChanged = Signal.new() -- (newState, oldState, payload)

local machine
local idGen -- created once per server in Init
local running = false

local function now()
	return Workspace:GetServerTimeNow()
end

function MatchService:Init(services)
	self.services = services
	machine = MatchMachine.new(Config.Match, now())
	idGen = MatchIdGenerator.new(game.JobId, os.time(), function(n)
		return math.random(1, n)
	end)
end

function MatchService:GetState(): string
	return machine.State
end

-- [v1.3.2 pending] STRING, unique across servers/restarts: "<JobId|studio boot stamp>-<per-server counter>".
-- machine.MatchId stays the per-server numeric counter (0 before the first match).
function MatchService:GetMatchId(): string
	return idGen.format(machine.MatchId)
end

function MatchService:_payload(extra)
	local p = {
		state = machine.State,
		matchId = idGen.format(machine.MatchId),
		endsAt = machine.EndsAt, -- server time (Workspace:GetServerTimeNow) or nil
		serverTime = now(),
		mode = Config.Match.Mode,
		targetEliminations = Config.Match.ScoreLimit,
	}
	if extra then
		for k, v in extra do
			p[k] = v
		end
	end
	return p
end

function MatchService:_broadcast(extra, player: Player?)
	local ev = Remotes.Get(Constants.Remotes.MatchStateChanged)
	if player then
		ev:FireClient(player, self:_payload(extra))
	else
		ev:FireAllClients(self:_payload(extra))
	end
end

-- [APPROVED] combat is enabled only while Active. CombatService is Bot 2's module (dot-call API).
function MatchService:_setCombat(enabled: boolean)
	local combat = self.services.CombatService
	if combat and combat.SetEnabled then
		combat.SetEnabled(enabled)
	end
end

-- Runs one labelled step; an error is logged and never aborts the remaining steps (contract v1.2.0 §7).
local function safe(label: string, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn(("[MatchService] %s failed: %s"):format(label, tostring(err)))
	end
	return ok
end

-- Side-effect order (each pcall-protected, so a failure cannot skip later steps or the broadcast):
--   1. combat/credit gates  2. per-state effects  3. MatchStateChanged broadcast  4. StateChanged signal
function MatchService:_apply(t)
	local svc = self.services
	local spawn, teams, score = svc.SpawnService, svc.TeamService, svc.ScoreService
	local extra = { reason = t.reason, winner = t.winner }

	-- 1. gates first: combat and kill credit are closed BEFORE anything that could kill or reset characters.
	local active = t.to == States.Active
	safe("combat gate", self._setCombat, self, active)
	safe("credit gate", function()
		score:SetCreditEnabled(active)
	end)

	-- 2. state effects. Respawn is enabled in every state except Results.
	if t.to == States.Intermission then
		safe("intermission", function()
			score:Reset()
			spawn:SetRespawnEnabled(true)
		end)
	elseif t.to == States.Countdown then
		safe("countdown", function()
			score:Reset()
			teams:AssignAll()
			spawn:SetRespawnEnabled(true)
			spawn:CancelAllRespawns()
			spawn:SpawnEveryone() -- distinct markers per player; Bot 2 locks input while state ~= Active
		end)
	elseif t.to == States.Active then
		safe("active", function()
			spawn:SetRespawnEnabled(true)
		end)
	elseif t.to == States.Results then
		safe("results", function()
			spawn:SetRespawnEnabled(false)
			spawn:CancelAllRespawns()
		end)
		local a, b = 0, 0
		safe("results scores", function()
			a, b = score:GetScores()
		end)
		extra.red, extra.blue = a, b
		safe("results broadcast", function()
			Remotes.Get(Constants.Remotes.MatchResults):FireAllClients({
				matchId = idGen.format(machine.MatchId),
				winner = t.winner,
				reason = t.reason,
				red = a,
				blue = b,
				players = score:GetPlayerStats(),
			})
		end)
	elseif t.to == States.Lobby then
		safe("lobby", function()
			spawn:SetRespawnEnabled(true)
			spawn:CancelAllRespawns()
			teams:Clear()
			score:Reset()
			spawn:SpawnEveryone("Lobby")
		end)
	end

	-- 3 + 4. broadcast and signal ALWAYS run
	safe("broadcast", self._broadcast, self, extra)
	safe("StateChanged signal", function()
		self.StateChanged:Fire(t.to, t.from, extra)
	end)
end

local function teamCounts(self)
	local teams = self.services.TeamService
	return #teams:GetPlayers("Red"), #teams:GetPlayers("Blue")
end

-- [APPROVED v1.2.0] synchronous win check, called by ScoreService inside the score event.
function MatchService:OnScoreChanged(red: number, blue: number)
	local t = machine:OnScore(now(), red, blue)
	if t then
		self:_apply(t)
	end
end

function MatchService:Tick()
	local a, b = self.services.ScoreService:GetScores()
	local rc, bc = teamCounts(self)
	local t = machine:Step(now(), #Players:GetPlayers(), a, b, rc, bc)
	if t then
		self:_apply(t)
	end
end

function MatchService:Start()
	running = true
	Players.PlayerAdded:Connect(function(p)
		self:_onJoin(p)
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(self._onJoin, self, p)
	end
	while running do
		-- an error in the tick body must never kill the loop
		local ok, err = pcall(self.Tick, self)
		if not ok then
			warn("[MatchService] Tick error: " .. tostring(err))
		end
		task.wait(Config.Match.TickSeconds)
	end
end

function MatchService:_onJoin(player: Player)
	local svc = self.services
	local state = machine.State
	local inMatch = state == States.Countdown or state == States.Active
	if inMatch then
		svc.TeamService:AssignLate(player)
		svc.SpawnService:SpawnPlayer(player)
	else
		svc.SpawnService:SpawnPlayer(player, "Lobby")
	end
	self:_broadcast(nil, player) -- late-join state sync
	local a, b = svc.ScoreService:GetScores()
	Remotes.Get(Constants.Remotes.ScoreUpdated):FireClient(player, { red = a, blue = b, target = Config.Match.ScoreLimit })
	svc.ScoreService:SendScoreboard(player) -- [v1.3.0 CR-4] late-join snapshot (unicast)
end

function MatchService:Destroy()
	running = false
end

return MatchService
