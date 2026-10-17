--!nonstrict
-- Motion.luau (Bot 4) -- single choke point for animation & flashy effects.
-- Reduced Motion: no tweens/slides/pulses (state changes are instant). Reduced Effects: no screen flashes,
-- vignettes, shake, particles or looping glows; static equivalents are used.
local TweenService = game:GetService("TweenService")
local Motion = { reducedMotion = false, reducedEffects = false }

function Motion.configure(settings)
	Motion.reducedMotion = settings.reducedMotion == true
	Motion.reducedEffects = settings.reducedEffects == true
end

-- Returns the tween (or nil when motion is reduced and props were applied instantly).
function Motion.tween(inst, duration, props, style, dir)
	if Motion.reducedMotion or duration <= 0 then
		for k, v in pairs(props) do
			inst[k] = v
		end
		return nil
	end
	local t = TweenService:Create(inst, TweenInfo.new(duration, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

-- Runs `fn` only if full effects are allowed; else runs optional `fallback` (a static cue).
function Motion.effect(fn, fallback)
	if Motion.reducedEffects then
		if fallback then
			fallback()
		end
		return false
	end
	fn()
	return true
end

return Motion
