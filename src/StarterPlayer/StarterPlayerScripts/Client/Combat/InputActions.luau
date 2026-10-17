--!nonstrict
-- UNTESTED. ModuleScript: StarterPlayerScripts/Client/Combat/InputActions
-- Lets Bot 4's touch buttons drive the same handlers as keyboard/gamepad: InputActions.Trigger(actionName, UserInputState).
-- Semantics (contract §4): Fire/Aim = hold (Begin..End); Reload/SwapWeapon/Melee = press (Begin only).
local InputActions = {}
local handlers: { [string]: (string, Enum.UserInputState, InputObject?) -> any } = {}

function InputActions.Register(name: string, fn)
	handlers[name] = fn
end

-- Unknown/unbuilt names (Sprint, Crouch, Jump, ShoulderSwap, ...) are ignored safely: no error, returns false.
-- Returns true when a handler ran. Handler errors are caught and warned, never propagated to the UI.
function InputActions.Trigger(name: any, state: any): boolean
	if type(name) ~= "string" then return false end
	local fn = handlers[name]
	if not fn then return false end
	local ok, err = pcall(fn, name, state, nil)
	if not ok then warn("[InputActions] handler '" .. name .. "' failed: " .. tostring(err)) end
	return ok
end

return InputActions
