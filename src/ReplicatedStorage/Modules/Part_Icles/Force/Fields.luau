--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Fields: where a Force pushes and which way. Vector3 and CFrame maths only, no instances:
	Force/init builds one field per play, the Reactor side samples it.

	Fields.new(shape, origin, settings) -> field (origin is a CFrame whose LookVector is the shape's axis)
	Fields.sample(field, position, pulls) -> direction, distance, distance01, or nil outside the shape
	  `pulls` is true for a negative strength.
	  direction   unit length, except in a Vortex where the Spin / Pull / Lift shares keep their size.
	              A pull turns the push round but still lifts upward; a Vortex is turned round whole.
	  distance    how far the front travels to reach the point
	  distance01  that over the shape's reach, for the Falloff graph
	Fields.heading(field, pulls) -> the one way a Linear field sends whatever it reaches
]]

local Fields = {}

local UP = Vector3.new(0, 1, 0)
local TINY = 1e-4
local REFERENCE_SIZE = 4
local SIZE_SHARE_MIN = 0.1
local LEAST_GRAVITY = 10

local FACE_TURN = {
	Front = CFrame.new(),
	Back = CFrame.Angles(0, math.pi, 0),
	Right = CFrame.Angles(0, -math.pi / 2, 0),
	Left = CFrame.Angles(0, math.pi / 2, 0),
	Top = CFrame.Angles(math.pi / 2, 0, 0),
	Bottom = CFrame.Angles(-math.pi / 2, 0, 0),
}

function Fields.orient(frame, face)
	return frame * (FACE_TURN[face] or FACE_TURN.Front)
end

function Fields.new(shape, origin, settings)
	return {
		shape = shape,
		origin = origin,
		range = settings.Range,
		inner = settings.Inner,
		halfWidth = settings.Width / 2,
		halfHeight = settings.Height / 2,
		height = settings.Height,
		cosHalfAngle = math.cos(math.rad(math.clamp(settings.Angle, 0, 360)) / 2),
		lift = settings.Lift,
		spin = settings.Spin,
		pull = settings.Pull,
	}
end

local function lifted(direction, lift)
	if lift == 0 then
		return direction
	end
	local raised = direction + UP * lift
	local size = raised.Magnitude
	if size < TINY then
		return direction
	end
	return raised / size
end

local function sampleRadial(field, position, isCone, pulls)
	local offset = position - field.origin.Position
	local distance = offset.Magnitude
	if distance > field.range or distance < field.inner then
		return nil
	end
	local direction = UP
	if distance > TINY then
		direction = offset / distance
		if isCone and direction:Dot(field.origin.LookVector) < field.cosHalfAngle then
			return nil
		end
	end
	if pulls then
		direction = -direction
	end
	return lifted(direction, field.lift), distance, distance / field.range
end

function Fields.heading(field, pulls)
	local direction = field.origin.LookVector
	if pulls then
		direction = -direction
	end
	return lifted(direction, field.lift)
end

local function sampleLinear(field, position, pulls)
	local localPoint = field.origin:PointToObjectSpace(position)
	local forward = -localPoint.Z
	if forward > field.range or forward < field.inner then
		return nil
	end
	if math.abs(localPoint.X) > field.halfWidth or math.abs(localPoint.Y) > field.halfHeight then
		return nil
	end
	return Fields.heading(field, pulls), forward, forward / field.range
end

local VORTEX_UNDER = 0.1
Fields.VORTEX_UNDER = VORTEX_UNDER

local function sampleVortex(field, position, pulls)
	local axis = field.origin.LookVector
	local offset = position - field.origin.Position
	local along = offset:Dot(axis)
	if along < -field.height * VORTEX_UNDER or along > field.height then
		return nil
	end
	local radial = offset - axis * along
	local distance = radial.Magnitude
	if distance > field.range or distance < field.inner then
		return nil
	end
	local outward = field.origin.RightVector
	if distance > TINY then
		outward = radial / distance
	end
	local around = axis:Cross(outward)
	local direction = around * field.spin - outward * field.pull + axis * field.lift
	if pulls then
		direction = -direction
	end
	return direction, distance, distance / field.range
end

function Fields.sample(field, position, pulls)
	if field.range <= 0 then
		return nil
	end
	local shape = field.shape
	if shape == "Linear" then
		return sampleLinear(field, position, pulls)
	elseif shape == "Vortex" then
		return sampleVortex(field, position, pulls)
	end
	return sampleRadial(field, position, shape == "Cone", pulls)
end

function Fields.frontSpeed(range, travelTime)
	if travelTime <= 0 or range <= 0 then
		return 0
	end
	return range / travelTime
end

function Fields.kept(falloff, distance01)
	return math.max(1 - math.clamp(falloff, 0, 1) * distance01, 0)
end

function Fields.reachesAny(field, frame, points, pulls)
	for _, point in ipairs(points) do
		if Fields.sample(field, frame:PointToWorldSpace(point), pulls) then
			return true
		end
	end
	return false
end

function Fields.sizeShare(size, response)
	if response <= 0 or size <= 0 then
		return 1
	end
	return math.clamp((REFERENCE_SIZE / size) ^ response, SIZE_SHARE_MIN, 1)
end

function Fields.throwSpeed(distance, gravity)
	return math.sqrt(math.abs(distance) * math.max(gravity, LEAST_GRAVITY))
end

return Fields
