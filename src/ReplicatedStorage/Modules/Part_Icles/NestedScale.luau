--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	NestedScale  -  what an emitted copy holds, kept to the scale of the Model it is nested in.

	A Model's Scale reaches the plain things in its own copy through Model:ScaleTo. A mesh or
	an Attachment nested in that Model is a play of its own: the Model's factor sizes it and
	scales its motion (UpdatePart, UpdateAttachment), and this module does the same for what
	its copy holds, which Transform moved into its RenderTemplate: the Attachments, set apart
	by the factor, and the plain Beams between them (widths, curve sizes, segments, and the
	texture's length when the Model's Scale Texture is on).

	  NestedScale.textureScales(beam) -> boolean
	      TextureLength is studs a repeat in Wrap and Static, and a count of repeats along the
	      whole beam in Stretch, which a scale leaves alone. UpdateBeam asks it for a nested
	      Beam's own visual.
	  NestedScale.start(visual, parentScale, factor, driveScale) -> record or nil
	      at the emit of a nested Part or Attachment, before its copy is parented. nil when
	      the copy holds nothing to scale. driveScale: the Scale of the Container that carries
	      the play (nil for none), with which parentScale may be nil.
	  NestedScale.apply(record, factor, driveScale)
	      every frame from the update; writes only when a factor moved.
	  NestedScale.restore(record)
	      before the copy returns to the pool (LifecycleRelease._releaseVisual), so the next
	      play finds it as it was copied.

	Mutates a CLONE only: start is called from EmitPart and EmitAttachment, never from the
	Animate emits, whose visual is the live RenderTemplate.
	The scale a copy is made at: an Animate Model plays its live RenderTemplate and its ScaleTo
	scales the templates inside it, so a copy of one comes out at the Model's scale of that
	moment, and what it holds is scaled from there. Under a Model that emits a copy a template
	is never scaled. The copy keeps that scale as the attribute _copiedScale,
	because a pooled copy is taken again when the live Model stands at another scale.
	A part or a model inside the copy is not moved, so what it holds is left with it.
	A Container that carries the copy sets its Attachments apart by its own Scale as well
	(driveScale). It does not act on the Beams here: their widths and curve sizes are the
	Container's to write every frame (Container/Lines).
]]

local NestedScale = {}

function NestedScale.textureScales(beam)
	return beam.TextureMode ~= Enum.TextureMode.Stretch
end

local function copiedAt(visual, parentScale)
	local kept = visual:GetAttribute("_copiedScale")
	if kept then
		return kept
	end
	local node = parentScale
	while node do
		local owner = node.Owner
		if owner and owner.IsAnimate then
			local live = owner.VisualPart
			if live and live.Parent then
				return math.max(live:GetScale(), 0.001)
			end
			return 1
		end
		node = node.Parent
	end
	return 1
end

local function collect(holder, record)
	for _, child in ipairs(holder:GetChildren()) do
		if child:GetAttribute("_PartIcleEmit") then
			continue
		end
		if child:IsA("Attachment") then
			table.insert(record.attachments, child)
			table.insert(record.positions, child.Position)
			collect(child, record)
		elseif child:IsA("Beam") then
			table.insert(record.beams, child)
			table.insert(record.shapes, {
				width0 = child.Width0,
				width1 = child.Width1,
				curveSize0 = child.CurveSize0,
				curveSize1 = child.CurveSize1,
				segments = child.Segments,
				textureLength = (record.scaleTexture and NestedScale.textureScales(child)) and child.TextureLength or nil,
			})
		elseif not (child:IsA("BasePart") or child:IsA("Model")) then
			collect(child, record)
		end
	end
end

function NestedScale.start(visual, parentScale, factor, driveScale)
	if not parentScale and not driveScale then
		return nil
	end
	local copied = 1
	if parentScale then
		copied = copiedAt(visual, parentScale)
	end
	local record = {
		copied = copied,
		factor = copied,
		drive = 1,
		scaleTexture = parentScale ~= nil and parentScale.ScaleTextureLength ~= false,
		attachments = {},
		positions = {},
		beams = {},
		shapes = {},
	}
	collect(visual, record)
	if #record.attachments == 0 and #record.beams == 0 then
		return nil
	end
	if copied ~= 1 then
		visual:SetAttribute("_copiedScale", copied)
	end
	NestedScale.apply(record, factor, driveScale)
	return record
end

function NestedScale.apply(record, factor, driveScale)
	driveScale = driveScale or 1
	if factor == record.factor and driveScale == record.drive then
		return
	end
	local grew = factor ~= record.factor
	record.factor = factor
	record.drive = driveScale
	local grown = factor / record.copied
	local positions = record.positions
	for index, attachment in ipairs(record.attachments) do
		attachment.Position = positions[index] * (grown * driveScale)
	end
	if not grew then
		return
	end
	local shapes = record.shapes
	for index, beam in ipairs(record.beams) do
		local shape = shapes[index]
		beam.Width0 = shape.width0 * grown
		beam.Width1 = shape.width1 * grown
		beam.CurveSize0 = shape.curveSize0 * grown
		beam.CurveSize1 = shape.curveSize1 * grown
		beam.Segments = math.max(shape.segments, math.round(shape.segments * grown))
		if shape.textureLength then
			beam.TextureLength = shape.textureLength * grown
		end
	end
end

function NestedScale.restore(record)
	NestedScale.apply(record, record.copied, 1)
end

return NestedScale
