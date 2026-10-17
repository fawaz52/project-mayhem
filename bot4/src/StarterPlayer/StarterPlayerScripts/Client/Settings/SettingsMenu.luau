--!nonstrict
-- SettingsMenu.luau (Bot 4; Client/Settings). Sensitivity, volumes, Reduced Motion, Reduced Effects, etc.
-- Persisted through the server (DataService) once CR-1 is approved; until then the menu says it is NOT saved.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Adapter = require(Shared.UI.ContractAdapter)
local Kit = require(script.Parent.Parent.UI.Kit)
local Prefs = require(script.Parent.Prefs)

local SettingsMenu = {}
local C, S = Theme.colors, Theme.space

function SettingsMenu.build(modalLayer, onClose, onEditLayout)
	local dim = Kit.frame(modalLayer, { BackgroundColor3 = C.bg, BackgroundTransparency = 0.3, Active = true })
	local panel = Kit.panel(dim, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 560, 0.9, 0) })
	Kit.padding(panel, S.l)
	Kit.label(panel, "Settings", "title", { Size = UDim2.new(1, 0, 0, 40), AutomaticSize = Enum.AutomaticSize.None })
	local banner = Kit.label(panel, "", "small", { Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 34), AutomaticSize = Enum.AutomaticSize.None, TextColor3 = C.warn })
	local scroll = Kit.new("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 80), Size = UDim2.new(1, 0, 1, -150),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 8,
	}, panel)
	Kit.list(scroll, Enum.FillDirection.Vertical, S.s)
	local st = Prefs.settings
	local function set(k) return function(v) Prefs.set({ [k] = v }) end end

	Kit.slider(scroll, "Look sensitivity", 0.1, 3, st.sensitivity, set("sensitivity"))
	Kit.slider(scroll, "Aim sensitivity", 0.1, 3, st.aimSensitivity, set("aimSensitivity"))
	Kit.slider(scroll, "Master volume", 0, 1, st.master, set("master"))
	Kit.slider(scroll, "Effects volume", 0, 1, st.sfx, set("sfx"))
	Kit.slider(scroll, "Music volume", 0, 1, st.music, set("music"))
	Kit.slider(scroll, "UI size", 0.8, 1.4, st.uiScale, set("uiScale"))
	Kit.toggle(scroll, "Reduced Motion", st.reducedMotion, set("reducedMotion"), "No sliding or pulsing UI animation.")
	Kit.toggle(scroll, "Reduced Effects", st.reducedEffects, set("reducedEffects"), "No fades, flashes or shake in UI.")
	Kit.toggle(scroll, "Invert Y", st.invertY, set("invertY"))
	Kit.toggle(scroll, "Crouch toggle (PC)", st.toggleCrouchPC, set("toggleCrouchPC"))
	Kit.toggle(scroll, "Kill feed", st.showKillFeed, set("showKillFeed"))
	local shoulder = Kit.button(scroll, { text = "Camera shoulder: " .. st.shoulder, name = "Shoulder", onClick = function() end })
	shoulder.btn.Activated:Connect(function()
		Prefs.set({ shoulder = Prefs.settings.shoulder == "Right" and "Left" or "Right" })
		shoulder.setText("Camera shoulder: " .. Prefs.settings.shoulder)
	end)
	local layoutBtn = Kit.button(scroll, { text = "Edit touch layout", name = "EditTouch", enabled = onEditLayout ~= nil, reason = onEditLayout and "Move/resize on-screen buttons; the screen centre stays clear" or "Unavailable", onClick = function() if onEditLayout then onEditLayout() end end })
	local reset = Kit.button(scroll, { text = "Reset touch layout to default", name = "ResetTouch", onClick = function()
		Prefs.set({ touchLayout = {} })
	end })

	local close = Kit.button(panel, { text = "Close", primary = true, name = "Close", size = UDim2.new(1, 0, 0, Theme.minTouch + 8), onClick = function() onClose() end })
	close.btn.AnchorPoint = Vector2.new(0, 1)
	close.btn.Position = UDim2.new(0, 0, 1, 0)

	local function paintBanner()
		if Prefs.persisted() then
			banner.Text = ""
		elseif not Adapter.Approved.Bot4Remotes then
			banner.Text = "Settings apply now but are NOT saved yet (save connection is pending approval)."
		else
			banner.Text = "Your progress isn't saving this session; settings will reset when you leave."
		end
	end
	paintBanner()
	Prefs.ProfileChanged:Connect(paintBanner)
	return { frame = dim, focus = close.btn }
end

return SettingsMenu
