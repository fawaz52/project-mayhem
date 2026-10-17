--!strict
-- UNTESTED. ModuleScript: ReplicatedStorage/Combat/Spread
-- Deterministic spread shared by client (presentation + request) and server (authoritative recompute).
-- Same inputs -> same output on both sides. Prototype maths, not playtested.
local Spread = {}

function Spread.Degrees(cfg: any, aiming: boolean, moving: boolean): number
	local d = aiming and cfg.spread.aim or cfg.spread.hip
	if moving then d += cfg.spread.movingAdd end
	return d
end

-- aimDir must be a unit vector. seedId/shotIndex are integers (seedId < 2^30, shotIndex < 2^20).
function Spread.Apply(aimDir: Vector3, spreadDeg: number, seedId: number, shotIndex: number): Vector3
	local rng = Random.new(seedId * 65599 + shotIndex)
	local r = math.sqrt(rng:NextNumber()) * math.tan(math.rad(spreadDeg))
	local th = rng:NextNumber() * math.pi * 2
	local cf = CFrame.lookAt(Vector3.zero, aimDir)
	return (cf * Vector3.new(math.cos(th) * r, math.sin(th) * r, -1)).Unit
end

return Spread
