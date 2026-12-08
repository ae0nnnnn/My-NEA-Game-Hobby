--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Container/Clock  -  where on its graphs a Container holds one driven emitter, and how long a
	play lasts. Plain numbers only.
	  Clock.position(mode, elapsed, containerLife, timing) -> 0..1
	      elapsed        seconds since the play started
	      containerLife  the Container's Lifetime for this play
	      timing         { delay, duration, life }: the emitter's EmitDelay, its EmitDuration
	                     (0 for a burst) and its Lifetime.Max
	  Clock.playLength(containerLife, timings, slowestTimescale) -> seconds
	      until the Container's Lifetime is over and every emitter's last particle can have died
	  Clock.maxDuration(raw) -> seconds   an EmitDuration attribute: a number or a "min,max" text
	Modes are the strings of TypeDataContainer.MODES:
	  Absolute           one clock for every emitter: elapsed / containerLife
	  Relative           each emitter starts after its own delay, containerLife long
	  Relative Lifetime  starts after its delay, its own life long
	  Relative Span      starts after its delay, its duration + life long
	Before its start an emitter sits at 0; after its end it holds 1.
]]

local Clock = {}

local SLOWEST_COUNTED_TIMESCALE = 0.1
local MAX_PLAY_SECONDS = 120

function Clock.position(mode, elapsed, containerLife, timing)
	local start = 0
	local length = containerLife
	if mode == "Relative" then
		start = timing.delay
	elseif mode == "Relative Lifetime" then
		start = timing.delay
		length = timing.life
	elseif mode == "Relative Span" then
		start = timing.delay
		length = timing.duration + timing.life
	end
	if elapsed <= start then
		return 0
	end
	if length <= 0 then
		return 1
	end
	return math.min((elapsed - start) / length, 1)
end

function Clock.playLength(containerLife, timings, slowestTimescale)
	local timescale = math.max(slowestTimescale or 1, SLOWEST_COUNTED_TIMESCALE)
	local length = containerLife
	for _, timing in ipairs(timings) do
		local lastParticleGone = timing.delay + timing.duration + timing.life / timescale
		if lastParticleGone > length then
			length = lastParticleGone
		end
	end
	return math.min(length, MAX_PLAY_SECONDS)
end

function Clock.maxDuration(raw)
	if type(raw) == "number" then
		return math.max(raw, 0)
	end
	if type(raw) ~= "string" then
		return 0
	end
	local longest = 0
	for text in string.gmatch(raw, "[^,]+") do
		local seconds = tonumber((string.gsub(text, "%s", "")))
		if seconds and seconds > longest then
			longest = seconds
		end
	end
	return longest
end

return Clock
