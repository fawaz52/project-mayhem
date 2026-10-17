--!strict
-- UNTESTED. ModuleScript: ReplicatedStorage/Combat/WeaponConfig (client-readable: gameplay numbers only).
-- All values are PROTOTYPE TUNING VALUES, not playtested. Anti-cheat tolerances live server-side (CombatTuning).
local Contract = require(script.Parent:WaitForChild("Contract"))
local ids = Contract.WeaponIds

local Config = {}

Config.Weapons = {
	[ids.Rifle] = {
		kind = "gun",
		damage = 18,
		headshotMultiplier = 1.5,
		falloffStart = 60,
		falloffEnd = 160,
		minDamageMultiplier = 0.5,
		fireInterval = 0.1,       -- seconds (600 RPM), full auto
		magSize = 30,
		reserve = 120,
		reloadTime = 2.0,
		range = 300,
		recoil = { pitch = 1.1, yawRandom = 0.35, recoverPerSecond = 6 }, -- client presentation only
		spread = { hip = 2.5, aim = 0.8, movingAdd = 1.0 },               -- degrees half-cone; seeded (Spread.lua)
		equipTime = 0.4,
	},
	[ids.Sword] = {
		kind = "melee",
		damage = 55,
		range = 7,
		cooldown = 0.7,
		arcDegrees = 110,
		equipTime = 0.35,
	},
}

-- Shared by client prediction and server (not a security value: the server uses its own velocity reading).
Config.MovingSpeedThreshold = 3 -- studs/s horizontal root speed counted as "moving" for spread

return Config
