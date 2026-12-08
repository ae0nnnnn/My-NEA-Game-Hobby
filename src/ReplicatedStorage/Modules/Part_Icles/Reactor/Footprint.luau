--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Footprint  -  what one Impulse cracks of a ground's struck face (Reactor/Wounds), and the
	template each rectangle of it is cut from (Reactor/Patches). Numbers only, no instances.

	A round Force opens a square around its hit, PATCH_REACH Ranges to each side: a little past
	what it can move, so the pieces along the square's sides stay at rest, and two Forces
	farther apart than twice that along one axis of the face never share ground. A Linear Force
	that lies along the face opens a strip around its split's path (Reactor/Fissure).

	Footprint.of(ground, field, hitInPart, reach, seed) -> footprint
	    ground: { frame, size, face = { axis, side }, uAxis, vAxis } (Reactor/Wounds).
	    field: Force/Fields'. hitInPart: where the Force is, in the ground's space. reach: its
	    Range. seed: the split's path is drawn from it, the same for every ground and every
	    later crack of one Force at one place.
	    footprint = { minU, minV, maxU, maxV, area, reach, probes, line }: the rectangle of the
	    face, how far the crack's hairlines go, places just under the face to ask the field
	    at, and for a split its line (Reactor/Fissure.of), nil for a round crack.
	Footprint.reaches(footprint, rectangle) -> whether the crack moves any of that rectangle
	Footprint.job(ground, rectangle, footprint, hitInPart, seed, alone, pieces) -> job
	    The template one rectangle is cut from: { size, frame, hit, reach, count, seed, face,
	    line, whole, variant }. hit and line are in the template's own space. A rectangle that
	    is all of a round crack's square (alone = it is the footprint's only one) is whole: its
	    cut depends on nothing but its size, the Range, the count and `variant`, so
	    Reactor/Patches keeps it. A split is never whole: its path turns with its Force.
	    A rectangle of a blade's wound is carved, not cracked: its job has bladeFrame,
	    bladeSize and slash in the template's space, the cut's mode, and stands = true, since
	    what a blade leaves of the ground never moves (Reactor/Carve).
	    A round crack's rectangle gets its share of `pieces` by its area. A split's rectangles
	    all carry the whole count and the line's seed: its places are laid once along the
	    path, and each rectangle keeps those that fall in it (Reactor/Sites.cracks).
	Footprint.pieces(footprint, jobs) -> the pieces those jobs are expected to bring: every
	    place gives Sites.LAYERS of them, every job a base; a carved rectangle its one side
	    and, with Band, the most bits a cut gives
	Footprint.ofBlade(ground, blade, mode, room) -> footprint or nil
	    The wound of a Force with a Cut (Reactor/Blade): the rectangle of the face its blade
	    stands over, BLADE_MARGIN studs more to every side, so the blade ends inside the patch
	    and the patch stays in one piece with a gash in it. nil when there is no blade or it
	    does not come down into the ground. room: the pieces the budget still has room for;
	    with too little for a Band's debris the gash is cut as Halves. footprint = { minU,
	    minV, maxU, maxV, area, reach = 0, blade, mode, under }, under the blade's own rectangle.
	Footprint.bladePieces(mode) -> the pieces one cut of a blade may bring
]]

local Sites = require(script.Parent.Sites)
local Fissure = require(script.Parent.Fissure)
local Blade = require(script.Parent.Blade)
local Carve = require(script.Parent.Carve)
local Layers = require(script.Parent.Layers)

local Footprint = {}

Footprint.PATCH_REACH = 1.3
local STRIP_REACH = 2.2
local VARIANTS = 3
local SAME_LENGTH = 1e-3
local BLADE_MARGIN = 2
local LEAST_DEPTH = 0.05
local SIGNS = { -1, 1 }

function Footprint.ofBlade(ground, blade, mode, room)
	local size = ground.size
	if not blade or not Blade.touches(blade, ground.frame, size) then
		return nil
	end
	if mode == "Band" and room and room < 2 * Footprint.bladePieces(mode) then
		mode = "Halves"
	end
	local axis, side = ground.face.axis, ground.face.side
	local uAxis, vAxis = ground.uAxis, ground.vAxis
	local own = Blade.inPart(blade, ground.frame)
	local half = blade.size / 2
	local minU, minV, maxU, maxV = math.huge, math.huge, -math.huge, -math.huge
	local deepest = -math.huge
	for _, x in ipairs(SIGNS) do
		for _, y in ipairs(SIGNS) do
			for _, z in ipairs(SIGNS) do
				local corner = own:PointToWorldSpace(Vector3.new(x * half.X, y * half.Y, z * half.Z))
				minU = math.min(minU, corner[uAxis])
				maxU = math.max(maxU, corner[uAxis])
				minV = math.min(minV, corner[vAxis])
				maxV = math.max(maxV, corner[vAxis])
				deepest = math.max(deepest, size[axis] / 2 - corner[axis] * side)
			end
		end
	end
	if deepest < LEAST_DEPTH then
		return nil
	end
	return {
		minU = minU - BLADE_MARGIN, minV = minV - BLADE_MARGIN, maxU = maxU + BLADE_MARGIN, maxV = maxV + BLADE_MARGIN,
		area = (maxU - minU + 2 * BLADE_MARGIN) * (maxV - minV + 2 * BLADE_MARGIN),
		reach = 0,
		blade = blade,
		mode = mode,
		under = { minU = minU, minV = minV, maxU = maxU, maxV = maxV },
	}
end

function Footprint.of(ground, field, hitInPart, reach, seed)
	local size = ground.size
	local axis, side = ground.face.axis, ground.face.side
	local uAxis, vAxis = ground.uAxis, ground.vAxis
	local normal = Sites.alongFace(axis, 0, 0, side)
	local faceAt = normal * (size[axis] / 2)
	local line = Fissure.of(field, ground.frame, faceAt, normal, Sites.sequence(seed))
	if line then
		local least, most = Fissure.bounds(line.path)
		local margin = line.reach * STRIP_REACH
		local minU, maxU = least[uAxis] - margin, most[uAxis] + margin
		local minV, maxV = least[vAxis] - margin, most[vAxis] + margin
		line.seed = seed
		return {
			minU = minU, minV = minV, maxU = maxU, maxV = maxV,
			area = (maxU - minU) * (maxV - minV),
			reach = line.reach,
			probes = line.probes,
			line = line,
			uAxis = uAxis, vAxis = vAxis,
		}
	end
	local u, v = hitInPart[uAxis], hitInPart[vAxis]
	local half = reach * Footprint.PATCH_REACH
	return {
		minU = u - half, minV = v - half, maxU = u + half, maxV = v + half,
		area = 4 * half * half,
		reach = reach,
		probes = Sites.probes(size, axis, side, u, v, reach),
		u = u, v = v, half = half,
	}
end

local function awayFrom(rectangle, u, v)
	local awayU = math.max(rectangle.minU - u, 0, u - rectangle.maxU)
	local awayV = math.max(rectangle.minV - v, 0, v - rectangle.maxV)
	return math.sqrt(awayU * awayU + awayV * awayV)
end

function Footprint.reaches(footprint, rectangle)
	local under = footprint.under
	if under then
		return rectangle.minU < under.maxU and rectangle.maxU > under.minU and rectangle.minV < under.maxV and rectangle.maxV > under.minV
	end
	local line = footprint.line
	if not line then
		return awayFrom(rectangle, footprint.u, footprint.v) <= footprint.reach
	end
	for _, point in ipairs(line.path.points) do
		if awayFrom(rectangle, point[footprint.uAxis], point[footprint.vAxis]) <= line.reach then
			return true
		end
	end
	return false
end

function Footprint.job(ground, rectangle, footprint, hitInPart, seed, alone, pieces)
	local width = rectangle.maxU - rectangle.minU
	local height = rectangle.maxV - rectangle.minV
	local axis = ground.face.axis
	local centre = Sites.alongFace(axis, (rectangle.minU + rectangle.maxU) / 2, (rectangle.minV + rectangle.maxV) / 2, 0)
	local size = Sites.alongFace(axis, width, height, ground.size[axis])
	local layers = nil
	if ground.layers then
		layers = Layers.inPatch(ground, centre, size)
	end
	local blade = footprint.blade
	if blade then
		local patch = ground.frame * CFrame.new(centre.X, centre.Y, centre.Z)
		local ribbon, ribbonFrame = Blade.ribbonFor(blade, ground.frame, ground.size, patch:Inverse())
		return {
			size = size,
			frame = patch,
			layers = layers,
			face = ground.face,
			seed = seed,
			count = 2,
			bladeFrame = Blade.inPart(blade, patch),
			bladeSize = blade.size,
			ribbon = ribbon,
			ribbonFrame = ribbonFrame,
			always = true,
			slash = {
				origin = patch:PointToObjectSpace(blade.origin),
				normal = patch:VectorToObjectSpace(blade.normal),
				heading = patch:VectorToObjectSpace(blade.heading),
				kerf = blade.kerf,
			},
			mode = footprint.mode,
			stands = true,
		}
	end
	local wanted = math.max(math.floor(pieces * width * height / footprint.area + 0.5), 2)
	local job = {
		size = size,
		frame = ground.frame * CFrame.new(centre.X, centre.Y, centre.Z),
		hit = hitInPart - centre,
		reach = footprint.reach,
		count = Sites.count(size, wanted),
		seed = seed,
		face = ground.face,
		layers = layers,
	}
	local line = footprint.line
	if line then
		job.count = Sites.count(size, pieces)
		job.line = { path = Fissure.moved(line.path, CFrame.new(centre.X, centre.Y, centre.Z), true), reach = line.reach, seed = line.seed }
		return job
	end
	local side = 2 * footprint.half
	local skinned = false
	for _, share in ipairs(layers or {}) do
		skinned = skinned or share.skin ~= nil
	end
	if alone and not skinned and math.abs(width - side) < SAME_LENGTH and math.abs(height - side) < SAME_LENGTH then
		job.whole = true
		job.variant = math.floor(seed / 4) % VARIANTS
		job.hit = Sites.alongFace(axis, 0, 0, ground.face.side * ground.size[axis] / 2)
	end
	return job
end

function Footprint.bladePieces(mode)
	if mode == "Band" then
		return 1 + Carve.MOST_BITS
	end
	return 1
end

function Footprint.pieces(footprint, jobs)
	if footprint.blade then
		local carved = 0
		for _, job in ipairs(jobs) do
			if job.layers then
				carved += #job.layers
			else
				carved += 1
			end
		end
		return carved * Footprint.bladePieces(footprint.mode)
	end
	local bases = #jobs
	local places = 0
	for _, job in ipairs(jobs) do
		if footprint.line then
			places = math.max(places, job.count)
		else
			places += job.count
		end
	end
	return places * Sites.LAYERS + bases
end

return Footprint
