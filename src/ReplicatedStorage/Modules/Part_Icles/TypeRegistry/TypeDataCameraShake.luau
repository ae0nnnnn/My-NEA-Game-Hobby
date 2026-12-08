--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	TypeDataCameraShake  -  CameraShake type definition (positional trauma-style camera shake;
	runtime in Modules/Part/CameraShake/). Merged into TypeData.Types at the bottom of TypeData.luau.

	ShakeAmplitude / ShakeRotAmplitude are the authored envelopes over life: no amp-squared
	perceptual remap is applied, the curve IS what plays. math.noise spans roughly +-0.5, so the
	effective peak offset is about half the amplitude value.
]]

local CameraShake = {}

CameraShake.CameraShakeProperties = {
	ShakeAmplitude    = { type = "NumberSequence", default = NumberSequence.new(1) },
	ShakeRotAmplitude = { type = "NumberSequence", default = NumberSequence.new(0.6) },
	Timescale         = { type = "NumberSequence", default = NumberSequence.new(1) },

	ShakeFrequency = { type = "NumberSequence", default = NumberSequence.new(10) },
	ShakeFalloff   = { type = "number", default = 0, nonNegative = true },

	Lifetime       = { type = "NumberRange", default = NumberRange.new(0.5) },
	Rate           = { type = "number",  default = 10 },
	Enabled        = { type = "boolean", default = false },
	TotalKeyFrames = { type = "number",  default = 100 },
}

CameraShake.Types = {
	CameraShake = {
		classCheck = function(item)
			return item:IsA("BasePart") and item:GetAttribute("IsCameraShake") == true
				and item:FindFirstChild("PartIcleProperties") ~= nil
		end,
		pDataType = "CameraShake",
		uiSection = "Camera Shakes",
		properties = CameraShake.CameraShakeProperties,

		resize = {
			scaleGraphs = { "ShakeAmplitude" },
			scaleNumbers = { "ShakeFalloff" },
		},
		retime = {
			multiplyNumbers = { "Rate" },
			multiplyGraphs = { "ShakeFrequency" },
			divideRanges = { "Lifetime" },
		},
		clipboard = {
			{name = "Emission", props = {"Rate", "Lifetime", "Timescale", "EmitCount", "EmitDelay", "EmitDuration"}},
			{name = "Shake", props = {"ShakeAmplitude", "ShakeRotAmplitude", "ShakeFrequency", "ShakeFalloff"}},
			{name = "Advanced", props = {"TotalKeyFrames"}},
			{name = "Events", props = {"OnEmit", "OnDeath", "OnDestruction"}},
		},
	},
}

return CameraShake
