--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Fissure  -  a crack that runs along a line: what a Linear Force splits cracked ground into
	(Shard Pattern "Cracks"). Maths on Vector3 and CFrame values only, no instances.

	A round crack is rings of pieces around its hit. A split is the same rings drawn out along
	a path: a strip of pieces that sinks, lips beside it that are heaved, hairlines beyond.
	The path is the Force's line laid on the struck face and roughened, so a split wanders as a
	crack does; and it is a leaf, narrow where it starts, widest before its middle, a point at
	its end.

	Fissure.CRATER, Fissure.RIM
	    The shares of a crack's reach that are its crater and its rim. A round crack's reach is
	    its radius, a split's is how far its hairlines lie to either side of its path.
	    Reactor/Crack poses a piece by them; the rows of a split are laid by them.
	Fissure.reach(width, length) -> the reach of a split whose strip is `width` studs across at
	    its widest; never a thinner strip than LEAST_WIDTH of the split's length
	Fissure.of(field, frame, faceAt, normal, random) -> line or nil
	    field: Force/Fields'. frame: the part's. faceAt: any point of the struck face, normal:
	    that face's outward unit normal, both in the part's space. nil for any shape but Linear,
	    and for a line that points into the face more than along it: that is a round crack.
	    line = { path, reach, probes }: probes are places just under the face along the
	    Force's own straight line, to ask its field at.
	Fissure.path(start, along, normal, length, random) -> path
	    path = { points, run, length, normal }: points on one plane, run[index] the length up
	    to points[index]. Roughened by midpoint displacement: WANDER of the length at most.
	Fissure.moved(path, frame, toObject) -> the same path in another space: through `frame`
	    into the world, or with toObject out of the world into the frame's own space
	Fissure.at(path, share) -> position, direction     share 0 at the start, 1 at the end
	Fissure.from(path, position) -> away, share, outward
	    how far the position (laid onto the path's plane) is from the path, the share of the
	    way along its nearest place is, and the unit direction from that place out to it
	Fissure.leaf(share) -> 0 to 1: how wide the split is there, of its widest
	Fissure.places(count, path, reach, runOn, random, inside) -> { Vector3 }
	    about `count` places for the points of a split: rows along both sides of the path (the
	    strip, the lips, the hairlines, long pieces out to runOn times the reach), rubble in
	    the strip, a few round both ends so the strip stops there. inside(position) keeps one.
	Fissure.bounds(path) -> least, most: the corners of the box the path lies in
]]

local Fissure = {}

Fissure.CRATER = 0.42
Fissure.RIM = 0.71

local LEAST_WIDTH = 0.03
local WANDER = 0.045
local LEVELS = 4
local FLAT_LEAST = 0.3
local PROBE_DEPTH = 0.5
local PROBE_SHARES = { 0.05, 0.25, 0.5, 0.75, 0.95 }
local RUBBLE_SHARE = 0.1
local RUBBLE_FROM = 0.1
local RUBBLE_SPAN = 0.7
local ROW_WIDTH = 5
local LIP_WEIGHT = 0.75
local HAIR_WEIGHT = 0.5
local FAR_WEIGHT = 0.3
local CAPS = { { 0.6, 0 }, { 1.0, -0.9 }, { 1.0, 0.9 }, { 1.7, -0.5 }, { 1.7, 0.5 } }
local TINY = 1e-4

function Fissure.reach(width, length)
	return math.max(width / 2, length * LEAST_WIDTH) / Fissure.CRATER
end

function Fissure.path(start, along, normal, length, random)
	local side = normal:Cross(along)
	local points = { start, start + along * length }
	local sway = length * WANDER
	for _ = 1, LEVELS do
		local finer = {}
		for index = 1, #points - 1 do
			table.insert(finer, points[index])
			table.insert(finer, (points[index] + points[index + 1]) / 2 + side * ((random() * 2 - 1) * sway))
		end
		table.insert(finer, points[#points])
		points = finer
		sway /= 2
	end
	local run = { 0 }
	for index = 2, #points do
		run[index] = run[index - 1] + (points[index] - points[index - 1]).Magnitude
	end
	return { points = points, run = run, length = run[#run], normal = normal }
end

function Fissure.moved(path, frame, toObject)
	local points = table.create(#path.points)
	for index, point in ipairs(path.points) do
		if toObject then
			points[index] = frame:PointToObjectSpace(point)
		else
			points[index] = frame:PointToWorldSpace(point)
		end
	end
	local normal = path.normal
	if toObject then
		normal = frame:VectorToObjectSpace(normal)
	else
		normal = frame:VectorToWorldSpace(normal)
	end
	return { points = points, run = path.run, length = path.length, normal = normal }
end

function Fissure.at(path, share)
	local target = math.clamp(share, 0, 1) * path.length
	local points, run = path.points, path.run
	local index = 2
	while index < #points and run[index] < target do
		index += 1
	end
	local first, second = points[index - 1], points[index]
	local span = run[index] - run[index - 1]
	local direction = (second - first) / span
	return first + direction * (target - run[index - 1]), direction
end

function Fissure.from(path, position)
	local normal = path.normal
	local points, run = path.points, path.run
	local flat = position - normal * (position - points[1]):Dot(normal)
	local least, share, outward = math.huge, 0, nil
	for index = 2, #points do
		local first = points[index - 1]
		local step = points[index] - first
		local span = step.Magnitude
		local along = math.clamp((flat - first):Dot(step) / (span * span), 0, 1)
		local off = flat - (first + step * along)
		local away = off.Magnitude
		if away < least then
			least = away
			share = (run[index - 1] + span * along) / path.length
			if away > TINY then
				outward = off / away
			else
				outward = normal:Cross(step / span)
			end
		end
	end
	return least, share, outward
end

function Fissure.leaf(share)
	local rise = math.clamp(share / 0.4, 0, 1)
	local fall = math.clamp((1 - share) / 0.6, 0, 1)
	return 0.3 + 0.7 * math.sin(rise * math.pi / 2) * math.sin(fall * math.pi / 2) ^ 0.8
end

function Fissure.places(count, path, reach, runOn, random, inside)
	local normal = path.normal
	local places = {}
	local function add(position)
		if inside(position) then
			table.insert(places, position)
		end
	end

	local rubble = math.floor(count * RUBBLE_SHARE)
	for _ = 1, rubble do
		local share = RUBBLE_FROM + random() * RUBBLE_SPAN
		local position, direction = Fissure.at(path, share)
		local off = (random() * 2 - 1) * reach * Fissure.CRATER * Fissure.leaf(share) * 0.8
		add(position + normal:Cross(direction) * off)
	end

	local rows = {}
	local stripRows = math.clamp(math.ceil(reach * Fissure.CRATER / ROW_WIDTH), 1, 3)
	for row = 1, stripRows do
		table.insert(rows, { offset = (row - 0.5) / stripRows * Fissure.CRATER, weight = 1 })
	end
	table.insert(rows, { offset = (Fissure.CRATER + Fissure.RIM) / 2, weight = LIP_WEIGHT })
	table.insert(rows, { offset = (Fissure.RIM + 1) / 2, weight = HAIR_WEIGHT })
	table.insert(rows, { offset = (1 + runOn) / 2, weight = FAR_WEIGHT, straight = true })
	local weights = 0
	for _, row in ipairs(rows) do
		weights += row.weight * 2
	end
	local left = math.max(count - rubble - #CAPS * 2, #rows * 4)
	for _, row in ipairs(rows) do
		for side = -1, 1, 2 do
			local along = math.max(2, math.round(left * row.weight / weights))
			local phase = random()
			for step = 1, along do
				local share = (step - 1 + 0.1 + phase * 0.8) / along
				local position, direction = Fissure.at(path, share)
				local width = reach
				if not row.straight then
					width *= Fissure.leaf(share)
				end
				local off = side * row.offset * width * (1 + (random() - 0.5) * 0.3)
				add(position + normal:Cross(direction) * off)
			end
		end
	end

	for _, ending in ipairs({ { share = 0, turned = -1 }, { share = 1, turned = 1 } }) do
		local position, direction = Fissure.at(path, ending.share)
		local ahead = direction * ending.turned
		local across = normal:Cross(ahead)
		local width = math.max(reach * Fissure.leaf(ending.share), reach * 0.5)
		for _, cap in ipairs(CAPS) do
			local angle = cap[2] + (random() - 0.5) * 0.3
			add(position + (ahead * math.cos(angle) + across * math.sin(angle)) * (cap[1] * width))
		end
	end
	return places
end

function Fissure.bounds(path)
	local least, most = path.points[1], path.points[1]
	for _, point in ipairs(path.points) do
		least = Vector3.new(math.min(least.X, point.X), math.min(least.Y, point.Y), math.min(least.Z, point.Z))
		most = Vector3.new(math.max(most.X, point.X), math.max(most.Y, point.Y), math.max(most.Z, point.Z))
	end
	return least, most
end

function Fissure.of(field, frame, faceAt, normal, random)
	if field.shape ~= "Linear" then
		return nil
	end
	local heading = frame:VectorToObjectSpace(field.origin.LookVector)
	local flat = heading - normal * heading:Dot(normal)
	local share = flat.Magnitude
	if share < FLAT_LEAST then
		return nil
	end
	local along = flat / share
	local origin = frame:PointToObjectSpace(field.origin.Position)
	local onFace = origin - normal * (origin - faceAt):Dot(normal)
	local length = (field.range - field.inner) * share
	if length <= 0 then
		return nil
	end
	local start = onFace + along * (field.inner * share)
	local probes = {}
	for _, at in ipairs(PROBE_SHARES) do
		table.insert(probes, start + along * (length * at) - normal * PROBE_DEPTH)
	end
	return {
		path = Fissure.path(start, along, normal, length, random),
		reach = Fissure.reach(field.halfWidth * 2, length),
		probes = probes,
	}
end

return Fissure
