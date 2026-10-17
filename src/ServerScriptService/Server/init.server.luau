--!nonstrict
-- Server bootstrap (OWNER Bot 1). Rojo: ServerScriptService/Server (Script). UNTESTED in Studio.
-- Order matters only for Init-time dependencies; services only reach each other through the registry.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Core = script:WaitForChild("Core")
local Services = script:WaitForChild("Services")
local ServiceLoader = require(Core.ServiceLoader)

Remotes.Init() -- create all RemoteEvents before any service touches them

local list = {
	require(Services.TeamService),
	require(Services.ScoreService),
	require(Services.SpawnService),
	require(Services.MatchService),
	require(Services.HitboxService), -- [v1.3.2 pending] Bot 1; attaches Hitbox_Head/Body; listed (so started) before CombatService is Start()ed below
	require(Services.CosmeticSanitizer), -- N-13 Bot 1 (from Bot 3 SanitizeCosmetics); after HitboxService, before CombatService.Start()
	-- Bot 2 appends: CombatService, MovementValidationService (contract §3).
	require(Services.DataService), -- [v1.3.0] Bot 4; AFTER MatchService/ScoreService (reads them). Reverse-order Destroy => saves flush first-in-last-out.
	require(Services.ShopService), -- [v1.3.0] Bot 4; must follow DataService; sole owner of ProcessReceipt
}

local registry = ServiceLoader.load(list)

-- [APPROVED] Bot 1 bootstrap calls CombatService.Start() exactly once; MatchService drives SetEnabled;
-- PlayerEliminated(victim, killer?, weaponId?) (BindableEvent) is consumed here for scoring.
local combat = Services:FindFirstChild("CombatService")
if combat then
	local CombatService = require(combat)
	registry.CombatService = CombatService
	if CombatService.SetEnabled then
		CombatService.SetEnabled(false) -- off until Active
	end
	-- [v1.2.0] wiring (dot calls). Must happen before Start().
	if CombatService.SetTeamProvider then
		CombatService.SetTeamProvider(registry.TeamService.GetTeam) -- plain function, dot-call style
	else
		warn("[Mayhem] CombatService.SetTeamProvider missing; combat cannot resolve teams")
	end
	if CombatService.SetSpawnService then
		-- combat calls SpawnService:EndProtection(player) on first fire/melee; it must NOT destroy the ForceField itself
		CombatService.SetSpawnService(registry.SpawnService)
	else
		warn("[Mayhem] CombatService.SetSpawnService missing; spawn protection will not end on first fire")
	end
	CombatService.Start()
	-- PlayerEliminated fires (victim, killer?, weaponId?); deathId defaults to SpawnService life id (idempotent per death)
	CombatService.PlayerEliminated.Event:Connect(function(victim, killer, weaponId)
		registry.ScoreService:RegisterElimination(killer, victim, weaponId)
	end)
else
	warn("[Mayhem] CombatService not present; eliminations will not score")
end
game:BindToClose(function()
	if registry.CombatService and registry.CombatService.Stop then
		pcall(registry.CombatService.Stop) -- N-15: CombatService has Stop(), not Destroy(); not in ServiceLoader list
	end
	ServiceLoader.destroy(registry)
end)
print("[Mayhem] server bootstrapped (UNTESTED skeleton)")
