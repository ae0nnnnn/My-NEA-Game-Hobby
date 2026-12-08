--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Wounds  -  the cracks of a Reactor's ground parts. Logic only (instances, the engine's cut and the
	plays come through Wounds.new).
	A ground (a block part, Break "Shards", pattern "Cracks") is never cut whole. An Impulse opens a
	wound: a square of the struck face around the hit (a strip along a Linear Force's split,
	Reactor/Footprint), less what open wounds hold; each rectangle is cut from its own template
	(Reactor/Patches) and its pieces are one Reactor/Play. A Cut carves a gash under its blade, through
	the ground; over an open wound it cuts what stands again (Reactor/Recarve). The rest of the ground
	is drawn as boxes around the wounds (Reactor/GroundDisplay).
	Wounds that touch are one group and heal together, after the group's Delay counted from when its
	last piece came to rest (After and Delay: the Reactor's, or the last Force's record.after).
	The cut takes a few frames: a wound holds its ground at once and shows when its pieces arrive;
	the Force kicks late (Play:strike).
	  Wounds.new(options) -> wounds. options: grounds { { part, frame, size } }, pieceCount,
	    maxPieces (over all grounds; older groups return early to make room, Reactor/WoundBudget),
	    after, afterDelay, snap, cut(jobs, done), play(pieces, record) -> play, display,
	    draw(ground, rectangles, face), isCurrent(), revive()
	  wounds:watch(record), wounds:strike(record) (again only once the Force moved half its Range)
	  wounds:step(dt, override, frozen) -> "active" | "dormant" | "done"
	  wounds:restore(), wounds:busy(), wounds:count() -> open wounds, live pieces
]]

local Ground = require(script.Parent.Ground)
local Footprint = require(script.Parent.Footprint)
local Sites = require(script.Parent.Sites)
local Pieces = require(script.Parent.Pieces)
local Recrack = require(script.Parent.Recrack)
local Recarve = require(script.Parent.Recarve)
local WoundBudget = require(script.Parent.WoundBudget)
local Recut = require(script.Parent.Recut)
local Blade = require(script.Parent.Blade)
local Index = require(script.Parent.Index)
local Fields = require(script.Parent.Parent.Force.Fields)
local Registry = require(script.Parent.Parent.Force.Registry)

local WATCH_REACH = 1.5
local STRIKE_AGAIN = 0.5
local QUICK_RETURN = 0.25

local Wounds = {}
Wounds.__index = Wounds
Wounds.PATCH_REACH = Footprint.PATCH_REACH
for name, method in pairs(WoundBudget.methods) do
	Wounds[name] = method
end
local livePieces = WoundBudget.livePieces

function Wounds.new(options)
	local self = setmetatable({}, Wounds)
	self.grounds = options.grounds
	self.pieceCount = options.pieceCount
	self.maxPieces = options.maxPieces
	self.after = options.after
	self.afterDelay = options.afterDelay
	self.snap = options.snap
	self.cut = options.cut
	self.play = options.play
	self.draw = options.draw
	self.isCurrent = options.isCurrent
	self.revive = options.revive
	self.open = {}
	self.groups = {}
	self.struck = setmetatable({}, { __mode = "k" })
	return self
end

local function settle(ground)
	if ground.sheet and ground.sheet:isWhole() then
		ground.sheet = nil
		ground.face = nil
	end
end

function Wounds:_leave(group)
	group.leaving = true
	for _, wound in ipairs(table.clone(group.wounds)) do
		local play = wound.play
		if play.phase == "live" and (#play.flying > 0 or #play.driven > 0 or #play.pendingWake > 0) then
			self:_close(wound)
			settle(wound.ground)
		end
	end
	self:_send(group, "Return", QUICK_RETURN)
end

function Wounds:_draw(ground)
	local sheet = ground.sheet
	local unshown = {}
	local shown = false
	for _, wound in ipairs(self.open) do
		if wound.ground == ground then
			if wound.shown then
				shown = true
			else
				unshown[wound] = true
			end
		end
	end
	if not sheet or not shown then
		self.draw(ground, nil, nil)
	else
		self.draw(ground, sheet:remainder(unshown), ground.face)
	end
end

function Wounds:_close(wound, quiet)
	if wound.closed then
		return
	end
	wound.closed = true
	table.remove(self.open, table.find(self.open, wound))
	table.clear(wound.cracks)
	local group = wound.group
	table.remove(group.wounds, table.find(group.wounds, wound))
	if #group.wounds == 0 then
		table.remove(self.groups, table.find(self.groups, group))
	end
	if wound.display then
		wound.display.clear()
	end
	local ground = wound.ground
	if ground.sheet then
		ground.sheet:release(wound)
	end
	if not quiet then
		self:_draw(ground)
	end
end

local function touch(group, record)
	group.idle = 0
	if record.after and not group.leaving then
		group.after = record.after
		group.delay = record.afterDelay
	end
end

function Wounds:_closeGroup(group)
	for _, wound in ipairs(table.clone(group.wounds)) do
		self:_close(wound)
	end
end

function Wounds:_merge(first, second)
	if not first or first == second then
		return second
	end
	local older, newer = first, second
	if table.find(self.groups, second) < table.find(self.groups, first) then
		older, newer = second, first
	end
	for _, wound in ipairs(newer.wounds) do
		wound.group = older
		table.insert(older.wounds, wound)
	end
	table.remove(self.groups, table.find(self.groups, newer))
	return older
end

local function stillOpen(self, wound)
	return function()
		return not wound.closed and self.isCurrent()
	end
end

function Wounds:_again(wound, record, kicked)
	touch(wound.group, record)
	self:_room(wound)
	local again = if record.cut then Recarve else Recrack
	again.request(wound, record, kicked, stillOpen(self, wound), self.revive)
end

function Wounds:_crackAgain(wound, record)
	local play = wound.play
	if not play then
		table.insert(wound.waiting, record)
		return
	end
	if play:watch(record) then
		if record.cut then
			self:_sweep(Footprint.bladePieces(record.cut.mode))
		else
			self:_makeRoom((record.pieces or self.pieceCount) * Sites.LAYERS, wound.group)
		end
		self:_again(wound, record, play.kicks[record])
	end
end

function Wounds:_show(wound, jobs, sets)
	if wound.closed or not self.isCurrent() then
		return
	end
	local ground = wound.ground
	local pieces = {}
	local siblings = {}
	for position, job in ipairs(jobs) do
		local shards = sets[position]
		if shards and (#shards >= 2 or shards.slash) then
			Pieces.ofSet(pieces, ground.part, job.frame, shards, siblings, { size = job.size, face = job.face }, ground.layers)
		else
			local blocks = job.layers or { { offset = Vector3.zero, size = job.size } }
			for _, share in ipairs(blocks) do
				local part = ground.part
				if share.index then
					part = ground.layers[share.index].part
				end
				local piece = Pieces.ofBlock(part, job.frame * CFrame.new(share.offset), share.size)
				piece.fixed = true
				piece.siblings = siblings
				table.insert(pieces, piece)
				table.insert(siblings, #pieces)
			end
		end
	end
	for _, piece in ipairs(pieces) do
		if piece.strike then
			piece.strike.by = wound.record
		end
		if piece.slash then
			piece.slash.by = wound.record
		end
	end
	local play, display = self.play(pieces, wound.record)
	wound.play = play
	wound.display = display
	wound.shown = true
	play.settings.After = "Stay"
	touch(wound.group, wound.record)
	display.wake(1)
	self:_draw(ground)

	play:strike(wound.record)
	for _, record in ipairs(wound.waiting) do
		local struck, kicked = play:strike(record)
		if struck then
			self:_again(wound, record, kicked)
		end
	end
	table.clear(wound.waiting)
	self.revive()
end

function Wounds:_crack(ground, record, hit, reach)
	local size = ground.size
	local hitInPart = ground.frame:PointToObjectSpace(hit)
	if (hitInPart - Sites.hitIn(size, hitInPart)).Magnitude > reach then
		return
	end
	local axis, side = Sites.face(size, hitInPart)
	local face = ground.face
	if record.cut then
		side = 1
		if face then
			axis, side = face.axis, face.side
		end
	end
	if face and (face.axis ~= axis or face.side ~= side) then
		return
	end
	if not face then
		ground.face = { axis = axis, side = side }
		ground.uAxis, ground.vAxis = Sites.faceAxes(axis)
		ground.sheet = Ground.new(size[ground.uAxis] / 2, size[ground.vAxis] / 2, self.snap)
	end
	local sheet = ground.sheet
	local seed = Sites.seedAt(hit)
	local footprint
	if record.cut then
		self:_sweep(2 * Footprint.bladePieces(record.cut.mode))
		footprint = Footprint.ofBlade(ground, Blade.of(record.field, record.cut), record.cut.mode, self.maxPieces - self:_held())
		if not footprint then
			settle(ground)
			return
		end
	else
		footprint = Footprint.of(ground, record.field, hitInPart, reach, seed)
	end

	local touched = sheet:touching(footprint.minU, footprint.minV, footprint.maxU, footprint.maxV)
	local group = nil
	for _, wound in ipairs(touched) do
		if not wound.closed then
			if wound.group.sent then
				self:_closeGroup(wound.group)
			else
				group = self:_merge(group, wound.group)
			end
		end
	end
	for _, wound in ipairs(touched) do
		if not wound.closed then
			self:_crackAgain(wound, record)
		end
	end

	if footprint.probes and not Fields.reachesAny(record.field, ground.frame, footprint.probes, record.strength < 0) then
		settle(ground)
		return
	end
	local pieces = record.pieces or self.pieceCount
	local wound = { ground = ground, record = record, cracks = {}, waiting = {}, pieceCount = self.pieceCount }
	local rectangles = sheet:claimArea(wound, footprint.minU, footprint.minV, footprint.maxU, footprint.maxV)
	local inReach = false
	for _, rectangle in ipairs(rectangles) do
		if Footprint.reaches(footprint, rectangle) then
			inReach = true
		end
	end
	if not inReach then
		sheet:release(wound)
		settle(ground)
		return
	end
	local middleU = (footprint.minU + footprint.maxU) / 2
	local middleV = (footprint.minV + footprint.maxV) / 2
	wound.centre = ground.frame:PointToWorldSpace(Sites.alongFace(axis, middleU, middleV, side * size[axis] / 2))
	wound.radius = math.sqrt((footprint.maxU - footprint.minU) ^ 2 + (footprint.maxV - footprint.minV) ^ 2) / 2 * WATCH_REACH
	if not group then
		group = { wounds = {}, idle = 0, after = self.after, delay = self.afterDelay, sent = false, leaving = false }
		table.insert(self.groups, group)
	end
	wound.group = group
	table.insert(group.wounds, wound)
	group.idle = 0
	table.insert(self.open, wound)
	local jobs = {}
	for position, rectangle in ipairs(rectangles) do
		jobs[position] = Footprint.job(ground, rectangle, footprint, hitInPart, seed + position * 7919, #rectangles == 1, pieces)
	end
	wound.expected = Footprint.pieces(footprint, jobs)
	self:_makeRoom(0, nil)
	self.cut(jobs, function(sets)
		self:_show(wound, jobs, sets)
	end)
end

function Wounds:strike(record)
	if record.actsAs ~= "Impulse" then
		return
	end
	local hit = record.field.origin.Position
	local reach = record.field.range
	local last = self.struck[record]
	if last and (last - hit).Magnitude < reach * STRIKE_AGAIN then
		return
	end
	self.struck[record] = hit
	for _, ground in ipairs(self.grounds) do
		self:_crack(ground, record, hit, reach)
	end
end

function Wounds:watch(record)
	local follows = false
	for _, wound in ipairs(self.open) do
		if wound.play and Index.reaches(record.field, wound.centre, wound.radius) and wound.play:watch(record) then
			follows = true
		end
	end
	return follows
end

function Wounds:step(dt, override, frozen)
	local status = "done"
	for _, group in ipairs(self.groups) do
		group.busy = false
	end
	local position = 1
	while position <= #self.open do
		local wound = self.open[position]
		local state = "active"
		if wound.play then
			local timescale = override or Registry.slowest(wound.play.times)
			if frozen then
				timescale = 0
			end
			state = wound.play:step(dt * math.max(timescale, 0))
		end
		if state == "done" then
			self:_close(wound)
			settle(wound.ground)
		else
			position += 1
			if not wound.play or wound.play.busy then
				wound.group.busy = true
			end
			if state == "active" then
				status = "active"
			elseif status == "done" then
				status = "dormant"
			end
		end
	end
	for _, group in ipairs(self.groups) do
		if group.busy then
			group.idle = 0
		elseif not group.sent and group.after ~= "Stay" then
			status = "active"
			if not frozen then
				group.idle += dt
				if group.idle >= group.delay then
					self:_send(group, group.after, nil)
				end
			end
		end
	end
	return status
end

function Wounds:restore()
	for _, wound in ipairs(table.clone(self.open)) do
		self:_close(wound, true)
	end
	self.groups = {}
	for _, ground in ipairs(self.grounds) do
		self.draw(ground, nil, nil)
		ground.sheet = nil
		ground.face = nil
	end
end

function Wounds:busy()
	for _, wound in ipairs(self.open) do
		if not wound.play then
			return true
		end
	end
	return false
end

function Wounds:count()
	local pieces = 0
	for _, wound in ipairs(self.open) do
		if wound.play then
			pieces += livePieces(wound)
		end
	end
	return #self.open, pieces
end

return Wounds
