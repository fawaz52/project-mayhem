--!strict
-- UNTESTED. ModuleScript: ServerScriptService/Server/Combat/CombatTuning  (SERVER-ONLY; never replicates) [C-07]
-- All validation bounds / policy flags. Prototype values, not playtested.
local T = {}

-- Policy flags (were Contract.* in v0). Contract §3 says AllowDamageWhenTeamsUnassigned stays false in builds.
T.AllowDamageWhenTeamsUnassigned = false
-- Studio-only solo test: if true AND RunService:IsStudio(), combat starts enabled and nil-team players may fight.
T.StudioSoloTest = false
-- Fallback team lookup path (children of ServerScriptService). Bot 1 may instead call CombatService.SetTeamProvider.
T.TeamServicePath = { "Server", "Services", "TeamService" }

T.Validation = {
	-- rate limit: token bucket per player, all combat remotes
	rateLimit = { capacity = 30, refillPerSecond = 25 },
	-- per-remote seq: max accepted jump over the last seq (Fire is tight: bounds seed-index grinding, C-10/C-01)
	maxSeqJump = { Fire = 4, Reload = 64, Swap = 64, Melee = 64 },
	directionUnitTolerance = 0.02,
	maxWeaponIdLength = 48,
	maxCoordinate = 100000,
	-- cadence credit accumulator (C-09): shot allowed when credit >= interval * cadenceTolerance; each shot costs one interval
	cadenceTolerance = 0.9,
	fireBurstShots = 2,           -- max stored credit, in shots
	-- origin (C-04): client origin must be within this of the server Head; root->origin must have clear LOS
	maxOriginOffset = 2.5,
	-- direction-vs-look (C-04): aimDir vs HumanoidRootPart facing
	lookCheckEnabled = true,
	lookYawToleranceDeg = 70,
	lookPitchMaxDeg = 80,
	-- spread seed
	seedRolloverIndex = 32,       -- new seed after a shot at this index
	maxSeedIndex = 64,
	-- lag compensation fallback (C-08)
	lagCompMaxSeconds = 0.2,      -- hard cap on rewind
	lagInterpSeconds = 0.1,       -- added to measured ping
	historyInterval = 1 / 30,
	hitRadius = 2.5,              -- studs around rewound root position
	hitRadiusSlack = 0.5,
	maxFallbackSamples = 6,
	-- melee
	meleeRangeSlack = 1.5,
	meleeMaxVerticalDelta = 5,
	-- misc
	attackerCreditSeconds = 10,
	rejectSyncInterval = 0.2,     -- min seconds between rejection-triggered AmmoSync (C-02)
	syncEveryNShots = 4,          -- accepted-shot AmmoSync cadence (C-14); always on mag 0
	violationWarnEvery = 50,      -- telemetry warn threshold (C-20)
}

return T
