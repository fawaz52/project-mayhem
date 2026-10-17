--!nonstrict
-- UNTESTED. ModuleScript: StarterPlayerScripts/Client/Combat/CombatStateInternal
-- WRITER side of CombatState. Only WeaponController may require this module. UI code must use CombatState (read-only).
local Internal = {}

Internal.state = {
	equippedWeaponId = "",
	ammo = {} :: { [string]: { mag: number, reserve: number } },
	reloading = false,
	abilities = {} :: { [string]: { readyAt: number, duration: number } }, -- TODO next milestone (AbilityCooldown)
}

Internal.Events = {}
for _, name in ipairs({ "AmmoChanged", "ReloadStarted", "ReloadEnded", "WeaponEquipped", "HitConfirmed" }) do
	Internal.Events[name] = Instance.new("BindableEvent")
end
-- TODO (deferred, errata v1.1.1): AbilityCooldown(abilityId, readyAt, duration), DamageTaken(amount, sourceDirection)

return Internal
