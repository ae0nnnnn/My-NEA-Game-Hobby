--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Slash: what the sides of a cut do. Part of Reactor/Play: the functions take a play and read and
	write its own tables. Maths on Vector3 and CFrame values, no instances.

	A Linear Force with a Cut (record.cut = { mode, pushAlong, pushApart }) carves the parts its blade
	touches (Reactor/Carve). A carved piece carries piece.slash = { origin, normal, heading, kerf, by }
	(one table per part, `by` the Force it was cut for) and piece.side (1 or -1) or piece.bit (debris).

	The first time that Force reaches the play its cuts show and their sides are let go:
	  - The upper side of a sloping cut is loose. With no Push Apart it drops onto the cut and slides
	    down it, then falls (Rocks/Trajectory.slide); Push Along sends it along the Force's heading.
	    A level cut with no push only closes. With a Push Apart it is thrown clear at once.
	  - The lower side is carried; Reactor/Support lets it fall when nothing carries it.
	  - Of an upright cut both sides stand unless a push throws each to its own side.
	  - A lone side (the blade ended inside the part) stands.
	Pushes are distances, as a Force's Strength is (Force/Fields.throwSpeed). Bits are thrown by the
	Force's Strength as its front reaches them, whatever the Reactor's Hold.

	A standing side is kept like a piece of cracked ground: RESTING with play.crackFrame[index] at its
	pose. Pieces of a piece cut again (Reactor/Recarve) stand where that piece stood, so everything
	here goes by where a side stands now. A slide stops where one ray along it meets the world.

	Slash.kick(play, record, kicked)
	  Called by Play:_applyImpulse for every Impulse; the sides and bits it lets go join `kicked`.
]]

local Trajectory = require(script.Parent.Parent.Rocks.Trajectory)
local Fields = require(script.Parent.Parent.Force.Fields)
local Blade = require(script.Parent.Blade)

local RESTING = 0
local FLYING = 1
local LANDED = 2

local ZERO = Vector3.new(0, 0, 0)
local UP = Vector3.new(0, 1, 0)
local TINY = 1e-4
local LEAST_PUSH = 0.05
local SLIDE_FRICTION = 0.08
local LEAST_SLIDE = 1
local MOST_SLIDE = 4
local TIP_SHARE = 0.5
local BIT_STRAY = 0.35
local TIME_STEPS = 16

local Slash = {}

local function stoodAt(play, index)
	return play.crackFrame[index] or play.pieces[index].rest
end

local function reachAlong(stood, half, direction)
	return math.abs(stood.XVector:Dot(direction)) * half.X + math.abs(stood.YVector:Dot(direction)) * half.Y + math.abs(stood.ZVector:Dot(direction)) * half.Z
end

local function overhang(play, indices, direction)
	local total = 0
	local farthest = -math.huge
	for _, index in ipairs(indices) do
		local stood = stoodAt(play, index)
		local along = stood.Position:Dot(direction)
		total += along
		farthest = math.max(farthest, along + reachAlong(stood, play.pieces[index].halfExt, direction))
	end
	return farthest - total / #indices
end

local function slid(velocity, acceleration, settle, settleTime, time)
	local settled = math.min(time / settleTime, 1)
	return velocity * time + acceleration * (0.5 * time * time) + settle * (settled * settled)
end

local function clearFor(play, index, velocity, acceleration, settle, settleTime, duration)
	local stood = stoodAt(play, index)
	local half = play.pieces[index].halfExt
	local start = stood.Position
	local travel = slid(velocity, acceleration, settle, settleTime, duration)
	local distance = travel.Magnitude
	if distance < TINY then
		return duration
	end
	local direction = travel / distance
	local hit = play.castRay(start, direction * (distance + reachAlong(stood, half, direction)))
	if not hit then
		return duration
	end
	local normal = hit.Normal
	local seat = hit.Position:Dot(normal) + reachAlong(stood, half, normal)
	local function clear(time)
		return (start + slid(velocity, acceleration, settle, settleTime, time)):Dot(normal) >= seat
	end
	if clear(duration) then
		return duration
	end
	local low, high = 0, duration
	for _ = 1, TIME_STEPS do
		local middle = (low + high) / 2
		if clear(middle) then
			low = middle
		else
			high = middle
		end
	end
	return low
end

local function launch(play, index, path, built)
	play.display.wake(index)
	play.awake += 1
	play.hidden += 1
	play.path[index] = path
	play.pathStart[index] = play.clock
	play.pathBuilt[index] = built
	play.lastFrame[index] = stoodAt(play, index)
	if not built then
		table.insert(play.buildQueue, index)
	end
	play.state[index] = FLYING
	table.insert(play.flying, index)
	play.supportStale = true
end

local function slideOff(play, indices, slash, downhill, sine, cosine, along)
	local gravity = play:_rolled(indices[1])
	local accel = gravity * (sine - SLIDE_FRICTION * cosine)
	local drop = slash.kerf / math.max(cosine, TINY)
	local settle = UP * -drop
	local settleTime = math.sqrt(2 * drop / math.max(gravity, TINY))
	local slides = downhill ~= nil and accel > LEAST_SLIDE
	if not slides and along <= 0 then
		for _, index in ipairs(indices) do
			play:_rolled(index)
			local stood = stoodAt(play, index)
			local lead = Trajectory.slide(stood.Position, ZERO, stood.Rotation, ZERO, settleTime, settle, settleTime)
			launch(play, index, Trajectory.settled(lead, UP), true)
		end
		return
	end

	local velocity = slash.heading * along
	local acceleration = ZERO
	local duration = MOST_SLIDE
	if slides then
		acceleration = downhill * accel
		local length = overhang(play, indices, downhill)
		local start = velocity:Dot(downhill)
		duration = math.min(duration, (-start + math.sqrt(start * start + 2 * accel * length)) / accel)
	end
	if along > 0 then
		duration = math.min(duration, overhang(play, indices, slash.heading) / along)
	end
	for _, index in ipairs(indices) do
		play:_rolled(index)
		local stood = stoodAt(play, index)
		local own = clearFor(play, index, velocity, acceleration, settle, settleTime, duration)
		local lead = Trajectory.slide(stood.Position, velocity, stood.Rotation, acceleration, own, settle, settleTime)
		local finish = stood.Position + slid(velocity, acceleration, settle, settleTime, own)
		local leave = velocity + acceleration * own
		local level = Vector3.new(leave.X, 0, leave.Z)
		local spin = ZERO
		if level.Magnitude > TINY then
			spin = UP:Cross(level.Unit) * (play.settings.rollTumble() * TIP_SHARE)
		end
		launch(play, index, Trajectory.led(lead, Trajectory.ballistic(finish, leave, stood.Rotation, spin)), false)
	end
end

local function release(play, group, cut)
	local slash = group.slash
	local sides = group.sides
	if #sides[1] == 0 or #sides[-1] == 0 then
		return
	end
	local gravity = play:_rolled(group.first)
	local along = 0
	if cut.pushAlong > LEAST_PUSH then
		along = Fields.throwSpeed(cut.pushAlong, gravity)
	end
	local apart = 0
	if cut.pushApart > LEAST_PUSH then
		apart = Fields.throwSpeed(cut.pushApart, gravity)
	end
	local over, downhill, sine, cosine = Blade.slope(slash)
	if over == 0 then
		if along > 0 or apart > 0 then
			for side = -1, 1, 2 do
				for _, index in ipairs(sides[side]) do
					play:_push(index, slash.heading * along + slash.normal * (side * apart))
				end
			end
		end
		return
	end
	local loose = sides[over]
	if apart > 0 then
		for _, index in ipairs(loose) do
			play:_push(index, slash.heading * along + slash.normal * (over * apart))
		end
		return
	end
	slideOff(play, loose, slash, downhill, sine, cosine, along)
end

local function throwLoose(play, record, kicked)
	local cut = record.cut
	for index, piece in ipairs(play.pieces) do
		local slash = piece.slash
		local state = play.state[index]
		if slash and slash.by == record and piece.side and (state == LANDED or state == FLYING) and not kicked[index] then
			kicked[index] = true
			local gravity = play:_rolled(index)
			local push = ZERO
			if cut.pushAlong > LEAST_PUSH then
				push += slash.heading * Fields.throwSpeed(cut.pushAlong, gravity)
			end
			if cut.pushApart > LEAST_PUSH then
				push += slash.normal * (piece.side * Fields.throwSpeed(cut.pushApart, gravity))
			end
			if push.Magnitude > TINY then
				play:_push(index, push)
				play:_takeTime(record)
			end
		end
	end
end

local function letGo(play, record, kicked)
	throwLoose(play, record, kicked)
	local groups = {}
	local ordered = {}
	for index, piece in ipairs(play.pieces) do
		local slash = piece.slash
		if slash and slash.by == record and play.state[index] == RESTING and not play.pendingPush[index] then
			local group = groups[slash]
			if not group then
				group = { slash = slash, sides = { [1] = {}, [-1] = {} }, first = index }
				groups[slash] = group
				table.insert(ordered, group)
			end
			if piece.side then
				play.crackFrame[index] = stoodAt(play, index)
				kicked[index] = true
				if not piece.fixed then
					table.insert(group.sides[piece.side], index)
				end
			end
		end
	end
	for _, group in ipairs(ordered) do
		play.display.wake(group.first)
		play.hidden += 1
		release(play, group, record.cut)
	end
	if #ordered > 0 then
		play:_takeTime(record)
	end
end

local function throwBits(play, record, kicked)
	local field = record.field
	local strength = record.strength
	local heading = Fields.heading(field, strength < 0)
	local origin = field.origin.Position
	local axis = field.origin.LookVector
	local random = play.settings.random
	for index, piece in ipairs(play.pieces) do
		local slash = piece.slash
		local state = play.state[index]
		if piece.bit and slash.by == record and not kicked[index] and (state == RESTING or state == LANDED or state == FLYING) and not play.pendingPush[index] then
			local distance = math.clamp((play:_position(index) - origin):Dot(axis), field.inner, field.range)
			if distance <= record.front then
				kicked[index] = true
				local spread = 1 + record.variation * (random() * 2 - 1)
				local throw = strength * Fields.kept(record.falloff, distance / field.range) * spread
				local speed = Fields.throwSpeed(throw, play:_rolled(index))
				local stray = slash.normal * ((random() * 2 - 1) * BIT_STRAY * speed)
				play:_push(index, heading * speed + stray)
			end
		end
	end
end

function Slash.kick(play, record, kicked)
	if not record.cut then
		return
	end
	local shown = play.slashed
	if not shown then
		shown = setmetatable({}, { __mode = "k" })
		play.slashed = shown
	end
	if not shown[record] then
		shown[record] = true
		letGo(play, record, kicked)
	end
	throwBits(play, record, kicked)
end

return Slash
