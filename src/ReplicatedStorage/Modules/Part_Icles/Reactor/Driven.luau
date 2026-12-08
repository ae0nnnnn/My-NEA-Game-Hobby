--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Driven: the pieces of a play that a Continuous Force is carrying (wind, a tornado, a pull).
	Part of Reactor/Play; reads and writes the play's own tables.

	A Continuous Force's Strength is the speed in studs per second it carries a piece at, along the
	direction Force/Fields gives. A carried piece takes up that speed within a fraction of a second
	(GRIP). Gravity still holds it down unless the flow rises, in which case it carries the piece up
	at the flow's speed until the piece leaves the shape and falls. Each piece is stepped live (one
	floor ray and one wall ray a step) only while a Force holds it; afterwards it is put back on a
	built path (Play:_launch) and lands like any other.

	A carried piece's way is kept (play.track[index] = { frames, times }: a pose every TRACK_EVERY
	seconds from when a Force took hold, thinned when long) so Reactor/After's Return can take it back
	the way it came. A piece a Force lets go and retakes from the same flight keeps one way.
	Play:_launch drops the way of a piece launched from anywhere but where a Force let it go.

	capture(play, record) takes in the pieces a Continuous record has reached.
	poseAt(track, seconds) -> the pose `seconds` after the Force took hold.
	step(play, dt, count) advances every driven piece, adds its pose to the play's move lists from
	position count + 1, and returns the new count.
]]

local Fields = require(script.Parent.Parent.Force.Fields)
local Trajectory = require(script.Parent.Parent.Rocks.Trajectory)

local RESTING = 0
local FLYING = 1
local LANDED = 2
local GONE = 3
local DRIVEN = 4

local ZERO = Vector3.new(0, 0, 0)
local TINY = 1e-4
local TRACK_EVERY = 0.05
local TRACK_MOST = 160
local STEP_SECONDS = 1 / 60
local MAX_STEPS = 3
local GRIP = 6
local FLOOR_MARGIN = 0.1
local LIFTING_SHARE = 0.25
local GUST_RATE = 1.7
local GUST_SPREAD = 0.37

local Driven = {}

Driven.STATE = DRIVEN

local function support(rotation, halfExt, direction)
	return math.abs(rotation.XVector:Dot(direction)) * halfExt.X
		+ math.abs(rotation.YVector:Dot(direction)) * halfExt.Y
		+ math.abs(rotation.ZVector:Dot(direction)) * halfExt.Z
end

local function flowAt(play, index, position)
	local piece = play.pieces[index]
	local velocity = ZERO
	local held = false
	for record in pairs(play.kicks) do
		if record.actsAs == "Continuous" and not record.ended then
			local strength = record.strength
			local direction, distance, distance01 = Fields.sample(record.field, position, strength < 0)
			if direction and distance <= record.front then
				local share = Fields.kept(record.falloff, distance01) * Fields.sizeShare(piece.size, record.sizeResponse)
				local gust = 1
				if record.turbulence > 0 then
					gust = 1 + record.turbulence * 2 * math.noise(play.clock * GUST_RATE, index * GUST_SPREAD, record.seed * 10)
				end
				velocity += direction * (math.abs(strength) * share * gust)
				held = true
			end
		end
	end
	local speed = velocity.Magnitude
	local rising = 0
	if speed > TINY then
		rising = math.clamp(velocity.Y / (speed * LIFTING_SHARE), 0, 1)
	end
	return velocity, rising, held
end

local function note(track, seconds, frame)
	table.insert(track.frames, frame)
	table.insert(track.times, seconds)
	track.due = seconds + track.every
	if #track.frames <= TRACK_MOST then
		return
	end
	local frames, times = {}, {}
	for place = 1, #track.frames, 2 do
		table.insert(frames, track.frames[place])
		table.insert(times, track.times[place])
	end
	if times[#times] ~= seconds then
		table.insert(frames, frame)
		table.insert(times, seconds)
	end
	track.frames = frames
	track.times = times
	track.every *= 2
end

function Driven.poseAt(track, seconds)
	local frames, times = track.frames, track.times
	local last = #times
	if seconds <= times[1] then
		return frames[1]
	elseif seconds >= times[last] then
		return frames[last]
	end
	local low, high = 1, last
	while high - low > 1 do
		local middle = (low + high) // 2
		if times[middle] <= seconds then
			low = middle
		else
			high = middle
		end
	end
	return frames[low]:Lerp(frames[high], (seconds - times[low]) / (times[high] - times[low]))
end

local function wayFrom(play, index, frame, elapsed)
	local track = play.track[index]
	if not track or track.releasedAt ~= play.pathStart[index] then
		play.track[index] = { frames = { frame }, times = { 0 }, every = TRACK_EVERY, due = TRACK_EVERY, started = play.clock }
		return
	end
	local released = track.releasedAt - track.started
	local flown = track.every
	while flown < elapsed do
		note(track, released + flown, Trajectory.evaluate(play.path[index], flown, play.gravity[index]))
		flown += track.every
	end
	note(track, released + elapsed, frame)
	track.releasedAt = nil
end

local function enter(play, index)
	play:_buildPath(index)
	local elapsed = play.clock - play.pathStart[index]
	local gravity = play.gravity[index]
	local frame = Trajectory.evaluate(play.path[index], elapsed, gravity)
	wayFrom(play, index, frame, elapsed)
	local velocity, spin = Trajectory.velocity(play.path[index], elapsed, gravity)
	if spin.Magnitude < TINY then
		spin = play.path[index].segs[1].w
	end
	play.drivePosition[index] = frame.Position
	play.driveRotation[index] = frame.Rotation
	play.driveVelocity[index] = velocity
	play.driveSpin[index] = spin
	play.state[index] = DRIVEN
	table.insert(play.driven, index)
end

local function reaches(play, record, index, position, pulls)
	local direction, distance, distance01 = Fields.sample(record.field, position, pulls)
	if not direction then
		return false, false
	end
	if distance > record.front then
		return false, true
	end
	local speed = math.abs(record.strength) * Fields.kept(record.falloff, distance01) * Fields.sizeShare(play.pieces[index].size, record.sizeResponse)
	return speed > play:_holdOf(index), false
end

function Driven.capture(play, record)
	local pulls = record.strength < 0
	for index, piece in ipairs(play.pieces) do
		local state = play.state[index]
		if state ~= DRIVEN and state ~= GONE then
			local carried, awaited = reaches(play, record, index, play:_position(index), pulls)
			if carried then
				if state == RESTING then
					play:_push(index, ZERO)
				elseif state == FLYING or state == LANDED then
					enter(play, index)
				end
				play:_takeTime(record)
			elseif awaited then
				play.held = true
			elseif state ~= RESTING and reaches(play, record, index, piece.rest.Position, pulls) then
				play.held = true
			end
		end
	end
end

local function advance(play, index, position, velocity, rotation, flow, spared, stepSeconds)
	local piece = play.pieces[index]
	local gravity = play.gravity[index]
	velocity += (flow - velocity) * math.min(GRIP * stepSeconds, 1)
	velocity += Vector3.new(0, -gravity * (1 - spared) * stepSeconds, 0)
	local move = velocity * stepSeconds

	local level = Vector3.new(move.X, 0, move.Z)
	local levelDistance = level.Magnitude
	if levelDistance > TINY then
		local ahead = level / levelDistance
		local wall = play.castRay(position, ahead * (levelDistance + support(rotation, piece.halfExt, ahead)))
		if wall then
			local into = move:Dot(wall.Normal)
			if into < 0 then
				move -= wall.Normal * into
			end
			local speedInto = velocity:Dot(wall.Normal)
			if speedInto < 0 then
				velocity -= wall.Normal * speedInto
			end
		end
	end

	local halfHeight = support(rotation, piece.halfExt, Vector3.new(0, 1, 0))
	local floor = play.castRay(position, Vector3.new(0, -(halfHeight + math.max(-move.Y, 0) + FLOOR_MARGIN), 0))
	if floor then
		local lowest = floor.Position.Y + halfHeight
		if position.Y + move.Y < lowest then
			move = Vector3.new(move.X, lowest - position.Y, move.Z)
			if velocity.Y < 0 then
				velocity = Vector3.new(velocity.X, 0, velocity.Z)
			end
		end
	end

	local spin = play.driveSpin[index]
	local turn = spin.Magnitude
	if turn * stepSeconds > TINY then
		rotation = CFrame.fromAxisAngle(spin / turn, turn * stepSeconds) * rotation
	end
	return position + move, velocity, rotation
end

function Driven.step(play, dt, count)
	local driven = play.driven
	if #driven == 0 or dt <= 0 then
		return count
	end
	local steps = math.clamp(math.ceil(dt / STEP_SECONDS), 1, MAX_STEPS)
	local stepSeconds = dt / steps
	local place = 1
	while place <= #driven do
		local index = driven[place]
		local position = play.drivePosition[index]
		local velocity = play.driveVelocity[index]
		local rotation = play.driveRotation[index]
		local held = true
		for _ = 1, steps do
			local flow, spared, inside = flowAt(play, index, position)
			if not inside then
				held = false
				break
			end
			position, velocity, rotation = advance(play, index, position, velocity, rotation, flow, spared, stepSeconds)
		end

		local frame = rotation + position
		play.lastFrame[index] = frame
		local track = play.track[index]
		local carried = play.clock - track.started
		if held then
			if carried >= track.due then
				note(track, carried, frame)
			end
			play.drivePosition[index] = position
			play.driveVelocity[index] = velocity
			play.driveRotation[index] = rotation
			count += 1
			play.moveIndices[count] = index
			play.moveFrames[count] = frame
			place += 1
		else
			local last = #driven
			driven[place] = driven[last]
			driven[last] = nil
			play.state[index] = LANDED
			note(track, carried, frame)
			track.kept = true
			track.releasedAt = play.clock
			play:_launch(index, frame, velocity, play.driveSpin[index])
		end
	end
	return count
end

return Driven
