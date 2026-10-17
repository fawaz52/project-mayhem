--!nonstrict
-- Pure match state machine. No Roblox APIs. MatchService feeds it and applies side effects.
-- States: Lobby -> Intermission -> Countdown -> Active -> Results -> Lobby
-- Win rules (contract v1.2.0 §7):
--  * OnScore(now, red, blue) is called synchronously from the score event. First team to reach ScoreLimit wins at once;
--    afterwards state is Results so later scores are ignored.
--  * Step() handles time-up (tie => cfg.TimeUpTieResult, default "Draw"), the empty-team rule and aborts.
export type Cfg = {
	MinPlayersToStart: number,
	DevSolo: boolean?,
	ScoreLimit: number,
	TimeUpTieResult: string?,
	EmptyTeamGraceSeconds: number?,
	DurationSeconds: number,
	IntermissionSeconds: number,
	CountdownSeconds: number,
	ResultsSeconds: number,
}
export type Transition = { from: string, to: string, reason: string?, winner: string? } -- winner: team id | "Draw" | nil
export type Machine = {
	State: string,
	EndsAt: number?,
	MatchId: number, -- per-server counter; MatchService turns it into the string matchId (MatchIdGenerator)
	Step: (self: Machine, now: number, playerCount: number, redScore: number, blueScore: number, redCount: number?, blueCount: number?) -> Transition?,
	OnScore: (self: Machine, now: number, redScore: number, blueScore: number) -> Transition?,
	MinPlayers: (self: Machine) -> number,
}

local MatchMachine = {}
MatchMachine.__index = MatchMachine

function MatchMachine.new(cfg: Cfg, startTime: number): Machine
	local self = setmetatable({
		_cfg = cfg,
		State = "Lobby",
		EndsAt = nil,
		MatchId = 0,
		_emptySince = { Red = nil, Blue = nil },
	}, MatchMachine)
	return self :: any
end

local function go(self: any, to: string, now: number, dur: number?, reason: string?, winner: string?): Transition
	local from = self.State
	self.State = to
	self.EndsAt = if dur then now + dur else nil
	self._emptySince = { Red = nil, Blue = nil }
	if to == "Countdown" then
		self.MatchId += 1
	end
	return { from = from, to = to, reason = reason, winner = winner }
end

local function leader(red: number, blue: number, tie: string): string
	if red == blue then
		return tie
	end
	return if red > blue then "Red" else "Blue"
end

function MatchMachine:MinPlayers(): number
	if self._cfg.DevSolo then
		return 1
	end
	return self._cfg.MinPlayersToStart
end

-- Synchronous win check. Returns the transition (caller applies side effects) or nil.
function MatchMachine:OnScore(now, redScore, blueScore): Transition?
	if self.State ~= "Active" then
		return nil -- later scores (and scores outside Active) are ignored
	end
	local limit = self._cfg.ScoreLimit
	if redScore >= limit or blueScore >= limit then
		return go(self, "Results", now, self._cfg.ResultsSeconds, "TargetScore", leader(redScore, blueScore, "Draw"))
	end
	return nil
end

function MatchMachine:Step(now, playerCount, redScore, blueScore, redCount, blueCount): Transition?
	local cfg = self._cfg
	local state = self.State
	local ends = self.EndsAt
	local minPlayers = self:MinPlayers()
	if state == "Lobby" then
		if playerCount >= minPlayers then
			return go(self, "Intermission", now, cfg.IntermissionSeconds)
		end
	elseif state == "Intermission" then
		if playerCount < minPlayers then
			return go(self, "Lobby", now, nil, "Aborted")
		elseif ends and now >= ends then
			return go(self, "Countdown", now, cfg.CountdownSeconds)
		end
	elseif state == "Countdown" then
		if playerCount < minPlayers then
			return go(self, "Lobby", now, nil, "Aborted")
		elseif ends and now >= ends then
			return go(self, "Active", now, cfg.DurationSeconds)
		end
	elseif state == "Active" then
		local scored = self:OnScore(now, redScore, blueScore) -- safety net; normally already fired by the score event
		if scored then
			return scored
		end
		if ends and now >= ends then
			return go(self, "Results", now, cfg.ResultsSeconds, "TimeUp", leader(redScore, blueScore, cfg.TimeUpTieResult or "Draw"))
		end
		if redCount ~= nil and blueCount ~= nil then
			if redCount == 0 and blueCount == 0 then
				return go(self, "Lobby", now, nil, "BothTeamsEmpty")
			end
			if not cfg.DevSolo then
				local grace = cfg.EmptyTeamGraceSeconds or 30
				local counts = { Red = redCount, Blue = blueCount }
				for _, team in { "Red", "Blue" } do
					if counts[team] == 0 then
						self._emptySince[team] = self._emptySince[team] or now
					else
						self._emptySince[team] = nil
					end
				end
				for _, team in { "Red", "Blue" } do
					local since = self._emptySince[team]
					if since and now - since >= grace then
						return go(self, "Results", now, cfg.ResultsSeconds, "EmptyTeam", if team == "Red" then "Blue" else "Red")
					end
				end
			end
		elseif playerCount < 1 then
			return go(self, "Lobby", now, nil, "BothTeamsEmpty")
		end
	elseif state == "Results" then
		if ends and now >= ends then
			return go(self, "Lobby", now)
		end
	end
	return nil
end

return MatchMachine
