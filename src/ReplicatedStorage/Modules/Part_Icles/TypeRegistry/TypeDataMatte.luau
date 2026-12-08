--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	TypeDataMatte  -  Matte type definition: a transformed Part that draws nothing itself and
	shows the mesh part-icles nested in it as windows onto one picture (runtime in
	Modules/Part/Matte/). Merged into TypeData.Types at the bottom of TypeData.luau.
]]

local Matte = {}

Matte.BACK_FACES = { "Auto", "Off", "X", "Y", "Z" }
Matte.VIEW_MODES = { "Tilted", "Semi Tilt", "Middle", "Front", "On Top" }
Matte.FLIPBOOK_MODES = { "None", "OneShot", "Loop", "PingPong" }

Matte.MatteProperties = {
	Lifetime = { type = "NumberRange", default = NumberRange.new(2), nonNegative = true },
	Rate     = { type = "number",  default = 1 },
	Enabled  = { type = "boolean", default = false },

	Texture      = { type = "string", default = "" },
	TextureScale = { type = "number", default = 1, nonNegative = true },
	BackFaces    = { type = "string", default = "Auto" },
	ViewMode     = { type = "string", default = "Tilted" },
	Pool         = { type = "boolean", default = true, optional = true },

	FlipbookMode        = { type = "string",      default = "OneShot" },
	FlipbookTime        = { type = "NumberSequence", default = NumberSequence.new(0, 1), nonNegative = true },
	FlipbookFramerate   = { type = "NumberRange", default = NumberRange.new(30), nonNegative = true },
	FlipbookStartRandom = { type = "boolean",     default = false },
	FlipbookReverse     = { type = "boolean",     default = false },

	MaskTexture             = { type = "string",      default = "" },
	MaskScale               = { type = "number",      default = 1, nonNegative = true },
	MaskEdgeColor           = { type = "ColorSequence",  default = ColorSequence.new(Color3.new(1, 1, 1)) },
	MaskEdgeBrightness      = { type = "NumberSequence", default = NumberSequence.new(1), nonNegative = true },
	MaskFlipbookMode        = { type = "string",      default = "OneShot" },
	MaskFlipbookTime        = { type = "NumberSequence", default = NumberSequence.new(0, 1), nonNegative = true },
	MaskFlipbookFramerate   = { type = "NumberRange", default = NumberRange.new(30), nonNegative = true },
	MaskFlipbookStartRandom = { type = "boolean",     default = false },
	MaskFlipbookReverse     = { type = "boolean",     default = false },
	PictureActive = { type = "boolean", default = true },
	MaskActive    = { type = "boolean", default = false },

	Brightness   = { type = "NumberSequence", default = NumberSequence.new(1), nonNegative = true },
	Transparency = { type = "NumberSequence", default = NumberSequence.new(0), nonNegative = true },
	Color        = { type = "ColorSequence", default = ColorSequence.new(Color3.new(1, 1, 1)) },
}

Matte.Types = {
	Matte = {
		classCheck = function(item)
			return item:IsA("BasePart") and item:GetAttribute("IsMatte") == true
				and item:FindFirstChild("PartIcleProperties") ~= nil
		end,
		pDataType = "Matte",
		uiSection = "Mattes",
		properties = Matte.MatteProperties,

		resize = {},
		retime = {
			multiplyNumbers = { "Rate" },
			divideRanges = { "Lifetime" },
			multiplyRanges = { "FlipbookFramerate", "MaskFlipbookFramerate" },
		},
		clipboard = {
			{name = "Emission", props = {"Rate", "Lifetime", "EmitCount", "EmitDelay"}},
			{name = "Look", props = {"Texture", "TextureScale", "BackFaces", "ViewMode", "Brightness", "Transparency", "Color"}},
			{name = "Flipbook", props = {"FlipbookMode", "FlipbookTime", "FlipbookFramerate", "FlipbookStartRandom", "FlipbookReverse"}},
			{name = "Mask", props = {"MaskTexture", "MaskScale", "MaskEdgeColor", "MaskEdgeBrightness", "MaskFlipbookMode", "MaskFlipbookTime", "MaskFlipbookFramerate", "MaskFlipbookStartRandom", "MaskFlipbookReverse"}},
			{name = "Advanced", props = {"Pool"}},
		},
	},
}

return Matte
