--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Container/Colors  -  what a Container's colour does to an emitter's own Color, by Color Mode.
	  Colors.MODES                          { "Recolor", "Colorize", "Shift", "Tint" }, as the panel lists them
	  Colors.isNeutral(sequence, mode)      true when that sequence changes nothing in that mode
	  Colors.referenceHue(sequence)         Shift's "as it is now": the first keypoint's hue, or
	                                        nil when that keypoint is white or grey
	  Colors.apply(base, driven, mode, referenceHue) -> ColorSequence
	      base: the emitter's own Color; driven: the Container's colour at this moment (Color3)
	  Colors.sequence(base, look) -> ColorSequence   every keypoint through a prepared look
	  Colors.prepare(look, driven, mode, referenceHue) -> look
	      works out once what a driven colour means in a mode, into a table the caller keeps
	  Colors.one(color, look) -> Color3        one colour through a prepared look
	  Colors.driven(cache, color, drive) -> Color3
	      for the mesh code: one colour through a carried record's look (Container/Drive). The
	      answer is kept on `cache` (a particle, a decal layer) and reused while neither the
	      colour nor the record's colour has changed.
	Modes, each acting on every keypoint of the emitter's Color:
	  Recolor  takes the driven colour's hue and keeps its own saturation and value; the driven
	           colour's saturation is the strength (white leaves the hue alone).
	  Shift    every hue turns by the angle between the sequence's first colour and the driven
	           colour, scaled by the driven saturation, so differently coloured emitters stay different.
	  Colorize as Recolor, and a white or grey keypoint is coloured too (driven hue and saturation,
	           its own value).
	  Tint     the keypoint is multiplied by the driven colour, channel by channel.
	A white or grey keypoint has no hue: Recolor and Shift leave it; Colorize and Tint colour it.
	White is neutral in all four. Hue arithmetic is in turns (0..1), the shorter way round.
]]

local Colors = {}

Colors.MODES = { "Recolor", "Colorize", "Shift", "Tint" }

local NO_HUE = 0.01
local NEARLY_ONE = 0.999

local function turnBetween(fromHue, toHue)
	return (toHue - fromHue + 0.5) % 1 - 0.5
end

function Colors.referenceHue(sequence)
	local hue, saturation = sequence.Keypoints[1].Value:ToHSV()
	if saturation < NO_HUE then
		return nil
	end
	return hue
end

function Colors.isNeutral(sequence, mode)
	local reference = Colors.referenceHue(sequence)
	for _, keypoint in ipairs(sequence.Keypoints) do
		local color = keypoint.Value
		if mode == "Tint" then
			if color.R < NEARLY_ONE or color.G < NEARLY_ONE or color.B < NEARLY_ONE then
				return false
			end
		else
			local hue, saturation = color:ToHSV()
			if saturation >= NO_HUE then
				if mode ~= "Shift" then
					return false
				end
				if reference and math.abs(turnBetween(reference, hue)) * saturation > 1 / 720 then
					return false
				end
			end
		end
	end
	return true
end

local function turned(color, turn)
	local hue, saturation, value = color:ToHSV()
	if saturation < NO_HUE then
		return color
	end
	return Color3.fromHSV((hue + turn) % 1, saturation, value)
end

local function recolored(color, drivenHue, strength)
	local hue, saturation, value = color:ToHSV()
	if saturation < NO_HUE then
		return color
	end
	return Color3.fromHSV((hue + turnBetween(hue, drivenHue) * strength) % 1, saturation, value)
end

function Colors.prepare(look, driven, mode, referenceHue)
	local hue, saturation = driven:ToHSV()
	look.mode = mode
	look.red = driven.R
	look.green = driven.G
	look.blue = driven.B
	look.hue = hue
	look.strength = saturation
	look.shift = 0
	if mode == "Shift" and referenceHue and saturation >= NO_HUE then
		look.shift = turnBetween(referenceHue, hue) * saturation
	end
	return look
end

function Colors.one(color, look)
	if look.mode == "Tint" then
		return Color3.new(color.R * look.red, color.G * look.green, color.B * look.blue)
	end
	if look.mode == "Shift" then
		if look.shift == 0 then
			return color
		end
		return turned(color, look.shift)
	end
	if look.strength < NO_HUE then
		return color
	end
	if look.mode == "Colorize" then
		local _, saturation, value = color:ToHSV()
		if saturation < NO_HUE then
			return Color3.fromHSV(look.hue, look.strength, value)
		end
	end
	return recolored(color, look.hue, look.strength)
end

function Colors.sequence(base, look)
	local keypoints = {}
	for index, keypoint in ipairs(base.Keypoints) do
		keypoints[index] = ColorSequenceKeypoint.new(keypoint.Time, Colors.one(keypoint.Value, look))
	end
	return ColorSequence.new(keypoints)
end

function Colors.apply(base, driven, mode, referenceHue)
	return Colors.sequence(base, Colors.prepare({}, driven, mode, referenceHue))
end

function Colors.driven(cache, color, drive)
	if cache._lookStamp == drive.colorStamp and cache._lookFrom == color then
		return cache._lookColor
	end
	local result = Colors.one(color, drive.look)
	cache._lookStamp = drive.colorStamp
	cache._lookFrom = color
	cache._lookColor = result
	return result
end

return Colors
