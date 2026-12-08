--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Blade: the cut of a Linear Force that has a Cut (Force/init: record.cut). Vector3 and CFrame
	maths only, no instances.

	The blade is the Force's box (Width x Height, from Inner to Range along its heading). The cut
	goes across the thinner of Width and Height; that thinner side is the kerf, and where the box
	ends inside a part the cut ends too (Reactor/Carve).

	Blade.of(field, cut) -> blade, or nil for a non-Linear shape or a blade with no length
	  blade = { frame, size, origin, heading, normal, across, kerf }
	    frame, size  the box in the world (X width, Y height, Z length)
	    origin       a point of the cut's plane
	    heading      unit way the Force heads, in the plane
	    normal       the plane's unit normal (the box's thinner side)
	    across       unit way across the blade, in the plane
	    kerf         the cut's width, never under LEAST_KERF
	  With cut.noise over 0 the cut is jagged: a zig-zag ribbon along one way of the blade
	  (Blade.ribbonFor picks lengthwise or crosswise), a joint every cut.noiseScale studs (at most
	  MOST_JOINTS), straying up to cut.noise but held to STEEPEST of the stretch between joints.
	  blade.size then holds either ribbon (wider by blade.stray) and blade.flat is the clean box.
	Blade.ribbon(blade, lengthwise) -> nil for a clean blade, else
	  { key, lengthwise, tool, frames, straight, length, stray, joints, step, flat }: a box of size
	  `tool` set at each of `frames` (in blade.frame space), joined up and stretched to `length`
	  along axis `straight`, is the cutter. key is the Force's cut table (Reactor/Ribbon caches by it).
	Blade.ribbonFor(blade, frame, size, toSpace) -> ribbon in `toSpace`, or nil for a clean blade
	  Lengthwise when the blade runs farther through the box along its heading than across it.
	  Asked with the whole part's box so all its pieces share one surface.
	Blade.touches(blade, frame, size) -> whether the blade's box meets the box `size` at `frame`
	Blade.side(blade, position) -> 1 where the normal points, -1 on the other side
	Blade.slope(blade) -> over, downhill, sine, cosine
	  over      side (1 or -1) lying on top of the cut, 0 for an upright cut
	  downhill  unit way down the cut's slope, in the plane; nil for an upright or level cut
	  sine, cosine  of the angle between the cut and level ground
	Blade.inPart(blade, frame) -> the blade's frame in the space of a part at `frame`
]]

local Sites = require(script.Parent.Sites)

local Blade = {}

local LEAST_KERF = 0.1
local LEAST_NOISE = 0.01
local LEAST_GRAIN = 0.5
local MOST_JOINTS = 96
local STEEPEST = 0.9
local THICKER = 1.25
local OWN_SHARE = 0.65
local WANDER = 4
local TOOL_DEPTH = 0.05
local SWEPT_LENGTH = 8
local SIGNS = { -1, 1 }
local UPRIGHT = 0.05
local LEVEL = 0.02
local TINY = 1e-6

local UP = Vector3.new(0, 1, 0)

local X_AXIS = Vector3.new(1, 0, 0)
local Y_AXIS = Vector3.new(0, 1, 0)
local Z_AXIS = Vector3.new(0, 0, 1)

local function jointsOf(length, grain)
	local count = math.clamp(math.ceil(length / grain), 1, MOST_JOINTS)
	return count, length / count
end

local function straysOf(count, amount, random)
	local knots = {}
	for knot = 0, math.ceil(count / WANDER) + 1 do
		knots[knot] = random() * 2 - 1
	end
	local strays = table.create(count + 1)
	for joint = 0, count do
		local at = joint / WANDER
		local low = math.floor(at)
		local wander = knots[low] + (knots[low + 1] - knots[low]) * (at - low)
		strays[joint + 1] = (OWN_SHARE * (random() * 2 - 1) + (1 - OWN_SHARE) * wander) * amount
	end
	return strays
end

function Blade.of(field, cut)
	if field.shape ~= "Linear" then
		return nil
	end
	local length = field.range - field.inner
	if length <= 0 then
		return nil
	end
	local origin = field.origin
	local width = field.halfWidth * 2
	local height = field.halfHeight * 2
	local normal = origin.RightVector
	local across = origin.UpVector
	local thinIsWidth = true
	if height < width then
		thinIsWidth = false
		normal = origin.UpVector
		across = origin.RightVector
		height = math.max(height, LEAST_KERF)
		width = math.max(width, height)
	else
		width = math.max(width, LEAST_KERF)
		height = math.max(height, width)
	end
	local blade = {
		frame = origin * CFrame.new(0, 0, -(field.inner + field.range) / 2),
		size = Vector3.new(width, height, length),
		origin = origin.Position,
		heading = origin.LookVector,
		normal = normal,
		across = across,
		kerf = math.min(width, height),
		thinIsWidth = thinIsWidth,
	}
	if cut and (cut.noise or 0) > LEAST_NOISE then
		local grain = math.max(cut.noiseScale or 0, LEAST_GRAIN)
		local _, alongStep = jointsOf(length, grain)
		local _, acrossStep = jointsOf(math.max(width, height), grain)
		blade.key = cut
		blade.noise = cut.noise
		blade.grain = grain
		blade.flat = blade.size
		blade.ribbons = {}
		blade.stray = math.min(cut.noise, STEEPEST * math.max(alongStep, acrossStep))
		if blade.thinIsWidth then
			blade.size += Vector3.new(2 * blade.stray, 0, 0)
		else
			blade.size += Vector3.new(0, 2 * blade.stray, 0)
		end
	end
	return blade
end

function Blade.ribbon(blade, lengthwise)
	if not blade.noise then
		return nil
	end
	local kept = blade.ribbons[lengthwise]
	if kept then
		return kept
	end
	local flat = blade.flat
	local thin, across, acrossName, wide = Y_AXIS, X_AXIS, "X", flat.X
	if blade.thinIsWidth then
		thin, across, acrossName, wide = X_AXIS, Y_AXIS, "Y", flat.Y
	end
	local way, ruling, straight, pathLength, rulingLength = across, Z_AXIS, "Z", wide, flat.Z
	if lengthwise then
		way, ruling, straight, pathLength, rulingLength = Z_AXIS, across, acrossName, flat.Z, wide
	end
	local joints, step = jointsOf(pathLength, blade.grain)
	local stray = math.min(blade.noise, STEEPEST * step)
	local strays = straysOf(joints, stray, Sites.sequence(Sites.seedAt(blade.origin)))
	local depth = thin:Cross(ruling)
	local frames = table.create(joints + 1)
	for joint = 0, joints do
		frames[joint + 1] = CFrame.fromMatrix(way * (-pathLength / 2 + joint * step) + thin * strays[joint + 1], thin, ruling, depth)
	end
	local ribbon = {
		key = blade.key,
		lengthwise = lengthwise,
		tool = Vector3.new(blade.kerf * THICKER, math.min(rulingLength, SWEPT_LENGTH), TOOL_DEPTH),
		frames = frames,
		straight = straight,
		length = rulingLength,
		stray = stray,
		joints = joints,
		step = step,
		flat = flat,
	}
	blade.ribbons[lengthwise] = ribbon
	return ribbon
end

local function axesOf(frame)
	return { frame.XVector, frame.YVector, frame.ZVector }
end

local function reach(axes, half, direction)
	return math.abs(axes[1]:Dot(direction)) * half.X + math.abs(axes[2]:Dot(direction)) * half.Y + math.abs(axes[3]:Dot(direction)) * half.Z
end

function Blade.touches(blade, frame, size)
	local bladeAxes = axesOf(blade.frame)
	local partAxes = axesOf(frame)
	local bladeHalf = blade.size / 2
	local partHalf = size / 2
	local between = frame.Position - blade.frame.Position
	local function separates(axis)
		local length = axis.Magnitude
		if length < TINY then
			return false
		end
		local unit = axis / length
		return math.abs(between:Dot(unit)) > reach(bladeAxes, bladeHalf, unit) + reach(partAxes, partHalf, unit)
	end
	for index = 1, 3 do
		if separates(bladeAxes[index]) or separates(partAxes[index]) then
			return false
		end
	end
	for _, bladeAxis in ipairs(bladeAxes) do
		for _, partAxis in ipairs(partAxes) do
			if separates(bladeAxis:Cross(partAxis)) then
				return false
			end
		end
	end
	return true
end

function Blade.ribbonFor(blade, frame, size, toSpace)
	if not blade.noise then
		return nil, nil
	end
	local own = blade.frame
	local half = size / 2
	local lowAlong, highAlong, lowAcross, highAcross = math.huge, -math.huge, math.huge, -math.huge
	for _, x in ipairs(SIGNS) do
		for _, y in ipairs(SIGNS) do
			for _, z in ipairs(SIGNS) do
				local corner = own:PointToObjectSpace(frame:PointToWorldSpace(Vector3.new(x * half.X, y * half.Y, z * half.Z)))
				local across = corner.X
				if blade.thinIsWidth then
					across = corner.Y
				end
				lowAlong = math.min(lowAlong, corner.Z)
				highAlong = math.max(highAlong, corner.Z)
				lowAcross = math.min(lowAcross, across)
				highAcross = math.max(highAcross, across)
			end
		end
	end
	local flat = blade.flat
	local wide = flat.X
	if blade.thinIsWidth then
		wide = flat.Y
	end
	local alongRun = math.min(highAlong, flat.Z / 2) - math.max(lowAlong, -flat.Z / 2)
	local acrossRun = math.min(highAcross, wide / 2) - math.max(lowAcross, -wide / 2)
	return Blade.ribbon(blade, alongRun >= acrossRun), toSpace * own
end

function Blade.side(blade, position)
	if (position - blade.origin):Dot(blade.normal) >= 0 then
		return 1
	end
	return -1
end

function Blade.slope(blade)
	local normal = blade.normal
	local rise = normal:Dot(UP)
	local cosine = math.abs(rise)
	local sine = math.sqrt(math.max(1 - cosine * cosine, 0))
	if cosine < UPRIGHT then
		return 0, nil, sine, cosine
	end
	local over = 1
	if rise < 0 then
		over = -1
	end
	if sine < LEVEL then
		return over, nil, sine, cosine
	end
	local down = -UP + normal * rise
	return over, down.Unit, sine, cosine
end

function Blade.inPart(blade, frame)
	return frame:ToObjectSpace(blade.frame)
end

return Blade
