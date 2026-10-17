--!nonstrict
-- Kit.luau (Bot 4) -- small widget kit. All interactive widgets are Selectable (controller focus) and >= Theme.minTouch.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Motion = require(script.Parent.Motion)

local Kit = {}
local C, S = Theme.colors, Theme.space

function Kit.new(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function Kit.corner(inst, r)
	return Kit.new("UICorner", { CornerRadius = UDim.new(0, r or Theme.radius) }, inst)
end
function Kit.stroke(inst, color, thickness)
	return Kit.new("UIStroke", { Color = color or C.stroke, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, inst)
end
function Kit.padding(inst, p)
	p = p or S.m
	return Kit.new("UIPadding", { PaddingTop = UDim.new(0, p), PaddingBottom = UDim.new(0, p), PaddingLeft = UDim.new(0, p), PaddingRight = UDim.new(0, p) }, inst)
end
function Kit.list(inst, dir, gap, align)
	return Kit.new("UIListLayout", {
		FillDirection = dir or Enum.FillDirection.Vertical, Padding = UDim.new(0, gap or S.s),
		SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
	}, inst)
end

function Kit.frame(parent, props)
	local p = { BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) }
	for k, v in pairs(props or {}) do
		p[k] = v
	end
	return Kit.new("Frame", p, parent)
end

function Kit.panel(parent, props)
	local f = Kit.frame(parent, props)
	Kit.corner(f)
	Kit.stroke(f)
	return f
end

function Kit.label(parent, text, sizeKey, props)
	local p = {
		BackgroundTransparency = 1, Text = text, TextColor3 = C.text, Font = Theme.font.bold,
		TextSize = Theme.textSize[sizeKey or "body"], TextWrapped = true, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in pairs(props or {}) do
		p[k] = v
	end
	return Kit.new("TextLabel", p, parent)
end

-- Focus ring used as SelectionImageObject so controller focus is clearly visible.
local function focusRing()
	local ring = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	Kit.corner(ring, Theme.radius + 2)
	Kit.stroke(ring, C.focus, 3)
	return ring
end

--[[ Kit.button(parent, {text, onClick, enabled=true, reason=nil, primary=false, size=UDim2, sub=nil})
	Disabled buttons stay visible with an honest reason line and still take focus so controller users can read why. ]]
function Kit.button(parent, opts)
	local enabled = opts.enabled ~= false
	local btn = Kit.new("TextButton", {
		Name = opts.name or "Button", AutoButtonColor = false, Text = "", BorderSizePixel = 0,
		Size = opts.size or UDim2.new(1, 0, 0, Theme.minTouch + 8), Selectable = true,
		SelectionImageObject = focusRing(),
	}, parent)
	Kit.corner(btn)
	local main = Kit.new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, opts.reason and 0.62 or 1), Font = Theme.font.bold,
		TextSize = opts.primary and Theme.textSize.heading or Theme.textSize.body, Text = opts.text or "", TextWrapped = true,
	}, btn)
	local sub = Kit.new("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromScale(0, 0.58), Size = UDim2.fromScale(1, 0.4), Font = Theme.font.regular,
		TextSize = Theme.textSize.small, Text = opts.reason or "", TextWrapped = true,
	}, btn)
	local state = { btn = btn, label = main, enabled = enabled }
	local function paint(hover)
		if state.enabled then
			btn.BackgroundColor3 = opts.primary and C.accent or (hover and C.stroke or C.panelAlt)
			main.TextColor3 = opts.primary and C.accentText or C.text
			sub.TextColor3 = C.textDim
		else
			btn.BackgroundColor3 = C.disabled
			main.TextColor3 = C.disabledText
			sub.TextColor3 = C.disabledText
		end
	end
	paint(false)
	btn.MouseEnter:Connect(function() paint(true) end)
	btn.MouseLeave:Connect(function() paint(false) end)
	btn.SelectionGained:Connect(function() paint(true) end)
	btn.SelectionLost:Connect(function() paint(false) end)
	btn.Activated:Connect(function()
		if state.enabled and opts.onClick then
			opts.onClick()
		end
	end)
	function state.setEnabled(v, reason)
		state.enabled = v
		sub.Text = reason or ""
		main.Size = UDim2.fromScale(1, (reason and reason ~= "") and 0.62 or 1)
		paint(false)
	end
	function state.setText(t) main.Text = t end
	return state
end

-- Shape + text team cue (never color-only).
function Kit.teamBadge(parent, teamId, withLabel, size)
	local t = Theme.teamOf(teamId)
	size = size or 18
	local holder = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, withLabel and (size + 8 + 56) or size, 0, size) }, parent)
	local shape = Kit.new("Frame", { BackgroundColor3 = t.color, BorderSizePixel = 0, Size = UDim2.fromOffset(size, size) }, holder)
	Kit.stroke(shape, C.text, 2)
	if t.shape == "circle" then
		Kit.corner(shape, size)
	elseif t.shape == "diamond" then
		shape.Rotation = 45
		shape.Size = UDim2.fromOffset(size * 0.78, size * 0.78)
		shape.Position = UDim2.fromOffset(size * 0.11, size * 0.11)
	end
	if withLabel then
		Kit.new("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.fromOffset(size + 8, 0), Size = UDim2.new(0, 56, 1, 0),
			Font = Theme.font.bold, TextSize = Theme.textSize.small, TextColor3 = C.text, Text = t.label, TextXAlignment = Enum.TextXAlignment.Left,
		}, holder)
	end
	return holder
end

function Kit.bar(parent, color, size)
	local back = Kit.new("Frame", { BackgroundColor3 = C.bg, BorderSizePixel = 0, Size = size or UDim2.new(1, 0, 0, 14) }, parent)
	Kit.corner(back, 7)
	Kit.stroke(back, C.stroke, 1)
	local fill = Kit.new("Frame", { BackgroundColor3 = color or C.good, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) }, back)
	Kit.corner(fill, 7)
	return back, fill
end

-- Toggle (switch) row: label + button. onChanged(bool)
function Kit.toggle(parent, text, value, onChanged, note)
	local row = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, Theme.minTouch), AutomaticSize = Enum.AutomaticSize.Y }, parent)
	local lbl = Kit.label(row, text, "body", { Size = UDim2.new(1, -120, 0, Theme.minTouch), AutomaticSize = Enum.AutomaticSize.None, TextYAlignment = Enum.TextYAlignment.Center })
	local b = Kit.button(row, { text = value and "ON" or "OFF", size = UDim2.new(0, 104, 0, Theme.minTouch), name = "Toggle" })
	b.btn.Position = UDim2.new(1, -104, 0, 0)
	local cur = value
	local function paint()
		b.setText(cur and "ON" or "OFF")
		b.btn.BackgroundColor3 = cur and C.good or C.panelAlt
		b.label.TextColor3 = cur and C.accentText or C.text
	end
	paint()
	b.btn.Activated:Connect(function()
		cur = not cur
		paint()
		onChanged(cur)
	end)
	if note then
		lbl.Text = text .. "\n" .. note
	end
	return { row = row, set = function(v) cur = v paint() end }
end

-- Slider: mouse/touch drag + gamepad left/right when focused. onChanged(value) on every change.
function Kit.slider(parent, text, min, max, value, onChanged, step)
	step = step or (max - min) / 20
	local row = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, Theme.minTouch + 20) }, parent)
	local head = Kit.label(row, "", "body", { Size = UDim2.new(1, 0, 0, 22), AutomaticSize = Enum.AutomaticSize.None })
	local track = Kit.new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = C.bg, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, Theme.minTouch), Selectable = true, SelectionImageObject = focusRing(),
	}, row)
	Kit.corner(track, 8)
	Kit.stroke(track, C.stroke, 1)
	local fill = Kit.new("Frame", { BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, track)
	Kit.corner(fill, 8)
	local cur = value
	local function paint()
		local a = (cur - min) / (max - min)
		fill.Size = UDim2.fromScale(math.clamp(a, 0, 1), 1)
		head.Text = ("%s: %.2f"):format(text, cur)
	end
	paint()
	local function setFromX(x)
		local a = math.clamp((x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
		cur = min + a * (max - min)
		paint()
		onChanged(cur)
	end
	local dragging = false
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFromX(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFromX(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	UserInputService.InputBegan:Connect(function(input)
		if GuiService.SelectedObject ~= track then
			return
		end
		local dir = (input.KeyCode == Enum.KeyCode.DPadLeft or input.KeyCode == Enum.KeyCode.Left) and -1
			or ((input.KeyCode == Enum.KeyCode.DPadRight or input.KeyCode == Enum.KeyCode.Right) and 1 or 0)
		if dir ~= 0 then
			cur = math.clamp(cur + dir * step, min, max)
			paint()
			onChanged(cur)
		end
	end)
	return { row = row, set = function(v) cur = v paint() end }
end

-- Toast stack. Kit.toast(root, text, kind) -- respects Reduced Motion (no slide).
function Kit.toast(layer, text, kind)
	local color = kind == "error" and C.danger or (kind == "good" and C.good or C.accent)
	local t = Kit.panel(layer, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.panelAlt })
	Kit.stroke(t, color, 2)
	Kit.padding(t, S.s)
	Kit.label(t, text, "small")
	task.delay(5, function()
		if t.Parent then
			t:Destroy()
		end
	end)
	return t
end

return Kit
