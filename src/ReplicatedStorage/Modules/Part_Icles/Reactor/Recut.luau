--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Recut  -  a later crack in ground already cracked ("Cracks"). Part of Reactor/Play. Maths only;
	the cut is Reactor/Shards.recut.
	A later Impulse lays rings of its own (Sites.cracks around its hit). A standing crust piece two or
	more of its points fall in is cut again around them: its pieces take its place with a strike of
	their own. A standing piece within the reach that is not cut joins the crack whole. Thrown pieces
	and the base stay. A piece keeps what earlier cracks did to it (Reactor/Crack.pose).
	No crack is refused for room: past Max Pieces fewer points are used (nearest first), and a piece
	with no room joins whole; one wider than the crater may use up to PLATE_ROOM times Max Pieces.
	Which piece a point falls in: the nearest point of a cut owns the space (sites / siteIndex, and
	cutPoints / children for a piece cut again).
	  Recut.plan(play, hit, reach, count, seed, field) -> plan or nil
	      plan.jobs { { index, template, points, strike, within, always } }, plan.joins { { index,
	      strike } }, plan.strikes. A Linear Force splits along its path (Reactor/Fissure), one path
	      across every ground it crosses.
	  Recut.apply(play, plan, results) -> indices (Play:kickAgain gives them the Force's kick)
	  Recut.PLATE_ROOM
]]

local Sites = require(script.Parent.Sites)
local Pieces = require(script.Parent.Pieces)
local Fissure = require(script.Parent.Fissure)
local Crack = require(script.Parent.Crack)

local RESTING = 0
local GONE = 3

local SAME_FACE = 0.99
local LEAST_RECUT = 1.5

local Recut = {}

Recut.PLATE_ROOM = 1.5

local function partFrame(piece)
	return piece.rest * piece.box:Inverse()
end

local function stands(play, index)
	local piece = play.pieces[index]
	return play.state[index] == RESTING and play.pendingPush[index] == nil and not piece.retired and not piece.fixed
end

local function nearest(points, point)
	local best = nil
	local least = math.huge
	for index, candidate in ipairs(points) do
		local distance = (candidate - point).Magnitude
		if distance < least then
			least = distance
			best = index
		end
	end
	return best
end

local function ownerOf(play, ground, point)
	local index = ground.pieceOf[nearest(ground.sites, point)]
	while index do
		local piece = play.pieces[index]
		if not piece.retired then
			return index
		end
		index = piece.children[nearest(piece.cutPoints, point)]
	end
	return nil
end

local function grounds(play)
	local bySpace = {}
	local ordered = {}
	local live = 0
	for index, piece in ipairs(play.pieces) do
		if not piece.retired then
			live += 1
		end
		if piece.box and piece.siteIndex and not piece.fixed then
			local space = piece.cut or piece.part
			local ground = bySpace[space]
			if not ground then
				local size = piece.part.Size
				if piece.cut then
					size = piece.cut.size
				end
				ground = { size = size, face = piece.cut and piece.cut.face, frame = partFrame(piece), pieceOf = {}, strikes = {}, pieces = {} }
				bySpace[space] = ground
				table.insert(ordered, ground)
			end
			table.insert(ground.pieces, index)
			if piece.sites then
				ground.sites = piece.sites
				ground.pieceOf[piece.siteIndex] = index
			end
			if piece.strike and not table.find(ground.strikes, piece.strike) then
				table.insert(ground.strikes, piece.strike)
			end
		end
	end
	return ordered, live
end

local function comesNear(size, hitInPart, reach, line)
	if not line then
		return (hitInPart - Sites.hitIn(size, hitInPart)).Magnitude <= reach * Sites.RUN_ON
	end
	for _, point in ipairs(line.path.points) do
		if (point - Sites.hitIn(size, point)).Magnitude <= line.reach * Sites.RUN_ON then
			return true
		end
	end
	return false
end

local function planGround(play, ground, crack, position, plan)
	if not ground.sites or #ground.strikes == 0 then
		return
	end
	local frame = ground.frame
	local size = ground.size
	local hit, reach = crack.hit, crack.reach
	local hitInPart = frame:PointToObjectSpace(hit)
	local points = Sites.count(size, crack.count)
	local first = ground.strikes[1]
	local normal = frame:VectorToObjectSpace(first.normal)
	local line = nil
	if crack.field then
		line = Fissure.of(crack.field, frame, frame:PointToObjectSpace(first.origin), normal, Sites.sequence(Sites.seedAt(hit)))
	end
	if points < 2 or not comesNear(size, hitInPart, reach, line) then
		return
	end
	if line then
		line.seed = crack.seed
	end
	local random = Sites.sequence(crack.seed + position * 7919)
	local offsets, cut = Sites.cracks(size, points, hitInPart, reach, random, { face = ground.face, crust = first.crust, line = line })
	if cut.normal:Dot(normal) < SAME_FACE then
		return
	end
	local origin = frame:PointToWorldSpace(cut.origin)
	local strike = { origin = origin, normal = first.normal, reach = cut.reach, crust = first.crust }
	if cut.path then
		strike.path = Fissure.moved(cut.path, frame, false)
	end
	table.insert(plan.strikes, strike)

	local byPiece = {}
	for _, point in ipairs(offsets) do
		local owner = ownerOf(play, ground, point)
		if owner and stands(play, owner) then
			local list = byPiece[owner]
			if not list then
				list = {}
				byPiece[owner] = list
			end
			table.insert(list, point)
		end
	end

	for _, index in ipairs(ground.pieces) do
		if stands(play, index) then
			local piece = play.pieces[index]
			local within = Crack.shareAt(strike, piece.rest.Position) <= 1
			local list = byPiece[index]
			if list and #list >= 2 and piece.reach >= LEAST_RECUT then
				table.insert(plan.jobs, { index = index, template = piece.shard, layered = piece.layered, points = list, strike = strike, within = within, always = Crack.outsizes(piece, strike) })
			elseif within then
				table.insert(plan.joins, { index = index, strike = strike })
			end
		end
	end
end

local function fit(plan, room, plateRoom)
	local jobs = {}
	for _, job in ipairs(plan.jobs) do
		local points = job.points
		local allowed = room
		if job.always then
			allowed = plateRoom
		end
		for position = #points, math.max(allowed + 2, 1), -1 do
			points[position] = nil
		end
		if #points >= 2 then
			room -= #points - 1
			plateRoom -= #points - 1
			table.insert(jobs, job)
		elseif job.within then
			table.insert(plan.joins, { index = job.index, strike = job.strike })
		end
	end
	plan.jobs = jobs
end

function Recut.plan(play, hit, reach, count, seed, field)
	local ordered, live = grounds(play)
	local plan = { jobs = {}, joins = {}, strikes = {} }
	local crack = { hit = hit, reach = reach, count = count, seed = seed, field = field }
	for position, ground in ipairs(ordered) do
		planGround(play, ground, crack, position, plan)
	end
	if #plan.jobs == 0 and #plan.joins == 0 then
		return nil
	end
	local settings = play.settings
	local most = settings.MostPieces or settings.MaxPieces * Recut.PLATE_ROOM
	fit(plan, settings.MaxPieces - live, most - live)
	return plan
end

local function replace(play, job, shards, taken, movedIndices, movedFrames)
	local leaf = play.pieces[job.index]
	local siblings = leaf.siblings
	local place = table.find(siblings, job.index)
	if place then
		table.remove(siblings, place)
	end
	local stood = play.crackFrame[job.index]
	local children = {}
	local shown = nil
	for _, shard in ipairs(shards) do
		local rest = leaf.rest * leaf.box:ToObjectSpace(shard.box)
		local piece = Pieces.ofShard(leaf.part, rest, shard, leaf.looks)
		piece.siblings = siblings
		piece.strike = job.strike
		piece.baked = leaf.baked
		piece.cut = leaf.cut
		if leaf.cut and Pieces.touchesSide(shard.box, piece.halfExt, leaf.cut) then
			piece.atEdge = true
		end
		if leaf.cut and Pieces.reachesFace(shard.box, piece.halfExt, leaf.cut) then
			piece.atFace = true
		end
		table.insert(play.pieces, piece)
		local index = #play.pieces
		play.state[index] = RESTING
		table.insert(siblings, index)
		table.insert(taken, index)
		if shard.siteIndex then
			children[shard.siteIndex] = index
		end
		shown = shown or index
		if stood then
			local frame = stood * leaf.rest:ToObjectSpace(rest)
			play.crackFrame[index] = frame
			table.insert(movedIndices, index)
			table.insert(movedFrames, frame)
		end
	end
	leaf.retired = true
	leaf.children = children
	leaf.cutPoints = job.points
	play.state[job.index] = GONE
	play.cracked[job.index] = nil
	play.crackFrame[job.index] = nil
	play.display.drop(job.index)
	if not stood then
		play.hidden += 1
	end
	play.display.wake(shown)
end

function Recut.apply(play, plan, results)
	local taken = {}
	local movedIndices = {}
	local movedFrames = {}
	local function join(index, strike)
		if not stands(play, index) then
			return
		end
		local piece = play.pieces[index]
		piece.strike = strike
		piece.joined = true
		play.cracked[index] = nil
		table.insert(taken, index)
	end
	for position, job in ipairs(plan.jobs) do
		local shards = results[position]
		if shards and #shards >= 2 and stands(play, job.index) then
			replace(play, job, shards, taken, movedIndices, movedFrames)
		elseif job.within then
			join(job.index, job.strike)
		end
	end
	for _, joined in ipairs(plan.joins) do
		join(joined.index, joined.strike)
	end
	if #movedIndices > 0 then
		play.display.move(movedIndices, movedFrames, #movedIndices)
	end
	play.support = nil
	return taken
end

return Recut
