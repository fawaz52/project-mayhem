--!nonstrict
-- Pure decision logic for CosmeticSanitizer (no Instances). Unit-tested in tests/run.luau.
local Plan = {}

-- R15 rig part names (direct children of the character). R6 names included for safety.
local RIG = {}
for _, n in ipairs({
	"HumanoidRootPart", "Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
	"Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg",
}) do RIG[n] = true end

Plan.RigNames = RIG

-- info: { name: string, parentIsChar: boolean, inAccessoryOrTool: boolean, isHitbox: boolean }
-- Returns nil when the part must not be touched (hitbox), else
-- { canQuery = false, canTouch = false, canCollide = false|nil, massless = true|nil }
-- nil = leave the engine/rig value alone.
function Plan.decide(info): any?
	if info.isHitbox then return nil end
	local isRig = info.parentIsChar and RIG[info.name] == true and not info.inAccessoryOrTool
	local out = { canQuery = false, canTouch = false, canCollide = nil, massless = nil }
	if not isRig then
		out.canCollide = false
		out.massless = true
	end
	return out
end

return Plan
