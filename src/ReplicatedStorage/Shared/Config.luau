--!strict
-- Config.luau  (OWNER: Bot 1 for Match/Team/Spawn/Score; sections owned by others are marked)
-- ALL balance/tuning numbers live here. Values are PROPOSED DEFAULTS unless marked [DESIGN].
-- No design bible was found on the box (see PROJECT_SPEC.md §0), so nothing is [DESIGN] yet except
-- values the user stated in the task brief, marked [BRIEF].

local Config = {}

Config.Version = 1

Config.Match = {
	TeamSize = 6, -- [BRIEF] 6v6
	MaxPlayers = 12, -- [APPROVED] enforced in team assignment (overflow => Spectator). The place's own max-players setting must also be 12 (not script-settable).
	MinPlayersToStart = 2, -- [APPROVED] default 2
	DevSolo = false, -- [APPROVED] dev flag: allows starting with 1 player and disables the empty-team rule. MUST be false in live builds.
	ScoreLimit = 75, -- [BRIEF/APPROVED] first team to reach this wins immediately, checked synchronously inside the score event
	TimeUpTieResult = "Draw", -- [APPROVED] "Draw" (default) | "Red" | "Blue": result when time is up with equal scores
	EmptyTeamGraceSeconds = 30, -- [APPROVED] a team with 0 players during Active this long forfeits; other team wins
	DurationSeconds = 420, -- [BRIEF] 7 minutes
	IntermissionSeconds = 15, -- proposed
	CountdownSeconds = 5, -- proposed
	ResultsSeconds = 15, -- proposed
	TickSeconds = 0.25, -- state machine poll interval
	Mode = "TeamClash",
}

Config.Teams = {
	-- proposed names/colours; Bot 4/3 may restyle but IDs are contract-fixed
	Red = { Id = "Red", DisplayName = "Red", Color = Color3.fromRGB(235, 70, 60) }, -- [APPROVED ids]
	Blue = { Id = "Blue", DisplayName = "Blue", Color = Color3.fromRGB(65, 120, 235) },
}
Config.TeamIds = { "Red", "Blue" }

Config.Spawn = {
	MarkerFolderPath = { "Map", "Spawns" }, -- [APPROVED] Workspace/Map/Spawns
	-- [APPROVED] marker parts are named Spawn_Red_## / Spawn_Blue_##; Spawn_Lobby_## is [PROPOSED] for the lobby
	MarkerNamePattern = "^Spawn_(%a+)_%d+$",
	-- Used when no marker of the needed kind is authored (e.g. no Spawn_Lobby_##): SpawnService warns and pivots here
	-- instead of silently leaving the character at the engine default (0,0,0 = centre of Frostbite Mart). Proposed value; tune to a safe lobby spot.
	FallbackPosition = Vector3.new(150, 5, 6),
	MinEnemyDistance = 60, -- studs; markers closer than this to a living enemy are rejected (proposed)
	PreferredEnemyDistance = 120, -- studs; distance at which extra distance stops adding score
	RecentUsePenaltySeconds = 6, -- marker cooldown weight
	TopCandidates = 3, -- choose randomly among best N
	RespawnDelaySeconds = 3, -- proposed
	ProtectionSeconds = 3, -- [APPROVED] ForceField set by SpawnService; ends early on first fire/melee (SpawnService:EndProtection)
	CheckLineOfSight = true, -- raycast marker->enemy; exposed markers are penalised
	ExposedPenalty = 50,
}

Config.Score = {
	PointsPerElimination = 1,
	TeamKillPoints = 0, -- friendly fire gives no score
	SuicidePoints = 0, -- [APPROVED] suicide gives no team score and is not a friendly kill; this value is applied to nobody (reserved for a future personal stat)
}

Config.Attributes = {
	-- Player attributes (replicated) the contract guarantees
	Team = "MayhemTeam",
	-- Character attributes
	SpawnProtectedUntil = "SpawnProtectedUntil", -- workspace:GetServerTimeNow() timestamp
	Alive = "MayhemAlive",
}

-- Sections below are placeholders owned by other bots. Bot 1 does not read them.
Config.Combat = {} -- OWNER Bot 2

-- [ASSUMED] hitbox sizes/offsets (SHARED_CONTRACT §6/§14; Bot 3 may supply authored parts, which are then kept).
-- Offsets are relative to the weld anchor part (Head for head; HumanoidRootPart for body; UpperTorso uses BodyOffsetUpperTorso).
Config.Hitbox = {
	HeadName = "Hitbox_Head",
	BodyName = "Hitbox_Body",
	HeadSize = Vector3.new(2.2, 2.2, 2.2),
	BodySize = Vector3.new(2.4, 3.0, 1.4),
	HeadOffset = Vector3.new(0, 0, 0), -- relative to Head
	BodyOffsetRoot = Vector3.new(0, -0.1, 0), -- relative to HumanoidRootPart
	BodyOffsetUpperTorso = Vector3.new(0, 0, 0), -- relative to UpperTorso
}
Config.Heroes = {} -- OWNER Bot 2/3
-- [v1.3.0 CR-6] PROVISIONAL PLACEHOLDER values (not balanced; Bot 4 owns section).
Config.Economy = {
	CreditsPerElimination = 10,
	CreditsWinBonus = 50,
	CreditsLossBonus = 20,
	CreditsMatchCap = 400, -- server-side per-match sanity cap
}

-- [v1.3.0 CR-3] Persistence names. Tests/Studio staging override StoreName (e.g. "PlayerData_test") so they never touch live data.
Config.Data = {
	-- StoreName = nil  -> "PlayerData_v1" in live servers, "PlayerData_v1_STUDIO" in Studio. Set a string (<=50 chars) to override;
	-- the ServerScriptService attribute "MayhemDataStoreName" beats this (Bot 4 resolveStoreName). Tests MUST use a separate name.
	KeyPrefix = "Player_", -- key = KeyPrefix .. UserId
}

-- [v1.3.0 CR-4] ScoreboardUpdated throttle (Bot 1 section).
Config.Scoreboard = {
	MinIntervalSeconds = 1, -- max 1 broadcast/second to all clients; eliminations inside the window are batched into one trailing send
}

return Config
