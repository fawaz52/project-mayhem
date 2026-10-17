--!nonstrict
-- Lobby.luau (Bot 4) -- lobby / intermission screen: hero + loadout selection, honest disabled features.
-- CR-2 DEFERRED (Bot 1): no live Play button in M1. Matches auto-start; the status line shows "waiting for players X of 2".
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Adapter = require(Shared.UI.ContractAdapter)
local UI = script.Parent.Parent
local Kit = require(UI.Kit)
local InputDevice = require(UI.InputDevice)
local Prefs = require(UI.Parent.Settings.Prefs)

local Lobby = {}
local C, S = Theme.colors, Theme.space

function Lobby.build(layer, openSettings, closeMenu)
	local self = {}
	local dim = Kit.frame(layer, { BackgroundColor3 = C.bg, BackgroundTransparency = 0.25 })
	local panel = Kit.panel(dim, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 760, 0.92, 0) })
	Kit.padding(panel, S.l)
	Kit.label(panel, "PROJECT MAYHEM  ·  Team Clash 6v6", "title", { Size = UDim2.new(1, 0, 0, 38), AutomaticSize = Enum.AutomaticSize.None })
	local credits = Kit.label(panel, "", "body", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 6), Size = UDim2.fromOffset(240, 26), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = C.accent })
	-- Close/Play button: the menu must always be dismissible (M or Escape also toggle it, see UIMain).
	local closeBtn = Kit.button(panel, { text = "Close menu (M)", name = "CloseMenu", primary = true, size = UDim2.fromOffset(200, Theme.minTouch), onClick = function() if closeMenu then closeMenu() end end })
	closeBtn.btn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.btn.Position = UDim2.new(1, 0, 0, 40)
	closeBtn.btn.ZIndex = 5
	local statusLine = Kit.label(panel, "", "body", { Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, -210, 0, 26), AutomaticSize = Enum.AutomaticSize.None, TextColor3 = C.textDim })
	local saveWarn = Kit.label(panel, "", "small", { Position = UDim2.fromOffset(0, 68), Size = UDim2.new(1, -210, 0, 20), AutomaticSize = Enum.AutomaticSize.None, TextColor3 = C.warn })

	local body = Kit.new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 94), Size = UDim2.new(1, 0, 1, -94), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 8 }, panel)
	Kit.list(body, Enum.FillDirection.Vertical, S.m)

	-- Hero select ------------------------------------------------------------------------------
	local heroSection = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 }, body)
	Kit.list(heroSection, Enum.FillDirection.Vertical, S.s)
	Kit.label(heroSection, "Hero", "heading")
	local heroButtons = {}
	local function loadoutFor(heroId)
		local cur = Prefs.profile.loadout
		return { hero = heroId, primary = cur.primary or "rifle_r1", melee = cur.melee or "sword_s1" }
	end
	local ids = {}
	for id in pairs(Adapter.Catalog.Heroes) do table.insert(ids, id) end
	table.sort(ids)
	for _, id in ipairs(ids) do
		local h = Adapter.Catalog.Heroes[id]
		local b = Kit.button(heroSection, { text = h.name .. " — " .. h.blurb, enabled = h.available, reason = (not h.available) and h.reason or nil, name = "Hero_" .. id, size = UDim2.new(1, 0, 0, 64),
			onClick = function() Prefs.setLoadout(loadoutFor(id)) self.refresh() end })
		heroButtons[id] = b
	end

	-- Weapons (one primary, one melee exist) -------------------------------------------------------
	local wSection = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 }, body)
	Kit.list(wSection, Enum.FillDirection.Vertical, S.s)
	Kit.label(wSection, "Loadout", "heading")
	local wInfo = Kit.label(wSection, "", "body")
	Kit.label(wSection, "Only one primary and one melee weapon exist right now; more unlock in later milestones.", "small", { TextColor3 = C.textDim })

	-- Honest disabled features -----------------------------------------------------------------
	local feat = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 4 }, body)
	Kit.list(feat, Enum.FillDirection.Vertical, S.s)
	for _, key in ipairs({ "Shop", "Quests", "Ranked" }) do
		local f = Adapter.Features[key]
		Kit.button(feat, { text = key == "Shop" and "Cosmetic Shop" or key, enabled = f.enabled, reason = f.reason, name = key })
	end
	local settingsBtn = Kit.button(body, { text = "Settings", name = "Settings", onClick = openSettings })
	settingsBtn.btn.LayoutOrder = 5

	-- First-run help card ------------------------------------------------------------------------
	local helpDismissed = false -- local: survives ProfileSync snapshots (guest mode never persists tutorialDone)
	local help = Kit.panel(body, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.panelAlt, LayoutOrder = 0 })
	Kit.padding(help, S.m)
	Kit.list(help, Enum.FillDirection.Vertical, S.s)
	Kit.label(help, "How to play", "heading")
	local helpText = Kit.label(help, "", "body")
	local gotIt = Kit.button(help, { text = "Got it", name = "GotIt", size = UDim2.new(0, 160, 0, Theme.minTouch), onClick = function()
		helpDismissed = true
		help.Visible = false
		Prefs.profile.tutorialDone = true
		Adapter.fireBot4("TutorialDone")
	end })

	local function hints()
		local d = InputDevice.current
		local t = "Team Clash: your team wins by reaching the target eliminations first, or by leading when time runs out. "
		if d == "Touch" then return t .. "Use the on-screen buttons to fire, aim, reload and jump." end
		if d == "Gamepad" then return t .. "RT fires, LT aims, X reloads, Y swaps weapon, RB melee." end
		return t .. "Left click fires, right click aims, R reloads, F melee, Q/E/X abilities, hold Tab for the scoreboard."
	end

	function self.refresh()
		local p = Prefs.profile
		credits.Text = p.persistable and ("Credits: %d"):format(p.credits or 0) or "Credits: --"
		local sel = p.loadout.hero
		for id, b in pairs(heroButtons) do
			local h = Adapter.Catalog.Heroes[id]
			b.setText((id == sel and "✔ " or "") .. h.name .. " — " .. h.blurb)
			b.btn.BackgroundColor3 = (id == sel and h.available) and C.good or (h.available and C.panelAlt or C.disabled)
			b.label.TextColor3 = (id == sel and h.available) and C.accentText or (h.available and C.text or C.disabledText)
		end
		local pw, mw = Adapter.Catalog.Weapons[p.loadout.primary or ""], Adapter.Catalog.Weapons[p.loadout.melee or ""]
		wInfo.Text = ("Primary: %s    Melee: %s"):format(pw and pw.name or "?", mw and mw.name or "?")
		if p.status == "Loading" then
			saveWarn.Text = "Loading your progress…"
		elseif Adapter.Approved.Bot4Remotes and not p.persistable then
			saveWarn.Text = "GUEST MODE: your progress couldn't be loaded. You can play, but nothing is saved and no credits are earned this session."
		else
			saveWarn.Text = ""
		end
		help.Visible = not (p.tutorialDone or helpDismissed)
		helpText.Text = hints()
	end

	local function paintStatus()
		local m = Adapter.Latest.MatchState
		local st = Adapter.getStatus()
		if st ~= "Ready" and not m then
			statusLine.Text = st == "Connecting" and "Connecting…" or "Can't reach match data."
			return
		end
		local left = m and m.endsAt and math.max(0, math.ceil(m.endsAt - Adapter.serverNow())) or nil
		if m and m.state == "Lobby" then
			local why = ({ Aborted = "Last match cancelled: not enough players.", BothTeamsEmpty = "Last match ended: both teams left." })[m.reason or ""]
			local have = #Players:GetPlayers()
			statusLine.Text = (why and (why .. " ") or "") .. ("Waiting for players %d of %d"):format(have, Adapter.MinPlayersToStart)
		elseif m and m.state == "Intermission" then
			statusLine.Text = left and ("Next match starts in %d s  (Red vs Blue, first to %d)"):format(left, Adapter.ScoreLimit) or "Next match starting soon"
		else
			statusLine.Text = ""
		end
	end
	task.spawn(function()
		while true do
			task.wait(0.5)
			if layer.Visible then paintStatus() end
		end
	end)
	Adapter.Events.MatchState:Connect(paintStatus)
	Adapter.ConnectionChanged:Connect(paintStatus)
	Prefs.ProfileChanged:Connect(self.refresh)
	InputDevice.Changed:Connect(self.refresh)
	self.refresh()
	paintStatus()
	self.focus = heroButtons.hero_vanguard and heroButtons.hero_vanguard.btn or settingsBtn.btn
	return self
end

return Lobby
