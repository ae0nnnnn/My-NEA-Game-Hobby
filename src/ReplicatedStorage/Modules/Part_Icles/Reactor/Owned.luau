--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Owned  -  what the entry of a Reactor does differently when its reactor is a COPY the runtime
	made: the emitted copy of a mesh part-icle that a Force has reached (Reactor/HandOver). Such an
	entry has an owner:
	  { copy, particle, source, settings, velocity, whole, context, entry, leaving, released }
	  copy       the emitted copy: the entry's reactor. The runtime's own; never pooled again.
	  particle   the copy's own play (its pData): off the engine's list since the hand-over,
	             and ended here when the owner is gone
	  source     the transformed item the copy was emitted from
	  settings   the Reactor settings read from that item's config at the emit
	  velocity   the copy's own velocity at the hand-over
	  whole      true for a copy that is never cut (a Matte's shape: a window, not a thing)
	  context    what the entry's play is registered with: the part-icle's own play token
	  entry      nil while the engine cuts the copy
	  leaving    true once the cap has sent it away (Reactor/HandOver)

	A piece that is a whole part of the copy is marked own: Reactor/Display then moves that part
	itself, so what is linked to the copy goes along (nested part-icles, emitters, trails, a Matte's
	twin). A copy in pieces is hidden where it was reached and what drew on it is switched off.
	Nothing carries a copy, so when its entry is made every piece is let go at the copy's own
	velocity; what a Force throws is thrown on top.

	Owned.mark(pieces, owner)        before the play is made: own pieces, none fixed
	Owned.adopt(entry, owner)        when the entry is made (Reactor/Entries): ties the two,
	                                 and lets every piece go
	Owned.spent(entry) -> boolean    an owned entry whose play has nothing left to show
	Owned.gone(self, owner, natural)
	    The end of an owner: its copy is destroyed and the copy's own play ended through the
	    engine's helpers. natural = true fires OnDeath and OnDestruction, as for a play that
	    ends by itself; a stop from outside (Disable, Stop Emits, Deactivate) passes false.
	    Harmless with no owner, and when called again.
	Mutates: the copy (a CLONE its own play made), never anything of the user's.
	Cross-file: Particle._reacted (Reactor/HandOver) lists the owners; gone takes one out.
	Reactor/Recarve leaves a piece marked uncut alone.
]]

local Display = require(script.Parent.Display)

local Owned = {}

function Owned.mark(pieces, owner)
	for _, piece in ipairs(pieces) do
		if not piece.shard and not piece.blockSize then
			piece.own = true
		end
		piece.fixed = nil
		piece.partStands = nil
		if owner.whole then
			piece.uncut = true
		end
	end
end

function Owned.adopt(entry, owner)
	entry.owner = owner
	owner.entry = entry
	local play = entry.play
	local pieces = play.pieces
	play.settings.Collapse = false
	local wholeCopy = #pieces == 1 and pieces[1].own == true and pieces[1].part == owner.copy
	if not wholeCopy then
		Display.quiet(owner.copy)
		local nested = owner.particle._nestedAlive
		if nested then
			nested[1] = false
		end
	end
	play:place()
	for index in ipairs(pieces) do
		play:_push(index, owner.velocity)
	end
	play.placed = false
end

function Owned.spent(entry)
	return entry.owner ~= nil and entry.play.awake <= 0
end

function Owned.gone(self, owner, natural)
	if not owner or owner.released then
		return
	end
	owner.released = true
	local listed = table.find(self._reacted, owner)
	if listed then
		table.remove(self._reacted, listed)
	end
	local particle = owner.particle
	local copy = owner.copy
	if natural then
		self:_fireOnDeath(particle)
		self:_fireOnDestruction(particle, copy)
	end
	self:_releaseOrDestroy(particle, copy)
	self:_reclaimPData(particle)
end

return Owned
