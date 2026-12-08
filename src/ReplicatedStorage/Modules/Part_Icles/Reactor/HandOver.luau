--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	HandOver Mixin  -  a mesh part-icle that becomes a Reactor. A mesh whose config says Reacts plays
	as authored until a Force of its Group reaches its emitted copy. In that frame its own play ends
	and the copy is handed to the Reactor code: an entry is made around it (Reactor/Entries, owner:
	Reactor/Owned), and Play, After and the rest run it from there.

	_watchForForces(pData, settings, whole)
	    EmitPart calls it for a play whose data has Reactor settings, before it registers the play.
	    The play is listed in Particle._watched; pData._onReclaim (run by every removal route,
	    LifecycleRelease._reclaimPData) takes it off. `whole`: a Matte carries the copy, which then
	    reacts in one piece and is never cut. Asks the engine now whether it cuts the copy's mesh
	    at all (Shards.judge, once a mesh a session), since a refusal is slow.
	_handOverReached(now)
	    Engine's step calls it before it walks ActiveEmits. Does nothing while no play is watched or
	    no Force is alive. Else reads each record's place and reach once, then for each watched play
	    checks the record's Group, the copy's place and size and a distance, and only then
	    Reactor/Reach. Makes no table, but for a Force with a Cut whose box the copy is in
	    (Reactor/Blade.touches).
	_followReacted(record)
	    Reactor/init's _reactToForce calls it: a reacted copy follows a later Force of its Group
	    that could reach one of its pieces. Copies carry no tag and may be hundreds, so one out of
	    reach stays off the engine's list.
	_endReacted(item, token)
	    Releases at once every reacted copy of an item (item given) or of one play (token given).
	    Lifecycle.Disable and PlayHandle:Disable call it.

	The hand-over: the copy's velocity is measured (Reactor/Momentum); its play leaves ActiveEmits
	without dying and is kept by the owner, which ends it when the copy is gone; the entry lets every
	piece go at that velocity (Owned.adopt) and the Force strikes. A copy the engine has to cut first
	hangs where it was reached until the cut is in. Copies reached in one frame are one pass
	(Reactor/Batch) and answer together. Max Pieces is the most reacted pieces of one item out at
	once; a hand-over past it sends the oldest away, sunk where they lie.

	Mutates: the copy and its play (both the runtime's own).
	Cross-file: sets _onReclaim on a Part play; another user of it must chain.
	Flipbook.luau and MeshFrames.luau stop a play's tasks on pData._handedOver.
]]

local ForceRegistry = require(script.Parent.Parent.Force.Registry)
local Index = require(script.Parent.Index)
local Entries = require(script.Parent.Entries)
local Play = require(script.Parent.Play)
local Owned = require(script.Parent.Owned)
local Reach = require(script.Parent.Reach)
local Momentum = require(script.Parent.Momentum)
local Blade = require(script.Parent.Blade)
local Shards = require(script.Parent.Shards)
local Batch = require(script.Parent.Batch)

local LEAVE_SECONDS = 0.25

return function(Particle)

Particle._watched = {}
Particle._reacted = {}

local blades = setmetatable({}, { __mode = "k" })
local origins = {}
local reaches = {}

local function unwatch(pData)
	local watched = Particle._watched
	local place = pData._watchIndex
	if not place or watched[place] ~= pData then
		return
	end
	local last = #watched
	local moved = watched[last]
	watched[place] = moved
	moved._watchIndex = place
	watched[last] = nil
	pData._watchIndex = nil
end

function Particle:_watchForForces(pData, settings, whole)
	if whole and settings.Break ~= "None" then
		settings = table.clone(settings)
		settings.Break = "None"
	end
	pData._reacts = settings
	pData._reactWhole = whole == true
	local visual = pData.VisualPart
	if visual and not whole then
		Shards.judge(visual)
	end
	pData._reactHold = settings.Hold * (1 + settings.HoldSpread * (math.random() * 2 - 1))
	local watched = self._watched
	pData._watchIndex = #watched + 1
	watched[pData._watchIndex] = pData
	pData._onReclaim = unwatch
end

local function cutBy(record, visual, position, radius, age)
	if not Reach.inBlade(record, position, radius, age) then
		return false
	end
	local origin = record.field.origin
	local kept = blades[record]
	if not kept then
		kept = {}
		blades[record] = kept
	end
	if kept.at ~= origin then
		kept.at = origin
		kept.blade = Blade.of(record.field, record.cut)
	end
	return kept.blade ~= nil and Blade.touches(kept.blade, visual.ExtentsCFrame, visual.ExtentsSize)
end

local function reachedBy(pData, visual, records, live, now)
	local group = pData._reacts.Group
	local position, extent, radius = nil, nil, 0
	for place = 1, live do
		local record = records[place]
		if Index.groupMatches(record.group, group) then
			if not position then
				position = visual.CFrame.Position
				extent = visual.Size
				radius = extent.Magnitude / 2
			end
			if (position - origins[place]).Magnitude <= radius + reaches[place] then
				local age = now - pData.StartTime
				if Reach.moved(record, position, extent, pData._reactHold, age) then
					return record
				end
				if record.cut and not pData._reactWhole and cutBy(record, visual, position, radius, age) then
					return record
				end
			end
		end
	end
	return nil
end

local function release(self, owner)
	Entries.forget(self._reactorCutting[owner.copy])
	if owner.entry and self._reactorPlays[owner.copy] == owner.entry then
		Entries.discard(self, owner.entry)
	end
	Owned.gone(self, owner, false)
end

local function piecesOf(owner)
	local entry = owner.entry
	if entry then
		return math.max(entry.play.awake, 1)
	end
	return 1
end

local function leave(self, owner)
	owner.leaving = true
	local entry = owner.entry
	if not entry or entry.pData or entry.play.phase ~= "live" then
		release(self, owner)
		return
	end
	local settings = entry.play.settings
	settings.After = "Fade"
	settings.AfterDelay = 0
	settings.AfterTime = LEAVE_SECONDS
	entry.play.idleFor = 0
	if not Entries.resume(self, entry) then
		release(self, owner)
	end
end

local function keepWithin(self, newest)
	local source = newest.source
	local most = math.max(newest.settings.MaxPieces, 1)
	local reacted = self._reacted
	local out = 0
	for _, owner in ipairs(reacted) do
		if owner.source == source and not owner.leaving then
			out += piecesOf(owner)
		end
	end
	local place = 1
	while out > most and place <= #reacted do
		local owner = reacted[place]
		if owner ~= newest and owner.source == source and not owner.leaving then
			out -= piecesOf(owner)
			leave(self, owner)
		end
		if reacted[place] == owner then
			place += 1
		end
	end
end

local function handOver(self, pData, record, now)
	local copy = pData.VisualPart
	local emits = self.ActiveEmits
	local listed = table.find(emits, pData)
	unwatch(pData)
	if not listed then
		return
	end
	local velocity = Momentum.of(self, pData, now)
	local last = #emits
	emits[listed] = emits[last]
	emits[last] = nil
	pData._onReclaim = nil
	pData._handedOver = true
	pData._noPool = true

	local token = pData._playToken
	local owner = {
		copy = copy,
		particle = pData,
		source = pData._sourceItem,
		settings = pData._reacts,
		velocity = velocity,
		whole = pData._reactWhole,
		context = token and { _playToken = token } or nil,
	}
	table.insert(self._reacted, owner)
	keepWithin(self, owner)

	local asking = record
	if owner.whole then
		asking = nil
	end
	local entry, cutting = Entries.entryFor(self, copy, nil, asking, owner)
	if cutting then
		Entries.owe(cutting, record)
		return
	end
	if not entry then
		release(self, owner)
		return
	end
	self:_tellEntry(entry, record, true)
end

local function handOverAll(self, watched, count, records, live, now)
	for place = count, 1, -1 do
		local pData = watched[place]
		local visual = pData.VisualPart
		if visual and visual.Parent then
			local record = reachedBy(pData, visual, records, live, now)
			if record then
				handOver(self, pData, record, now)
			end
		end
	end
end

function Particle:_handOverReached(now)
	local watched = self._watched
	local count = #watched
	if count == 0 then
		return
	end
	local records = ForceRegistry.list()
	local live = #records
	if live == 0 then
		return
	end
	for place = 1, live do
		local field = records[place].field
		origins[place] = field.origin.Position
		reaches[place] = Index.reachOf(field)
	end
	Batch.pass(handOverAll, self, watched, count, records, live, now)
end

local function couldReach(record, entry)
	local play = entry.play
	local field = record.field
	for index, piece in ipairs(play.pieces) do
		if play.state[index] ~= Play.GONE and Index.reaches(field, play:_position(index), piece.reach) then
			return true
		end
	end
	return false
end

function Particle:_followReacted(record)
	local reacted = self._reacted
	for place = #reacted, 1, -1 do
		local owner = reacted[place]
		local entry = owner.entry
		if not owner.copy.Parent then
			release(self, owner)
		elseif entry and not owner.leaving and Index.groupMatches(record.group, entry.group) and couldReach(record, entry) then
			self:_tellEntry(entry, record, false)
		end
	end
end

function Particle:_endReacted(item, token)
	local reacted = self._reacted
	for place = #reacted, 1, -1 do
		local owner = reacted[place]
		if owner and ((item ~= nil and owner.source == item) or (token ~= nil and owner.particle._playToken == token)) then
			release(self, owner)
		end
	end
end

end
