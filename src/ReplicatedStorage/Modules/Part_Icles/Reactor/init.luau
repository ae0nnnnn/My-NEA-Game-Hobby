--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Reactor mixin  -  a transformed Model or Part whose parts are pieces that Forces push.
	At rest a Reactor costs nothing. When a Force is emitted, every Reactor it could reach
	(Reactor/Index) gets a play (Reactor/Play) and a pData; the play moves stand-ins and hides the
	originals (Reactor/Display), never moving them. A play whose pieces lie still goes dormant.
	Emit puts a Reactor back as built; at an origin it stands it up there as stand-ins (Play:place).
	Disable, the engine's shutdown and a Reactor leaving the world restore it.
	Break = "Shards" (and "Blocks" on a part that is not a plain box): the engine cuts fragments
	(Reactor/Shards), which yields; a Reactor without its shards is cut first and answers a few frames
	late (_reactorCutting). PrepareReactor cuts ahead (every Reactor when a game starts, the selected
	one in the plugin). "Around hit" and "Cracks" are cut around the first Force, so always answer it
	late; a later Impulse cracks the ground again (Reactor/Recrack).
	What one Force sets off breaks in one frame (Reactor/Batch, _tellEntry).
	A mesh part-icle with Reacts becomes a Reactor when a Force reaches its copy (Reactor/HandOver);
	its entry has an owner (Reactor/Owned) and ends with the copy.
	Cross-file: Lifecycle.Disable calls RestoreReactor and Engine's Deactivate RestoreAllReactors, or
	a hidden original stays hidden; Engine's Activate calls ShowStrandedReactors.
]]

local CollectionService = game:GetService("CollectionService")

local TypeRegistry = require(script.Parent.TypeRegistry)
local ForceRegistry = require(script.Parent.Force.Registry)
local Index = require(script.Index)
local Entries = require(script.Entries)
local Pieces = require(script.Pieces)
local Display = require(script.Display)
local Owned = require(script.Owned)
local HandOver = require(script.HandOver)
local Batch = require(script.Batch)

return function(Particle)

Particle._reactorPlays = {}
Particle._reactorCutting = {}

function Particle._isReactor(item)
	return (item:IsA("Model") or item:IsA("BasePart")) and item:GetAttribute("IsReactor") == true
end

function Particle:TransformReactor(item, typeDef)
	if item:GetAttribute("Transformed") then return end
	TypeRegistry.createConfig(item, typeDef)
	item:SetAttribute("Transformed", true)
	item:SetAttribute("Qwinkle", true)
	item:SetAttribute("EmitCount", 1)
	item:SetAttribute("EmitDuration", 0)
	item:SetAttribute("EmitDelay", 0)
	item:SetAttribute("IsEmitter", true)
	item:SetAttribute("EmissionMode", "Emit")
	item:SetAttribute("AnimateLoop", false)
	CollectionService:AddTag(item, Index.TAG)
	pcall(function() Particle.TransformCompleted:Fire(item) end)
end

local function roughBounds(reactor)
	if reactor:IsA("Model") then
		local frame, size = reactor:GetBoundingBox()
		return frame.Position, size.Magnitude / 2
	end
	local centre = reactor.ExtentsCFrame.Position
	local radius = reactor.ExtentsSize.Magnitude / 2
	for _, descendant in ipairs(reactor:GetDescendants()) do
		if descendant:IsA("BasePart") then
			radius = math.max(radius, (descendant.ExtentsCFrame.Position - centre).Magnitude + descendant.ExtentsSize.Magnitude / 2)
		end
	end
	return centre, radius
end

local function couldReach(record, reactor)
	local config = TypeRegistry.getConfig(reactor)
	if not config or not Index.groupMatches(record.group, config:GetAttribute("Group") or "") then
		return false
	end
	local centre, radius = roughBounds(reactor)
	return Index.reaches(record.field, centre, radius)
end

function Particle:_tellEntry(entry, record, fresh)
	local waiting = entry.waiting
	if not fresh and not waiting then
		Entries.follow(self, entry, record)
		return
	end
	if entry.wounds then
		entry.wounds:strike(record)
	end
	if waiting then
		if not table.find(waiting, record) then
			table.insert(waiting, record)
		end
		return
	end
	waiting = { record }
	entry.waiting = waiting
	Batch.hold(function(late)
		entry.waiting = nil
		local reactor = entry.reactor
		local owner = entry.owner
		if self._reactorPlays[reactor] ~= entry or (owner and owner.leaving) then
			return
		end
		late = late or owner ~= nil
		for _, told in ipairs(waiting) do
			if self._reactorPlays[reactor] == entry then
				Entries.follow(self, entry, told, late)
			end
		end
		if self._reactorPlays[reactor] == entry and not entry.pData then
			Entries.discard(self, entry)
		end
	end)
end

local function tellReactors(self, record)
	for _, reactor in ipairs(Index.reactors()) do
		local entry = self._reactorPlays[reactor]
		local fresh = false
		if entry then
			if not Index.groupMatches(record.group, entry.group) then
				entry = nil
			end
		elseif couldReach(record, reactor) then
			local cutting
			entry, cutting = Entries.entryFor(self, reactor, nil, record)
			fresh = entry ~= nil
			if cutting then
				Entries.owe(cutting, record)
			end
		end
		if entry then
			self:_tellEntry(entry, record, fresh)
		end
	end
	self:_followReacted(record)
end

function Particle:_reactToForce(record)
	if not self.Connection then return end
	Batch.pass(tellReactors, self, record)
end

function Particle:UpdateReactor(pData, dt, currentTime)
	local entry = pData._entry
	local reactor = entry.reactor
	if not reactor.Parent or self._reactorPlays[reactor] ~= entry then
		Entries.putBack(entry)
		if self._reactorPlays[reactor] == entry then
			self._reactorPlays[reactor] = nil
			Owned.gone(self, entry.owner, false)
		end
		return true
	end

	local timescale = ForceRegistry.slowest(entry.play.times)
	local override = nil
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		override = pData._tsOverride
		timescale = override
	end
	local frozen = pData._timeFrozen == true
	local step = 0
	if not frozen then
		step = dt * math.max(timescale, 0)
	end

	local status = Entries.step(entry, step, dt, override, frozen)
	if status == "active" then
		return false
	end
	if status == "done" then
		self._reactorPlays[reactor] = nil
		Owned.gone(self, entry.owner, true)
	elseif Owned.spent(entry) then
		Entries.discard(self, entry, true)
	end
	return true
end

function Particle:EmitReactor(item, link, emitCtx)
	if not item or not item.Parent then return end
	local standing = self._reactorPlays[item]
	if standing then
		Entries.discard(self, standing)
	end
	Entries.forget(self._reactorCutting[item])
	if not Entries.emitOrigin(emitCtx) then return end
	local entry, cutting = Entries.entryFor(self, item, emitCtx)
	if cutting then
		cutting.place = true
		cutting.emitCtx = emitCtx
	end
	if not entry then return end
	entry.play:place()
	if not Entries.resume(self, entry) then
		Entries.discard(self, entry)
	end
end

function Particle:RestoreReactor(item)
	Entries.forget(self._reactorCutting[item])
	local entry = self._reactorPlays[item]
	if entry then
		Entries.discard(self, entry)
	end
end

function Particle:RestoreAllReactors()
	for _, cutting in pairs(self._reactorCutting) do
		Entries.forget(cutting)
	end
	for _, entry in pairs(table.clone(self._reactorPlays)) do
		Entries.discard(self, entry)
	end
	for _, owner in ipairs(table.clone(self._reacted)) do
		Owned.gone(self, owner, false)
	end
end

function Particle:ShowStrandedReactors()
	for _, reactor in ipairs(Index.reactors()) do
		if not self._reactorPlays[reactor] then
			for _, part in ipairs(Pieces.parts(reactor)) do
				if part.LocalTransparencyModifier ~= 0 then
					Display.unhide(part)
				end
			end
		end
	end
end

function Particle:PrepareReactor(item)
	Entries.prepare(self, item)
end

function Particle:PrepareReactors()
	for _, reactor in ipairs(Index.reactors()) do
		self:PrepareReactor(reactor)
	end
end

HandOver(Particle)

ForceRegistry.onAdded(function(record)
	Particle:_reactToForce(record)
end)

end
