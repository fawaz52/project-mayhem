--!nonstrict
-- Scoreboard.luau (Bot 4) -- hold Tab (keyboard) / Select (gamepad) / tap the score bar on touch.
-- The contract has NO live scoreboard remote (only MatchResults at match end). Until CR-4 is approved this shows the
-- live roster (names + teams from the replicated MayhemTeam attribute) and says K/D is unavailable until the match ends.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Adapter = require(Shared.UI.ContractAdapter)
local UI = script.Parent.Parent
local Kit = require(UI.Kit)

local Scoreboard = {}
local C, S = Theme.colors, Theme.space

function Scoreboard.build(layer)
	local self = { visible = false }
	local panel = Kit.panel(layer, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(640, 420), BackgroundTransparency = 0.05 })
	Kit.padding(panel, S.l)
	Kit.label(panel, "Scoreboard", "heading", { Size = UDim2.new(1, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.None })
	local note = Kit.label(panel, "", "small", { Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 0, 18), AutomaticSize = Enum.AutomaticSize.None, TextColor3 = C.textDim })
	local cols = Kit.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 54), Size = UDim2.new(1, 0, 1, -54) }, panel)
	local function side(teamId, xScale)
		local f = Kit.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromScale(xScale, 0), Size = UDim2.new(0.5, -6, 1, 0) }, cols)
		Kit.list(f, Enum.FillDirection.Vertical, 4)
		local head = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 0 }, f)
		Kit.teamBadge(head, teamId, true, 18)
		return f
	end
	local sides = { Red = side("Red", 0), Blue = side("Blue", 0.5) }

	local function rows()
		-- prefer approved live data; else roster
		local live = Adapter.Approved.LiveScoreboard and Adapter.Latest.Scoreboard
		if live then
			note.Text = ""
			return live.rows
		end
		note.Text = "Kills/deaths appear on the results screen (live stats not available yet)."
		local out = {}
		for _, p in ipairs(Players:GetPlayers()) do
			local t = p:GetAttribute(Adapter.TeamAttribute)
			table.insert(out, { userId = p.UserId, name = p.DisplayName, team = (t == "Red" or t == "Blue") and t or nil, kills = nil, deaths = nil })
		end
		return out
	end

	local function refresh()
		for _, f in pairs(sides) do
			for _, c in ipairs(f:GetChildren()) do
				if c:IsA("Frame") and c.LayoutOrder ~= 0 then c:Destroy() end
			end
		end
		local list = rows()
		table.sort(list, function(a, b) return (a.kills or 0) > (b.kills or 0) end)
		for i, r in ipairs(list) do
			local f = sides[r.team or "Red"] or sides.Red
			local row = Kit.new("Frame", { BackgroundColor3 = r.userId == Players.LocalPlayer.UserId and C.panelAlt or C.panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = i }, f)
			Kit.label(row, r.name, "small", { Size = UDim2.new(0.6, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(4, 0) })
			Kit.label(row, ("%s / %s"):format(r.kills and tostring(r.kills) or "–", r.deaths and tostring(r.deaths) or "–"), "small", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 0), Size = UDim2.new(0.35, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Right })
		end
	end

	function self.show(v)
		self.visible = v
		layer.Visible = v
		if v then refresh() end
	end
	function self.toggle() self.show(not self.visible) end

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.ButtonSelect then self.show(true) end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.ButtonSelect then self.show(false) end
	end)
	Adapter.Events.Scoreboard:Connect(function() if self.visible then refresh() end end)
	return self
end

return Scoreboard
