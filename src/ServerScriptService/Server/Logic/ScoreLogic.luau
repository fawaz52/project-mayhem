--!strict
-- Pure elimination scoring rules (contract v1.2.0 §3 ScoreService).
-- reasons: Enemy (scores) | Friendly (TeamKillPoints, default 0) | Suicide (never team score, never "Friendly") | Environment | NoVictimTeam
export type Result = { counted: boolean, team: string?, points: number, reason: string }
local ScoreLogic = {}

-- killerTeam/victimTeam may be nil (environment). killerId == victimId => suicide.
-- pts.SuicidePoints is intentionally NOT applied to any team (applied to nobody); a suicide is reported as reason "Suicide".
function ScoreLogic.evaluate(
	killerId: string?,
	killerTeam: string?,
	victimTeam: string?,
	pts: { PointsPerElimination: number, TeamKillPoints: number, SuicidePoints: number },
	victimId: string?
): Result
	if victimTeam == nil or victimTeam == "Spectator" then
		return { counted = false, points = 0, reason = "NoVictimTeam" }
	end
	-- [v1.2.1] killer == nil (environment/self death reported by combat) or killer == victim => Suicide, scores nothing.
	if killerId == nil or (victimId ~= nil and killerId == victimId) then
		return { counted = false, team = nil, points = 0, reason = "Suicide" }
	end
	if killerTeam == nil then
		return { counted = false, points = 0, reason = "Environment" }
	end
	if killerTeam == victimTeam then
		return { counted = pts.TeamKillPoints ~= 0, team = killerTeam, points = pts.TeamKillPoints, reason = "Friendly" }
	end
	return { counted = true, team = killerTeam, points = pts.PointsPerElimination, reason = "Enemy" }
end

return ScoreLogic
