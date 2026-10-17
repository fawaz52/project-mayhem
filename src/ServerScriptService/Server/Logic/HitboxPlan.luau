--!nonstrict
-- Pure decision logic for HitboxService (no Instances). Unit-tested in tests/run.luau.
-- has: set of child names present on the character, e.g. { Hitbox_Head = true, Head = true, HumanoidRootPart = true }
local HitboxPlan = {}

-- Returns { head = bool, body = bool, headAnchor = string?, bodyAnchor = string?, reason = string? }
function HitboxPlan.decide(has: { [string]: boolean }, cfg): any
	local plan = { head = false, body = false, headAnchor = nil, bodyAnchor = nil, reason = nil }
	if not has.HumanoidRootPart then
		plan.reason = "no HumanoidRootPart"
		return plan
	end
	if not has[cfg.HeadName] and has.Head then
		plan.head = true
		plan.headAnchor = "Head"
	end
	if not has[cfg.BodyName] then
		plan.body = true
		plan.bodyAnchor = has.UpperTorso and "UpperTorso" or "HumanoidRootPart"
	end
	return plan
end

-- Valid positive finite Vector3-like (x,y,z) size
function HitboxPlan.validSize(x: number, y: number, z: number): boolean
	for _, n in { x, y, z } do
		if type(n) ~= "number" or n ~= n or n <= 0 or n == math.huge then return false end
	end
	return true
end

return HitboxPlan
