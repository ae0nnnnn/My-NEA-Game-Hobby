--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Container/Fade: a Container's Transparency as each thing it holds takes it. Opacities multiply, so
	a group fades evenly and keeps its own look: shown = 1 - (1 - own) * (1 - fade). A fade of 0 changes
	nothing, 1 hides everything, 0.5 halves every opacity; a hidden thing stays hidden. A light dims by
	the same opacity.
	  Fade.KINDS                       the kinds a fade is worked out for: TypeDataContainer.APPLY_KINDS but Reactor
	  Fade.KIND_OF_TYPE[typeName]      the kind a carried part-icle's own fade answers to; a type without
	                                   one is faded through what its copy holds (Model, Attachment) or draws nothing
	  Fade.combine(first, second)      two fades on top of each other (a Container inside one)
	  Fade.number(own, fade)           a transparency faded
	  Fade.light(brightness, fade)     a light's brightness dimmed
	  Fade.sequence(sequence, fade)    a NumberSequence faded, each envelope narrowed alike
	  Fade.moved(last, now)            whether a fade moved enough to build a sequence again
	  Fade.of(record)                  the fade a carried record asks for, 0 without one
	  Fade.fading(record)              whether the Container's play behind a record fades at all: a visual it
	                                   fades is kept out of the pool (pData._noPool), or the next play would
	                                   take the faded value as its own
	Requires nothing: the update of every type that draws reads it.
]]

local Fade = {}

local STEP = 1 / 256

Fade.KINDS = { "Emitter", "Mesh", "Beam", "Trail", "Part", "Effect" }

Fade.KIND_OF_TYPE = {
	Part = "Mesh",
	Beam = "Beam",
	TrailEmitter = "Trail",
	Highlight = "Effect",
	Lightning = "Effect",
	Rope = "Effect",
	Rocks = "Effect",
	Matte = "Effect",
	Distortion = "Effect",
	ImageLabel = "Effect",
	PointLight = "Effect",
}

function Fade.combine(first, second)
	return 1 - (1 - first) * (1 - second)
end

function Fade.number(own, fade)
	return 1 - (1 - own) * (1 - fade)
end

function Fade.light(brightness, fade)
	return brightness * (1 - fade)
end

function Fade.sequence(sequence, fade)
	local keep = 1 - fade
	local keypoints = {}
	for index, keypoint in ipairs(sequence.Keypoints) do
		keypoints[index] = NumberSequenceKeypoint.new(keypoint.Time, 1 - (1 - keypoint.Value) * keep, keypoint.Envelope * keep)
	end
	return NumberSequence.new(keypoints)
end

function Fade.moved(last, now)
	return last == nil or math.abs(now - last) > STEP or (now == 0) ~= (last == 0)
end

function Fade.of(record)
	return record and record.transparency or 0
end

function Fade.fading(record)
	return record ~= nil and record.play ~= nil and record.play._fades == true
end

return Fade
