--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Momentum: the velocity a mesh part-icle's own motion gives its copy at this moment, for the moment
	the copy is handed to the Reactor code (Reactor/HandOver).

	A play moves its copy in keyframe steps and keeps no velocity (its motion is Speed along a direction,
	Acceleration, Drag, Displacement graphs, a Timescale), so the velocity is measured with the play's own
	update. One step tells how fast the play's time runs against real time. The play is then set exactly
	on its keyframe and stepped exactly one keyframe on: the way its copy goes over the real time that
	keyframe stands for is its velocity. The copy is put back where it stood.

	Momentum.of(particle, pData, now) -> Vector3, studs per second of real time
	  particle: the engine, whose UpdatePart is called. Zero for a play whose time stands still, is at
	  the end of its life, or was stopped by a collision.
	Mutates: the play (stepped on, its clock set on a keyframe) and its copy's look (up to two steps of
	its graphs); the copy's CFrame is as it was afterwards. Only for a play whose own motion ends here.
	Cross-file: reads and writes what UpdatePart keeps (Update.luau): _effectiveElapsed, AccumulatedDT,
	CurrentStep and _lastEffectiveDt. A step that starts and ends on a keyframe is the one stretch
	both of UpdatePart's ways of moving agree on (closed forms move by keyframes, loops by gathered
	time). _postUpdateCF (Engine.luau) is the last keyframe's pose without the later overlays (Orientation, Z-Offset).
]]

local Momentum = {}

local ZERO = Vector3.new(0, 0, 0)
local TINY = 1e-6
local PAST = 1e-6

function Momentum.of(particle, pData, now)
	local visual = pData.VisualPart
	local shown = visual.CFrame
	local keyframeSeconds = pData.LifeTime / math.max(pData.TotalKeyFrames, 1)
	local velocity = ZERO

	local step = pData.CurrentStep
	particle:UpdatePart(pData, keyframeSeconds, now)
	local timescale = (pData._lastEffectiveDt or 0) / keyframeSeconds
	if math.abs(timescale) > TINY then
		local from = visual.CFrame.Position
		if pData.CurrentStep == step then
			from = (pData._postUpdateCF or shown).Position
		end
		local direction = math.sign(timescale)
		step = pData.CurrentStep
		pData._effectiveElapsed = step * keyframeSeconds
		pData.AccumulatedDT = 0
		local wanted = direction * keyframeSeconds * (1 + direction * PAST)
		particle:UpdatePart(pData, wanted / timescale, now)
		local took = pData._lastEffectiveDt or 0
		if pData.CurrentStep ~= step and math.abs(took) > TINY then
			velocity = (visual.CFrame.Position - from) * (timescale / took)
		end
	end
	visual.CFrame = shown
	return velocity
end

return Momentum
