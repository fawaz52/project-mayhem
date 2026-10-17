--!nonstrict
-- CosmeticSanitizer (OWNER Bot 1; logic adapted from Bot 3 SanitizeCosmetics, N-13). UNTESTED in Studio.
-- Every character part except Hitbox_Head/Hitbox_Body gets CanQuery=false, CanTouch=false so shots only
-- hit the authoritative hitboxes. Rig collision/mass is never touched; accessory/tool/extra parts also get
-- CanCollide=false, Massless=true. Decision logic in Logic/CosmeticSanitizePlan.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local Plan = require(script.Parent.Parent.Logic.CosmeticSanitizePlan)

local CosmeticSanitizer = { Name = "CosmeticSanitizer" }

local started = false
local playerConns: { [Player]: { RBXScriptConnection } } = {}
local charConns: { [Model]: RBXScriptConnection } = {}

local function sanitizePart(part: BasePart, char: Model)
	local d = Plan.decide({
		name = part.Name,
		parentIsChar = part.Parent == char,
		inAccessoryOrTool = part:FindFirstAncestorOfClass("Accessory") ~= nil or part:FindFirstAncestorOfClass("Tool") ~= nil,
		isHitbox = part.Parent == char and (part.Name == Config.Hitbox.HeadName or part.Name == Config.Hitbox.BodyName),
	})
	if not d then return end
	part.CanQuery = d.canQuery
	part.CanTouch = d.canTouch
	if d.canCollide ~= nil then part.CanCollide = d.canCollide end
	if d.massless ~= nil then part.Massless = d.massless end
end

function CosmeticSanitizer.SanitizeCharacter(char: Model)
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then sanitizePart(d, char) end
	end
end

local function untrackChar(char: Model)
	local c = charConns[char]
	charConns[char] = nil
	if c then c:Disconnect() end
end

local function trackChar(char: Model)
	if charConns[char] then return end
	charConns[char] = char.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then sanitizePart(d, char) end
	end)
	CosmeticSanitizer.SanitizeCharacter(char)
end

local function track(p: Player)
	if playerConns[p] then return end
	local c = {}
	playerConns[p] = c
	table.insert(c, p.CharacterAdded:Connect(trackChar))
	table.insert(c, p.CharacterRemoving:Connect(untrackChar))
	if p.Character then trackChar(p.Character) end
end

local function untrack(p: Player)
	local c = playerConns[p]
	playerConns[p] = nil
	if c then
		for _, k in ipairs(c) do k:Disconnect() end
	end
	if p.Character then untrackChar(p.Character) end
end

function CosmeticSanitizer.Start(_self)
	if started then return end
	started = true
	CosmeticSanitizer._added = Players.PlayerAdded:Connect(track)
	CosmeticSanitizer._removing = Players.PlayerRemoving:Connect(untrack)
	for _, p in ipairs(Players:GetPlayers()) do track(p) end
end

function CosmeticSanitizer.Destroy(_self)
	started = false
	if CosmeticSanitizer._added then CosmeticSanitizer._added:Disconnect() end
	if CosmeticSanitizer._removing then CosmeticSanitizer._removing:Disconnect() end
	for p in pairs(playerConns) do untrack(p) end
	for char in pairs(charConns) do untrackChar(char) end
end

return CosmeticSanitizer
