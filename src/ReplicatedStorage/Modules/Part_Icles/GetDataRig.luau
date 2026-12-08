--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	GetDataRig  -  config readers for the rig-based procedural types (Rocks, Rope), the Container,
	the Force, the Reactor and the Matte. All props are FLAT on data, never inside data.ParticleData
	(EngineReplay reads ParticleData.Acceleration whenever ParticleData exists; a partial table would
	crash the step).
	GetData asks readerFor(item) before its Attachment and BasePart branches: a Container is either
	class and must not reach them.
	readReacting is the Reactor's reader for a mesh part-icle that becomes a Reactor.
]]

local TypeData = require(script.Parent.TypeRegistry.TypeData)
local DragModel = require(script.Parent.DragModel)
local HitFilter = require(script.Parent.HitFilter)
local DRIVE_GRAPHS = TypeData.ContainerDriveGraphs
local APPLY_KINDS = TypeData.ContainerApplyKinds
local SKIP_ROWS = TypeData.ContainerSkipRows
local FORCE_PROPERTIES = TypeData.ForceProperties
local REACTOR_PROPERTIES = TypeData.ReactorProperties

local GetDataRig = {}

local function asRange(v, default)
	if typeof(v) == "NumberRange" then return v end
	if typeof(v) == "number" then return NumberRange.new(v) end
	return default
end

function GetDataRig.readRocks(data, item, config, safeEnum)
	data.PartLife = config:GetAttribute("PartLife") or 0
	data.Lifetime = config:GetAttribute("Lifetime") or NumberRange.new(3)
	data.Rate = config:GetAttribute("Rate") or 2

	data.BurstMode = config:GetAttribute("BurstMode") or "Directional"
	data.EmissionDirection = safeEnum(Enum.NormalId, config:GetAttribute("EmissionDirection"), Enum.NormalId.Top)
	data.SpreadAngle = config:GetAttribute("SpreadAngle") or Vector2.new(25, 25)
	data.Speed = config:GetAttribute("Speed")
	data.ChunkCount = asRange(config:GetAttribute("ChunkCount"), NumberRange.new(6, 10))
	data.ChunkScale = asRange(config:GetAttribute("ChunkScale"), NumberRange.new(0.5, 1.5))

	data.PosX = asRange(config:GetAttribute("PosX"), NumberRange.new(0))
	data.PosY = asRange(config:GetAttribute("PosY"), NumberRange.new(0))
	data.PosZ = asRange(config:GetAttribute("PosZ"), NumberRange.new(0))
	data.PosMode = config:GetAttribute("PosMode") or "Local"
	data.PosXEven = config:GetAttribute("PosXEven") == true
	data.PosYEven = config:GetAttribute("PosYEven") == true
	data.PosZEven = config:GetAttribute("PosZEven") == true

	data.Gravity = asRange(config:GetAttribute("Gravity"), NumberRange.new(196.2))
	data.Bounciness = asRange(config:GetAttribute("Bounciness"), NumberRange.new(0.3, 0.5))
	data.Friction = asRange(config:GetAttribute("Friction"), NumberRange.new(0.3))
	data.TumbleSpeed = asRange(config:GetAttribute("TumbleSpeed"), NumberRange.new(90, 360))
	data.SinkOut = config:GetAttribute("SinkOut") ~= false
	data.HitPerChunk = config:GetAttribute("HitPerChunk") == true
	data.InheritFloor = config:GetAttribute("InheritFloor") == true

	data.Scale = config:GetAttribute("Scale")
	data.Color = config:GetAttribute("Color")
	data.Brightness = config:GetAttribute("Brightness")
	data.Transparency = config:GetAttribute("Transparency")
	data.Timescale = config:GetAttribute("Timescale")

	data.Pool = config:GetAttribute("Pool")
	return data
end

function GetDataRig.readRope(data, item, config, safeEnum)
	data.PartLife = config:GetAttribute("PartLife") or 0
	data.Lifetime = config:GetAttribute("Lifetime") or NumberRange.new(2)
	data.Rate = config:GetAttribute("Rate") or 1

	data.SegmentCount = asRange(config:GetAttribute("SegmentCount"), NumberRange.new(12))
	data.PinMode = config:GetAttribute("PinMode") or "BothEnds"
	local targetValue = item:FindFirstChild("Target")
	data.Target = (targetValue and targetValue:IsA("ObjectValue")) and targetValue.Value or nil
	data.RopeLength = asRange(config:GetAttribute("RopeLength"), NumberRange.new(0))
	data.Slack = config:GetAttribute("Slack") or 1.2

	data.Stiffness = config:GetAttribute("Stiffness") or 4
	data.Damping = config:GetAttribute("Damping") or 0.03
	data.Gravity = config:GetAttribute("Gravity") or Vector3.new(0, -40, 0)
	data.WindAmplitude = asRange(config:GetAttribute("WindAmplitude"), NumberRange.new(0))
	data.WindFrequency = config:GetAttribute("WindFrequency") or 2

	data.SpawnTarget = config:GetAttribute("SpawnTarget") or "Start"
	data.PosX = asRange(config:GetAttribute("PosX"), NumberRange.new(0))
	data.PosY = asRange(config:GetAttribute("PosY"), NumberRange.new(0))
	data.PosZ = asRange(config:GetAttribute("PosZ"), NumberRange.new(0))
	data.PosXEven = config:GetAttribute("PosXEven") == true
	data.PosYEven = config:GetAttribute("PosYEven") == true
	data.PosZEven = config:GetAttribute("PosZEven") == true
	data.PosMode = config:GetAttribute("PosMode") or "Local"
	data.RotX = asRange(config:GetAttribute("RotX"), NumberRange.new(0))
	data.RotY = asRange(config:GetAttribute("RotY"), NumberRange.new(0))
	data.RotZ = asRange(config:GetAttribute("RotZ"), NumberRange.new(0))
	data.RotXEven = config:GetAttribute("RotXEven") == true
	data.RotYEven = config:GetAttribute("RotYEven") == true
	data.RotZEven = config:GetAttribute("RotZEven") == true
	data.RotOrder = config:GetAttribute("RotOrder") or "Global"

	data.GrowIn = config:GetAttribute("GrowIn") or 0
	data.DeathMode = config:GetAttribute("DeathMode") or "None"
	data.DeathWindow = config:GetAttribute("DeathWindow") or 0.2
	data.BendStiffness = config:GetAttribute("BendStiffness") or 0
	data.ThicknessProfile = config:GetAttribute("ThicknessProfile")
	data.MotionDirection = safeEnum(Enum.NormalId, config:GetAttribute("MotionDirection"), Enum.NormalId.Front)

	data.MotionTarget = config:GetAttribute("MotionTarget") or "Start"
	data.Speed = config:GetAttribute("Speed")
	data.Acceleration = config:GetAttribute("Acceleration") or Vector3.new(0, 0, 0)
	data.Drag = config:GetAttribute("Drag") or 0
	data.PosOffsetX = config:GetAttribute("PosOffsetX")
	data.PosOffsetY = config:GetAttribute("PosOffsetY")
	data.PosOffsetZ = config:GetAttribute("PosOffsetZ")
	data.Turbulence = config:GetAttribute("Turbulence")
	data.TurbulenceFrequency = config:GetAttribute("TurbulenceFrequency") or 1
	data.DisplacementMode = config:GetAttribute("DisplacementMode") or "Global"

	data.LaunchSpeed = asRange(config:GetAttribute("LaunchSpeed"), NumberRange.new(40))
	data.EmissionDirection = safeEnum(Enum.NormalId, config:GetAttribute("EmissionDirection"), Enum.NormalId.Front)
	data.SpreadAngle = config:GetAttribute("SpreadAngle") or Vector2.new(0, 0)

	data.Color = config:GetAttribute("Color")
	data.Brightness = config:GetAttribute("Brightness")
	data.Transparency = config:GetAttribute("Transparency")
	data.Thickness = config:GetAttribute("Thickness")
	data.Timescale = config:GetAttribute("Timescale")

	data.Pool = config:GetAttribute("Pool")
	return data
end

function GetDataRig.readContainer(data, item, config)
	data.Lifetime = asRange(config:GetAttribute("Lifetime"), NumberRange.new(1))
	data.Rate = config:GetAttribute("Rate") or 2
	data.Mode = config:GetAttribute("Mode") or "Absolute"
	data.DriveColor = config:GetAttribute("DriveColor")
	data.ColorMode = config:GetAttribute("ColorMode") or "Recolor"
	data.DriveGraphs = {}
	for key in pairs(DRIVE_GRAPHS) do
		local graph = config:GetAttribute(key)
		if typeof(graph) == "NumberSequence" then
			data.DriveGraphs[key] = graph
		end
	end
	data.DriveSkips = {}
	for _, kind in ipairs(APPLY_KINDS) do
		data.DriveSkips[kind] = {}
	end
	for row, keys in pairs(SKIP_ROWS) do
		local skipped = config:GetAttribute(row .. "Skip")
		if type(skipped) == "string" then
			for kind in string.gmatch(skipped, "[^,%s]+") do
				local skips = data.DriveSkips[kind]
				if skips then
					for _, key in ipairs(keys) do
						skips[key] = true
					end
				end
			end
		end
	end
	return data
end

local MOTION_GRAPHS = { "Speed", "RotSpeedX", "RotSpeedY", "RotSpeedZ", "PosOffsetX", "PosOffsetY", "PosOffsetZ", "AccelStrength" }
local MOTION_RANGES = { "RotX", "RotY", "RotZ", "PosX", "PosY", "PosZ" }
local EVEN_FLAGS = { "RotXEven", "RotYEven", "RotZEven", "PosXEven", "PosYEven", "PosZEven" }
local NO_GRAPH = NumberSequence.new(0)
local NO_RANGE = NumberRange.new(0)

local function graphOf(value)
	if typeof(value) == "NumberSequence" then
		return value
	end
	return NO_GRAPH
end

local function readForceMotion(data, item, config, safeEnum, readAxisLinks)
	local motion = {
		LinkMode = data.LinkMode,
		LinkAxes = data.LinkAxes,
		DirMode = config:GetAttribute("DirMode") or "RigidLocal",
		InvertMotion = config:GetAttribute("InvertMotion") == true,
		RotMode = config:GetAttribute("RotMode") or "OverLife",
		RotOrder = config:GetAttribute("RotOrder") or "Global",
		PosMode = config:GetAttribute("PosMode") or "Local",
		DisplacementMode = config:GetAttribute("DisplacementMode") or "Global",
		EmissionDirection = safeEnum(Enum.NormalId, config:GetAttribute("MoveDirection"), Enum.NormalId.Front),
		Turbulence = graphOf(config:GetAttribute("MotionTurbulence")),
		TurbulenceFrequency = config:GetAttribute("TurbulenceFrequency") or 1,
		AccelerationTowardsInstance = config:GetAttribute("AccelerationTowardsInstance") == true,
		AxisLinks = readAxisLinks and readAxisLinks(config) or {},
		ParticleData = {
			SpreadAngle = config:GetAttribute("SpreadAngle") or Vector2.new(0, 0),
			Acceleration = config:GetAttribute("Acceleration") or Vector3.new(0, 0, 0),
			Drag = DragModel.rate(config, "Drag"),
		},
	}
	motion.VelocityVectored = motion.DirMode == "Local"
	for _, key in ipairs(MOTION_GRAPHS) do
		motion[key] = graphOf(config:GetAttribute(key))
	end
	for _, key in ipairs(MOTION_RANGES) do
		local range = config:GetAttribute(key)
		if typeof(range) ~= "NumberRange" then
			range = NO_RANGE
		end
		motion[key] = range
	end
	for _, key in ipairs(EVEN_FLAGS) do
		motion[key] = config:GetAttribute(key) == true
	end
	local target = item:FindFirstChild("AccelTarget")
	local picked = target and target:IsA("ObjectValue") and target.Value or nil
	if picked and (picked:IsA("BasePart") or picked:IsA("Attachment") or picked:IsA("Camera") or picked:IsA("Model") or picked:IsA("Bone")) then
		motion.AccelTarget = picked
	end
	return motion
end

local function authoredTimescale(sequence)
	if typeof(sequence) ~= "NumberSequence" then
		return nil
	end
	for _, keypoint in ipairs(sequence.Keypoints) do
		if keypoint.Value ~= 1 or keypoint.Envelope ~= 0 then
			return sequence
		end
	end
	return nil
end

local FORCE_NUMBERS = { "Range", "Inner", "Width", "Height", "Angle", "Falloff", "TravelTime", "Lift", "Spin", "Pull", "Variation", "Turbulence", "SizeResponse", "Rate", "AfterDelay", "Pieces", "PushAlong", "PushApart", "CutNoise", "CutNoiseScale" }
function GetDataRig.readForce(data, item, config, safeEnum, readAxisLinks)
	for _, key in ipairs(FORCE_NUMBERS) do
		local value = config:GetAttribute(key)
		if type(value) ~= "number" then
			value = FORCE_PROPERTIES[key].default
		end
		data[key] = value
	end
	local strength = config:GetAttribute("Strength")
	if typeof(strength) ~= "NumberSequence" then
		strength = FORCE_PROPERTIES.Strength.default
	end
	data.Strength = strength
	data.Timescale = authoredTimescale(config:GetAttribute("Timescale"))
	data.Lifetime = asRange(config:GetAttribute("Lifetime"), FORCE_PROPERTIES.Lifetime.default)
	data.Shape = config:GetAttribute("Shape") or FORCE_PROPERTIES.Shape.default
	data.ActsAs = config:GetAttribute("ActsAs") or FORCE_PROPERTIES.ActsAs.default
	data.Group = config:GetAttribute("Group") or ""
	data.After = config:GetAttribute("After") or FORCE_PROPERTIES.After.default
	data.Cut = config:GetAttribute("Cut") or FORCE_PROPERTIES.Cut.default
	data.EmissionDirection = safeEnum(Enum.NormalId, config:GetAttribute("EmissionDirection"), Enum.NormalId.Front)
	data.Motion = readForceMotion(data, item, config, safeEnum, readAxisLinks)
	for _, key in ipairs(EVEN_FLAGS) do
		data[key] = data.Motion[key]
	end
	return data
end

function GetDataRig.readReactor(data, item, config)
	for _, key in ipairs({ "Hold", "HoldSpread", "Pieces", "AfterDelay", "AfterTime", "MaxPieces", "MaxAirTime" }) do
		local value = config:GetAttribute(key)
		if type(value) ~= "number" then
			value = REACTOR_PROPERTIES[key].default
		end
		data[key] = value
	end
	data.Break = config:GetAttribute("Break") or REACTOR_PROPERTIES.Break.default
	data.ShardPattern = config:GetAttribute("ShardPattern") or REACTOR_PROPERTIES.ShardPattern.default
	data.Collapse = config:GetAttribute("Collapse") ~= false
	for _, key in ipairs({ "Gravity", "Bounciness", "Friction", "TumbleSpeed" }) do
		data[key] = asRange(config:GetAttribute(key), REACTOR_PROPERTIES[key].default)
	end
	data.After = config:GetAttribute("After") or REACTOR_PROPERTIES.After.default
	data.Group = config:GetAttribute("Group") or ""
	data.HitGroup, data.HitExcludes = HitFilter.readConfig(config)
	return data
end

function GetDataRig.readReacting(item, config)
	if config:GetAttribute("Reacts") ~= true then
		return nil
	end
	local settings = GetDataRig.readReactor({}, item, config)
	settings.NoGrounds = true
	if settings.ShardPattern == "Cracks" then
		settings.ShardPattern = "Around hit"
	end
	return settings
end

local function timeline(value)
	if typeof(value) ~= "NumberSequence" then
		return nil
	end
	local points = value.Keypoints
	if #points == 2 and points[1].Value == 0 and points[2].Value == 1 and points[1].Envelope == 0 and points[2].Envelope == 0 then
		return nil
	end
	return value
end

function GetDataRig.readMatte(data, item, config)
	data.Lifetime = asRange(config:GetAttribute("Lifetime"), NumberRange.new(2))
	data.Rate = config:GetAttribute("Rate") or 1
	data.Texture = config:GetAttribute("Texture") or ""
	local scale = config:GetAttribute("TextureScale")
	data.TextureScale = (type(scale) == "number" and scale > 0) and scale or 1
	data.BackFaces = config:GetAttribute("BackFaces") or "Auto"
	data.ViewMode = config:GetAttribute("ViewMode") or "Tilted"
	data.Pool = config:GetAttribute("Pool") ~= false
	data.FlipbookMode = config:GetAttribute("FlipbookMode") or "OneShot"
	data.FlipbookFramerate = asRange(config:GetAttribute("FlipbookFramerate"), NumberRange.new(30))
	data.FlipbookStartRandom = config:GetAttribute("FlipbookStartRandom") == true
	data.FlipbookReverse = config:GetAttribute("FlipbookReverse") == true
	data.FlipbookTime = timeline(config:GetAttribute("FlipbookTime"))
	data.MaskFlipbookTime = timeline(config:GetAttribute("MaskFlipbookTime"))
	local maskScale = config:GetAttribute("MaskScale")
	data.MaskScale = (type(maskScale) == "number" and maskScale > 0) and maskScale or 1
	data.MaskFlipbookMode = config:GetAttribute("MaskFlipbookMode") or "OneShot"
	data.MaskFlipbookFramerate = asRange(config:GetAttribute("MaskFlipbookFramerate"), NumberRange.new(30))
	data.MaskFlipbookStartRandom = config:GetAttribute("MaskFlipbookStartRandom") == true
	data.MaskFlipbookReverse = config:GetAttribute("MaskFlipbookReverse") == true
	local brightness = config:GetAttribute("Brightness")
	data.Brightness = typeof(brightness) == "NumberSequence" and brightness or NumberSequence.new(1)
	local transparency = config:GetAttribute("Transparency")
	data.Transparency = typeof(transparency) == "NumberSequence" and transparency or NumberSequence.new(0)
	local color = config:GetAttribute("Color")
	data.Color = typeof(color) == "ColorSequence" and color or ColorSequence.new(Color3.new(1, 1, 1))
	local edgeColor = config:GetAttribute("MaskEdgeColor")
	data.MaskEdgeColor = typeof(edgeColor) == "ColorSequence" and edgeColor or ColorSequence.new(Color3.new(1, 1, 1))
	local edgeBrightness = config:GetAttribute("MaskEdgeBrightness")
	data.MaskEdgeBrightness = typeof(edgeBrightness) == "NumberSequence" and edgeBrightness or NumberSequence.new(1)
	return data
end

function GetDataRig.readerFor(item)
	if item:GetAttribute("IsContainer") == true then
		return GetDataRig.readContainer
	end
	if item:GetAttribute("IsForce") == true then
		return GetDataRig.readForce
	end
	if item:GetAttribute("IsReactor") == true then
		return GetDataRig.readReactor
	end
	if not item:IsA("BasePart") then
		return nil
	end
	if item:GetAttribute("IsMatte") == true then
		return GetDataRig.readMatte
	end
	if item:GetAttribute("IsRocks") == true then
		return GetDataRig.readRocks
	end
	if item:GetAttribute("IsRope") == true then
		return function(data, rope, config, safeEnum, readAxisLinks)
			data.AxisLinks = readAxisLinks(config)
			return GetDataRig.readRope(data, rope, config, safeEnum)
		end
	end
	return nil
end

return GetDataRig
