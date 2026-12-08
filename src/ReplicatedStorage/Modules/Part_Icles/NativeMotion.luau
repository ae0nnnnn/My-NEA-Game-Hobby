--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	NativeMotion  -  the path of one particle of a native ParticleEmitter, as the engine moves it.
	Every step the engine adds Acceleration to the particle's velocity and scales the whole
	velocity by 2 ^ (-Drag * dt). Drag is therefore a half-life (after 1 / Drag seconds half the
	speed is left), and it acts on Acceleration's share too: a falling particle approaches a
	terminal velocity. With k = ln(2) * Drag that is v' = a - k v, whose solution is
	  offset(t) = v0 * velocityShare + a * accelerationShare
	  velocityShare     = (1 - e^(-k t)) / k
	  accelerationShare = (t - velocityShare) / k
	and, for k = 0, velocityShare = t and accelerationShare = t^2 / 2.
	  NativeMotion.shares(drag, t) -> velocityShare, accelerationShare
	Plain numbers; the caller multiplies its own vectors. A negative Drag grows the speed.
	Not the plugin's own particles: theirs is the same half-life on the Speed graph alone,
	Acceleration undragged (Part/DragModel).
]]

local NativeMotion = {}

local LN2 = math.log(2)
local NO_DRAG = 1e-6

function NativeMotion.shares(drag, t)
	local k = LN2 * drag
	if math.abs(k * t) < NO_DRAG then
		return t, t * t / 2
	end
	local velocityShare = (1 - math.exp(-k * t)) / k
	return velocityShare, (t - velocityShare) / k
end

return NativeMotion
