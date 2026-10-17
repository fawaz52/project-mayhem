--!nonstrict
local Schema = require("../../src/ReplicatedStorage/Shared/Data/Schema")
local Progression = require("../../src/ReplicatedStorage/Shared/Data/Progression")
local tests = {}
local function test(n, f) table.insert(tests, { name = n, fn = f }) end
local function eq(a, b, m) if a ~= b then error(("%s: expected %s got %s"):format(m or "eq", tostring(b), tostring(a)), 2) end end

local catalog = {
	Heroes = { hero_vanguard = { available = true, starter = true, weapons = { "rifle_r1", "sword_s1", "rifle_unlock" } }, hero_eclipse_reaper = { available = false, weapons = { "rifle_r1", "sword_s1" } } },
	Weapons = { rifle_r1 = { slot = "primary", available = true, starter = true }, sword_s1 = { slot = "melee", available = true, starter = true }, rifle_unlock = { slot = "primary", available = true } },
	Cosmetics = { cos_a = { slot = "skin" } },
	CosmeticSlots = { "skin", "trail" },
}

test("settings sanitize: clamps, rejects NaN/inf/strings, ignores unknown keys, keeps nil touchLayout default", function()
	local cur = Schema.defaults(0).settings
	local out, n = Schema.sanitizeSettings({ sensitivity = 99, master = -3, sfx = 0/0, music = math.huge, reducedMotion = true, invertY = "yes", evil = 1, shoulder = "Left" }, cur)
	eq(out.sensitivity, 3); eq(out.master, 0); eq(out.sfx, 1); eq(out.music, 1)
	eq(out.reducedMotion, true); eq(out.invertY, false); eq(out.evil, nil); eq(out.shoulder, "Left")
	eq(n, 4)
	local o2 = Schema.sanitizeSettings({ shoulder = "Up" }, cur)
	eq(o2.shoulder, "Right")
end)

test("touchLayout sanitize clamps and caps entries", function()
	local layout = {}
	for i = 1, 40 do layout["b" .. i] = { x = 5, y = -1, scale = 9 } end
	layout["bad id"] = { x = 0, y = 0, scale = 1 }
	local out = Schema.sanitizeSettings({ touchLayout = layout }, Schema.defaults(0).settings)
	local n = 0
	for id, e in pairs(out.touchLayout) do n += 1; eq(e.x, 1); eq(e.y, 0); eq(e.scale, 1.6) end
	eq(n, 16)
end)

test("loadout validation: availability, slots, hero/weapon compatibility, bad ids", function()
	local ok, l = Schema.validateLoadout({ hero = "hero_vanguard", primary = "rifle_r1", melee = "sword_s1" }, nil, catalog)
	eq(ok, true); eq(l.hero, "hero_vanguard")
	eq(select(2, Schema.validateLoadout({ hero = "hero_eclipse_reaper", primary = "rifle_r1", melee = "sword_s1" }, nil, catalog)), "HeroUnavailable")
	eq(select(2, Schema.validateLoadout({ hero = "hero_vanguard", primary = "sword_s1", melee = "rifle_r1" }, nil, catalog)), "WrongSlot")
	eq(select(2, Schema.validateLoadout({ hero = "../x", primary = "rifle_r1", melee = "sword_s1" }, nil, catalog)), "BadId")
	eq(select(2, Schema.validateLoadout("x", nil, catalog)), "BadPayload")
	eq(select(2, Schema.validateLoadout({ hero = "hero_vanguard", primary = "nope", melee = "sword_s1" }, nil, catalog)), "WeaponUnavailable")
end)

test("equip validation requires ownership and matching slot", function()
	local inv = { cosmetics = { cos_a = true } }
	eq(select(1, Schema.validateEquip("skin", "cos_a", inv, catalog)), true)
	eq(select(2, Schema.validateEquip("skin", "cos_b", inv, catalog)), "CosmeticNotOwned")
	eq(select(2, Schema.validateEquip("trail", "cos_a", inv, catalog)), "WrongSlot")
	eq(select(2, Schema.validateEquip("hat", "cos_a", inv, catalog)), "BadSlot")
	eq(select(2, Schema.validateEquip("hat", nil, inv, catalog)), "BadSlot")
	eq(select(1, Schema.validateEquip("skin", nil, inv, catalog)), true)
end)

test("match reward is capped and integral", function()
	local R = { CreditsPerElimination = 10, CreditsWinBonus = 50, CreditsLossBonus = 20, CreditsMatchCap = 400 }
	eq(Progression.matchReward({ eliminations = 3, won = true }, R).credits, 80)
	eq(Progression.matchReward({ eliminations = 1e6, won = false }, R).credits, 400)
	eq(Progression.matchReward({ eliminations = -5, won = false }, R).credits, 20)
end)

test("retired weapon ids (rifle_basic/sword_basic) are remapped on load without a version bump", function()
	local p = Schema.defaults(0)
	p.loadout = { hero = "hero_vanguard", primary = "rifle_basic", melee = "sword_basic" }
	local ok, out = Schema.migrate(p, nil, 0)
	eq(ok, true); eq(out.loadout.primary, "rifle_r1"); eq(out.loadout.melee, "sword_s1"); eq(out.schemaVersion, 1)
end)

test("defaults use final ids", function()
	local d = Schema.defaults(0)
	eq(d.loadout.primary, "rifle_r1"); eq(d.loadout.melee, "sword_s1")
end)

test("touchLayout sanitize bounds work on oversized hostile payload (v1.3.0)", function()
	local layout = {}
	for i = 1, 5000 do layout["bad key " .. i] = "x" end
	layout.Fire = { x = 0.5, y = 0.5, scale = 1 }
	local out = Schema.sanitizeSettings({ touchLayout = layout }, Schema.defaults(0).settings)
	local n = 0
	for _ in pairs(out.touchLayout) do n += 1 end
	eq(n <= Schema.LIMITS.MaxTouchButtons, true)
end)
test("equip/loadout reject non-string ids and oversized strings", function()
	local inv = { cosmetics = {}, equipped = {} }
	local ok1 = Schema.validateEquip(string.rep("a", 65), nil, inv, { Cosmetics = {} })
	eq(ok1, false)
	local ok2 = Schema.validateEquip("hat", { 1 }, inv, { Cosmetics = {} })
	eq(ok2, false)
	local ok3 = Schema.validateLoadout({ hero = 5, primary = {}, melee = true }, inv, { Heroes = {}, Weapons = {} })
	eq(ok3, false)
	local ok4 = Schema.validateLoadout("rifle_r1", inv, { Heroes = {}, Weapons = {} })
	eq(ok4, false)
end)
test("unowned cosmetic rejected", function()
	local inv = { cosmetics = {}, equipped = {} }
	local ok = Schema.validateEquip("hat", "hat_1", inv, { Cosmetics = { hat_1 = { slot = "hat" } } })
	eq(ok, false)
end)

test("isSmallTable: bounds keys, depth, string length, rejects functions", function()
	eq(Schema.isSmallTable({ a = 1, b = "x", c = true }, 5, 0), true)
	local many = {}
	for i = 1, 50 do many["k" .. i] = 1 end
	eq(Schema.isSmallTable(many, 40, 2), false)
	eq(Schema.isSmallTable({ a = { b = { c = 1 } } }, 5, 1), false)
	eq(Schema.isSmallTable({ a = { b = 1 } }, 5, 1), true)
	eq(Schema.isSmallTable({ a = string.rep("x", 200) }, 5, 0), false)
	eq(Schema.isSmallTable({ a = function() end }, 5, 0), false)
	eq(Schema.isSmallTable("x", 5, 0), false)
end)

test("loadout: old and new retired ids stay rejected by validateLoadout (only remap-on-load accepts them)", function()
	eq(select(2, Schema.validateLoadout({ hero = "hero_vanguard", primary = "rifle_basic", melee = "sword_s1" }, nil, catalog)), "WeaponUnavailable")
end)

test("B4-02: loadout requires ownership: unlock-gated weapon rejected unless in inventory.weapons; starters always owned", function()
	local req = { hero = "hero_vanguard", primary = "rifle_unlock", melee = "sword_s1" }
	eq(select(2, Schema.validateLoadout(req, nil, catalog)), "NotOwned")
	eq(select(2, Schema.validateLoadout(req, { weapons = {}, heroes = {} }, catalog)), "NotOwned")
	eq(select(2, Schema.validateLoadout(req, { weapons = { rifle_unlock = false } }, catalog)), "NotOwned")
	eq(select(1, Schema.validateLoadout(req, { weapons = { rifle_unlock = true } }, catalog)), true)
	eq(select(1, Schema.validateLoadout({ hero = "hero_vanguard", primary = "rifle_r1", melee = "sword_s1" }, nil, catalog)), true)
	-- locked hero (non-starter, available) also rejected
	local cat2 = { Heroes = { hero_x = { available = true, weapons = { "rifle_r1", "sword_s1" } } }, Weapons = catalog.Weapons }
	eq(select(2, Schema.validateLoadout({ hero = "hero_x", primary = "rifle_r1", melee = "sword_s1" }, nil, cat2)), "NotOwned")
	eq(select(1, Schema.validateLoadout({ hero = "hero_x", primary = "rifle_r1", melee = "sword_s1" }, { heroes = { hero_x = true } }, cat2)), true)
end)

test("B4-02: legacy profiles gain inventory.heroes/weapons on load (additive)", function()
	local p = Schema.defaults(0, {})
	p.inventory = { cosmetics = {}, equipped = {} }
	local ok, out = Schema.migrate(p, {}, 0)
	eq(ok, true); eq(type(out.inventory.heroes), "table"); eq(type(out.inventory.weapons), "table")
end)

test("B4-08: isSmallTable rejects long string keys and NaN/inf numbers", function()
	eq(Schema.isSmallTable({ [string.rep("k", 65)] = 1 }, 5, 0), false)
	eq(Schema.isSmallTable({ [string.rep("k", 64)] = 1 }, 5, 0), true)
	eq(Schema.isSmallTable({ a = 0/0 }, 5, 0), false)
	eq(Schema.isSmallTable({ a = math.huge }, 5, 0), false)
	eq(Schema.isSmallTable({ a = { b = -math.huge } }, 5, 1), false)
end)

return tests
