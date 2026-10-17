--!strict
-- Contract-fixed identifiers. Changing any value here is an interface change (Bot 1 approval).
local Constants = {}

Constants.MatchStates = {
	Lobby = "Lobby",
	Intermission = "Intermission",
	Countdown = "Countdown",
	Active = "Active",
	Results = "Results",
}

Constants.EndReasons = {
	TargetScore = "TargetScore",
	TimeUp = "TimeUp",
	Aborted = "Aborted", -- not enough players
	EmptyTeam = "EmptyTeam", -- a team stayed empty for EmptyTeamGraceSeconds; other team wins
	BothTeamsEmpty = "BothTeamsEmpty", -- everyone left during Active; transition goes straight to Lobby
}

Constants.Teams = { Red = "Red", Blue = "Blue", Spectator = "Spectator" }

Constants.RemotesFolderName = "Remotes" -- [APPROVED] ReplicatedStorage/Remotes

-- RemoteEvent names. Direction: S2C = server->client, C2S = client->server.
Constants.Remotes = {
	MatchStateChanged = "MatchStateChanged", -- S2C
	ScoreUpdated = "ScoreUpdated", -- S2C
	EliminationFeed = "EliminationFeed", -- S2C
	MatchResults = "MatchResults", -- S2C
	TeamAssigned = "TeamAssigned", -- S2C
	RespawnTimer = "RespawnTimer", -- S2C
	-- [v1.3.0] Bot 4 remotes (CR-1) and live scoreboard (CR-4). All created by Remotes.Init.
	ProfileSync = "ProfileSync", -- S2C (owning client only)
	SettingsUpdate = "SettingsUpdate", -- C2S
	LoadoutUpdate = "LoadoutUpdate", -- C2S
	EquipUpdate = "EquipUpdate", -- C2S
	TutorialDone = "TutorialDone", -- C2S
	ScoreboardUpdated = "ScoreboardUpdated", -- S2C, <= 1/s
	-- Combat remotes are named in ReplicatedStorage/Combat/Contract (Bot 2) and created by Remotes.Init from it.
}

Constants.WeaponIds = { Rifle = "rifle_r1", Sword = "sword_s1" } -- final ids (contract v1.2.0 §5); rifle_basic/sword_basic/PLACEHOLDER_* are retired
Constants.HeroIds = { Vanguard = "hero_vanguard", EclipseReaper = "hero_eclipse_reaper" }

return Constants
