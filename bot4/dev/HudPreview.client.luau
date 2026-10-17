--!nonstrict
-- DEV ONLY (not part of the build). Studio solo smoke test WITHOUT the server match loop:
-- put in StarterPlayerScripts as a LocalScript, press Play. It starts the UI and feeds fake events through the
-- Adapter's normalizers (so payload shapes are exercised). Remove before shipping.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Adapter = require(Shared.UI.ContractAdapter)
local UIMain = require(script.Parent.Client.UI.UIMain) -- adjust if placed elsewhere
UIMain.start()
task.wait(1)
local now = workspace:GetServerTimeNow()
Adapter.emit("MatchState", { state = "Intermission", matchId = "dev-1", endsAt = now + 15, serverTime = now, targetEliminations = 75 })
task.wait(3)
Adapter.emit("MatchState", { state = "Active", matchId = "dev-1", endsAt = now + 420, serverTime = now, targetEliminations = 75 })
Adapter.emit("Score", { red = 12, blue = 9, target = 75 })
Adapter.emit("Health", { current = 62, max = 100 })
Adapter.emit("WeaponEquipped", { weaponId = "rifle_basic" })
Adapter.emit("Ammo", { weaponId = "rifle_basic", mag = 24, reserve = 90 })
Adapter.emit("AbilityCooldown", { abilityId = "reaper_shadow_slash", readyAt = now + 6, duration = 8 })
Adapter.emit("Feed", { killerName = "Ana", killerTeam = "Red", victimName = "Ben", victimTeam = "Blue", weaponId = "rifle_basic", scored = true })
Adapter.emit("DamageTaken", { amount = 20, direction = Vector3.new(1, 0, 0) })
Adapter.emit("Respawn", { seconds = 3, serverTime = now })
task.wait(8)
Adapter.emit("MatchState", { state = "Results", matchId = "dev-1", endsAt = workspace:GetServerTimeNow() + 15, serverTime = now, winner = "Red" })
Adapter.emit("Results", { matchId = "dev-1", winner = "Red", reason = "TargetScore", red = 75, blue = 60, players = { { userId = 1, name = "Ana", team = "Red", kills = 14, deaths = 3 } } })
