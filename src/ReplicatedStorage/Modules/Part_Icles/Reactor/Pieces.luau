--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Pieces  -  the parts of a Reactor that can be pushed, as records for Reactor/Play:
	{ part, rest, halfExt, size, reach }, read each time a play starts. A shape lying off its part's
	CFrame (an engine union) rests where its shape is: standOffset and box say where.
	A Model has every BasePart under it, a one-part Reactor itself and the parts under it; a
	transformed item inside is skipped with everything under it.
	Break = "Blocks": a plain block is cut by arithmetic (Reactor/Dice.cut) into records with
	blockSize and shared siblings; any other part as shards on a grid. Each part has its own seed.
	Break = "Shards": a record per shard from shardsOf(part) (Reactor/Shards), its rest the shard's
	box in the world, with shard, standOffset, siblings, box, siteIndex and sites. Cracked ground:
	the base is fixed, the rest carry strike. A blade's cut: every record carries slash, a side or a
	bit mark (and `under`), and partStands when the part stays standing.
	  Pieces.parts(reactor), Pieces.isPlainBlock(part)
	  Pieces.ofShard(part, rest, shard, looks), Pieces.ofBlock(part, rest, size)
	  Pieces.ofSet(pieces, part, frame, shards, siblings, cut, looks) -> siblings (cut: a ground's patch;
	      records touching its side are atEdge; looks: as for ofShard)
	  Pieces.touchesSide(box, halfExt, cut), Pieces.reachesFace(box, halfExt, cut)
	  Pieces.underTop(frame, size, piece), Pieces.collect(reactor, breakMode, pieceCount, shardsOf, leftOut)
	  Pieces.carry(pieces, own, origin, fullPose)   the records of a Reactor emitted elsewhere
]]

local Dice = require(script.Parent.Dice)
local Sites = require(script.Parent.Sites)
local Fissure = require(script.Parent.Fissure)

local Pieces = {}

local function record(part, rest, size)
	return {
		part = part,
		rest = rest,
		halfExt = size / 2,
		size = (size.X * size.Y * size.Z) ^ (1 / 3),
		reach = math.max(size.X, size.Y, size.Z),
	}
end

local OFF_CENTRE = 0.01

local function whole(part)
	local extents = part.ExtentsCFrame
	if (extents.Position - part.CFrame.Position).Magnitude < OFF_CENTRE then
		return record(part, part.CFrame, part.Size)
	end
	local piece = record(part, extents, part.ExtentsSize)
	piece.standOffset = extents:ToObjectSpace(part.CFrame)
	piece.box = part.CFrame:ToObjectSpace(extents)
	return piece
end

function Pieces.isPlainBlock(part)
	if part.ClassName ~= "Part" or part.Shape ~= Enum.PartType.Block then
		return false
	end
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("DataModelMesh") then
			return false
		end
	end
	return true
end

function Pieces.ofBlock(part, rest, size)
	local piece = record(part, rest, size)
	piece.blockSize = size
	return piece
end

function Pieces.ofShard(part, rest, shard, looks)
	local piece = record(part, rest, shard.size)
	piece.shard = shard.template
	piece.standOffset = shard.standOffset
	piece.box = shard.box
	piece.siteIndex = shard.siteIndex
	if looks and shard.layer then
		piece.looks = looks
		piece.part = looks[shard.layer].part
		piece.plain = not looks[shard.layer].aligned
		piece.skin = looks[shard.layer].skin
		if shard.parts then
			local layered = table.create(#shard.parts)
			for position, fragment in ipairs(shard.parts) do
				local look = looks[fragment.layer]
				layered[position] = {
					shard = fragment.template,
					layer = fragment.layer,
					part = look.part,
					plain = not look.aligned,
					skin = look.skin,
					standOffset = fragment.standOffset,
					offset = fragment.offset,
					halfExt = fragment.size / 2,
				}
			end
			piece.layered = layered
		end
	end
	return piece
end

local EDGE_SLACK = 0.05

local function halfHeight(frame, half)
	return math.abs(frame.XVector.Y) * half.X + math.abs(frame.YVector.Y) * half.Y + math.abs(frame.ZVector.Y) * half.Z
end

function Pieces.touchesSide(box, halfExt, cut)
	local alongX = box:VectorToWorldSpace(Vector3.new(halfExt.X, 0, 0))
	local alongY = box:VectorToWorldSpace(Vector3.new(0, halfExt.Y, 0))
	local alongZ = box:VectorToWorldSpace(Vector3.new(0, 0, halfExt.Z))
	local uAxis, vAxis = Sites.faceAxes(cut.face.axis)
	for _, axis in ipairs({ uAxis, vAxis }) do
		local reach = math.abs(alongX[axis]) + math.abs(alongY[axis]) + math.abs(alongZ[axis])
		if math.abs(box.Position[axis]) + reach > cut.size[axis] / 2 - EDGE_SLACK then
			return true
		end
	end
	return false
end

function Pieces.reachesFace(box, halfExt, cut)
	local axis = cut.face.axis
	local alongX = box:VectorToWorldSpace(Vector3.new(halfExt.X, 0, 0))
	local alongY = box:VectorToWorldSpace(Vector3.new(0, halfExt.Y, 0))
	local alongZ = box:VectorToWorldSpace(Vector3.new(0, 0, halfExt.Z))
	local reach = math.abs(alongX[axis]) + math.abs(alongY[axis]) + math.abs(alongZ[axis])
	return box.Position[axis] * cut.face.side + reach > cut.size[axis] / 2 - EDGE_SLACK
end

function Pieces.underTop(frame, size, piece)
	local top = frame.Position.Y + halfHeight(frame, size / 2)
	return math.max(top - piece.rest.Position.Y - halfHeight(piece.rest, piece.halfExt), 0)
end

function Pieces.ofSet(pieces, part, frame, shards, siblings, cut, looks)
	local strike = nil
	if shards.strike then
		strike = {
			origin = frame:PointToWorldSpace(shards.strike.origin),
			normal = frame:VectorToWorldSpace(shards.strike.normal),
			reach = shards.strike.reach,
			crust = shards.strike.crust,
		}
		if shards.strike.path then
			strike.path = Fissure.moved(shards.strike.path, frame, false)
		end
	end
	local slash = nil
	if shards.slash then
		slash = {
			origin = frame:PointToWorldSpace(shards.slash.origin),
			normal = frame:VectorToWorldSpace(shards.slash.normal),
			heading = frame:VectorToWorldSpace(shards.slash.heading),
			kerf = shards.slash.kerf,
		}
	end
	local partStands = nil
	if slash then
		for _, shard in ipairs(shards) do
			if shard.fixed then
				partStands = true
			end
		end
	end
	siblings = siblings or table.create(#shards)
	for _, shard in ipairs(shards) do
		local piece = Pieces.ofShard(part, frame * shard.box, shard, looks)
		piece.siblings = siblings
		piece.cut = cut
		piece.slash = slash
		piece.partStands = partStands
		piece.baked = shard.baked
		piece.side = shard.side
		piece.bit = shard.bit
		if shard.bit then
			local size = part.Size
			if cut then
				size = cut.size
			end
			piece.under = Pieces.underTop(frame, size, piece)
		end
		if shard.fixed then
			piece.fixed = true
			if slash and cut and Pieces.reachesFace(shard.box, piece.halfExt, cut) then
				piece.atFace = true
			end
		else
			piece.strike = strike
			piece.sites = shards.sites
			if cut and Pieces.touchesSide(shard.box, piece.halfExt, cut) then
				piece.atEdge = true
			end
			if cut and Pieces.reachesFace(shard.box, piece.halfExt, cut) then
				piece.atFace = true
			end
		end
		table.insert(pieces, piece)
		table.insert(siblings, #pieces)
	end
	return siblings
end

local function addShards(pieces, part, shardsOf)
	local shards = shardsOf and shardsOf(part) or nil
	if not shards or #shards == 0 or (#shards < 2 and not shards.slash) then
		return false
	end
	Pieces.ofSet(pieces, part, part.CFrame, shards)
	return true
end

local function add(pieces, part, breakMode, pieceCount, shardsOf)
	local plainBlock = breakMode == "Blocks" and Pieces.isPlainBlock(part)
	if addShards(pieces, part, shardsOf) then
		return
	end
	if not plainBlock then
		table.insert(pieces, whole(part))
		return
	end
	local blocks = Dice.cut(part.Size, Sites.count(part.Size, pieceCount), Sites.sequence(#pieces * 7919 + 13))
	if #blocks == 1 then
		table.insert(pieces, record(part, part.CFrame, part.Size))
		return
	end
	local siblings = table.create(#blocks)
	for _, block in ipairs(blocks) do
		local piece = record(part, part.CFrame * CFrame.new(block.offset.X, block.offset.Y, block.offset.Z), block.size)
		piece.blockSize = block.size
		piece.siblings = siblings
		table.insert(pieces, piece)
		table.insert(siblings, #pieces)
	end
end

local function visit(parent, parts)
	for _, child in ipairs(parent:GetChildren()) do
		if not child:GetAttribute("Transformed") then
			if child:IsA("BasePart") and not child:IsA("Terrain") then
				table.insert(parts, child)
			end
			visit(child, parts)
		end
	end
end

function Pieces.parts(reactor)
	local parts = {}
	if reactor:IsA("BasePart") then
		table.insert(parts, reactor)
	end
	visit(reactor, parts)
	return parts
end

function Pieces.carry(pieces, own, origin, fullPose)
	local strikes = {}
	local slashes = {}
	for _, piece in ipairs(pieces) do
		if piece.strike then
			strikes[piece.strike] = true
		end
		if piece.slash then
			slashes[piece.slash] = true
		end
	end
	if fullPose then
		for _, piece in ipairs(pieces) do
			piece.rest = origin * own:ToObjectSpace(piece.rest)
		end
		for strike in pairs(strikes) do
			strike.origin = origin:PointToWorldSpace(own:PointToObjectSpace(strike.origin))
			strike.normal = origin:VectorToWorldSpace(own:VectorToObjectSpace(strike.normal))
			if strike.path then
				strike.path = Fissure.moved(Fissure.moved(strike.path, own, true), origin, false)
			end
		end
		for slash in pairs(slashes) do
			slash.origin = origin:PointToWorldSpace(own:PointToObjectSpace(slash.origin))
			slash.normal = origin:VectorToWorldSpace(own:VectorToObjectSpace(slash.normal))
			slash.heading = origin:VectorToWorldSpace(own:VectorToObjectSpace(slash.heading))
		end
		return
	end
	local shift = origin.Position - own.Position
	for _, piece in ipairs(pieces) do
		piece.rest = piece.rest + shift
	end
	for strike in pairs(strikes) do
		strike.origin = strike.origin + shift
		if strike.path then
			strike.path = Fissure.moved(strike.path, CFrame.new(shift), false)
		end
	end
	for slash in pairs(slashes) do
		slash.origin = slash.origin + shift
	end
end

function Pieces.collect(reactor, breakMode, pieceCount, shardsOf, leftOut)
	local pieces = {}
	for _, part in ipairs(Pieces.parts(reactor)) do
		if not (leftOut and leftOut(part)) then
			add(pieces, part, breakMode, pieceCount or 50, shardsOf)
		end
	end
	return pieces
end

return Pieces
