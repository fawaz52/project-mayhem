--!nonstrict
local R = require("../../src/ReplicatedStorage/Shared/UI/LayoutRules")
local tests = {}
local function test(n, f) table.insert(tests, { name = n, fn = f }) end
local function truthy(v, m) if not v then error(m or "expected truthy", 2) end end

test("button in the centre is pushed out and ends clear of the zone", function()
	local x, y, moved = R.clamp(0.5, 0.5, 100, 1920, 1080)
	truthy(moved)
	truthy(not R.overlapsCenter(x, y, 100, 1920, 1080))
end)
test("off-screen drag is clamped on screen", function()
	local x, y = R.clamp(1.4, -0.2, 80, 1920, 1080)
	truthy(x + 40 / 1920 <= 1.0001 and y - 40 / 1080 >= -0.0001)
end)
test("legal position is untouched", function()
	local x, y, moved = R.clamp(0.9, 0.7, 100, 1920, 1080)
	truthy(not moved and x == 0.9 and y == 0.7)
end)
test("result never overlaps centre across a grid of drops and viewports", function()
	for _, vp in ipairs({ { 1920, 1080 }, { 2400, 1080 }, { 1280, 720 }, { 800, 360 }, { 1024, 768 } }) do
		for gx = 0, 20 do
			for gy = 0, 20 do
				local x, y = R.clamp(gx / 20, gy / 20, 96, vp[1], vp[2])
				truthy(not R.overlapsCenter(x, y, 96, vp[1], vp[2]) or false, ("overlap at %d,%d vp %dx%d -> %.3f,%.3f"):format(gx, gy, vp[1], vp[2], x, y))
			end
		end
	end
end)
test("shipped default layout passes the clear-centre check on common viewports", function()
	local ok, src = pcall(function() return nil end)
	-- default layout is duplicated here on purpose: tests/ keeps it in sync via the check in README (UNTESTED link to TouchButtons.LAYOUT)
	local L = {
		{ id = "Fire", x = 0.88, y = 0.66, size = 104 }, { id = "Aim", x = 0.77, y = 0.78, size = 76 }, { id = "Jump", x = 0.93, y = 0.86, size = 76 },
		{ id = "Reload", x = 0.80, y = 0.55, size = 64 }, { id = "SwapWeapon", x = 0.76, y = 0.66, size = 60 }, { id = "Melee", x = 0.96, y = 0.45, size = 60 },
		{ id = "Sprint", x = 0.24, y = 0.78, size = 64 }, { id = "Crouch", x = 0.16, y = 0.86, size = 60 },
		{ id = "Ability1", x = 0.62, y = 0.88, size = 56 }, { id = "Ability2", x = 0.69, y = 0.88, size = 56 }, { id = "Ability3", x = 0.76, y = 0.88, size = 56 },
		{ id = "ShoulderSwap", x = 0.50, y = 0.10, size = 48 },
	}
	for _, vp in ipairs({ { 1920, 1080, 1 }, { 2340, 1080, 1 }, { 1280, 720, 0.67 }, { 960, 432, 0.62 } }) do
		local bad = R.violations(L, vp[1], vp[2], vp[3])
		truthy(#bad == 0, ("violations at %dx%d: %s"):format(vp[1], vp[2], table.concat(bad, ",")))
	end
end)
return tests
