--!strict
-- UNTESTED. ModuleScript: ReplicatedStorage/Combat/Contract
-- Aligned to SHARED_CONTRACT.md v1.2.0 (incl. errata v1.1.1). Single source of combat NAMES (names only; tuning is
-- server-only in ServerScriptService/Server/Combat/CombatTuning, see C-07). Bot 1's Shared/Remotes.Init()
-- creates every remote listed in Contract.Remotes under ReplicatedStorage/Remotes; CombatService never creates remotes.

local Contract = {}

Contract.RemoteFolderName = "Remotes" -- [APPROVED #1]

-- Combat remotes. C2S: Fire, Reload, Swap, Melee. S2C: AmmoSync, HitConfirm, SpreadSeed, EquipSync.
-- Each C2S remote has ITS OWN monotonic seq counter (contract v1.2.0).
Contract.Remotes = {
	Fire = "Fire",             -- C2S (seq, origin: Vector3, aimDir: unit Vector3 PRE-spread, aiming: boolean, claimedPart: BasePart?)
	Reload = "Reload",         -- C2S (seq)
	Swap = "Swap",             -- C2S (seq, weaponId)
	Melee = "Melee",           -- C2S (seq, direction: unit Vector3)
	AmmoSync = "AmmoSync",     -- S2C (weaponId, mag, reserve, reloading, ackFireSeq)   weaponId = server-equipped weapon
	HitConfirm = "HitConfirm", -- S2C to shooter (appliedDamage, headshot, eliminated)
	SpreadSeed = "SpreadSeed", -- S2C (weaponId, seed: int, firstSeq: int) -> shot with Fire seq s uses index s - firstSeq
	EquipSync = "EquipSync",   -- S2C (weaponId) on every server-confirmed equip (v1.2.0)
	-- Milestone 1b, NOT in this table yet: DamageTaken(amount, sourceDirection, attackerUserId?), Ability, AbilitySync/CooldownSync
}

-- IDs (contract §5)
Contract.WeaponIds = {
	Rifle = "rifle_r1",
	Sword = "sword_s1",
}
Contract.DefaultWeaponId = Contract.WeaponIds.Rifle

-- ContextActionService names (contract §4). Fire/Aim = hold; Reload/SwapWeapon/Melee = press.
-- Move/Look/Sprint/Crouch/Jump/ShoulderSwap/Ability1-3 belong to other modules / later milestone.
Contract.Actions = {
	Fire = "Mayhem_Fire",
	Aim = "Mayhem_Aim",
	Reload = "Mayhem_Reload",
	SwapWeapon = "Mayhem_SwapWeapon",
	Melee = "Mayhem_Melee",
}

-- Client-only presentation folder (BindableEvents, not replicated). Contract §3: Fired(weaponId, muzzleCFrame),
-- MeleeSwing(weaponId). Extras (CR): Recoil, DryFire, AimChanged. Impact(position, normal, material): TODO (needs server data).
Contract.PresentationFolderName = "CombatPresentation"

-- Hit rules (errata v1.1.1): hit tests use these invisible parts, direct children of the character (identical on every hero).
Contract.HitboxHead = "Hitbox_Head"
Contract.HitboxBody = "Hitbox_Body"
-- A queryable part blocks shots unless CanQuery=false or it has this CollectionService tag. Code never depends on "Cover_".
Contract.NoShotBlockTag = "NoShotBlock"

-- Spawn protection (contract §3): SpawnService adds a 3 s ForceField and sets this character attribute (server time).
Contract.SpawnProtectedAttribute = "SpawnProtectedUntil"

return Contract
