--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	CutPlan: what the engine is asked to cut of a Reactor at rest, and what is kept of it already.
	Part of the Reactor mixin's entry-making (Reactor/Entries).

	The engine cuts a Reactor's parts with Break = "Shards" or "Blocks" (a plain box with Blocks is
	left to Reactor/Dice). A part touched by the blade of a Force that has a Cut (Reactor/Blade,
	Reactor/Carve) is carved instead; every other part keeps the cut of its Break.

	CutPlan.byEngine(data) -> whether the Reactor's Break is cut by the engine at all
	CutPlan.waitsForHit(data) -> whether its Shard Pattern is cut around a Force, so only once one arrives
	CutPlan.strike(data, record) -> strike or nil (nil when the arriving Force means nothing for the cut)
	  strike = { hit, reach, field, blade, mode }
	    hit           where the Force is, for patterns cut around it
	    reach, field  with Shard Pattern "Cracks": the Force's Range and field (a Linear one splits
	                  the ground along its line, Reactor/Fissure)
	    blade, mode   for a Force with a Cut: its blade and what becomes of the part. Such a Force
	                  cracks no ground; a part its blade misses is cut around the hit
	CutPlan.grounds(reactor) -> grounds, isGround
	  The Reactor's grounds (Reactor/Layers) and the set of their parts: plain blocks, and each mesh
	  part or union lying on one as its skin.
	CutPlan.of(reactor, data, grounds, strike) -> sets, jobs
	  sets: part -> its kept shards (a part without moves whole). jobs: parts still to be cut
	  (Reactor/Shards.prepare). A part the rings of cracked ground do not reach moves whole.
	  grounds = true: the plain boxes are grounds, left to Reactor/Wounds. A part whose mesh the engine
	  refuses gets no job and moves whole; the Output says why, once per mesh a session (Shards.explain).
]]

local Shards = require(script.Parent.Shards)
local Sites = require(script.Parent.Sites)
local Fissure = require(script.Parent.Fissure)
local Pieces = require(script.Parent.Pieces)
local Blade = require(script.Parent.Blade)
local Carve = require(script.Parent.Carve)
local Layers = require(script.Parent.Layers)

local CutPlan = {}

function CutPlan.byEngine(data)
	return data.Break == "Shards" or data.Break == "Blocks"
end

function CutPlan.waitsForHit(data)
	return data.Break == "Shards" and (data.ShardPattern == "Around hit" or data.ShardPattern == "Cracks")
end

function CutPlan.strike(data, record)
	if not record then
		return nil
	end
	local strike = {}
	if CutPlan.waitsForHit(data) then
		strike.hit = record.field.origin.Position
	end
	if record.cut then
		strike.blade = Blade.of(record.field, record.cut)
		strike.mode = record.cut.mode
	elseif strike.hit and data.ShardPattern == "Cracks" then
		strike.reach = record.field.range
		strike.field = record.field
	end
	if not strike.hit and not strike.blade then
		return nil
	end
	return strike
end

local function splitOf(part, hit, hitInPart, field)
	local axis, side = Sites.face(part.Size, hitInPart)
	local normal = Sites.alongFace(axis, 0, 0, side)
	local seed = Sites.seedAt(hit)
	local line = Fissure.of(field, part.CFrame, normal * (part.Size[axis] / 2), normal, Sites.sequence(seed))
	if line then
		line.seed = seed
		line.face = { axis = axis, side = side }
	end
	return line
end

local function carveJob(part, data, seed, strike, grounds)
	local blade = strike.blade
	if not Shards.cuttable(part) or (grounds and grounds[part]) then
		if Shards.refused(part) and Blade.touches(blade, part.ExtentsCFrame, part.ExtentsSize) then
			Shards.explain(part)
		end
		return nil
	end
	local frame = part.CFrame
	if not Blade.touches(blade, part.ExtentsCFrame, part.ExtentsSize) then
		return nil
	end
	local count = 0
	if strike.mode == "Pieces" and CutPlan.byEngine(data) then
		count = Sites.count(part.Size, data.Pieces)
	end
	local grid = data.Break == "Blocks"
	local bladeFrame = Blade.inPart(blade, frame)
	local ribbon, ribbonFrame = Blade.ribbonFor(blade, frame, part.Size, frame:Inverse())
	return {
		part = part,
		key = Carve.key(part, bladeFrame, blade.size, strike.mode, count, seed, grid, blade.grain),
		bladeFrame = bladeFrame,
		bladeSize = blade.size,
		ribbon = ribbon,
		ribbonFrame = ribbonFrame,
		slash = {
			origin = frame:PointToObjectSpace(blade.origin),
			normal = frame:VectorToObjectSpace(blade.normal),
			heading = frame:VectorToObjectSpace(blade.heading),
			kerf = blade.kerf,
		},
		mode = strike.mode,
		count = count,
		seed = seed,
		grid = grid,
	}
end

local function breakJob(part, data, seed, strike, grounds)
	local blocks = data.Break == "Blocks"
	local count = Sites.count(part.Size, data.Pieces)
	if (blocks and Pieces.isPlainBlock(part)) or (grounds and grounds[part]) then
		count = 0
	end
	local hit = strike and strike.hit
	local reach = strike and strike.reach
	local hitInPart = nil
	if hit then
		hitInPart = part.CFrame:PointToObjectSpace(hit)
		local nearest = Sites.hitIn(part.Size, hitInPart)
		if not reach then
			hitInPart = nearest
		elseif (hitInPart - nearest).Magnitude > reach * Sites.RUN_ON then
			count = 0
		end
	end
	if count < 2 or not Shards.cuttable(part) then
		if count >= 2 then
			Shards.explain(part)
		end
		return nil
	end
	local line = nil
	if reach and strike.field then
		line = splitOf(part, hit, hitInPart, strike.field)
	end
	return {
		part = part,
		key = Shards.key(part, count, seed, hitInPart, reach, blocks, line),
		count = count,
		seed = seed,
		hit = hitInPart,
		reach = reach,
		grid = blocks,
		line = line,
		face = line and line.face,
	}
end

function CutPlan.grounds(reactor)
	local blocks = {}
	local others = {}
	local isGround = {}
	for _, part in ipairs(Pieces.parts(reactor)) do
		if Pieces.isPlainBlock(part) then
			isGround[part] = true
			table.insert(blocks, part)
		elseif (part:IsA("MeshPart") or part:IsA("PartOperation")) and Shards.cuttable(part) then
			table.insert(others, part)
		end
	end
	local grounds, skins = Layers.grounds(blocks, others)
	for part in pairs(skins) do
		isGround[part] = true
	end
	return grounds, isGround
end

function CutPlan.of(reactor, data, grounds, strike)
	local sets = {}
	local jobs = {}
	if grounds then
		local _
		_, grounds = CutPlan.grounds(reactor)
	end
	local engine = CutPlan.byEngine(data)
	for order, part in ipairs(Pieces.parts(reactor)) do
		local seed = order * 7919 + 13
		local job = nil
		if strike and strike.blade then
			job = carveJob(part, data, seed, strike, grounds)
		end
		if not job and engine then
			job = breakJob(part, data, seed, strike, grounds)
		end
		if job then
			local shards = Shards.get(part, job.key)
			if shards == nil then
				table.insert(jobs, job)
			elseif shards then
				sets[part] = shards
			end
		end
	end
	return sets, jobs
end

return CutPlan
