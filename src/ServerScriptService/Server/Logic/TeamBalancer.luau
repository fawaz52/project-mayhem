--!strict
-- Pure team balancing. Inputs are ids (strings) so tests need no Players.
local TeamBalancer = {}

-- Per-team cap enforcing Config.Match.MaxPlayers on top of TeamSize.
function TeamBalancer.teamCap(teamSize: number, maxPlayers: number): number
	return math.max(0, math.min(teamSize, math.floor(maxPlayers / 2)))
end

-- Fresh assignment of all ids, alternating after shuffle. Overflow beyond 2*teamSize => "Spectator".
function TeamBalancer.assignAll(ids: { string }, teamSize: number, rng: (number) -> number): { [string]: string }
	local shuffled = table.clone(ids)
	for i = #shuffled, 2, -1 do
		local j = rng(i)
		shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
	end
	local out: { [string]: string } = {}
	local counts: { [string]: number } = { Red = 0, Blue = 0 }
	for _, id in shuffled do
		out[id] = TeamBalancer.pickTeam(counts, teamSize)
		if out[id] ~= "Spectator" then
			counts[out[id]] += 1
		end
	end
	return out
end

-- Smaller team wins; ties -> Red. Returns "Spectator" when both full.
function TeamBalancer.pickTeam(counts: { [string]: number }, teamSize: number): string
	if counts.Red >= teamSize and counts.Blue >= teamSize then
		return "Spectator"
	end
	if counts.Red >= teamSize then
		return "Blue"
	end
	if counts.Blue >= teamSize then
		return "Red"
	end
	return if counts.Blue < counts.Red then "Blue" else "Red"
end

return TeamBalancer
