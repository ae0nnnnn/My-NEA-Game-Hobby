--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte/Place  -  sets a Matte play's layers for one frame.

	Every record of the play (Matte/Twins: one mesh, or the pieces of one emit) is followed
	first: its twins are set to their parts, and it answers with the box it is shown by.
	View Mode Tilted: every record's own layer, on a sheet in a face of that box
	(View.sheet), the picture behind the box and the mask in front of it. Any other mode:
	the one layer the records share, on a sheet tilted into a face of the box around them
	all (Semi Tilt) or facing the camera (View.sharedDepth). Then the look: the Matte's
	Brightness, Transparency and Color over its Lifetime, the flipbook frame of the picture
	and of the mask, and the mask's edge.

	  Place.frame(pData, camera)    the Matte play's records, layers and look, for this frame
	  Place.MASK_NEAREST            the nearest a mask stands to the camera, in studs
	  Place.begin() / Place.finish()  around a frame's plays: finish sets the pixel share from the
	                                layers laid (down at once, up after RAISE_AFTER passes)
	  Place.share()                 the pixel share in use

	Mutates: the play's layers and twins, and pData._shapes (a record whose part is gone
	leaves the list; its layer rests in pData._spare for the play's next record).
	Cross-file: Matte/init calls Place.frame from _placeMattes, which Engine.luau runs at the
	END of its frame step: a sheet is cut to where its part stands, so laid any earlier it
	is a frame behind a part that moves or grows fast.
]]

local GraphMod = require(script.Parent.Parent.Graph)
local ContainerFade = require(script.Parent.Parent.Container.Fade)
local FlipbookMod = require(script.Parent.Parent.Flipbook)
local Field = require(script.Parent.Field)
local Layer = require(script.Parent.Layer)
local Twins = require(script.Parent.Twins)
local View = require(script.Parent.View)

local Place = {}

local LEAD_KEEPS = 1.2
local MASK_SHARE = 0.9
Place.MASK_NEAREST = 1

local laid = 0
local share = 1
local RAISE_AFTER = 120
local roomFor = 0

function Place.begin()
	laid = 0
end

function Place.finish()
	local wanted = View.shareOf(laid)
	if wanted < share then
		share = wanted
		roomFor = 0
	elseif wanted > share then
		roomFor += 1
		if roomFor >= RAISE_AFTER then
			share = wanted
			roomFor = 0
		end
	else
		roomFor = 0
	end
end

function Place.share()
	return share
end

local function leave(matte, record)
	Twins.destroy(record)
	if not matte._layer then
		Layer.rest(record.layer)
		table.insert(matte._spare, record.layer)
	end
end

local function placeShared(pData, camera, shown, mask)
	local frame = camera.CFrame
	local size = camera.ViewportSize
	local aspect = size.X / math.max(size.Y, 1)
	local shapes = pData._shapes
	local total = 0
	local count = 0
	local reach = 0
	local nearest = math.huge
	local shrink = pData._shrink or 1
	local first = pData._shrink == nil
	local sceneReach = View.sceneReach(camera.FieldOfView, aspect)
	Twins.scene(frame.Position, shrink)
	local largest = nil
	local largestLooks = 0
	local leadLooks = 0
	for index = #shapes, 1, -1 do
		local record = shapes[index]
		if not Twins.alive(record) then
			leave(pData, record)
			shapes[index] = shapes[#shapes]
			shapes[#shapes] = nil
		else
			local shapeFrame, shapeSize = Twins.follow(record)
			if shapeFrame then
				local centre = shapeFrame.Position
				local along = View.along(frame, centre)
				local half = shapeSize.Magnitude * 0.5
				total += along
				count += 1
				reach = math.max(reach, along + half)
				nearest = math.min(nearest, along - half)
				local looks = half / math.max((centre - frame.Position).Magnitude, View.NEAREST)
				if looks > largestLooks then
					largest = record
					largestLooks = looks
				end
				if record == pData._lead then
					leadLooks = looks
				end
			end
		end
	end
	if first and count > 0 then
		shrink = View.shrinkFor(reach, nearest, sceneReach)
		if shrink ~= 1 then
			Twins.scene(frame.Position, shrink)
			for _, record in ipairs(shapes) do
				Twins.follow(record)
			end
		end
	end
	local sheet = nil
	if count > 0 and pData.ViewMode == View.MODES.SemiTilt then
		local lead = pData._lead
		if leadLooks == 0 or largestLooks > leadLooks * LEAD_KEEPS then
			lead = largest
		end
		if not lead or not lead.frame then
			for _, record in ipairs(shapes) do
				if record.frame then
					lead = record
					break
				end
			end
		end
		pData._lead = lead
		local group = pData._group
		View.groupStart(group, lead.frame)
		for _, record in ipairs(shapes) do
			if record.frame then
				View.groupAdd(group, record.frame, record.size)
			end
		end
		local groupFrame, groupSize = View.groupBox(group)
		sheet = View.sheet(pData._sheet, frame, camera.FieldOfView, aspect, size.Y, groupFrame, groupSize, share)
	elseif count > 0 then
		local depth = View.sharedDepth(pData.ViewMode, nearest, total / count)
		sheet = View.facing(pData._sheet, frame, camera.FieldOfView, aspect, size.Y, depth, share)
	end
	if sheet then
		laid += 1
	end
	if mask and count > 0 then
		mask.distance = math.max(nearest * MASK_SHARE, Place.MASK_NEAREST)
	end
	Layer.place(pData._layer, camera, sheet, reach, pData.TextureScale, Field.SPANS, pData._picture, shown, mask, shrink)
	if count > 0 then
		pData._shrink = View.shrinkFor(reach, nearest, sceneReach)
	end
end

local function clockOf(pData, position, elapsed, graph, seed)
	if not graph then
		return elapsed
	end
	return math.max(GraphMod.QueryPointsWithTime(position, graph, seed), 0) * pData.LifeTime
end

function Place.frame(pData, camera)
	local elapsed = pData._effectiveElapsed
	local frame = camera.CFrame
	local size = camera.ViewportSize
	local aspect = size.X / math.max(size.Y, 1)
	local fieldOfView = camera.FieldOfView

	local position = math.clamp(elapsed / pData.LifeTime, 0, 1)
	local graphs = pData.Graphs
	local seeds = pData.Seeds
	local brightness = math.max(GraphMod.QueryPointsWithTime(position, graphs.Brightness, seeds.Brightness), 0)
	local transparency = math.clamp(GraphMod.QueryPointsWithTime(position, graphs.Transparency, seeds.Transparency), 0, 1)
	transparency = ContainerFade.number(transparency, ContainerFade.of(pData._drive))
	local color = GraphMod.QueryColorPointWithTime(position, graphs.Color)
	local edgeColor = nil
	if pData._mask then
		local edge = math.max(GraphMod.QueryPointsWithTime(position, graphs.EdgeBrightness, seeds.EdgeBrightness), 0)
		local pictureTint, edgeTint
		brightness, pictureTint, edgeTint = View.glow(brightness, edge)
		if pictureTint < 1 then
			color = Color3.new(color.R * pictureTint, color.G * pictureTint, color.B * pictureTint)
		end
		local authored = GraphMod.QueryColorPointWithTime(position, graphs.EdgeColor)
		edgeColor = Color3.new(authored.R * edgeTint, authored.G * edgeTint, authored.B * edgeTint)
	end

	local flip = pData._flip
	local shown = flip and FlipbookMod.frameIndex(flip, clockOf(pData, position, elapsed, graphs.FlipbookTime, seeds.FlipbookTime), pData.LifeTime) or 0
	local mask = pData._mask
	if mask then
		local maskFlip = pData._maskFlip
		mask.frame = maskFlip and FlipbookMod.frameIndex(maskFlip, clockOf(pData, position, elapsed, graphs.MaskFlipbookTime, seeds.MaskFlipbookTime), pData.LifeTime) or 0
	end

	if pData._layer then
		placeShared(pData, camera, shown, mask)
		Layer.look(pData._layer, brightness, transparency, color, edgeColor)
		return
	end

	local shapes = pData._shapes
	local sceneReach = View.sceneReach(fieldOfView, aspect)
	for index = #shapes, 1, -1 do
		local record = shapes[index]
		if not Twins.alive(record) then
			leave(pData, record)
			shapes[index] = shapes[#shapes]
			shapes[#shapes] = nil
		else
			local shrink = record.shrink or 1
			local first = record.shrink == nil
			Twins.scene(frame.Position, shrink)
			local shapeFrame, shapeSize = Twins.follow(record)
			local sheet = nil
			local reach = 0
			if shapeFrame then
				local along = View.along(frame, shapeFrame.Position)
				local half = shapeSize.Magnitude * 0.5
				reach = along + half
				record.shrink = View.shrinkFor(reach, along - half, sceneReach)
				if first and record.shrink ~= 1 then
					shrink = record.shrink
					Twins.scene(frame.Position, shrink)
					Twins.follow(record)
				end
				sheet = View.sheet(record.sheet, frame, fieldOfView, aspect, size.Y, shapeFrame, shapeSize, share)
				if mask then
					mask.distance = math.max((along - half) * MASK_SHARE, Place.MASK_NEAREST)
				end
			end
			if sheet then
				laid += 1
			end
			Layer.place(record.layer, camera, sheet, reach, pData.TextureScale, Field.SPANS, pData._picture, shown, mask, shrink)
			Layer.look(record.layer, brightness, transparency, color, edgeColor)
		end
	end
end

return Place
