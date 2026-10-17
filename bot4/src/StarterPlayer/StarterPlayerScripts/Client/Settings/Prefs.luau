--!nonstrict
-- Prefs.luau (Bot 4; Client/Settings/Prefs). Read API for Bot 2/3 (sensitivity, volumes, shoulder...): Prefs.settings + Prefs.Changed [CR-7]. -- -- client-side settings/profile mirror. Source of truth = server profile (ProfileSync) once
-- CR-1 is approved; until then settings live in memory only and `persisted` is false (UI says so honestly).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Schema = require(Shared.Data.Schema)
local Signal = require(Shared.Signal)
local Adapter = require(Shared.UI.ContractAdapter)

local Prefs = {}
Prefs.Changed = Signal.new() -- (settings)
Prefs.ProfileChanged = Signal.new() -- (profile snapshot)

Prefs.settings = Schema.defaults(0).settings
Prefs.profile = { status = "Loading", persistable = false, credits = 0, loadout = Schema.deepCopy(Adapter.Catalog.StarterLoadout), stats = {}, inventory = { cosmetics = {}, equipped = {} }, tutorialDone = false }

function Prefs.persisted()
	return Adapter.Approved.Bot4Remotes and Prefs.profile.persistable == true
end

function Prefs.applySnapshot(snap)
	if type(snap) ~= "table" then
		return
	end
	for k, v in pairs(snap) do
		Prefs.profile[k] = v
	end
	-- B4-09: a guest/loading snapshot carries only defaults and must not overwrite what the player already changed locally.
	-- Changes made before the profile was writable are queued in Prefs._pending and re-sent once the server says persistable.
	if type(snap.settings) == "table" and snap.persistable == true then
		Prefs.settings = Schema.sanitizeSettings(snap.settings, Prefs.settings)
		Prefs.Changed:Fire(Prefs.settings)
		local pending = Prefs._pending
		Prefs._pending = nil
		if pending then
			Prefs.set(pending) -- applies over the loaded values and sends one SettingsUpdate
		end
	end
	Prefs.ProfileChanged:Fire(Prefs.profile)
end

-- Local change is applied immediately (responsive UI); the server echo via ProfileSync is authoritative.
function Prefs.set(partial)
	local new, changed = Schema.sanitizeSettings(partial, Prefs.settings)
	if changed == 0 then
		return
	end
	Prefs.settings = new
	Prefs.Changed:Fire(new)
	if Prefs.profile.persistable ~= true then
		Prefs._pending = Prefs._pending or {}
		for k, v in pairs(partial) do
			Prefs._pending[k] = v -- last write wins per key; flushed in applySnapshot when the profile becomes writable
		end
	end
	Adapter.fireBot4("SettingsUpdate", partial)
end

function Prefs.setLoadout(loadout)
	Prefs.profile.loadout = loadout
	Prefs.ProfileChanged:Fire(Prefs.profile)
	Adapter.fireBot4("LoadoutUpdate", loadout)
end

function Prefs.start()
	if not Adapter.Approved.Bot4Remotes then
		return
	end
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild(Adapter.RemoteFolderName)
		local r = folder:WaitForChild(Adapter.Bot4Remotes.ProfileSync, 15)
		if r then
			r.OnClientEvent:Connect(Prefs.applySnapshot)
		else
			Prefs.profile.status = "Failed"
			Prefs.ProfileChanged:Fire(Prefs.profile)
		end
	end)
end

return Prefs
