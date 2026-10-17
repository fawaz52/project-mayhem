--!nonstrict
-- ScoreService (OWNER Bot 1). UNTESTED in Studio. Rules unit-tested via Logic/ScoreLogic.
-- Bot 2's CombatService is the ONLY caller of RegisterElimination (after server-validated lethal damage).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Constants = require(Shared.Constants)
local Signal = require(Shared.Signal)
local Remotes = require(Shared.Remotes)
local ScoreLogic = require(script.Parent.Parent.Logic.ScoreLogic)
local EliminationLedger = require(script.Parent.Parent.Logic.EliminationLedger)
local ScoreboardLogic = require(script.Parent.Parent.Logic.ScoreboardLogic)
local Players = game:GetService("Players")

local ScoreService = { Name = "ScoreService" }
ScoreService.ScoreChanged = Signal.new() -- (red:number, blue:number)
ScoreService.Eliminated = Signal.new() -- (EliminationEvent)

local teamScores = { Red = 0, Blue = 0 }
local ledger = EliminationLedger.new()
local creditsOpen = true -- MatchService closes this before any forced/round-reset kills so they never award credit
local stats: { [number]: { kills: number, deaths: number, name: string, team: string? } } = {}

local throttle = ScoreboardLogic.newThrottle(Config.Scoreboard.MinIntervalSeconds)
local running = true

local function stat(player: Player)
	local s = stats[player.UserId]
	if not s then
		s = { kills = 0, deaths = 0, name = player.DisplayName, team = nil }
		stats[player.UserId] = s
	end
	return s
end

function ScoreService:Init(services)
	self.services = services
end

function ScoreService:Destroy()
	running = false
end

-- [v1.3.0 CR-4] Live scoreboard. Rows = current Red/Blue players with kills/deaths: {userId, team, kills, deaths}.
function ScoreService:GetScoreboardRows()
	local roster = {}
	local teams = self.services.TeamService
	for _, p in Players:GetPlayers() do
		table.insert(roster, { userId = p.UserId, team = teams.GetTeam(p) })
	end
	return ScoreboardLogic.buildRows(roster, stats)
end

-- player == nil: broadcast to everyone (throttled by callers); else a single late joiner (not rate-limited: unicast).
function ScoreService:SendScoreboard(player: Player?)
	local ok, err = pcall(function()
		local payload = self:GetScoreboardRows() -- bare list of {userId, team, kills, deaths} (v1.3.0)
		local ev = Remotes.Get(Constants.Remotes.ScoreboardUpdated)
		if player then
			ev:FireClient(player, payload)
		else
			ev:FireAllClients(payload)
		end
	end)
	if not ok then
		warn("[ScoreService] scoreboard send failed: " .. tostring(err))
	end
end

-- Called after any change (elimination, reset). <=1 broadcast/s; extra changes in the window collapse into one trailing send.
function ScoreService:_scoreboardChanged()
	local decision, delay = throttle:request(os.clock())
	if decision == "now" then
		self:SendScoreboard(nil)
	elseif decision == "later" then
		task.delay(delay :: number, function()
			if running and throttle:flush(os.clock()) then
				self:SendScoreboard(nil)
			end
		end)
	end
end

function ScoreService:Reset()
	teamScores.Red, teamScores.Blue = 0, 0
	table.clear(stats)
	ledger:Reset()
	self:_broadcast()
	throttle:force(os.clock())
	self:SendScoreboard(nil) -- reset is a state change, not an elimination batch: sent once immediately
end

function ScoreService:GetScores()
	return teamScores.Red, teamScores.Blue
end

function ScoreService:GetPlayerStats()
	local out = {}
	for userId, s in stats do
		table.insert(out, { userId = userId, name = s.name, team = s.team, kills = s.kills, deaths = s.deaths })
	end
	table.sort(out, function(a, b)
		if a.kills ~= b.kills then
			return a.kills > b.kills
		end
		return a.deaths < b.deaths
	end)
	return out
end

function ScoreService:_broadcast()
	Remotes.Get(Constants.Remotes.ScoreUpdated):FireAllClients({
		red = teamScores.Red,
		blue = teamScores.Blue,
		target = Config.Match.ScoreLimit,
	})
	self.ScoreChanged:Fire(teamScores.Red, teamScores.Blue)
end

-- [APPROVED v1.2.0] Credit gate: false => RegisterElimination never awards anything (round reset / forced kills).
function ScoreService:SetCreditEnabled(enabled: boolean)
	creditsOpen = enabled
end

-- killer may be nil (environment). deathId identifies this death of `victim` (default: SpawnService life id), so a
-- repeated call for the same (victim, deathId) is a no-op. Returns true if a team score point was awarded.
-- After the point is added the win check runs SYNCHRONOUSLY via MatchService:OnScoreChanged (first to ScoreLimit wins).
function ScoreService:RegisterElimination(killer: Player?, victim: Player, weaponId: string?, deathId: (number | string)?): boolean
	local svc = self.services
	if not creditsOpen or svc.MatchService:GetState() ~= Constants.MatchStates.Active then
		return false -- also ignores scores after the winning point (state is already Results)
	end
	local id = deathId
	if id == nil then
		id = svc.SpawnService:GetLifeId(victim)
	end
	if not ledger:Claim(tostring(victim.UserId), id :: any) then
		return false -- duplicate (victim, deathId)
	end
	local teams = svc.TeamService
	local victimTeam = teams.GetTeam(victim)
	local killerTeam = killer and teams.GetTeam(killer) or nil
	local r = ScoreLogic.evaluate(killer and tostring(killer.UserId), killerTeam, victimTeam, Config.Score, tostring(victim.UserId))

	local vs = stat(victim)
	vs.deaths += 1
	vs.team = victimTeam
	if killer and killer ~= victim and r.reason == "Enemy" then
		local ks = stat(killer)
		ks.kills += 1
		ks.team = killerTeam
	end
	if r.counted and r.team and r.points > 0 then
		teamScores[r.team] += r.points
	end

	local event = {
		killerUserId = killer and killer.UserId or nil,
		killerName = killer and killer.DisplayName or nil,
		killerTeam = killerTeam,
		victimUserId = victim.UserId,
		victimName = victim.DisplayName,
		victimTeam = victimTeam,
		weaponId = weaponId,
		scored = r.counted,
		suicide = r.reason == "Suicide",
	}
	local ok, err = pcall(function()
		Remotes.Get(Constants.Remotes.EliminationFeed):FireAllClients(event)
		self.Eliminated:Fire(event)
		self:_broadcast()
		self:_scoreboardChanged()
	end)
	if not ok then
		warn("[ScoreService] feed/broadcast failed: " .. tostring(err))
	end
	if r.counted then
		-- synchronous win check inside the score event
		local mok, merr = pcall(svc.MatchService.OnScoreChanged, svc.MatchService, teamScores.Red, teamScores.Blue)
		if not mok then
			warn("[ScoreService] OnScoreChanged failed: " .. tostring(merr))
		end
	end
	return r.counted
end

return ScoreService
