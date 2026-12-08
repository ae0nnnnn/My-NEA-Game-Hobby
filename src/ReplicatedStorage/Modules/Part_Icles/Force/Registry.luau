--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Registry  -  the Forces alive right now. Force/init lists a record when a Force is emitted,
	refreshes it every frame and takes it out when the play ends; the Reactor side reads the list
	and is told when a record arrives.

	A record, all of it written by Force/init:
	  field         a Fields table; field.origin follows the Force every frame
	  actsAs        "Impulse" or "Continuous"
	  strength      this frame's value of the Strength graph
	  falloff       how much of the strength is lost by the edge, 0 to 1 (Fields.kept)
	  travelSpeed, front     studs per second the front moves, from Travel Time; front is how
	                far it has travelled (math.huge for an instant push)
	  age, length   seconds since the emit, and the play's whole length
	  moving        true in a frame in which the Force has moved: a Reactor's play waits for a
	                Force that is on its way (Reactor/Follow), not for one that stands still
	  variation, turbulence, sizeResponse, group
	  seed          one number per play, for what a piece draws at random from this Force
	  time          what the Force's time runs by, or nil: the record of the Container that
	                carries it (Container/Drive: its `timescale` now, and `play`). Force/init
	                runs its clock by it, and so does every Reactor play of which the Force
	                moves a piece (Reactor/Play keeps it), while the Container's play lasts.
	  after, afterDelay   what a ground does after this Force's crack ("Stay", "Fade" or
	                "Return", and the seconds it waits), in place of its Reactor's After and
	                Delay; nil leaves both to the Reactor (Reactor/Wounds)
	  pieces        the pieces of the crack this Force makes in a ground, in place of its
	                Reactor's Pieces; nil leaves it to the Reactor
	  cut           { mode, pushAlong, pushApart, noise, noiseScale } for a Linear Impulse that cuts what it strikes
	                with its own shape as the blade (Reactor/Blade, Reactor/Carve): mode is
	                "Halves", "Pieces" or "Band", the two pushes are studs (Reactor/Slash)
	  ended         true once the record has left the list

	Registry.timescale(source) -> the timescale a time source asks for now; 1 for none, and
	once its Container's play is over.
	Registry.slowest(sources) -> the slowest of a list of time sources, 1 for an empty list.
	A source that is over leaves the list.
]]

local Registry = {}

local records = {}
local listeners = {}

function Registry.add(record)
	record.ended = false
	table.insert(records, record)
	for _, listener in ipairs(listeners) do
		listener(record)
	end
end

function Registry.announce(record)
	if record.ended then
		return
	end
	for _, listener in ipairs(listeners) do
		listener(record)
	end
end

function Registry.remove(record)
	record.ended = true
	local index = table.find(records, record)
	if index then
		local last = #records
		records[index] = records[last]
		records[last] = nil
	end
end

function Registry.list()
	return records
end

function Registry.onAdded(listener)
	table.insert(listeners, listener)
end

local function isOver(source)
	local play = source.play
	return play == nil or play._released == true
end

function Registry.timescale(source)
	if source == nil or isOver(source) then
		return 1
	end
	return math.max(source.timescale, 0)
end

function Registry.slowest(sources)
	local slowest = 1
	local index = 1
	while index <= #sources do
		local source = sources[index]
		if isOver(source) then
			sources[index] = sources[#sources]
			sources[#sources] = nil
		else
			slowest = math.min(slowest, math.max(source.timescale, 0))
			index += 1
		end
	end
	return slowest
end

function Registry.clear()
	for index = #records, 1, -1 do
		records[index].ended = true
		records[index] = nil
	end
end

return Registry
