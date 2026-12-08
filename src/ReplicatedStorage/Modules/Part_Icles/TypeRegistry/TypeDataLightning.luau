--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

-- TypeDataLightning: property table + Types entry for Lightning (procedural part-based bolts).
-- Same schema as TypeData (see its header). Lightning is a BasePart told apart from Part by the
-- IsLightning item attribute; Part's classCheck excludes it so the predicates stay disjoint.

local Lightning = {}

Lightning.LightningProperties = {
	Color          = { type = "ColorSequence",  default = ColorSequence.new(Color3.new(1, 1, 1)) },
	Gradient       = { type = "ColorSequence",  default = ColorSequence.new(Color3.new(1, 1, 1)) },
	Brightness     = { type = "NumberSequence", default = NumberSequence.new(1) },
	Transparency   = { type = "NumberSequence", default = NumberSequence.new(0) },
	Thickness      = { type = "NumberSequence", default = NumberSequence.new(0.15) },
	ThicknessProfile = { type = "NumberSequence", default = NumberSequence.new(1) },
	Timescale      = { type = "NumberSequence", default = NumberSequence.new(1) },
	DiskEnabled      = { type = "boolean",        default = false },
	DiskMode         = { type = "string",         default = "Follow" },
	DiskSize         = { type = "NumberSequence", default = NumberSequence.new(2) },
	DiskTransparency = { type = "NumberSequence", default = NumberSequence.new(0) },
	DiskBrightness   = { type = "NumberSequence", default = NumberSequence.new(1) },
	DiskTexture      = { type = "string",         default = "" },
	DiskOffset       = { type = "number",         default = 0.05 },

	Rate           = { type = "number",      default = 10 },
	Lifetime       = { type = "NumberRange", default = NumberRange.new(1) },
	Enabled        = { type = "boolean",     default = false },
	TargetMode     = { type = "string",      default = "Directional" },
	SeekRadius     = { type = "NumberRange", default = NumberRange.new(30), nonNegative = true },
	SeekRetarget   = { type = "boolean",     default = false },
	SeekBias       = { type = "number",      default = 0, nonNegative = true },
	RetargetSpeed  = { type = "number",      default = 0, nonNegative = true },
	Length         = { type = "NumberRange", default = NumberRange.new(20) },
	GrowthSpeed    = { type = "NumberRange", default = NumberRange.new(0) },
	SpreadAngle    = { type = "Vector2",     default = Vector2.new(0, 0) },
	EmissionDirection = { type = "enum", enumType = "NormalId", default = Enum.NormalId.Top },

	SegmentCount    = { type = "NumberRange", default = NumberRange.new(12) },
	Amplitude       = { type = "NumberRange", default = NumberRange.new(0.15) },
	AmplitudeDecay  = { type = "NumberRange", default = NumberRange.new(0.5), nonNegative = true },
	JitterRate      = { type = "NumberRange", default = NumberRange.new(15), nonNegative = true },
	ForkChance      = { type = "NumberRange", default = NumberRange.new(0), nonNegative = true },
	ForkDepth       = { type = "NumberRange", default = NumberRange.new(0), nonNegative = true },
	ForkLengthScale = { type = "NumberRange", default = NumberRange.new(0.4), nonNegative = true },
	Sag             = { type = "NumberRange", default = NumberRange.new(0) },
	SagShape        = { type = "NumberRange", default = NumberRange.new(1), nonNegative = true },
	ShapeMode       = { type = "string", default = "Jitter" },
	ScrollSpeed     = { type = "NumberRange", default = NumberRange.new(1) },
	Waves           = { type = "NumberRange", default = NumberRange.new(3), nonNegative = true },

	UseShape        = { type = "boolean", default = false },
	Shape           = { type = "enum", enumType = "ParticleEmitterShape", default = Enum.ParticleEmitterShape.Box },
	ShapeInOut      = { type = "enum", enumType = "ParticleEmitterShapeInOut", default = Enum.ParticleEmitterShapeInOut.Outward },
	ShapePartial    = { type = "number", default = 0 },
	ShapeDirection  = { type = "string", default = "Emitter" },

	PosX              = { type = "NumberRange", default = NumberRange.new(0) },
	PosY              = { type = "NumberRange", default = NumberRange.new(0) },
	PosZ              = { type = "NumberRange", default = NumberRange.new(0) },
	PosXEven          = { type = "boolean", default = false },
	PosYEven          = { type = "boolean", default = false },
	PosZEven          = { type = "boolean", default = false },
	PositionEvenCycle = { type = "NumberRange", default = NumberRange.new(0) },
	PosMode           = { type = "string", default = "Local" },
	RotX              = { type = "NumberRange", default = NumberRange.new(0) },
	RotY              = { type = "NumberRange", default = NumberRange.new(0) },
	RotZ              = { type = "NumberRange", default = NumberRange.new(0) },
	RotXEven          = { type = "boolean", default = false },
	RotYEven          = { type = "boolean", default = false },
	RotZEven          = { type = "boolean", default = false },
	RotationEvenCycle = { type = "NumberRange", default = NumberRange.new(0) },
	RotOrder          = { type = "string", default = "Global" },
	DirMode           = { type = "string", default = "RigidLocal" },
	Speed             = { type = "NumberSequence", default = NumberSequence.new(0) },
	Acceleration      = { type = "Vector3", default = Vector3.new(0, 0, 0) },
	Drag              = { type = "number", default = 0 },
	PosOffsetX        = { type = "NumberSequence", default = NumberSequence.new(0) },
	PosOffsetY        = { type = "NumberSequence", default = NumberSequence.new(0) },
	PosOffsetZ        = { type = "NumberSequence", default = NumberSequence.new(0) },
	DisplacementMode  = { type = "string", default = "Global" },
	Turbulence          = { type = "NumberSequence", default = NumberSequence.new(0) },
	TurbulenceFrequency = { type = "number", default = 1 },

	PosXLinkedTo      = { type = "string", default = "" },
	PosYLinkedTo      = { type = "string", default = "" },
	PosZLinkedTo      = { type = "string", default = "" },
	RotXLinkedTo      = { type = "string", default = "" },
	RotYLinkedTo      = { type = "string", default = "" },
	RotZLinkedTo      = { type = "string", default = "" },
	PosOffsetXLinkedTo = { type = "string", default = "" },
	PosOffsetYLinkedTo = { type = "string", default = "" },
	PosOffsetZLinkedTo = { type = "string", default = "" },

	TotalKeyFrames = { type = "number",  default = 100 },
	PartLife       = { type = "number",  default = 0, nonNegative = true },
	Pool           = { type = "boolean", default = false },
}

Lightning.Types = {
	Lightning = {
		classCheck = function(item)
			return item:IsA("BasePart") and item:GetAttribute("IsLightning") == true
				and item:FindFirstChild("PartIcleProperties") ~= nil
		end,
		pDataType = "Lightning",
		uiSection = "Lightnings",
		properties = Lightning.LightningProperties,

		resize = {
			scaleGraphs = { "Thickness", "Speed", "PosOffsetX", "PosOffsetY", "PosOffsetZ", "Turbulence", "DiskSize" },
			scaleVectors = { "Acceleration" },
			scaleRanges = { "Length", "PosX", "PosY", "PosZ", "SeekRadius", "GrowthSpeed" },
			scaleNumbers = { "RetargetSpeed", "DiskOffset" },
		},
		retime = {
			multiplyNumbers = { "Rate", "Drag", "TurbulenceFrequency", "RetargetSpeed" },
			multiplyRanges = { "JitterRate", "ScrollSpeed", "GrowthSpeed" },
			multiplyGraphs = { "Speed" },
			squareVectors = { "Acceleration" },
			divideRanges = { "Lifetime" },
		},
		clipboard = {
			{name = "Emission", props = {"Rate", "Lifetime", "PartLife", "Timescale", "EmitCount", "EmitDelay", "EmitDuration"}},
			{name = "Bolt", props = {"TargetMode", "SeekRadius", "SeekRetarget", "SeekBias", "RetargetSpeed", "EmissionDirection", "SpreadAngle", "Length", "GrowthSpeed", "ShapeMode", "SegmentCount", "Amplitude", "AmplitudeDecay", "JitterRate", "ScrollSpeed", "Waves", "Sag", "SagShape", "ForkChance", "ForkDepth", "ForkLengthScale"}},
			{name = "Spawn", props = {"DirMode", "RotOrder", "RotX", "RotY", "RotZ", "RotXEven", "RotYEven", "RotZEven", "RotationEvenCycle", "PosMode", "PosX", "PosY", "PosZ", "PosXEven", "PosYEven", "PosZEven", "PositionEvenCycle", "UseShape", "Shape", "ShapeDirection", "ShapeInOut", "ShapePartial"}},
			{name = "Motion", props = {"Speed", "Acceleration", "Drag", "DisplacementMode", "PosOffsetX", "PosOffsetY", "PosOffsetZ", "Turbulence", "TurbulenceFrequency"}},
			{name = "Appearance", props = {"Material", "Color", "Gradient", "Brightness", "Transparency", "Thickness", "ThicknessProfile"}},
			{name = "Impact", props = {"DiskEnabled", "DiskMode", "DiskSize", "DiskTransparency", "DiskBrightness", "DiskTexture", "DiskOffset"}},
			{name = "Advanced", props = {"TotalKeyFrames", "Pool"}},
			{name = "Events", props = {"OnEmit", "OnDeath", "OnDestruction"}},
		},
	},
}

return Lightning
