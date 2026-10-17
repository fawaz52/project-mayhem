--!nonstrict
--[[
	Schema.luau (Bot 4; OWNERSHIP: Shared/Data/Schema.luau) -- pure data: defaults, versioned migrations, sanitizers.
	No Roblox APIs, no requires -> runs under a plain Luau interpreter for tests.

	Base shape = SHARED_CONTRACT v1.1.0 §8 (schemaVersion 1). Fields marked [CR-3] are ADDITIVE
	extensions that Bot 4 needs and that are NOT in the contract; they are pending Bot 1 approval
	(see README_BOT4.md change-request list). They are filled by defaults, never required for load.
]]

local function deepCopy(v, seen)
	if type(v) ~= "table" then
		return v
	end
	seen = seen or {}
	if seen[v] then
		error("cyclic table in profile")
	end
	seen[v] = true
	local out = {}
	for k, x in pairs(v) do
		out[k] = deepCopy(x, seen)
	end
	seen[v] = nil
	return out
end

local function validId(s)
	return type(s) == "string" and #s >= 1 and #s <= 64 and string.match(s, "^[%w_%-%.:]+$") ~= nil
end

local function isFinite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function baseDefaults(now, starter)
	starter = starter or {}
	return {
		schemaVersion = 1,
		credits = 0, -- EARNED only; no paid currency exists (cosmetic-only monetization)
		stats = { eliminations = 0, deaths = 0, matches = 0, wins = 0 },
		settings = {
			sensitivity = 1,
			aimSensitivity = 1,
			invertY = false,
			toggleCrouchPC = false,
			-- touchLayout = nil (contract default); table {[buttonId]={x,y,scale}} once customised
			shoulder = "Right",
			master = 1,
			sfx = 1,
			music = 1,
			-- [CR-3] Bot 4 additions:
			reducedMotion = false,
			reducedEffects = false,
			uiScale = 1,
			showKillFeed = true,
		},
		loadout = deepCopy(starter.loadout or { hero = "hero_vanguard", primary = "rifle_r1", melee = "sword_s1" }),
		inventory = { cosmetics = {}, equipped = {}, heroes = {}, weapons = {} }, -- heroes/weapons: unlocked non-starter ids (additive, B4-02)
		tutorialDone = false,
		lastSaved = now or 0,
		-- [CR-3] idempotency windows (bounded):
		transactions = { ids = {}, order = {} },
		receipts = { ids = {}, order = {} },
	}
end

local function fillMissing(target, defaults)
	for k, dv in pairs(defaults) do
		if target[k] == nil then
			target[k] = deepCopy(dv)
		elseif type(dv) == "table" and type(target[k]) == "table" and next(dv) ~= nil then
			fillMissing(target[k], dv) -- fixed-shape sub-tables only; id->bool maps default empty and are skipped
		end
	end
end

--[[ make(current, migrations, defaultsFn): builds a schema object. The shipping schema is make(1, {}, baseDefaults).
	Tests call Schema.derive(2, {[1]=fn}, defaultsFn) to exercise real migration machinery without
	inventing a fake production version. MIGRATIONS[n] converts n -> n+1 and must be pure. ]]
local function make(current, migrations, defaultsFn)
	local S = {}
	S.CURRENT_VERSION = current
	S.RECORD_VERSION = 1 -- envelope {recordVersion, lock, profile} [CR-3]
	S.MIGRATIONS = migrations
	S.LIMITS = {
		MaxTransactionIds = 200, -- dedup window for reward tx ids (use match-scoped ids)
		MaxReceiptIds = 500,
		MaxCredits = 1e9,
		MaxTouchButtons = 16,
	}
	S.SETTING_RANGES = {
		sensitivity = { 0.1, 3 },
		aimSensitivity = { 0.1, 3 },
		master = { 0, 1 },
		sfx = { 0, 1 },
		music = { 0, 1 },
		uiScale = { 0.8, 1.4 },
	}
	S.SETTING_BOOLS = { "invertY", "toggleCrouchPC", "reducedMotion", "reducedEffects", "showKillFeed" }
	S.SHOULDERS = { Left = true, Right = true }
	S.RETIRED_IDS = { rifle_basic = "rifle_r1", sword_basic = "sword_s1" } -- contract v1.2.0 final ids; remapped on load (no version bump)
	S.deepCopy = deepCopy
	S.validId = validId
	S.defaults = defaultsFn

	function S.derive(c, m, d)
		return make(c, m, d or defaultsFn)
	end

	-- Returns (true, profile, fromVersion) | (false, errString). Refuses unversioned and FUTURE data:
	-- callers must not overwrite those (contract §8: unknown higher version -> read-only, never overwrite).
	function S.migrate(profile, starter, now)
		if type(profile) ~= "table" then
			return false, "ProfileNotTable"
		end
		local v = profile.schemaVersion
		if type(v) ~= "number" or v ~= math.floor(v) or v < 1 then
			return false, "UnversionedProfile"
		end
		if v > S.CURRENT_VERSION then
			return false, "FutureVersion:" .. tostring(v)
		end
		local from, p = v, profile
		while v < S.CURRENT_VERSION do
			local step = S.MIGRATIONS[v]
			if not step then
				return false, "MissingMigration:" .. tostring(v)
			end
			local ok, res = pcall(step, deepCopy(p))
			if not ok or type(res) ~= "table" then
				return false, "MigrationError:" .. tostring(v) .. ":" .. tostring(res)
			end
			p = res
			v += 1
			p.schemaVersion = v
		end
		if type(p.loadout) == "table" then
			for _, k in ipairs({ "primary", "melee" }) do
				p.loadout[k] = S.RETIRED_IDS[p.loadout[k]] or p.loadout[k]
			end
		end
		fillMissing(p, S.defaults(now, starter))
		return true, p, from
	end

	local function sanitizeTouchLayout(layout)
		if type(layout) ~= "table" then
			return nil
		end
		local out, n, seen = {}, 0, 0
		for id, e in pairs(layout) do
			seen += 1
			if seen > 4 * S.LIMITS.MaxTouchButtons then
				break -- [v1.3.0] bound work on hostile oversized payloads
			end
			if validId(id) and type(e) == "table" and isFinite(e.x) and isFinite(e.y) and isFinite(e.scale) then
				n += 1
				if n > S.LIMITS.MaxTouchButtons then
					break
				end
				out[id] = { x = math.clamp(e.x, 0, 1), y = math.clamp(e.y, 0, 1), scale = math.clamp(e.scale, 0.6, 1.6) }
			end
		end
		return out
	end

	-- partial: client table (untrusted). current: stored settings. Returns newSettings, changedCount.
	function S.sanitizeSettings(partial, current)
		local out = deepCopy(current)
		local changed = 0
		if type(partial) ~= "table" then
			return out, 0
		end
		for key, range in pairs(S.SETTING_RANGES) do
			local v = partial[key]
			if isFinite(v) then
				v = math.clamp(v, range[1], range[2])
				if out[key] ~= v then
					out[key], changed = v, changed + 1
				end
			end
		end
		for _, key in ipairs(S.SETTING_BOOLS) do
			local v = partial[key]
			if type(v) == "boolean" and out[key] ~= v then
				out[key], changed = v, changed + 1
			end
		end
		if type(partial.shoulder) == "string" and S.SHOULDERS[partial.shoulder] and out.shoulder ~= partial.shoulder then
			out.shoulder, changed = partial.shoulder, changed + 1
		end
		if partial.touchLayout ~= nil then
			out.touchLayout = sanitizeTouchLayout(partial.touchLayout)
			changed += 1
		end
		return out, changed
	end

	-- Payload guard for untrusted remote args: plain data only, bounded key count / nesting / string length.
	function S.isSmallTable(t, maxKeys, depth)
		if type(t) ~= "table" then
			return false
		end
		local n = 0
		for k, v in pairs(t) do
			n += 1
			if n > maxKeys or (type(k) ~= "string" and type(k) ~= "number") then
				return false
			end
			if type(k) == "string" and #k > 64 then
				return false -- B4-08: bound key length too
			end
			if type(v) == "table" then
				if depth <= 0 or not S.isSmallTable(v, maxKeys, depth - 1) then
					return false
				end
			elseif type(v) == "string" then
				if #v > 64 then
					return false
				end
			elseif type(v) == "number" then
				if not isFinite(v) then
					return false -- B4-08: NaN/inf rejected at the guard
				end
			elseif type(v) ~= "boolean" then
				return false
			end
		end
		return true
	end

	-- req = {hero, primary, melee} (contract §8 keys). catalog = Adapter.Catalog. Ownership + availability + slot checked.
	function S.validateLoadout(req, inventoryOwned, catalog)
		if type(req) ~= "table" then
			return false, "BadPayload"
		end
		local hero, primary, melee = req.hero, req.primary, req.melee
		if not (validId(hero) and validId(primary) and validId(melee)) then
			return false, "BadId"
		end
		local h = catalog.Heroes[hero]
		if not h or h.available == false then
			return false, "HeroUnavailable"
		end
		-- B4-02 / contract §13.2: owned = starter (catalog starter=true) or unlocked in inventory.heroes / inventory.weapons.
		local function owned(kind, id)
			local entry = catalog[kind][id]
			if entry and entry.starter == true then
				return true
			end
			local bag = type(inventoryOwned) == "table" and inventoryOwned[string.lower(kind)] or nil
			return type(bag) == "table" and bag[id] == true
		end
		if not owned("Heroes", hero) then
			return false, "NotOwned"
		end
		for _, wid in ipairs({ primary, melee }) do
			local w = catalog.Weapons[wid]
			if not w or w.available == false then
				return false, "WeaponUnavailable"
			end
		end
		for _, wid in ipairs({ primary, melee }) do
			if not owned("Weapons", wid) then
				return false, "NotOwned"
			end
		end
		local allowed = {}
		for _, wid in ipairs(h.weapons or {}) do
			allowed[wid] = true
		end
		if not (allowed[primary] and allowed[melee]) then
			return false, "WeaponNotAllowedForHero"
		end
		if catalog.Weapons[primary].slot ~= "primary" or catalog.Weapons[melee].slot ~= "melee" then
			return false, "WrongSlot"
		end
		return true, { hero = hero, primary = primary, melee = melee }
	end

	-- Cosmetic equip: req = {slot, cosmeticId|nil}. Must be owned.
	function S.validateEquip(slot, cosmeticId, inventory, catalog)
		if not validId(slot) then
			return false, "BadSlot"
		end
		local known = false
		for _, s in ipairs(catalog.CosmeticSlots or {}) do
			if s == slot then
				known = true
			end
		end
		if not known then
			return false, "BadSlot" -- unknown slot names are rejected (also for unequip), so clients can't grow equipped{}
		end
		if cosmeticId == nil then
			return true, nil
		end
		if not validId(cosmeticId) or not inventory.cosmetics[cosmeticId] then
			return false, "CosmeticNotOwned"
		end
		local c = catalog.Cosmetics[cosmeticId]
		if not c or c.slot ~= slot then
			return false, "WrongSlot"
		end
		return true, cosmeticId
	end

	return S
end

return make(1, {}, baseDefaults)
