--!nonstrict
-- LayoutRules.luau (Bot 4; pure, unit-tested). Touch-button placement rules.
-- "Clear-centre check": no touch button may overlap the central battlefield zone (default x 0.30..0.70, y 0.25..0.75 of the
-- safe area) and every button must stay fully on screen. Positions are button CENTRES as fractions of the safe area.
local LayoutRules = {}

LayoutRules.CENTER = { x0 = 0.30, x1 = 0.70, y0 = 0.25, y1 = 0.75 }

-- px size of the viewport (W,H), `sizePx` = button diameter in px (already scaled). Returns rect in px.
local function rect(x, y, sizePx, W, H)
	local h = sizePx / 2
	return x * W - h, y * H - h, x * W + h, y * H + h
end

function LayoutRules.overlapsCenter(x, y, sizePx, W, H, center)
	center = center or LayoutRules.CENTER
	local l, t, r, b = rect(x, y, sizePx, W, H)
	local e = 1e-6
	return l < center.x1 * W - e and r > center.x0 * W + e and t < center.y1 * H - e and b > center.y0 * H + e
end

-- Returns nx, ny, moved. Clamps on-screen first, then, if overlapping the centre, pushes out along the axis/direction
-- needing the smallest move.
function LayoutRules.clamp(x, y, sizePx, W, H, center)
	center = center or LayoutRules.CENTER
	local h = sizePx / 2
	local minX, maxX = h / W, 1 - h / W
	local minY, maxY = h / H, 1 - h / H
	local nx, ny = math.clamp(x, minX, maxX), math.clamp(y, minY, maxY)
	local moved = nx ~= x or ny ~= y
	if LayoutRules.overlapsCenter(nx, ny, sizePx, W, H, center) then
		local cands = {
			{ nx = center.x0 - h / W, ny = ny },
			{ nx = center.x1 + h / W, ny = ny },
			{ nx = nx, ny = center.y0 - h / H },
			{ nx = nx, ny = center.y1 + h / H },
		}
		local best, bestD
		for _, c in ipairs(cands) do
			if c.nx >= minX and c.nx <= maxX and c.ny >= minY and c.ny <= maxY then
				local d = (c.nx - nx) ^ 2 * W * W + (c.ny - ny) ^ 2 * H * H
				if not bestD or d < bestD then
					best, bestD = c, d
				end
			end
		end
		if best then
			nx, ny, moved = best.nx, best.ny, true
		end
	end
	return nx, ny, moved
end

-- Validates a whole layout (list of {id,x,y,size}); returns array of ids that violate the rules.
function LayoutRules.violations(buttons, W, H, scale, center)
	local bad = {}
	for _, b in ipairs(buttons) do
		local s = b.size * (scale or 1)
		local nx, ny, moved = LayoutRules.clamp(b.x, b.y, s, W, H, center)
		if moved then
			table.insert(bad, b.id)
		end
	end
	return bad
end

return LayoutRules
