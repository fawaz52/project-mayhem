--!nonstrict
-- Remotes.luau: single place that creates (server) / fetches (client) RemoteEvents.
-- Server calls Remotes.Init() once in bootstrap. Client calls Remotes.Get(name) (yields until present).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Constants = require(script.Parent.Constants)

local Remotes = {}
local folder: Folder? = nil

function Remotes.Init()
	assert(RunService:IsServer(), "Remotes.Init is server-only")
	local f = Instance.new("Folder")
	f.Name = Constants.RemotesFolderName
	f.Parent = ReplicatedStorage
	folder = f
	for _, name in Constants.Remotes do
		local ev = Instance.new("RemoteEvent")
		ev.Name = name
		ev.Parent = f
	end
	-- [APPROVED] ReplicatedStorage/Combat/Contract is the single source of combat remote names until final.
	local combat = ReplicatedStorage:FindFirstChild("Combat")
	local contractModule = combat and combat:FindFirstChild("Contract")
	if contractModule then
		local contract = require(contractModule)
		for _, name in contract.Remotes do
			Remotes.Register(name)
		end
	else
		warn("[Remotes] ReplicatedStorage/Combat/Contract not found; combat remotes not created")
	end
end

-- Server-side registration for remotes owned by other bots (must also be listed in contract §5).
function Remotes.Register(name: string): RemoteEvent
	assert(RunService:IsServer())
	assert(folder, "Remotes.Init first")
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing :: RemoteEvent
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = folder
	return ev
end

function Remotes.Get(name: string): RemoteEvent
	local f = folder or ReplicatedStorage:WaitForChild(Constants.RemotesFolderName)
	folder = f :: Folder
	return (f :: Folder):WaitForChild(name) :: RemoteEvent
end

return Remotes
