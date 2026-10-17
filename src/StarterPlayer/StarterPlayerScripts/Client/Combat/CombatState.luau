--!nonstrict
-- UNTESTED. ModuleScript: StarterPlayerScripts/Client/Combat/CombatState  (READ-ONLY for Bot 4 / HUD; contract §3)
-- Get() returns a COPY; signals are the .Event side only. Never write combat state from UI code.
local Internal = require(script.Parent:WaitForChild("CombatStateInternal"))

local CombatState = {}

function CombatState.Get()
	local s = Internal.state
	local ammo = {}
	for id, a in pairs(s.ammo) do ammo[id] = { mag = a.mag, reserve = a.reserve } end
	local abilities = {}
	for id, a in pairs(s.abilities) do abilities[id] = { readyAt = a.readyAt, duration = a.duration } end
	return { equippedWeaponId = s.equippedWeaponId, ammo = ammo, reloading = s.reloading, abilities = abilities }
end

CombatState.AmmoChanged = Internal.Events.AmmoChanged.Event         -- (weaponId, mag, reserve)
CombatState.ReloadStarted = Internal.Events.ReloadStarted.Event     -- (weaponId, duration)
CombatState.ReloadEnded = Internal.Events.ReloadEnded.Event         -- (weaponId, completed: boolean)
CombatState.WeaponEquipped = Internal.Events.WeaponEquipped.Event   -- (weaponId)
CombatState.HitConfirmed = Internal.Events.HitConfirmed.Event       -- (damage, headshot, eliminated)

return CombatState
