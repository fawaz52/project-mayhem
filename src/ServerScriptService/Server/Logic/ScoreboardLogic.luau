--!strict
-- Pure helpers for the ScoreboardUpdated remote (contract v1.3.0 CR-4). No Roblox APIs; unit-tested in tests/run.luau.
local ScoreboardLogic = {}

export type Row = { userId: number, team: string, kills: number, deaths: number }

-- Throttle: at most one broadcast per `minInterval` seconds. Changes inside the window are batched into ONE trailing send.
-- request(now) -> "now" (send immediately, call nothing else) | "later", delay (schedule flush after delay) | "pending" (already scheduled)
-- flush(now) -> true if a send should happen (and marks it sent), false if nothing is dirty
export type Throttle = {
	request: (self: Throttle, now: number) -> (string, number?),
	flush: (self: Throttle, now: number) -> boolean,
	force: (self: Throttle, now: number) -> (),
}
local Throttle = {}
Throttle.__index = Throttle

function ScoreboardLogic.newThrottle(minInterval: number): Throttle
	return setmetatable({ _min = minInterval, _last = -math.huge, _dirty = false, _pending = false }, Throttle) :: any
end

function Throttle:request(now: number): (string, number?)
	self._dirty = true
	if self._pending then
		return "pending"
	end
	local wait = self._last + self._min - now
	if wait <= 0 then
		self._dirty = false
		self._last = now
		return "now"
	end
	self._pending = true
	return "later", wait
end

function Throttle:flush(now: number): boolean
	self._pending = false
	if not self._dirty then
		return false
	end
	self._dirty = false
	self._last = now
	return true
end

-- records an out-of-band send (e.g. match reset) so the window restarts
function Throttle:force(now: number)
	self._dirty = false
	self._last = now
end

-- players: { {userId, team} } (current roster; Spectator/nil teams are excluded)
-- stats: { [userId] = {kills, deaths} } (may lack players with no activity)
-- Rows sorted by kills desc, deaths asc, userId asc (deterministic). Counts are clamped to non-negative integers.
function ScoreboardLogic.buildRows(players: { { userId: number, team: string? } }, stats: { [number]: { kills: number?, deaths: number? } }): { Row }
	local rows: { Row } = {}
	for _, p in players do
		if p.team == "Red" or p.team == "Blue" then
			local s = stats[p.userId]
			local k = s and s.kills or 0
			local d = s and s.deaths or 0
			table.insert(rows, {
				userId = p.userId,
				team = p.team,
				kills = math.max(0, math.floor(k)),
				deaths = math.max(0, math.floor(d)),
			})
		end
	end
	table.sort(rows, function(a, b)
		if a.kills ~= b.kills then
			return a.kills > b.kills
		end
		if a.deaths ~= b.deaths then
			return a.deaths < b.deaths
		end
		return a.userId < b.userId
	end)
	return rows
end

return ScoreboardLogic
