--!nonstrict
-- TouchButtons.luau (Bot 4) -- on-screen buttons. DRAWS ONLY; every press calls Adapter.triggerAction(name, state), i.e.
-- Bot 2's Client/Combat/InputActions.Trigger. No combat rules, no cooldown/ammo logic, no state writes here.
-- Semantics (contract §4 + InputActions header): hold = Begin on touch / End on release (Fire, Aim, Sprint);
-- press = Begin only (Reload, SwapWeapon, Melee, Jump, abilities, ShoulderSwap); toggle (Crouch, mobile) = Begin when
-- switching on / End when switching off (CONFIRMED by Bot 2: Crouch is toggle on touch, hold on keyboard/controller;
-- crouching while sprinting starts the slide). Sprint/Crouch/Jump/ShoulderSwap handlers are pending (milestone 2):
-- those buttons are shown disabled with an honest label and send nothing (Adapter.ActionHandlers).
-- Layout: TouchButtons.LAYOUT defaults; saved overrides Prefs.settings.touchLayout[id] = {x, y, scale} (centre, 0..1 of the
-- safe area). EVERY layout (default or saved) is passed through LayoutRules.clamp => no button can cover the centre.
-- Edit mode (Settings -> "Edit touch layout"): drag any button (incl. Fire), size +/-, Save / Reset / Cancel.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Adapter = require(Shared.UI.ContractAdapter)
local LayoutRules = require(Shared.UI.LayoutRules)
local UI = script.Parent.Parent
local Kit = require(UI.Kit)
local Root = require(UI.Root)
local InputDevice = require(UI.InputDevice)
local Prefs = require(UI.Parent.Settings.Prefs)

local TouchButtons = {}
local C = Theme.colors

-- x,y = centre as fraction of the safe area; size in px at the 1080p reference (before UIScale).
-- Keep in sync with tests/LayoutRules_spec.luau (default layout must pass the clear-centre check).
TouchButtons.LAYOUT = {
	{ id = "Fire", action = "Fire", text = "FIRE", x = 0.88, y = 0.66, size = 104 },
	{ id = "Aim", action = "Aim", text = "AIM", x = 0.77, y = 0.78, size = 76 },
	{ id = "Jump", action = "Jump", text = "JUMP", x = 0.93, y = 0.86, size = 76 },
	{ id = "Reload", action = "Reload", text = "RELOAD", x = 0.80, y = 0.55, size = 64 },
	{ id = "SwapWeapon", action = "SwapWeapon", text = "SWAP", x = 0.76, y = 0.66, size = 60 },
	{ id = "Melee", action = "Melee", text = "MELEE", x = 0.96, y = 0.45, size = 60 },
	{ id = "Sprint", action = "Sprint", text = "SPRINT", x = 0.24, y = 0.78, size = 64 },
	{ id = "Crouch", action = "Crouch", text = "CROUCH", x = 0.16, y = 0.86, size = 60 },
	{ id = "Ability1", action = "Ability1", text = "Q", x = 0.62, y = 0.88, size = 56, ability = true },
	{ id = "Ability2", action = "Ability2", text = "E", x = 0.69, y = 0.88, size = 56, ability = true },
	{ id = "Ability3", action = "Ability3", text = "X", x = 0.76, y = 0.88, size = 56, ability = true },
	{ id = "ShoulderSwap", action = "ShoulderSwap", text = "⇄", x = 0.50, y = 0.10, size = 48 },
}

function TouchButtons.build(layer)
	local self = { buttons = {}, wanted = false, editing = false, draft = nil, selected = nil }
	local active = {}
	local defs = {}
	for _, d in ipairs(TouchButtons.LAYOUT) do defs[d.id] = d end

	local function send(action, state)
		Adapter.triggerAction(action, state) -- returns false (inert) if Bot 2's module isn't loaded; HUD unaffected
	end

	local function viewport()
		local a = layer.AbsoluteSize
		if a.X < 10 or a.Y < 10 then return 1920, 1080 end
		return a.X, a.Y
	end
	local function uiScale() return Root.uiScale and Root.uiScale.Scale or 1 end

	-- Effective placement for a button = (draft while editing | saved | default), then clamped by the clear-centre rule.
	local function place(def)
		local src = self.draft or Prefs.settings.touchLayout or {}
		local o = src[def.id]
		local scale = math.clamp((o and o.scale) or 1, 0.6, 1.6)
		local size = math.max(Theme.minTouch, def.size * scale)
		local W, H = viewport()
		local px = size * uiScale()
		local x, y, moved = LayoutRules.clamp((o and o.x) or def.x, (o and o.y) or def.y, px, W, H)
		return x, y, size, scale, moved
	end

	local function layout()
		for _, def in ipairs(TouchButtons.LAYOUT) do
			local x, y, size = place(def)
			local b = self.buttons[def.id]
			b.Size = UDim2.fromOffset(size, size)
			b.Position = UDim2.fromScale(x, y)
		end
	end

	-- Centre keep-clear outline shown only while editing ------------------------------------------------
	local zone = Kit.new("Frame", {
		BackgroundColor3 = C.danger, BackgroundTransparency = 0.88, BorderSizePixel = 0, Visible = false, ZIndex = 0,
		AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromScale(LayoutRules.CENTER.x0, LayoutRules.CENTER.y0),
		Size = UDim2.fromScale(LayoutRules.CENTER.x1 - LayoutRules.CENTER.x0, LayoutRules.CENTER.y1 - LayoutRules.CENTER.y0),
	}, layer)
	Kit.stroke(zone, C.danger, 2)
	Kit.label(zone, "Keep clear: battlefield view", "small", { Size = UDim2.fromScale(1, 1), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center, TextColor3 = C.text })

	for _, def in ipairs(TouchButtons.LAYOUT) do
		local b = Kit.new("TextButton", {
			Name = "Touch_" .. def.id, AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Text = def.text, Font = Theme.font.bold,
			TextSize = def.size >= 80 and Theme.textSize.heading or Theme.textSize.small, TextColor3 = C.text,
			BackgroundColor3 = C.panel, BackgroundTransparency = 0.25, BorderSizePixel = 0, Selectable = false, ZIndex = 2,
		}, layer)
		Kit.corner(b, 999)
		Kit.stroke(b, C.text, 2)
		self.buttons[def.id] = b
		local kind = Adapter.ActionKind[def.action]
		local pressing, dragInput = false, nil

		b.InputBegan:Connect(function(input)
			local t = input.UserInputType
			if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseButton1 then return end
			if self.editing then
				dragInput = input
				self.selected = def.id
				self.refreshEditor()
				return
			end
			if pressing then return end
			if Adapter.ActionHandlers[def.action] == false then
				Root.toast(def.text .. ": " .. Adapter.ActionPendingReason, "info")
				return
			end
			pressing = true
			b.BackgroundTransparency = 0
			if kind == "hold" then
				send(def.action, Enum.UserInputState.Begin)
			elseif kind == "press" then
				send(def.action, Enum.UserInputState.Begin)
			elseif kind == "toggle" then
				active[def.id] = not active[def.id]
				send(def.action, active[def.id] and Enum.UserInputState.Begin or Enum.UserInputState.End)
				b.BackgroundColor3 = active[def.id] and C.accent or C.panel
				b.TextColor3 = active[def.id] and C.accentText or C.text
			end
		end)
		b.InputEnded:Connect(function(input)
			if input == dragInput then
				dragInput = nil
				-- drop: clamp (already applied while dragging) and tell the player if we nudged it
				local _, _, _, _, moved = place(def)
				if moved then Root.toast("Moved: buttons can't cover the centre of the screen.", "info") end
				return
			end
			if not pressing then return end
			pressing = false
			b.BackgroundTransparency = 0.25
			if kind == "hold" then send(def.action, Enum.UserInputState.End) end
		end)
		UserInputService.InputChanged:Connect(function(input)
			if self.editing and dragInput and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
				local abs, sz = layer.AbsolutePosition, layer.AbsoluteSize
				local o = self.draft[def.id] or { x = def.x, y = def.y, scale = 1 }
				o.x = math.clamp((input.Position.X - abs.X) / sz.X, 0, 1)
				o.y = math.clamp((input.Position.Y - abs.Y) / sz.Y, 0, 1)
				self.draft[def.id] = o
				-- live clamp so the button visibly stops at the keep-clear zone
				local nx, ny = place(def)
				o.x, o.y = nx, ny
				layout()
			end
		end)
	end

	-- Buttons whose handler isn't shipped yet: dimmed + honest sub-label, inert (see Adapter.ActionHandlers)
	local function paintPending()
		for _, def in ipairs(TouchButtons.LAYOUT) do
			if Adapter.ActionHandlers[def.action] == false then
				local b = self.buttons[def.id]
				b.BackgroundTransparency = 0.6
				b.TextTransparency = 0.5
				b.Text = def.text .. "\nSOON"
				b.TextSize = Theme.minText
			end
		end
	end
	paintPending()

	-- Aim button mirrors the hold state coming back from Bot 2 (e.g. controller aim) for clarity only.
	Adapter.Events.AimChanged:Connect(function(e)
		local b = self.buttons.Aim
		b.BackgroundColor3 = e.aiming and C.accent or C.panel
		b.TextColor3 = e.aiming and C.accentText or C.text
	end)

	-- Ability buttons: shown but DISABLED (dimmed) until abilities exist (contract v1.2.0: CooldownSync deferred to 1b)
	local function paintAbilities()
		local hero = Adapter.Catalog.Heroes[Prefs.profile.loadout.hero or ""]
		local live = hero and #hero.abilities > 0 and Adapter.Features.Abilities.enabled
		for _, def in ipairs(TouchButtons.LAYOUT) do
			if def.ability then
				local b = self.buttons[def.id]
				b.Visible = true
				b.BackgroundTransparency = live and 0.25 or 0.6
				b.TextTransparency = live and 0 or 0.5
				b.Active = live and true or false
			end
		end
	end
	paintAbilities()
	Prefs.ProfileChanged:Connect(paintAbilities)

	layout()
	Prefs.Changed:Connect(layout)
	layer:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)

	-- Editor ----------------------------------------------------------------------------------------
	local editor = Kit.panel(layer, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), Size = UDim2.fromOffset(520, 120), ZIndex = 10, Visible = false })
	Kit.padding(editor, 8)
	local info = Kit.label(editor, "", "small", { Size = UDim2.new(1, 0, 0, 36), AutomaticSize = Enum.AutomaticSize.None, ZIndex = 11 })
	local row = Kit.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 56), ZIndex = 11 }, editor)
	Kit.list(row, Enum.FillDirection.Horizontal, 8)
	local function rowBtn(text, fn)
		local b = Kit.button(row, { text = text, size = UDim2.fromOffset(92, 52), onClick = fn })
		b.btn.ZIndex = 12
		return b
	end
	local function setScale(delta)
		local id = self.selected
		if not id then return end
		local o = self.draft[id] or { x = defs[id].x, y = defs[id].y, scale = 1 }
		o.scale = math.clamp(math.floor(((o.scale or 1) + delta) * 10 + 0.5) / 10, 0.6, 1.6)
		self.draft[id] = o
		layout()
		self.refreshEditor()
	end
	function self.refreshEditor()
		local id = self.selected
		info.Text = id and ("Selected: %s  (size x%.1f). Drag to move."):format(id, (self.draft[id] and self.draft[id].scale) or 1) or "Drag any button to move it. Tap one to select, then use Size +/-."
	end
	rowBtn("Size −", function() setScale(-0.1) end)
	rowBtn("Size +", function() setScale(0.1) end)
	rowBtn("Reset", function() self.draft = {} layout() self.refreshEditor() end)
	rowBtn("Cancel", function() self.endEdit(false) end)
	rowBtn("Save", function() self.endEdit(true) end)

	function self.beginEdit(onDone)
		local base = {}
		for id, e in pairs(Prefs.settings.touchLayout or {}) do base[id] = { x = e.x, y = e.y, scale = e.scale } end
		self.draft, self.editing, self.selected, self.onDone = base, true, nil, onDone
		layer.Visible = true
		zone.Visible, editor.Visible = true, true
		for _, b in pairs(self.buttons) do b.BackgroundTransparency = 0.25 end
		layout()
		self.refreshEditor()
	end
	function self.endEdit(save)
		if save then
			local out = {}
			for id, e in pairs(self.draft) do
				local x, y, _, scale = place(defs[id])
				out[id] = { x = x, y = y, scale = scale }
			end
			Prefs.set({ touchLayout = out }) -- clamped again server-side (range) once CR-1 is approved
			if not Prefs.persisted() then Root.toast("Layout applied for this session only (saving isn't connected).", "info") end
		end
		self.draft, self.editing = nil, false
		zone.Visible, editor.Visible = false, false
		layer.Visible = self.wanted and InputDevice.isTouch()
		layout()
		if self.onDone then self.onDone() end
	end

	function self.setActive(v) -- called by UIMain: visible only on touch devices during a match
		self.wanted = v
		if not self.editing then layer.Visible = v and InputDevice.isTouch() end
	end
	InputDevice.Changed:Connect(function() if not self.editing then layer.Visible = self.wanted and InputDevice.isTouch() end end)
	return self
end

return TouchButtons
