--!nonstrict
-- Root.luau (Bot 4) -- the ScreenGui + layers + scaling.
-- Safe area: ScreenGui.ScreenInsets = DeviceSafeInsets keeps UI out of notches/home bars/rounded corners
-- (Enum.ScreenInsets values DeviceSafeInsets / CoreUISafeInsets / TopbarSafeInsets verified in the docs).
-- Scaling: a UIScale = clamp(viewportHeight / 1080) * user uiScale, with a floor so text stays >= Theme.minText.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Kit = require(script.Parent.Kit)
local Prefs = require(script.Parent.Parent.Settings.Prefs)

local Root = {}

function Root.build()
	local gui = Kit.new("ScreenGui", {
		Name = "MayhemUI", ResetOnSpawn = false, IgnoreGuiInset = false, DisplayOrder = 10,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
	})
	local scaleHost = Kit.frame(gui, { BackgroundTransparency = 1, Name = "ScaleHost" })
	local uiScale = Kit.new("UIScale", {}, scaleHost)
	Root.uiScale = uiScale

	local function rescale()
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1920, 1080)
		local base = math.clamp(vp.Y / Theme.referenceHeight, 0.62, 1.25)
		local scale = base * Prefs.settings.uiScale
		-- Never let 14px "small" text drop under minText, nor 48px targets under minTouch
		local minForText = Theme.minText / Theme.textSize.small
		local minForTouch = Theme.minTouch / (Theme.minTouch + 8)
		uiScale.Scale = math.max(scale, minForText, minForTouch * 0.9)
		Root.small = vp.Y < 540 or vp.X < 800
	end
	rescale()
	Prefs.Changed:Connect(rescale)
	local function hookCam()
		local cam = Workspace.CurrentCamera
		if cam then
			cam:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
		end
	end
	hookCam()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		hookCam()
		rescale()
	end)

	local function layer(name, z)
		return Kit.frame(scaleHost, { Name = name, BackgroundTransparency = 1, ZIndex = z })
	end
	Root.gui = gui
	Root.hud = layer("Hud", Theme.zIndex.hud)
	Root.touch = layer("Touch", Theme.zIndex.touch)
	Root.scoreboard = layer("Scoreboard", Theme.zIndex.scoreboard)
	Root.lobby = layer("Lobby", Theme.zIndex.lobby)
	Root.results = layer("Results", Theme.zIndex.results)
	Root.modal = layer("Modal", Theme.zIndex.modal)
	Root.toasts = layer("Toasts", Theme.zIndex.toast)
	Root.toasts.AnchorPoint = Vector2.new(1, 0)
	Root.toasts.Position = UDim2.new(1, -16, 0, 16)
	Root.toasts.Size = UDim2.new(0, 320, 1, -32)
	Kit.list(Root.toasts, Enum.FillDirection.Vertical, 8)
	-- Guest-mode banner: always visible on every screen while the profile is not writable (never kicks, never hides).
	local banner = Kit.frame(scaleHost, { Name = "GuestBanner", BackgroundColor3 = Theme.colors.warn, BackgroundTransparency = 0.1, Size = UDim2.new(0, 520, 0, 28), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 4), ZIndex = Theme.zIndex.toast, Visible = false })
	local bannerText = Kit.label(banner, "", "small", { Size = UDim2.fromScale(1, 1), AutomaticSize = Enum.AutomaticSize.None, TextColor3 = Theme.colors.accentText, TextYAlignment = Enum.TextYAlignment.Center, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = Theme.zIndex.toast })
	Root.guestBanner = banner
	local function paintBanner()
		local p = Prefs.profile
		local st = p.status
		if st == nil or st == "Loading" or p.persistable then
			banner.Visible = false
		else
			banner.Visible = true
			bannerText.Text = st == "LockLost" and "Save session lost: playing read-only. Rejoin to save again."
				or "GUEST MODE: progress not loaded. Nothing is saved and no credits are earned."
		end
	end
	Prefs.ProfileChanged:Connect(paintBanner)
	paintBanner()
	for _, l in ipairs({ Root.scoreboard, Root.lobby, Root.results, Root.modal }) do
		l.Visible = false
	end
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return Root
end

function Root.toast(text, kind)
	Kit.toast(Root.toasts, text, kind)
end

return Root
