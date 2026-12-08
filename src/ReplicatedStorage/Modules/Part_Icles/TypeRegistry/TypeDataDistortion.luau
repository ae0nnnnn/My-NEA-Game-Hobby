--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	TypeDataDistortion: Distortion type definition (screen-space glass distortion canvas; runtime in
	Modules/Part/Distortion/). Merged into TypeData.Types at the bottom of TypeData.luau.

	A Distortion item is a transformed BasePart marked by the IsDistortion attribute. Every active
	effect sums its height field into ONE shared camera-locked glass plane (Distortion/Canvas.luau):
	overlapping glass planes cull each other, so per-effect planes cannot exist.
]]

local Distortion = {}

Distortion.DistortionProperties = {
	FieldKind    = { type = "string", default = "Ripple" },
	Amplitude    = { type = "NumberSequence", default = NumberSequence.new(0.5), nonNegative = true },
	Wavelength   = { type = "number", default = 1.5, nonNegative = true },
	Speed        = { type = "number", default = 3 },
	Direction    = { type = "number", default = 0 },
	NoiseScale   = { type = "number", default = 2, nonNegative = true },
	LensRadius   = { type = "number", default = 1.5, nonNegative = true },

	EpicenterMode = { type = "string", default = "WorldPoint" },
	Falloff      = { type = "number", default = 0, nonNegative = true },

	Transparency = { type = "NumberSequence", default = NumberSequence.new(0.3, 1), nonNegative = true },
	Strength     = { type = "number", default = 1, nonNegative = true },
	Amplify        = { type = "number", default = 0, nonNegative = true },
	AllowOverdrive = { type = "boolean", default = false },
	Resolution     = { type = "number", default = 24, nonNegative = true },

	Timescale      = { type = "NumberSequence", default = NumberSequence.new(1) },
	Lifetime       = { type = "NumberRange", default = NumberRange.new(0.5) },
	Rate           = { type = "number", default = 10 },
	Enabled        = { type = "boolean", default = false },
	TotalKeyFrames = { type = "number", default = 100 },
}

Distortion.Types = {
	Distortion = {
		classCheck = function(item)
			return item:IsA("BasePart") and item:GetAttribute("IsDistortion") == true
				and item:FindFirstChild("PartIcleProperties") ~= nil
		end,
		pDataType = "Distortion",
		uiSection = "Distortions",
		properties = Distortion.DistortionProperties,

		resize = {
			scaleNumbers = { "Falloff" },
		},
		retime = {
			multiplyNumbers = { "Rate", "Speed" },
			divideRanges = { "Lifetime" },
		},
		clipboard = {
			{name = "Emission", props = {"Rate", "Lifetime", "Timescale", "EmitCount", "EmitDelay", "EmitDuration"}},
			{name = "Field", props = {"FieldKind", "Amplitude", "Wavelength", "Speed", "Direction", "NoiseScale", "LensRadius"}},
			{name = "Screen", props = {"EpicenterMode", "Falloff", "Strength", "Transparency", "Amplify", "AllowOverdrive", "Resolution"}},
			{name = "Advanced", props = {"TotalKeyFrames"}},
			{name = "Events", props = {"OnEmit", "OnDeath", "OnDestruction"}},
		},
	},
}

return Distortion
