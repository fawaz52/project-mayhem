--!nonstrict
-- Hud.luau (Bot 4) -- match HUD. Consumes ONLY Adapter.Events/Adapter.Latest. No combat rules, no writes to combat state.
-- Battlefield centre (middle ~40% x 40%) stays empty: score/timer top-centre, health bottom-left, ammo/abilities bottom-right,
-- kill feed top-right, damage markers on a ring near the screen edge.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared.UI.Theme)
local Adapter = require(Shared.UI.ContractAdapter)
local UI = script.Parent.Parent
local Kit = require(UI.Kit)
local Motion = require(UI.Motion)
local Prefs = require(UI.Parent.Settings.Prefs)
local InputDevice = require(UI.InputDevice)

local Hud = {}
local C, S = Theme.colors, Theme.space

local function fmtTime(sec)
	sec = math.max(0, math.ceil(sec))
	return ("%d:%02d"):format(sec // 60, sec % 60)
end

function Hud.build(layer)
	local self = { endsAt = nil, state = "Lobby", respawnUntil = nil, abilities = {}, weaponId = nil, reloadUntil = nil }
	local conns = {}
	local function on(sig, fn) table.insert(conns, sig:Connect(fn)) end

	-- Top-centre: score + timer ------------------------------------------------------------
	local top = Kit.panel(layer, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, S.m), Size = UDim2.fromOffset(420, 64), BackgroundTransparency = 0.15 })
	local redHolder = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.38, 0, 1, 0), Position = UDim2.fromOffset(S.m, 0) }, top)
	Kit.list(redHolder, Enum.FillDirection.Horizontal, S.s)
	redHolder.UIListLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	Kit.teamBadge(redHolder, "Red", true, 20)
	local redScore = Kit.label(redHolder, "0", "hud", { Size = UDim2.fromOffset(60, 40), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Center })
	local blueHolder = Kit.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -S.m, 0, 0), Size = UDim2.new(0.38, 0, 1, 0) }, top)
	local bl = Kit.list(blueHolder, Enum.FillDirection.Horizontal, S.s)
	bl.HorizontalAlignment = Enum.HorizontalAlignment.Right
	bl.VerticalAlignment = Enum.VerticalAlignment.Center
	local blueScore = Kit.label(blueHolder, "0", "hud", { LayoutOrder = 1, Size = UDim2.fromOffset(60, 40), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Center })
	local bb = Kit.teamBadge(blueHolder, "Blue", true, 20)
	bb.LayoutOrder = 2
	local timer = Kit.label(top, "--:--", "hud", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 4), Size = UDim2.fromOffset(100, 36), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Center })
	local target = Kit.label(top, "", "small", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 38), Size = UDim2.fromOffset(160, 20), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = C.textDim, Font = Theme.font.regular })

	-- Banner (state / respawn / connection) upper third, outside the centre ---------------------
	local banner = Kit.panel(layer, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.18, 0), Size = UDim2.fromOffset(420, 44), BackgroundTransparency = 0.1, Visible = false })
	local bannerText = Kit.label(banner, "", "heading", { Size = UDim2.fromScale(1, 1), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center })

	-- Connection/loading/error strip (top-left) ------------------------------------------------
	local status = Kit.panel(layer, { Position = UDim2.fromOffset(S.m, S.m), Size = UDim2.fromOffset(340, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.panelAlt })
	Kit.padding(status, S.s)
	local statusText = Kit.label(status, "", "small")
	local function paintStatus()
		local st, missing = Adapter.getStatus()
		if st == "Ready" then
			status.Visible = false
		elseif st == "Connecting" then
			status.Visible = true
			statusText.Text = "Connecting to match…"
			statusText.TextColor3 = C.text
		else
			status.Visible = true
			statusText.Text = "Can't reach match data (missing: " .. table.concat(missing, ", ") .. "). The HUD will fill in when it appears."
			statusText.TextColor3 = C.warn
		end
	end
	paintStatus()
	on(Adapter.ConnectionChanged, paintStatus)

	-- Health (bottom-left): bar + number + label so it is not colour-only ----------------------
	local hp = Kit.panel(layer, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, S.l, 1, -S.l), Size = UDim2.fromOffset(260, 58), BackgroundTransparency = 0.15 })
	Kit.padding(hp, S.s)
	local hpText = Kit.label(hp, "HP 100 / 100", "body", { Size = UDim2.new(1, 0, 0, 22), AutomaticSize = Enum.AutomaticSize.None })
	local hpBack, hpFill = Kit.bar(hp, C.good, UDim2.new(1, 0, 0, 14))
	hpBack.Position = UDim2.fromOffset(0, 26)
	on(Adapter.Events.Health, function(h)
		local a = h.current / h.max
		hpText.Text = ("HP %d / %d%s"):format(math.ceil(h.current), h.max, a <= 0.3 and "  LOW" or "")
		hpFill.BackgroundColor3 = a <= 0.3 and C.danger or (a <= 0.6 and C.warn or C.good)
		Motion.tween(hpFill, 0.15, { Size = UDim2.fromScale(a, 1) })
	end)

	-- Ammo (bottom-right) -------------------------------------------------------------------
	local ammo = Kit.panel(layer, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -S.l, 1, -S.l), Size = UDim2.fromOffset(190, 72), BackgroundTransparency = 0.15 })
	Kit.padding(ammo, S.s)
	local ammoNum = Kit.label(ammo, "-- / --", "hudBig", { Size = UDim2.new(1, 0, 0, 40), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Right })
	local ammoSub = Kit.label(ammo, "", "small", { Position = UDim2.fromOffset(0, 44), Size = UDim2.new(1, 0, 0, 18), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = C.textDim })
	local ammoState = { mag = nil, reserve = nil, reloading = false, weapon = nil }
	local function paintAmmo()
		local w = Adapter.Catalog.Weapons[ammoState.weapon or ""]
		if not ammoState.mag then
			ammoNum.Text = "-- / --"
			ammoSub.Text = ""
			return
		end
		if w and w.slot == "melee" then
			ammoNum.Text = "MELEE"
			ammoSub.Text = w.name
			return
		end
		ammoNum.Text = ("%d / %d"):format(ammoState.mag, ammoState.reserve or 0)
		ammoNum.TextColor3 = (ammoState.mag == 0 and not ammoState.reloading) and C.danger or C.text
		if ammoState.reloading then
			ammoSub.Text = "RELOADING…"
		elseif ammoState.mag == 0 then
			ammoSub.Text = ("EMPTY - Reload (%s)"):format(InputDevice.hint("Reload") or "tap R")
		else
			ammoSub.Text = w and w.name or ""
		end
	end
	on(Adapter.Events.WeaponEquipped, function(e) ammoState.weapon = e.weaponId ammoState.reloading = false paintAmmo() end)
	on(Adapter.Events.Ammo, function(a)
		if a.weaponId == ammoState.weapon or ammoState.weapon == nil then
			ammoState.weapon, ammoState.mag, ammoState.reserve = a.weaponId, a.mag, a.reserve
			paintAmmo()
		end
	end)
	on(Adapter.Events.DryFire, function() -- local BindableEvent DryFire(weaponId), confirmed; static cue; no animation needed
		ammoSub.Text = ("EMPTY - Reload (%s)"):format(InputDevice.hint("Reload") or "tap RELOAD")
		ammoSub.TextColor3 = C.danger
		task.delay(1, function() ammoSub.TextColor3 = C.textDim paintAmmo() end)
	end)
	on(Adapter.Events.ReloadStarted, function(e) ammoState.reloading = true paintAmmo() end)
	on(Adapter.Events.ReloadEnded, function(e) ammoState.reloading = false paintAmmo() end)

	-- Ability cooldowns (above ammo). Contract v1.2.0: CooldownSync/AbilitySync are DEFERRED to milestone 1b, so the three
	-- slots are shown DISABLED with an honest label until a real AbilityCooldown event arrives for that slot.
	local abilityRow = Kit.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -S.l, 1, -(S.l + 82)), Size = UDim2.fromOffset(300, 64) }, layer)
	local al = Kit.list(abilityRow, Enum.FillDirection.Horizontal, S.s)
	al.HorizontalAlignment = Enum.HorizontalAlignment.Right
	local byAction = {}
	for i, action in ipairs({ "Ability1", "Ability2", "Ability3" }) do
		local f = Kit.panel(abilityRow, { Size = UDim2.fromOffset(88, 60), BackgroundTransparency = 0.1, LayoutOrder = i })
		local cover = Kit.new("Frame", { BackgroundColor3 = C.bg, BackgroundTransparency = 0.35, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(0, 0) }, f)
		Kit.corner(cover)
		local name = Kit.label(f, "Ability", "small", { Position = UDim2.fromOffset(4, 2), Size = UDim2.new(1, -8, 0, 32), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Center, TextSize = 12, TextColor3 = C.disabledText })
		local keyLbl = Kit.label(f, "Soon (1b)", "small", { Position = UDim2.fromOffset(4, 36), Size = UDim2.new(1, -8, 0, 20), AutomaticSize = Enum.AutomaticSize.None, TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = C.disabledText })
		byAction[action] = { frame = f, cover = cover, name = name, key = keyLbl, action = action, live = false, readyAt = 0, duration = 0 }
	end
	on(Adapter.Events.AbilityCooldown, function(e)
		local def = Adapter.Catalog.Abilities[e.abilityId]
		local s = def and byAction[def.action]
		if s then
			s.live, s.def, s.readyAt, s.duration = true, def, e.readyAt, e.duration
			s.name.Text, s.name.TextColor3 = def.name, C.text
		end
	end)

	-- Kill feed (top-right, below toasts) -------------------------------------------------------
	local feed = Kit.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -S.l, 0, 150), Size = UDim2.fromOffset(340, 160) }, layer)
	local fl = Kit.list(feed, Enum.FillDirection.Vertical, 4)
	fl.HorizontalAlignment = Enum.HorizontalAlignment.Right
	on(Adapter.Events.Feed, function(e)
		if not Prefs.settings.showKillFeed then return end
		local row = Kit.panel(feed, { Size = UDim2.new(0, 0, 0, 28), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 0.2 })
		Kit.list(row, Enum.FillDirection.Horizontal, 6).VerticalAlignment = Enum.VerticalAlignment.Center
		Kit.padding(row, 4)
		if e.suicide then
			-- no killer is shown or credited
			if e.victimTeam then Kit.teamBadge(row, e.victimTeam, false, 14) end
			Kit.label(row, (e.victimName .. " was eliminated (suicide / environment)"), "small", { Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, TextWrapped = false })
		else
			if e.killerTeam then Kit.teamBadge(row, e.killerTeam, false, 14) end
			Kit.label(row, ((e.killerName or "—") .. "  ▸  " .. e.victimName), "small", { Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, TextWrapped = false })
			if e.victimTeam then Kit.teamBadge(row, e.victimTeam, false, 14) end
		end
		if not e.scored and not e.suicide then Kit.label(row, "(no score)", "small", { Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, TextColor3 = C.textDim, TextWrapped = false }) end
		task.delay(5, function() if row.Parent then row:Destroy() end end)
		local kids = {}
		for _, c in ipairs(feed:GetChildren()) do if c:IsA("Frame") then table.insert(kids, c) end end
		while #kids > 5 do table.remove(kids, 1):Destroy() end
	end)

	-- Damage direction ring markers. Reduced Effects: static marker, no fade; never a full-screen flash. -----
	local ring = Kit.new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, layer)
	on(Adapter.Events.DamageTaken, function(e)
		local cam = Workspace.CurrentCamera
		if not (cam and e.direction) then return end
		local look = cam.CFrame.LookVector
		local fwd = Vector3.new(look.X, 0, look.Z)
		local dir = Vector3.new(e.direction.X, 0, e.direction.Z)
		if fwd.Magnitude < 0.01 or dir.Magnitude < 0.01 then return end
		local angle = math.atan2(fwd:Cross(dir).Y, fwd:Dot(dir)) -- 0 = ahead, +ve = to the left
		local x = 0.5 - math.sin(angle) * 0.36
		local y = 0.5 - math.cos(angle) * 0.36
		local mark = Kit.new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(x, y), Size = UDim2.fromOffset(10, 56), Rotation = -math.deg(angle), BackgroundColor3 = C.danger, BorderSizePixel = 0 }, ring)
		Kit.stroke(mark, C.text, 2)
		local life = 1.2
		Motion.effect(function() Motion.tween(mark, life, { BackgroundTransparency = 1 }) end)
		task.delay(life, function() if mark.Parent then mark:Destroy() end end)
	end)

	-- Match state / timer / respawn -------------------------------------------------------------
	local function setBanner(text)
		banner.Visible = text ~= nil and text ~= ""
		bannerText.Text = text or ""
	end
	on(Adapter.Events.MatchState, function(m)
		self.state, self.endsAt = m.state, m.endsAt
		if m.red then redScore.Text = tostring(m.red) end
		if m.blue then blueScore.Text = tostring(m.blue) end
		target.Text = ("First to %d  ·  tie = Draw"):format(m.target)
	end)
	on(Adapter.Events.Score, function(s)
		redScore.Text, blueScore.Text = tostring(s.red), tostring(s.blue)
		target.Text = ("First to %d"):format(s.target)
	end)
	on(Adapter.Events.Team, function(t) self.spectating = t.team == "Spectator" end)
	on(Adapter.Events.Respawn, function(r)
		self.respawnUntil = Adapter.serverNow() + r.seconds
	end)
	local acc = 0
	table.insert(conns, RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.1 then return end
		acc = 0
		local now = Adapter.serverNow()
		-- timer
		if self.endsAt and (self.state == "Active" or self.state == "Countdown") then
			timer.Text = fmtTime(self.endsAt - now)
		else
			timer.Text = "--:--"
		end
		-- banner priority: respawn > countdown
		if self.respawnUntil and self.respawnUntil > now and self.state ~= "Results" then
			setBanner(("Respawning in %d"):format(math.ceil(self.respawnUntil - now)))
		elseif self.spectating then
			setBanner("Match is full (12 players) — spectating")
		elseif self.state == "Countdown" and self.endsAt then
			setBanner(("Match starts in %d"):format(math.max(0, math.ceil(self.endsAt - now))))
		else
			setBanner(nil)
		end
		-- ability slots: disabled/"Soon" until live events exist (never shows a fake cooldown)
		for _, sl in pairs(byAction) do
			if sl.live then
				local left = math.max(0, sl.readyAt - now)
				local ready = left <= 0
				sl.cover.Size = UDim2.fromScale(1, (not ready and sl.duration > 0) and math.clamp(left / sl.duration, 0, 1) or 0)
				sl.key.Text = ready and ("READY " .. (InputDevice.hint(sl.action) or "")) or ("%.1fs"):format(left)
				sl.key.TextColor3 = ready and C.good or C.warn
			end
		end
	end))

	function self.setVisible(v) layer.Visible = v end
	function self.destroy() for _, c in ipairs(conns) do c:Disconnect() end end
	-- late-built screen: replay latest known values
	for _, name in ipairs({ "MatchState", "Score", "Health", "Ammo", "WeaponEquipped" }) do
		local p = Adapter.Latest[name]
		if p then Adapter.Events[name]:Fire(p) end
	end
	return self
end

return Hud
