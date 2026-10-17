--!nonstrict
--[[
	UIMain.luau (Bot 4; Rojo: StarterPlayerScripts/Client/UI/UIMain). Entry point; Bot 1 adds to Client/init.client.luau:
	    require(script.UI.UIMain).start()
	Screen routing from MatchStateChanged:
	  Lobby / Intermission -> Lobby          Countdown / Active -> HUD (+ touch buttons on touch devices)
	  Results -> Results screen              (HUD hidden)
	UNTESTED in Studio.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Adapter = require(Shared.UI.ContractAdapter)
local Prefs = require(script.Parent.Parent.Settings.Prefs)
local SettingsMenu = require(script.Parent.Parent.Settings.SettingsMenu)
local Motion = require(script.Parent.Motion)
local Root = require(script.Parent.Root)
local InputDevice = require(script.Parent.InputDevice)
local ControllerFocus = require(script.Parent.Input.ControllerFocus)
local TouchButtons = require(script.Parent.Input.TouchButtons)
local Hud = require(script.Parent.Screens.Hud)
local Scoreboard = require(script.Parent.Screens.Scoreboard)
local Results = require(script.Parent.Screens.Results)
local Lobby = require(script.Parent.Screens.Lobby)

local UIMain = {}
local started = false

function UIMain.start()
	if started then return end
	started = true
	Prefs.start()
	Motion.configure(Prefs.settings)
	Prefs.Changed:Connect(function(s) Motion.configure(s) end)
	InputDevice.start()
	local root = Root.build()
	ControllerFocus.start()

	local hud = Hud.build(root.hud)
	local board = Scoreboard.build(root.scoreboard)
	local touch = TouchButtons.build(root.touch)
	local resultsScreen = Results.build(root.results)
	local settingsHandle
	local lobby
	local menuOpen = true -- player-dismissible lobby menu; reopened with M / Escape; forced hidden in Countdown/Active
	local curState = nil
	local route
	local function closeSettings()
		root.modal.Visible = false
		ControllerFocus.setLayer(root.lobby.Visible and root.lobby or nil, lobby and lobby.focus)
	end
	local function closeMenu()
		menuOpen = false
		route(curState)
	end
	lobby = Lobby.build(root.lobby, function()
		if not settingsHandle then
			settingsHandle = SettingsMenu.build(root.modal, closeSettings, function()
				root.modal.Visible = false
				touch.beginEdit(function()
					root.modal.Visible = true
				end)
			end)
		end
		root.modal.Visible = true
		ControllerFocus.setLayer(root.modal, settingsHandle.focus)
	end, closeMenu)
	-- M or Escape toggles the lobby menu (only outside a match; never while Settings is open)
	UserInputService.InputBegan:Connect(function(input, processed)
		local k = input.KeyCode
		if k ~= Enum.KeyCode.M and k ~= Enum.KeyCode.Escape then return end
		if k == Enum.KeyCode.M and processed then return end
		if root.modal.Visible then return end
		local inLobby = curState == "Lobby" or curState == "Intermission" or curState == nil
		if not inLobby then return end
		menuOpen = not menuOpen
		route(curState)
	end)
	-- Tap on the score bar toggles the scoreboard for touch players (no key to hold)
	UserInputService.TouchTap:Connect(function(positions, processed)
		if not processed and InputDevice.isTouch() and root.hud.Visible and positions[1] and positions[1].Y < 90 * (root.gui.AbsoluteSize.Y / 1080) and math.abs(positions[1].X - root.gui.AbsoluteSize.X / 2) < 220 then
			board.toggle()
		end
	end)

	function route(state)
		if state ~= curState and (state == "Lobby" or state == "Intermission" or state == "Results") then
			menuOpen = true -- fresh lobby phase: show the menu again
		end
		curState = state
		local inLobby = state == "Lobby" or state == "Intermission" or state == nil
		local inMatch = state == "Countdown" or state == "Active"
		root.lobby.Visible = inLobby and menuOpen
		root.hud.Visible = inMatch
		root.results.Visible = state == "Results"
		touch.setActive(state == "Active" or state == "Countdown")
		if not inMatch then board.show(false) end
		if root.modal.Visible then return end
		if inLobby then ControllerFocus.setLayer(menuOpen and root.lobby or nil, lobby.focus)
		elseif state == "Results" then ControllerFocus.setLayer(root.results, resultsScreen.focus)
		else ControllerFocus.setLayer(nil) end
	end
	route(nil)
	Adapter.Events.MatchState:Connect(function(m) route(m.state) end)
	Adapter.start()
end

return UIMain
