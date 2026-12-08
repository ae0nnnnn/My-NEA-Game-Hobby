--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Sites  -  the points a part is broken around (Break = "Shards"): the engine cuts one shard per point,
	the solid nearer to it than to any other (a Voronoi cell). Numbers only. Points and `hit` are
	offsets in the part's own space; `random` gives 0..1, the same sequence the same points.
	  Sites.count(size, pieces) -> points for a part (held to Sites.MAX and LEAST_VOLUME; under 2: no cut)
	  Sites.even(size, count, random), Sites.aroundHit(size, count, hit, random) -> { Vector3 }
	  Sites.hitIn(size, point), Sites.face(size, point) -> axis, side (of faces about as near, the largest)
	  Sites.faceAxes(axis), Sites.underFace(size, axis, side, u, v, depth), Sites.alongFace(axis, u, v, normal)
	  Sites.probes(size, axis, side, u, v, reach) -> places under a face to ask a Force's field at
	  Sites.cracks(size, count, hit, reach, random, options) -> { Vector3 }, strike, split
	      Cracked ground: a crust's points in rings around the hit (rubble, forking cracks, long
	      pieces past the reach); a crust of LEAST_LAYERED or more gets two staggered points a place.
	      strike = { origin, normal, reach, crust }; split = { inCrust, inBase }, the two points that
	      cut crust from base (nil for a part too thin). options: face = { axis, side }; fill (the
	      face is cut whatever the rings give it); crust (keep a first cut's); line = { path, reach,
	      seed } (a Linear Force's split: places along the path, one layout for every part it crosses).
	  Sites.LAYERS, Sites.RUN_ON, Sites.sequence(seed) -> random, Sites.seedAt(point) -> seed
]]

local Fissure = require(script.Parent.Fissure)

local Sites = {}

Sites.MAX = 240
Sites.LAYERS = 2
local LEAST_VOLUME = 0.125
local INSET = 0.95
local NEAR_SHARE = 0.7
local NEAR_REACH = 0.4
local CROWDING = 0.6

local AXES = { "X", "Y", "Z" }
local SIDES = { 1, -1 }
local FACE_SLACK = 0.25
local RUBBLE_SHARE = 0.1
local RUBBLE_REACH = 0.12
local BAND_CROWDING = 1.3
local FORK_AT = 2.4
local UNEVEN = 0.3
local ACROSS = 0.3
local RUN_ON = 1.9
Sites.RUN_ON = RUN_ON
local MOST_BANDS = 14
local CRUST_REACH_SHARE = 0.075
local LEAST_CRUST = 0.5
local CRUST_SHARE = 0.45
local LEAST_LAYERED = 1
local UPPER = 0.28
local LOWER = 0.72
local STAGGER = 0.3

function Sites.sequence(seed)
	local state = seed % 2147483647
	return function()
		state = (state * 48271 + 11) % 2147483647
		return state / 2147483647
	end
end

function Sites.seedAt(point)
	return math.floor(math.abs(point.X * 31.7 + point.Y * 57.3 + point.Z * 17.1) * 1000) % 2147483646 + 1
end

function Sites.count(size, pieces)
	local wanted = math.floor(math.min(pieces, Sites.MAX))
	local room = math.floor(size.X * size.Y * size.Z / LEAST_VOLUME)
	return math.max(math.min(wanted, room), 0)
end

local function anywhere(size, random)
	return Vector3.new((random() - 0.5) * size.X, (random() - 0.5) * size.Y, (random() - 0.5) * size.Z) * INSET
end

function Sites.even(size, count, random)
	local points = table.create(count)
	for index = 1, count do
		points[index] = anywhere(size, random)
	end
	return points
end

function Sites.hitIn(size, point)
	local half = size / 2
	return Vector3.new(math.clamp(point.X, -half.X, half.X), math.clamp(point.Y, -half.Y, half.Y), math.clamp(point.Z, -half.Z, half.Z))
end

function Sites.aroundHit(size, count, hit, random)
	local points = table.create(count)
	local reach = math.max(size.X, size.Y, size.Z) * NEAR_REACH
	local near = math.floor(count * NEAR_SHARE)
	for index = 1, count do
		if index > near then
			points[index] = anywhere(size, random)
		else
			local direction = Vector3.new(random() - 0.5, random() - 0.5, random() - 0.5)
			if direction.Magnitude < 1e-4 then
				direction = Vector3.new(0, 1, 0)
			end
			local offset = hit + direction.Unit * (reach * random() ^ CROWDING)
			points[index] = Sites.hitIn(size, offset) * INSET
		end
	end
	return points
end

local function faceDistance(size, point, axis, side)
	local squared = (point[axis] - side * size[axis] / 2) ^ 2
	for _, other in ipairs(AXES) do
		if other ~= axis then
			local past = math.max(math.abs(point[other]) - size[other] / 2, 0)
			squared += past * past
		end
	end
	return math.sqrt(squared)
end

function Sites.face(size, point)
	local bestAxis, bestSide = "Y", 1
	local least, bestArea = math.huge, 0
	for _, axis in ipairs(AXES) do
		local area = size.X * size.Y * size.Z / size[axis]
		for _, side in ipairs(SIDES) do
			local distance = faceDistance(size, point, axis, side)
			local clearlyNearer = distance < least * (1 - FACE_SLACK)
			local asNearAndLarger = distance <= least * (1 + FACE_SLACK) and area > bestArea
			if clearlyNearer or asNearAndLarger then
				bestAxis, bestSide = axis, side
				least, bestArea = distance, area
			end
		end
	end
	return bestAxis, bestSide
end

local function faceAxes(axis)
	if axis == "X" then
		return "Y", "Z"
	elseif axis == "Y" then
		return "X", "Z"
	end
	return "X", "Y"
end

local function underFace(size, axis, side, u, v, depth)
	local along = side * (size[axis] / 2 - depth)
	if axis == "X" then
		return Vector3.new(along, u, v)
	elseif axis == "Y" then
		return Vector3.new(u, along, v)
	end
	return Vector3.new(u, v, along)
end

local function nextIn(angles, index)
	local following = angles[index % #angles + 1]
	if following <= angles[index] then
		following += 2 * math.pi
	end
	return following
end

local function rings(count, hitU, hitV, reach, random, inside)
	local places = {}
	local function add(u, v)
		if inside(u, v) then
			table.insert(places, { u, v })
		end
	end

	local rubble = math.floor(count * RUBBLE_SHARE)
	for _ = 1, rubble do
		local angle = random() * 2 * math.pi
		local radius = reach * RUBBLE_REACH * math.sqrt(random())
		add(hitU + math.cos(angle) * radius, hitV + math.sin(angle) * radius)
	end

	local cracksAtHit = math.clamp(math.round(math.sqrt(count) * 0.9), 6, 16) + math.floor(random() * 3)
	local angles = {}
	local turn = random() * 2 * math.pi
	for index = 1, cracksAtHit do
		angles[index] = turn + (index - 1 + (random() - 0.5) * 2 * UNEVEN) / cracksAtHit * 2 * math.pi
	end

	local function edges(band, bands)
		local inner = reach * (RUBBLE_REACH + (1 - RUBBLE_REACH) * ((band - 1) / bands) ^ BAND_CROWDING)
		local outer = reach * (RUBBLE_REACH + (1 - RUBBLE_REACH) * (band / bands) ^ BAND_CROWDING)
		return inner, outer
	end
	local function cost(bands)
		local total = 0
		local across = cracksAtHit
		for band = 1, bands do
			local inner, outer = edges(band, bands)
			if math.pi * (inner + outer) / across > FORK_AT * (outer - inner) then
				across *= 2
			end
			total += across
		end
		return total + across
	end
	local bands = 1
	while bands < MOST_BANDS and cost(bands + 1) <= count - rubble do
		bands += 1
	end

	for band = 1, bands + 1 do
		local inner, outer = edges(math.min(band, bands), bands)
		if band > bands then
			inner = reach
			outer = reach * RUN_ON
		end
		local depth = outer - inner
		if band <= bands and math.pi * (inner + outer) / #angles > FORK_AT * depth then
			local forked = {}
			for index, angle in ipairs(angles) do
				table.insert(forked, angle)
				table.insert(forked, angle + (nextIn(angles, index) - angle) * (0.5 + (random() - 0.5) * 0.3))
			end
			angles = forked
		end
		for index, angle in ipairs(angles) do
			local along = (angle + nextIn(angles, index)) / 2
			local radius = (inner + outer) / 2 + (random() - 0.5) * 2 * ACROSS * depth
			add(hitU + math.cos(along) * radius, hitV + math.sin(along) * radius)
		end
	end
	return places
end

local SPREAD_JITTER = 0.25
local function spread(count, halfU, halfV, random)
	local columns = math.clamp(math.round(math.sqrt(count * halfU / halfV)), 1, count)
	local rows = math.max(math.round(count / columns), 1)
	local places = {}
	for row = 1, rows do
		for column = 1, columns do
			local u = (2 * (column - 0.5 + (random() - 0.5) * 2 * SPREAD_JITTER) / columns - 1) * halfU * INSET
			local v = (2 * (row - 0.5 + (random() - 0.5) * 2 * SPREAD_JITTER) / rows - 1) * halfV * INSET
			table.insert(places, { u, v })
		end
	end
	return places
end

local function layered(places, crust, halfU, halfV, random, lay)
	local points = {}
	if crust < LEAST_LAYERED then
		for _, place in ipairs(places) do
			table.insert(points, lay(place[1], place[2], crust / 2))
		end
		return points
	end
	local limitU, limitV = halfU * INSET, halfV * INSET
	for index, place in ipairs(places) do
		local gap = 2 * math.max(halfU, halfV)
		for other, candidate in ipairs(places) do
			if other ~= index then
				gap = math.min(gap, math.sqrt((candidate[1] - place[1]) ^ 2 + (candidate[2] - place[2]) ^ 2))
			end
		end
		local angle = random() * 2 * math.pi
		local du = math.cos(angle) * gap * STAGGER
		local dv = math.sin(angle) * gap * STAGGER
		table.insert(points, lay(math.clamp(place[1] + du, -limitU, limitU), math.clamp(place[2] + dv, -limitV, limitV), crust * UPPER))
		table.insert(points, lay(math.clamp(place[1] - du, -limitU, limitU), math.clamp(place[2] - dv, -limitV, limitV), crust * LOWER))
	end
	return points
end

Sites.faceAxes = faceAxes
Sites.underFace = underFace

function Sites.alongFace(axis, u, v, normal)
	if axis == "X" then
		return Vector3.new(normal, u, v)
	elseif axis == "Y" then
		return Vector3.new(u, normal, v)
	end
	return Vector3.new(u, v, normal)
end

local PROBE_DEPTH = 0.5

function Sites.probes(size, axis, side, u, v, reach)
	local points = { underFace(size, axis, side, u, v, PROBE_DEPTH) }
	for ring = 1, 3 do
		local radius = reach * ring * 0.3
		for step = 1, 8 do
			local angle = step / 8 * 2 * math.pi
			table.insert(points, underFace(size, axis, side, u + math.cos(angle) * radius, v + math.sin(angle) * radius, PROBE_DEPTH))
		end
	end
	return points
end

function Sites.cracks(size, count, hit, reach, random, options)
	local face = options and options.face
	local fill = options and options.fill
	local line = options and options.line
	local axis, side = Sites.face(size, hit)
	if face then
		axis, side = face.axis, face.side
	end
	local uAxis, vAxis = faceAxes(axis)
	local halfU, halfV = size[uAxis] / 2, size[vAxis] / 2
	local hitU, hitV = hit[uAxis], hit[vAxis]
	local function inside(u, v)
		return math.abs(u) < halfU * INSET and math.abs(v) < halfV * INSET
	end

	local crustReach = reach
	if line then
		reach = line.reach
		crustReach = line.path.length
		local middle = Fissure.at(line.path, 0.5)
		hitU, hitV = middle[uAxis], middle[vAxis]
	else
		local farthest = math.sqrt((math.abs(hitU) + halfU) ^ 2 + (math.abs(hitV) + halfV) ^ 2)
		reach = math.min(reach, farthest / 1.2)
		crustReach = reach
	end

	local thickness = size[axis]
	local crust = math.min(math.max(crustReach * CRUST_REACH_SHARE, LEAST_CRUST), thickness * CRUST_SHARE)
	if options and options.crust then
		crust = options.crust
	end
	local split = nil
	if crust >= LEAST_CRUST then
		local apart = math.min(crust, thickness - crust) / 2
		local u = math.clamp(hitU, -halfU * INSET, halfU * INSET)
		local v = math.clamp(hitV, -halfV * INSET, halfV * INSET)
		split = {
			inCrust = underFace(size, axis, side, u, v, crust - apart),
			inBase = underFace(size, axis, side, u, v, crust + apart),
		}
	else
		crust = thickness
	end
	if crust >= LEAST_LAYERED then
		count = math.min(count, Sites.MAX // Sites.LAYERS)
	end

	local seed = math.floor(random() * 2147483645) + 1
	local places = {}
	local spare = count
	if line then
		local along = Fissure.places(count, line.path, reach, RUN_ON, Sites.sequence(line.seed or seed), function(position)
			return inside(position[uAxis], position[vAxis])
		end)
		for index, position in ipairs(along) do
			places[index] = { position[uAxis], position[vAxis] }
		end
		spare = 2
	else
		places = rings(count, hitU, hitV, reach, Sites.sequence(seed), inside)
		local asked = count
		for _ = 1, 16 do
			if #places >= count * 0.95 then
				break
			end
			asked = math.ceil(asked * 1.12)
			local more = rings(asked, hitU, hitV, reach, Sites.sequence(seed), inside)
			if #more > count then
				break
			end
			places = more
		end
	end
	if fill and #places < 2 then
		places = spread(math.max(spare, 2), halfU, halfV, Sites.sequence(seed))
	end
	local points = layered(places, crust, halfU, halfV, Sites.sequence(seed + 7), function(u, v, depth)
		return underFace(size, axis, side, u, v, depth)
	end)

	local strike = {
		origin = underFace(size, axis, side, hitU, hitV, 0),
		normal = underFace(Vector3.new(2, 2, 2), axis, side, 0, 0, 0),
		reach = reach,
		crust = crust,
	}
	if line then
		strike.path = line.path
	end
	return points, strike, split
end

return Sites
