--!strict
-- Pure spawn selection (no Roblox APIs beyond reading .X/.Y/.Z on position-like values) => unit-testable.
export type Vec = { X: number, Y: number, Z: number }
export type Marker = { Id: string, Position: Vec, Team: string }
export type Options = {
	MinEnemyDistance: number,
	PreferredEnemyDistance: number,
	RecentUsePenaltySeconds: number,
	TopCandidates: number,
	ExposedPenalty: number,
}

local SpawnSelector = {}

local function dist(a: Vec, b: Vec): number
	local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- markers: all markers; team: the spawning team; enemies: positions of LIVING enemies
-- lastUsed: markerId -> os-clock/time of last use; now: current time
-- isExposed: optional (marker, enemyPos)->bool line-of-sight check (service supplies raycast)
-- rng: function(n:number)->integer in [1,n]
function SpawnSelector.select(
	markers: { Marker },
	team: string,
	enemies: { Vec },
	lastUsed: { [string]: number },
	now: number,
	opts: Options,
	rng: (number) -> number,
	isExposed: ((Marker, Vec) -> boolean)?,
	excluded: { [string]: boolean }? -- marker ids already taken in this spawn pass; ignored if it would leave the team with no marker
): Marker?
	local scored: { { marker: Marker, score: number, safe: boolean } } = {}
	local useExcluded = false
	if excluded then
		for _, m in markers do
			if m.Team == team and not excluded[m.Id] then
				useExcluded = true -- at least one free marker exists: honour the exclusion
				break
			end
		end
	end
	for _, m in markers do
		if m.Team == team and not (useExcluded and (excluded :: any)[m.Id]) then
			local nearest = math.huge
			local exposedCount = 0
			for _, e in enemies do
				local d = dist(m.Position, e)
				if d < nearest then
					nearest = d
				end
				if isExposed and d < opts.PreferredEnemyDistance and isExposed(m, e) then
					exposedCount += 1
				end
			end
			local score = math.min(nearest, opts.PreferredEnemyDistance)
			if nearest == math.huge then
				score = opts.PreferredEnemyDistance -- no enemies alive: all equal
			end
			score -= exposedCount * opts.ExposedPenalty
			local since = now - (lastUsed[m.Id] or -math.huge)
			if since < opts.RecentUsePenaltySeconds then
				score -= (opts.RecentUsePenaltySeconds - since) * 5
			end
			table.insert(scored, { marker = m, score = score, safe = nearest >= opts.MinEnemyDistance and exposedCount == 0 })
		end
	end
	if #scored == 0 then
		return nil
	end
	-- Prefer safe markers; if none are safe, fall back to all (best score still wins => furthest from enemies).
	local pool: typeof(scored) = {}
	for _, s in scored do
		if s.safe then
			table.insert(pool, s)
		end
	end
	if #pool == 0 then
		pool = scored
	end
	table.sort(pool, function(a: any, b: any)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.marker.Id < b.marker.Id -- deterministic tiebreak
	end)
	local n = math.min(math.max(1, opts.TopCandidates), #pool)
	return pool[rng(n)].marker
end

return SpawnSelector
