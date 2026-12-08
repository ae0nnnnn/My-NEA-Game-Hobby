--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Dice  -  a box as a grid of blocks: what a part of a Reactor breaks into with Break =
	"Blocks". Numbers only, no instances.

	Dice.grid(size, pieces) -> countX, countY, countZ
	    how many blocks along each axis: the grid whose blocks are nearest to cubes and whose
	    number is nearest to `pieces`. A count can rarely be met exactly (50 in a cube is
	    3 x 4 x 4 = 48). An axis too short for a cube of its own is not cut, and the others are
	    cut the finer for it. Never more than Dice.MAX_BLOCKS.
	Dice.cut(size, pieces, random) -> { { offset = Vector3, size = Vector3 }, ... }
	    that grid as blocks that fill the box exactly, for a part that is a plain box. Each
	    axis is cut by planes that run through the whole box, spaced evenly and then shifted a
	    little, so the blocks are an uneven grid: every block touches its neighbours face to
	    face and nothing overlaps or is left out. offset is a block's centre in the box's own
	    space. random gives 0 to 1; the same sequence gives the same blocks.
	Dice.centres(size, pieces) -> { Vector3 }
	    the middles of that grid's cells, evenly spaced: the points the engine cuts a part that
	    is NOT a plain box around (Reactor/Shards). Each fragment is the part of the shape nearest
	    its point, which for an even grid is a cube.
]]

local Dice = {}

Dice.MAX_BLOCKS = 240
local SHIFT = 0.22
local UNCUT_UNDER = 0.75
local SHAPE_WEIGHT = 0.25

local AXES = { "X", "Y", "Z" }

local function planes(length, count, random)
	local edges = table.create(count + 1)
	local step = length / count
	edges[1] = -length / 2
	for cut = 1, count - 1 do
		edges[cut + 1] = -length / 2 + step * (cut + (random() * 2 - 1) * SHIFT)
	end
	edges[count + 1] = length / 2
	return edges
end

local function cubeEdge(size, pieces)
	local cut = { X = true, Y = true, Z = true }
	local edge = 0
	for _ = 1, #AXES do
		local measure = 1
		local axes = 0
		for _, axis in ipairs(AXES) do
			if cut[axis] then
				measure *= size[axis]
				axes += 1
			end
		end
		if axes == 0 then
			break
		end
		edge = (measure / pieces) ^ (1 / axes)
		local dropped = false
		for _, axis in ipairs(AXES) do
			if cut[axis] and size[axis] < edge * UNCUT_UNDER then
				cut[axis] = false
				dropped = true
			end
		end
		if not dropped then
			break
		end
	end
	return edge, cut
end

local function choices(length, edge, isCut)
	if not isCut then
		return { 1 }
	end
	local nearest = math.max(math.round(length / edge), 1)
	local list = {}
	for count = math.max(nearest - 1, 1), nearest + 1 do
		table.insert(list, count)
	end
	return list
end

function Dice.grid(size, pieces)
	pieces = math.clamp(math.floor(pieces), 1, Dice.MAX_BLOCKS)
	local edge, cut = cubeEdge(size, pieces)
	local bestX, bestY, bestZ = 1, 1, 1
	local bestScore = math.huge
	for _, countX in ipairs(choices(size.X, edge, cut.X)) do
		for _, countY in ipairs(choices(size.Y, edge, cut.Y)) do
			for _, countZ in ipairs(choices(size.Z, edge, cut.Z)) do
				local total = countX * countY * countZ
				if total <= Dice.MAX_BLOCKS then
					local longest, shortest = 0, math.huge
					local counts = { X = countX, Y = countY, Z = countZ }
					for _, axis in ipairs(AXES) do
						if cut[axis] then
							local length = size[axis] / counts[axis]
							longest = math.max(longest, length)
							shortest = math.min(shortest, length)
						end
					end
					local offCube = 0
					if longest > 0 then
						offCube = longest / shortest - 1
					end
					local score = math.abs(total - pieces) / pieces + SHAPE_WEIGHT * offCube
					if score < bestScore then
						bestX, bestY, bestZ = countX, countY, countZ
						bestScore = score
					end
				end
			end
		end
	end
	return bestX, bestY, bestZ
end

function Dice.cut(size, pieces, random)
	local countX, countY, countZ = Dice.grid(size, pieces)
	local edgesX = planes(size.X, countX, random)
	local edgesY = planes(size.Y, countY, random)
	local edgesZ = planes(size.Z, countZ, random)
	local blocks = table.create(countX * countY * countZ)
	for x = 1, countX do
		for y = 1, countY do
			for z = 1, countZ do
				table.insert(blocks, {
					offset = Vector3.new((edgesX[x] + edgesX[x + 1]) / 2, (edgesY[y] + edgesY[y + 1]) / 2, (edgesZ[z] + edgesZ[z + 1]) / 2),
					size = Vector3.new(edgesX[x + 1] - edgesX[x], edgesY[y + 1] - edgesY[y], edgesZ[z + 1] - edgesZ[z]),
				})
			end
		end
	end
	return blocks
end

function Dice.centres(size, pieces)
	local countX, countY, countZ = Dice.grid(size, pieces)
	local centres = table.create(countX * countY * countZ)
	for x = 1, countX do
		for y = 1, countY do
			for z = 1, countZ do
				table.insert(centres, Vector3.new(
					((x - 0.5) / countX - 0.5) * size.X,
					((y - 0.5) / countY - 0.5) * size.Y,
					((z - 0.5) / countZ - 0.5) * size.Z
				))
			end
		end
	end
	return centres
end

return Dice
