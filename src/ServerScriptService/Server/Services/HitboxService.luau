--!nonstrict
-- HitboxService (OWNER Bot 1). Attaches invisible Hitbox_Head / Hitbox_Body to player characters (N-03).
-- Skips any part the rig already has (Bot 3 authored). UNTESTED in Studio; decision logic in Logic/HitboxPlan.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local HitboxPlan = require(script.Parent.Parent.Logic.HitboxPlan)

local HitboxService = { Name = "HitboxService" }

local conns: { [Player]: { RBXScriptConnection } } = {}
local created: { [Model]: { Instance } } = {}
local started = false

local function build(char: Model, name: string, size: Vector3, anchor: BasePart, offset: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Transparency = 1
	part.CanQuery = true
	part.CanCollide = false
	part.CanTouch = false
	part.Massless = true
	part.Anchored = false
	part.CastShadow = false
	part.CFrame = anchor.CFrame * CFrame.new(offset)
	local weld = Instance.new("WeldConstraint")
	weld.Name = name .. "_Weld"
	weld.Part0 = anchor
	weld.Part1 = part
	weld.Parent = part
	part.Parent = char
	return part
end

local function attach(char: Model)
	if created[char] then return end
	local cfg = Config.Hitbox
	local has = {}
	for _, c in ipairs(char:GetChildren()) do has[c.Name] = true end
	local plan = HitboxPlan.decide(has, cfg)
	if plan.reason then
		warn(("[HitboxService] %s: %s; no hitboxes attached"):format(char.Name, plan.reason))
		return
	end
	local list = {}
	if plan.head and HitboxPlan.validSize(cfg.HeadSize.X, cfg.HeadSize.Y, cfg.HeadSize.Z) then
		table.insert(list, build(char, cfg.HeadName, cfg.HeadSize, char[plan.headAnchor], cfg.HeadOffset))
	end
	if plan.body and HitboxPlan.validSize(cfg.BodySize.X, cfg.BodySize.Y, cfg.BodySize.Z) then
		local off = plan.bodyAnchor == "UpperTorso" and cfg.BodyOffsetUpperTorso or cfg.BodyOffsetRoot
		table.insert(list, build(char, cfg.BodyName, cfg.BodySize, char[plan.bodyAnchor], off))
	end
	created[char] = list
end

local function detach(char: Model)
	local list = created[char]
	created[char] = nil
	if list then
		for _, inst in ipairs(list) do
			if inst.Parent then inst:Destroy() end
		end
	end
end

local function track(p: Player)
	if conns[p] then return end
	local c = {}
	conns[p] = c
	table.insert(c, p.CharacterAdded:Connect(function(char)
		-- rig may still be assembling; wait for the root, then attach
		if char:WaitForChild("HumanoidRootPart", 10) and char.Parent then
			if not char:FindFirstChild("Head") then char:WaitForChild("Head", 5) end
			attach(char)
		end
	end))
	table.insert(c, p.CharacterRemoving:Connect(detach))
	if p.Character then
		task.spawn(attach, p.Character)
	end
end

local function untrack(p: Player)
	local c = conns[p]
	conns[p] = nil
	if c then
		for _, k in ipairs(c) do k:Disconnect() end
	end
	if p.Character then detach(p.Character) end
end

function HitboxService.Start(_self)
	if started then return end
	started = true
	HitboxService._added = Players.PlayerAdded:Connect(track)
	HitboxService._removing = Players.PlayerRemoving:Connect(untrack)
	for _, p in ipairs(Players:GetPlayers()) do track(p) end
end

function HitboxService.Destroy(_self)
	started = false
	if HitboxService._added then HitboxService._added:Disconnect() end
	if HitboxService._removing then HitboxService._removing:Disconnect() end
	for p in pairs(conns) do untrack(p) end
	for char in pairs(created) do detach(char) end
end

return HitboxService
