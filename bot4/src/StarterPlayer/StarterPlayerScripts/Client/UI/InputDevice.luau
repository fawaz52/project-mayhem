--!nonstrict
-- InputDevice.luau (Bot 4) -- tracks the active input family so the UI can swap glyphs, show/hide touch buttons
-- and hand focus to the controller. LastInputType is the documented source (UserInputService.LastInputType /
-- LastInputTypeChanged; from memory - the docs page was unreachable when written, verify in Studio).
local UserInputService = game:GetService("UserInputService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Signal = require(Shared.Signal)

local InputDevice = { Changed = Signal.new(), current = "KeyboardMouse" }

local function classify(t)
	if t == Enum.UserInputType.Touch then
		return "Touch"
	elseif t.Name:find("Gamepad") then
		return "Gamepad"
	elseif t == Enum.UserInputType.Keyboard or t.Name:find("Mouse") then
		return "KeyboardMouse"
	end
	return nil -- ignore Focus/Accelerometer/etc.
end

local function set(kind)
	if kind and kind ~= InputDevice.current then
		InputDevice.current = kind
		InputDevice.Changed:Fire(kind)
	end
end

function InputDevice.start()
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and not UserInputService.MouseEnabled then
		InputDevice.current = "Touch"
	elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
		InputDevice.current = "Gamepad"
	end
	set(classify(UserInputService:GetLastInputType()))
	UserInputService.LastInputTypeChanged:Connect(function(t)
		set(classify(t))
	end)
end

function InputDevice.isTouch()
	return InputDevice.current == "Touch"
end

-- Glyph/hint text for an action on the current device (display only; real bindings are Bot 2's, contract §4).
local hints = {
	KeyboardMouse = { Reload = "R", SwapWeapon = "1/2", Melee = "F", Ability1 = "Q", Ability2 = "E", Ability3 = "X", Scoreboard = "Tab", Fire = "LMB", Aim = "RMB" },
	Gamepad = { Reload = "X", SwapWeapon = "Y", Melee = "RB", Ability1 = "LB", Ability2 = "D-Pad Up", Ability3 = "D-Pad Down", Scoreboard = "Select", Fire = "RT", Aim = "LT" },
	Touch = {},
}
function InputDevice.hint(logicalAction)
	return hints[InputDevice.current][logicalAction]
end

return InputDevice
