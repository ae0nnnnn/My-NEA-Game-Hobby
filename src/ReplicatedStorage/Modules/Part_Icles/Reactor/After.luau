--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	After  -  what a play does once its pieces have come to rest and After is Fade or Return. Part
	of Reactor/Play: it reads and writes the play's own tables.

	After.fade(play, dt): every piece that lies where it fell sinks into the surface it lies on,
	along that surface's normal, until it is wholly under it, and its stand-in is then removed.
	How far a piece sinks is its own thickness along the normal and a little more, so a thin
	slab goes just under while a tall block goes all the way.
	After.back(play, dt): each such piece flies its last path backwards, and before that goes
	back the way a Continuous Force carried it (Reactor/Driven: round a tornado as it came),
	then eases onto its rest pose; pieces of cracked ground stood out of place (Reactor/Crack)
	ease back with them. A play in place is then restored; a placed one stands again where it
	was placed.
	After.anyLanded(play): whether there is anything to fade or to return.
	After.close(play, dt): the ground grows back. Every piece that is gone (sunk away by a
	Fade, or lost in the air) gets a stand-in again and rises into its place from under it,
	the cracked ones ease to rest, and the play is restored. For a play whose settings say
	`closes`: a wound of a ground (Reactor/Wounds), which gives its ground back when it is done.
	After.begin(play) -> the phase a play enters when its wait is over.

	fade, back and close return what Play:step returns: "active", "dormant" or "done".
]]

local Trajectory = require(script.Parent.Parent.Rocks.Trajectory)
local Crack = require(script.Parent.Crack)
local Driven = require(script.Parent.Driven)

local RESTING = 0
local LANDED = 2
local GONE = 3

local UP = Vector3.new(0, 1, 0)
local TINY = 1e-4
local SINK_MARGIN_SHARE = 0.15
local SINK_MARGIN_STUDS = 0.1
local RETURN_PATH_SHARE = 0.85

local After = {}

local function reachAlong(frame, halfExt, direction)
	return math.abs(frame.XVector:Dot(direction)) * halfExt.X
		+ math.abs(frame.YVector:Dot(direction)) * halfExt.Y
		+ math.abs(frame.ZVector:Dot(direction)) * halfExt.Z
end

function After.sinkDepth(frame, halfExt, normal)
	local thickness = 2 * reachAlong(frame, halfExt, normal)
	return thickness * (1 + SINK_MARGIN_SHARE) + SINK_MARGIN_STUDS
end

function After.anyLanded(play)
	for index in ipairs(play.pieces) do
		if play.state[index] == LANDED then
			return true
		end
	end
	return false
end

function After.fade(play, dt)
	play.phaseTime += dt
	local progress = math.clamp(play.phaseTime / math.max(play.settings.AfterTime, TINY), 0, 1)
	local sink = progress * progress
	local count = 0
	for index, piece in ipairs(play.pieces) do
		if play.state[index] == LANDED then
			local frame = play.lastFrame[index]
			local normal = play.path[index].restNormal or UP
			count += 1
			play.moveIndices[count] = index
			play.moveFrames[count] = frame + normal * (-After.sinkDepth(frame, piece.halfExt, normal) * sink)
		end
	end
	play:_flush(count)
	if progress < 1 then
		return "active"
	end
	for index in ipairs(play.pieces) do
		if play.state[index] == LANDED then
			play.state[index] = GONE
			play.display.drop(index)
			play.awake -= 1
		end
	end
	if play.settings.closes then
		play.phase = "closing"
		play.phaseTime = 0
		return "active"
	end
	play.phase = "live"
	return "dormant"
end

function After.begin(play)
	if play.settings.After == "Return" then
		return "returning"
	end
	if After.anyLanded(play) or not play.settings.closes then
		return "fading"
	end
	return "closing"
end

function After.close(play, dt)
	if play.phaseTime == 0 then
		for index, piece in ipairs(play.pieces) do
			if play.state[index] == GONE and not piece.retired then
				play.display.wake(index)
			end
		end
	end
	play.phaseTime += dt
	local progress = math.clamp(play.phaseTime / math.max(play.settings.AfterTime, TINY), 0, 1)
	local left = (1 - progress) * (1 - progress)
	local count = 0
	for index, piece in ipairs(play.pieces) do
		if play.state[index] == GONE and not piece.retired then
			local normal = UP
			if piece.strike then
				normal = piece.strike.normal
			end
			count += 1
			play.moveIndices[count] = index
			play.moveFrames[count] = piece.rest + normal * (-After.sinkDepth(piece.rest, piece.halfExt, normal) * left)
		end
	end
	play:_flush(Crack.returning(play, progress, count))
	if progress < 1 then
		return "active"
	end
	play:restore()
	return "done"
end

function After.back(play, dt)
	play.phaseTime += dt
	local progress = math.clamp(play.phaseTime / math.max(play.settings.AfterTime, TINY), 0, 1)
	local count = 0
	for index, piece in ipairs(play.pieces) do
		if play.state[index] == LANDED then
			local frame
			local track = play.track[index]
			local carried = 0
			if track then
				carried = track.times[#track.times]
			end
			if progress < RETURN_PATH_SHARE then
				local left = (play.landedAfter[index] + carried) * (1 - progress / RETURN_PATH_SHARE)
				if not track or left > carried then
					frame = Trajectory.evaluate(play.path[index], left - carried, play.gravity[index])
				else
					frame = Driven.poseAt(track, left)
				end
			else
				local start
				if track then
					start = track.frames[1]
				else
					start = Trajectory.evaluate(play.path[index], 0, play.gravity[index])
				end
				frame = start:Lerp(piece.rest, (progress - RETURN_PATH_SHARE) / (1 - RETURN_PATH_SHARE))
			end
			count += 1
			play.moveIndices[count] = index
			play.moveFrames[count] = frame
		end
	end
	play:_flush(Crack.returning(play, progress, count))
	if progress < 1 then
		return "active"
	end
	if not play.placed then
		play:restore()
		return "done"
	end
	for index in ipairs(play.pieces) do
		if play.state[index] == LANDED then
			play.state[index] = RESTING
		end
	end
	play.cracked = {}
	play.crackFrame = {}
	play.track = {}
	play.phase = "live"
	play.phaseTime = 0
	play.idleFor = 0
	return "dormant"
end

return After
