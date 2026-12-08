--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Recrack  -  the later cracks of one Reactor's play, taken one after another.

	Reactor/Entries asks for one each time an Impulse reaches a Reactor that is out of place already
	(Recrack.request). Reactor/Recut plans it, Reactor/Shards cuts the pieces (a few frames), Recut
	puts them into the play, and the Force that asked is then given to the new pieces late
	(Play:kickAgain). A second request waits for the first: it is planned on the pieces the first
	one left.

	One Force cracks one place once: asked again where it last cracked, it is given nothing
	(Reactor/Entries asks for every Force a Reactor is told of, and is told again of one that has
	moved). Another Force at that place cracks the ground again with rings laid from other numbers,
	so the pieces there are cut finer and moved on.

	Recrack.request(entry, record, kicked, isCurrent, revive)
	    entry: Reactor/Entries', with play, pieceCount (the Reactor's Pieces) and cracks (the requests
	    waiting, oldest first); a wound of Reactor/Wounds has that shape. Recrack keeps two fields
	    of its own on it: places (record -> where it last cracked) and taken (the cracks planned so
	    far). kicked: the record's own list of the pieces it has kicked in this play (Play.kicks[record],
	    or what Play:strike returned for an Impulse that is over); nil asks for nothing.
	    isCurrent() -> whether the entry is still its Reactor's: a Reactor put back while a cut
	    runs gets nothing. revive(): the play has work again.
	Recrack.opened(entry, records, hit)
	    The entry's first cut was made around `hit`: the first Impulse of `records` that stands
	    there has cracked that place, and asks for nothing more at it.
]]

local Recut = require(script.Parent.Recut)
local Shards = require(script.Parent.Shards)
local Sites = require(script.Parent.Sites)

local SAME_PLACE = 1
local SEED_STEP = 104729

local Recrack = {}

local function placesOf(entry)
	if not entry.places then
		entry.places = setmetatable({}, { __mode = "k" })
	end
	return entry.places
end

local function takeNext(entry, isCurrent, revive)
	local request = entry.cracks[1]
	if not request then
		return
	end
	local play = entry.play
	local record = request.record

	local function finish(indices)
		table.remove(entry.cracks, 1)
		play.recracking[record] = nil
		play:kickAgain(record, request.kicked, indices or {})
		revive()
		takeNext(entry, isCurrent, revive)
	end

	if play.phase ~= "live" then
		finish(nil)
		return
	end
	local hit = record.field.origin.Position
	entry.taken = (entry.taken or 0) + 1
	local seed = Sites.seedAt(hit) + entry.taken * SEED_STEP
	local plan = Recut.plan(play, hit, record.field.range, record.pieces or entry.pieceCount, seed, record.field)
	if not plan then
		finish(nil)
		return
	end
	for _, strike in ipairs(plan.strikes) do
		strike.by = record
	end
	if #plan.jobs == 0 then
		finish(Recut.apply(play, plan, {}))
		return
	end
	Shards.recut(plan.jobs, function(results)
		if not isCurrent() then
			table.clear(entry.cracks)
			return
		end
		if play.phase ~= "live" then
			finish(nil)
			return
		end
		finish(Recut.apply(play, plan, results))
	end)
end

function Recrack.request(entry, record, kicked, isCurrent, revive)
	if not kicked then
		return
	end
	local places = placesOf(entry)
	local hit = record.field.origin.Position
	local last = places[record]
	if last and (last - hit).Magnitude < SAME_PLACE then
		return
	end
	places[record] = hit
	table.insert(entry.cracks, { record = record, kicked = kicked })
	entry.play.recracking[record] = true
	if #entry.cracks == 1 then
		takeNext(entry, isCurrent, revive)
	end
end

function Recrack.opened(entry, records, hit)
	for _, record in ipairs(records) do
		local stands = record.field.origin.Position
		if record.actsAs == "Impulse" and (stands - hit).Magnitude < SAME_PLACE then
			placesOf(entry)[record] = stands
			return
		end
	end
end

return Recrack
