--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Path  -  where a Force is and how it moves through its life, by a mesh particle's own rules:
	the Spawn, Motion and Link settings mean for a Force exactly what they mean for a mesh.

	Nothing here works motion out. Path.start places the Force the way Emit.luau places a mesh
	(origin or link at spawn, rotation offset, position offset, direction, spread) and hands that
	to Particle:PreSimulateForward, the pre-simulation Motion Preview draws and reversed meshes
	play back; Path.frame reads that path at the play's age and sets it on the link through
	LinkCF, as LinkTrack does for a mesh every frame.

	Path.linkOf(data, link, emitCtx) -> the link the play has: the one handed to the emit (the
	copy a nested Force is fired on), else the Force's own Link; none when the emit ignores links.
	Path.start(particle, item, data, link, emitCtx, lifetime) -> { frames, steps, rigid,
	linkLocal, reversed }: the fields Force/init keeps on its pData. `link` is linkOf's answer.
	Path.frame(pData, share) -> CFrame: the Force's world frame at `share` (0 to 1) of its life.
	Path.travels(data, link) -> boolean: whether the Force goes anywhere during its life.
	Path.length(data, link, lifetime) -> seconds a play lasts, given the Lifetime drawn for it.
	Path.sketch(particle, item, data, samples) -> { CFrame }: world frames from the start of a
	play to its end, for a drawing of it (the plugin's ForceGizmo). Spawn ranges are taken at
	their middle and Spread at 0, so the drawing holds still.
	Path.hostFrame(item) -> CFrame: the item's own world frame.

	The path is worked out once, at the emit; a mesh moving forward is stepped live. A Force
	therefore does not follow a Weld or Weld Without Rotation link that turns while the Force
	travels (the whole path turns with the link), nor an Accel toward a target that moves (the
	path heads for where the target was).

	Cross-file: Path.start mirrors Emit.luau's EmitPart from its link choice to its
	PreSimulateForward call, less what only a visible part has (the Use shape volume, Orientation,
	Z-Offset, a Container's drive, a parent Model's scale). A change to how a mesh spawns is
	repeated here, as it is in the plugin's MotionPreview.buildPartSetup.
	data.Motion (GetDataRig.readForce) carries the settings under the mesh's own names.
]]

local GraphMod = require(script.Parent.Parent.Graph)
local RangeMod = require(script.Parent.Parent.Range)
local Constants = require(script.Parent.Parent.PartConstants)
local LinkCF = require(script.Parent.Parent.LinkCF)
local AxisLinks = require(script.Parent.Parent.AxisLinks)
local Pool = require(script.Parent.Parent.Pool)

local DirectionVectors = Constants.DirectionVectors

local STEPS_PER_SECOND = 60
local MAX_STEPS = 240
local SEEDED = { "Speed", "RotSpeedX", "RotSpeedY", "RotSpeedZ", "PosOffsetX", "PosOffsetY", "PosOffsetZ", "AccelStrength" }
local MOVING = { "Speed", "RotSpeedX", "RotSpeedY", "RotSpeedZ", "PosOffsetX", "PosOffsetY", "PosOffsetZ", "Turbulence" }
local SPAWN_RANGES = { "RotX", "RotY", "RotZ", "PosX", "PosY", "PosZ" }

local Path = {}

function Path.hostFrame(item)
	if item:IsA("Attachment") then
		return item.WorldCFrame
	end
	return item.CFrame
end

local function isFlat(graph)
	if typeof(graph) ~= "NumberSequence" then
		return true
	end
	for _, keypoint in ipairs(graph.Keypoints) do
		if keypoint.Value ~= 0 or keypoint.Envelope ~= 0 then
			return false
		end
	end
	return true
end

function Path.linkOf(data, link, emitCtx)
	if emitCtx and emitCtx.IgnoreLink then
		return nil
	end
	return link or data.Link
end

function Path.travels(data, link)
	local motion = data.Motion
	if link then
		return true
	end
	if motion.ParticleData.Acceleration.Magnitude > 0 then
		return true
	end
	if motion.AccelerationTowardsInstance and motion.AccelTarget then
		return true
	end
	for _, key in ipairs(MOVING) do
		if not isFlat(motion[key]) then
			return true
		end
	end
	return false
end

function Path.length(data, link, lifetime)
	if data.ActsAs == "Continuous" then
		return lifetime
	end
	if Path.travels(data, link) or data.Timescale then
		return math.max(lifetime, data.TravelTime)
	end
	return data.TravelTime
end

function Path.start(particle, item, data, link, emitCtx, lifetime)
	local motion = data.Motion
	local own = Path.hostFrame(item)
	local linkLocal = emitCtx and emitCtx._linkLocal or nil

	local spawnAxes = LinkCF.spawnAxes(motion, emitCtx)
	local unrotatedCF
	local originOverrideCF
	if emitCtx then
		if emitCtx.EventOriginResolver then
			originOverrideCF = emitCtx.EventOriginResolver()
		end
		if not originOverrideCF then
			originOverrideCF = emitCtx.EventOriginCF
		end
	end
	if originOverrideCF then
		if emitCtx.UseFullOrigin then
			unrotatedCF = originOverrideCF
		else
			unrotatedCF = CFrame.new(originOverrideCF.Position) * own.Rotation
		end
	elseif link then
		unrotatedCF = LinkCF.spawnFrame(motion.LinkMode, link, item, own, linkLocal, emitCtx and emitCtx._sourceParentCF, spawnAxes)
	else
		unrotatedCF = own
	end
	local dirInfo = DirectionVectors[motion.EmissionDirection] or DirectionVectors[Enum.NormalId.Top]
	local rawWorldDirection = unrotatedCF[dirInfo.vector] * dirInfo.multiplier

	local turns = AxisLinks.sampleRangeAxes(motion, motion.AxisLinks, { "RotX", "RotY", "RotZ" }, RangeMod, emitCtx)
	local rotXYZ = Constants.composeRotation(motion.RotOrder, turns.RotX, turns.RotY, turns.RotZ)
	local initialCF = unrotatedCF * rotXYZ
	initialCF = Constants.applyPositionOffset(initialCF, motion, link, item, RangeMod, AxisLinks, emitCtx, nil, 1)

	local dirMode = motion.DirMode
	if dirMode == "Global" then
		initialCF = CFrame.new(initialCF.Position) * rotXYZ
	end
	local baseDirection
	if dirMode == "Local" then
		baseDirection = initialCF[dirInfo.vector] * dirInfo.multiplier
	elseif dirMode == "Global" then
		baseDirection = CFrame.new()[dirInfo.vector] * dirInfo.multiplier
	else
		baseDirection = rawWorldDirection
	end

	local spread = motion.ParticleData.SpreadAngle
	local randomX, randomY = 0, 0
	if spread.X > 0 or spread.Y > 0 then
		randomX = (math.random() * 2 - 1) * spread.X
		randomY = (math.random() * 2 - 1) * spread.Y
	end
	local spreadRotation = CFrame.Angles(math.rad(randomX), math.rad(randomY), 0)
	baseDirection = (CFrame.lookAt(Vector3.new(), baseDirection) * spreadRotation).LookVector

	local seeds = {}
	for _, key in ipairs(SEEDED) do
		seeds[key] = GraphMod.GenerateSeed(motion[key])
	end
	AxisLinks.applyGraphAxisAliases(motion, seeds, motion.AxisLinks)

	motion.TotalKeyFrames = math.clamp(math.ceil(lifetime * STEPS_PER_SECOND), 1, MAX_STEPS)
	local frames, steps = particle:PreSimulateForward(motion, seeds, initialCF, baseDirection, spreadRotation, link, lifetime,
		MAX_STEPS, initialCF.Rotation * rotXYZ:Inverse(), linkLocal, spawnAxes and own or nil)
	local parentNow = LinkCF.emitParentFrame(motion.LinkMode, link, linkLocal, spawnAxes, own)

	return {
		frames = frames,
		steps = steps,
		linkLocal = linkLocal,
		rigid = LinkCF.rigidSnapshot(motion.LinkMode, link, parentNow),
		reversed = motion.InvertMotion == true,
	}
end

function Path.frame(pData, share)
	local steps = pData._pathSteps
	local at = math.clamp(share, 0, 1) * steps
	if pData._pathReversed then
		at = steps - at
	end
	local low = math.clamp(math.floor(at), 0, steps)
	local high = math.min(low + 1, steps)
	local frames = pData._pathFrames
	local localCF = frames[low]:Lerp(frames[high], at - low)
	return LinkCF.reapplyFrame(pData.LinkMode, (LinkCF.parentFrame(pData)), localCF)
end

function Path.sketch(particle, item, data, samples)
	local steady = table.clone(data.Motion)
	for _, key in ipairs(SPAWN_RANGES) do
		local range = steady[key]
		steady[key] = NumberRange.new((range.Min + range.Max) / 2)
	end
	steady.ParticleData = table.clone(steady.ParticleData)
	steady.ParticleData.SpreadAngle = Vector2.new(0, 0)

	local link = Path.linkOf(data, nil, nil)
	local lifetime = math.max(Path.length(data, link, data.Lifetime.Max), 1 / STEPS_PER_SECOND)
	local path = Path.start(particle, item, { Motion = steady }, link, nil, lifetime)
	local play = {
		Link = link,
		LinkMode = data.LinkMode,
		LinkAxes = data.LinkAxes,
		_sourceItem = item,
		_linkLocal = path.linkLocal,
		_rigidLocalParentCF = path.rigid,
		_pathFrames = path.frames,
		_pathSteps = path.steps,
		_pathReversed = path.reversed,
	}
	if link then
		play._linkGen = Pool.linkGen(link)
	end
	LinkCF.captureEmitFrame(play)

	local frames = {}
	for index = 0, samples do
		frames[index + 1] = Path.frame(play, index / samples)
	end
	return frames
end

return Path
