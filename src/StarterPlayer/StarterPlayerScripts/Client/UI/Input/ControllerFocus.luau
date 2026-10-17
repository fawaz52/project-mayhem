--!nonstrict
-- ControllerFocus.luau (Bot 4) -- gamepad focus for menus via GuiService.SelectedObject.
-- During gameplay (HUD only) selection is cleared so the gamepad can't "click" HUD elements; in menus the first
-- Selectable of the active layer is selected whenever a gamepad is the active device. (APIs from memory; docs page unreachable.)
local GuiService = game:GetService("GuiService")
local InputDevice = require(script.Parent.Parent.InputDevice)

local ControllerFocus = { _target = nil, _layer = nil }

function ControllerFocus.start()
	GuiService.AutoSelectGuiEnabled = false -- we choose what gets focus
	GuiService.GuiNavigationEnabled = true
	InputDevice.Changed:Connect(function()
		ControllerFocus.refresh()
	end)
end

-- layer: the visible menu layer (or nil for gameplay). preferred: a GuiObject to focus first.
function ControllerFocus.setLayer(layer, preferred)
	ControllerFocus._layer = layer
	ControllerFocus._target = preferred
	ControllerFocus.refresh()
end

local function firstSelectable(root)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("GuiButton") and d.Selectable and d.Visible and d.AbsoluteSize.X > 0 then
			return d
		end
	end
	return nil
end

function ControllerFocus.refresh()
	if InputDevice.current ~= "Gamepad" then
		return
	end
	local layer = ControllerFocus._layer
	if not layer then
		GuiService.SelectedObject = nil
		return
	end
	local target = ControllerFocus._target
	if not (target and target:IsDescendantOf(layer) and target.Visible) then
		target = firstSelectable(layer)
	end
	if GuiService.SelectedObject == nil or not GuiService.SelectedObject:IsDescendantOf(layer) then
		GuiService.SelectedObject = target
	end
end

return ControllerFocus
