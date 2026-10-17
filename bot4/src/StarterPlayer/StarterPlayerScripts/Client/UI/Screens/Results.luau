--!nonstrict
-- Results.luau (Bot 4) -- results screen from MatchResults (contract §2.1). Credits delta is read from the profile sync
-- (server-authoritative); no reward math is duplicated in the client.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Adapter = require(Shared.UI.ContractAdapter)
local UI = script.Parent.Parent
local Kit = require(UI.Kit)
local Prefs = require(UI.Parent.Settings.Prefs)

local Results = {}
local C, S = Theme.colors, Theme.space

function Results.build(layer)
	local self = { creditsAtStart = nil, resultsEndsAt = nil }
	local dim = Kit.frame(layer, { BackgroundColor3 = C.bg, BackgroundTransparency = 0.35 })
	local panel = Kit.panel(dim, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(620, 520) })
	Kit.padding(panel, S.l)
	local lay = Kit.list(panel, Enum.FillDirection.Vertical, S.s)
	local head = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 1 }, panel)
	local badgeHolder = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(120, 40) }, head)
	local title = Kit.label(head, "", "title", { Position = UDim2.fromOffset(130, 0), Size = UDim2.new(1, -130, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextYAlignment = Enum.TextYAlignment.Center })
	local scoreLbl = Kit.label(panel, "", "heading", { LayoutOrder = 2 })
	local reason = Kit.label(panel, "", "small", { LayoutOrder = 3, TextColor3 = C.textDim })
	local list = Kit.new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 230), LayoutOrder = 4, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6 }, panel)
	Kit.list(list, Enum.FillDirection.Vertical, 2)
	local credits = Kit.label(panel, "", "body", { LayoutOrder = 5, TextColor3 = C.accent })
	local nextLbl = Kit.label(panel, "", "body", { LayoutOrder = 6, TextColor3 = C.accent })
	-- CR-2 deferred: no Play Again button. The next round starts automatically (Results -> Lobby/Intermission countdown).
	local function paintAgain() end

	Adapter.Events.MatchState:Connect(function(m)
		if m.state == "Active" or m.state == "Countdown" then
			self.creditsAtStart = Prefs.profile.credits
		end
		if m.state == "Results" then
			self.resultsEndsAt = m.endsAt
		end
	end)

	local function showResults(r)
		for _, c in ipairs(badgeHolder:GetChildren()) do c:Destroy() end
		local t = Theme.teamOf(r.winner)
		if r.winner == "Draw" then
			title.Text = "DRAW"
		else
			Kit.teamBadge(badgeHolder, r.winner, false, 32)
			title.Text = t.label .. " WINS"
		end
		scoreLbl.Text = ("Red %d  –  Blue %d"):format(r.red, r.blue)
		local why = ({
			TargetScore = ("First team to %d eliminations wins"):format(Adapter.ScoreLimit),
			TimeUp = r.winner == "Draw" and "Time's up — scores are tied: Draw" or "Time's up — higher score wins",
			EmptyTeam = "The other team left — win by forfeit (no credits)",
			Aborted = "Match ended early (not enough players)",
			BothTeamsEmpty = "Both teams left",
		})[r.reason or ""] or ""
		reason.Text = why
		for _, c in ipairs(list:GetChildren()) do if c:IsA("Frame") then c:Destroy() end end
		for i, p in ipairs(r.players) do
			local row = Kit.new("Frame", { BackgroundColor3 = p.userId == Players.LocalPlayer.UserId and C.panelAlt or C.panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = i }, list)
			if p.team then
				local b = Kit.teamBadge(row, p.team, false, 16)
				b.Position = UDim2.fromOffset(6, 7)
			end
			Kit.label(row, p.name, "small", { Position = UDim2.fromOffset(32, 0), Size = UDim2.new(0.55, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd, TextYAlignment = Enum.TextYAlignment.Center })
			Kit.label(row, ("K %d   D %d"):format(p.kills, p.deaths), "small", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 0), Size = UDim2.new(0.3, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Center })
		end
		paintAgain()
	end
	local function paintCredits()
		if Prefs.profile.persistable and self.creditsAtStart then
			local d = Prefs.profile.credits - self.creditsAtStart
			credits.Text = d > 0 and ("+%d credits earned  (total %d)"):format(d, Prefs.profile.credits) or ("Credits: %d"):format(Prefs.profile.credits)
		elseif Adapter.Approved.Bot4Remotes then
			credits.Text = "Guest mode: no progress saved, no credits earned."
		else
			credits.Text = "Credits & progress: not connected yet"
		end
	end
	paintCredits()
	Prefs.ProfileChanged:Connect(paintCredits)
	Adapter.Events.Results:Connect(function(r) showResults(r) paintCredits() end)

	-- countdown to lobby
	task.spawn(function()
		while true do
			task.wait(0.5)
			if layer.Visible and self.resultsEndsAt then
				nextLbl.Text = ("Next round starts automatically — back to lobby in %d s"):format(math.max(0, math.ceil(self.resultsEndsAt - Adapter.serverNow())))
			end
		end
	end)
	return { panel = panel, focus = nil }
end

return Results
