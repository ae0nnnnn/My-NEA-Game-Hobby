--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte/Layer  -  one shape's picture: an invisible quad in the world, the shape's sheet
	(View.sheet: in a face of the shape's own box), a SurfaceGui on it holding a ViewportFrame
	that fills it, the ViewportFrame's own Camera at the game camera's eye, and the field: the
	planes that carry the texture (Matte/Field). The shape's Glass twins are parented into the
	ViewportFrame by Matte/Twins. The quad covers what the camera sees of the shape and no more.

	The SurfaceGui sits in a gui container (GuiHost: CoreGui for the plugin, PlayerGui in a game)
	with the quad as Adornee: a ViewportFrame in a SurfaceGui parented in Workspace draws nothing.

	Planes are laid in sheets: the picture behind every shape and, when the Matte has one, the mask
	in front of them all. A sheet has ONE set of planes, whatever its flipbook's length: a plane
	shows a frame by the SurfaceAppearance it wears, and the frame is changed by changing that
	(Matte/Looks keeps the item's copies of every frame between planes).

	  Layer.new(host, folder) -> layer      { quad, gui, viewport, eye, sheet, picture, mask }; hidden until placed
	  Layer.rest(layer)                     hides it for a later shape to take; its planes are kept
	  Layer.place(layer, camera, sheet, reach, scale, spans, from, frame, mask, shrink)   every frame
	      sheet is what View.sheet filled, or nil: the layer is then not shown.
	      from is where a sheet's planes and textures come from: { owner (the Matte item),
	      plane(index) -> a new bare plane of that span, or nil while it loads,
	      look(frame) -> the stored appearance of that frame (0 is the still picture) or nil,
	      backing (the colour of a textured plane, or nil), needsLook (a frame without a
	      texture is not shown: what is shown stays) }.
	      mask is nil or { distance, scale, from, frame }: the sheet in front
	  Layer.look(layer, brightness, transparency, color, edgeColor) every frame; writes what changed
	      color tints the picture, edgeColor (nil without a mask) the mask: its texture's own
	      colour shows where it is half see-through, the rim round a dissolve's holes
	  Layer.destroy(layer)                  takes the twins in the ViewportFrame with it

	Glow: SurfaceGui.Brightness above 1 is what a BloomEffect in Lighting picks up.
]]

local Looks = require(script.Parent.Looks)
local View = require(script.Parent.View)

local Layer = {}

local LAP = 1.0005
local PARKED = CFrame.new(0, 1e7, 0)

local function newSheet()
	return {
		fields = nil,
		wears = {},
		stored = {},
		shown = nil,
		away = false,
		side = 0,
		color = nil,
		places = {},
		plane = nil,
		columns = 0,
		rows = 0,
	}
end

function Layer.new(host, folder)
	local quad = Instance.new("Part")
	quad.Name = "MatteLayer"
	quad.Archivable = false
	quad.Anchored = true
	quad.CanCollide = false
	quad.CanQuery = false
	quad.CanTouch = false
	quad.CastShadow = false
	quad.Transparency = 1
	quad.Locked = true
	quad.Parent = folder

	local gui = Instance.new("SurfaceGui")
	gui.Name = "PartIclesMatte"
	gui.Archivable = false
	gui.ResetOnSpawn = false
	gui.Face = Enum.NormalId.Back
	gui.LightInfluence = 0
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.Adornee = quad
	gui.Enabled = false
	gui.Parent = host

	local viewport = Instance.new("ViewportFrame")
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.new(1, 1, 1)
	viewport.LightColor = Color3.new(0, 0, 0)
	viewport.Parent = gui

	local eye = Instance.new("Camera")
	eye.Parent = viewport
	viewport.CurrentCamera = eye

	return {
		quad = quad,
		gui = gui,
		viewport = viewport,
		eye = eye,
		sheet = {},
		picture = newSheet(),
		mask = nil,
		canvasX = 0,
		canvasY = 0,
		shown = false,
		brightness = 1,
		transparency = 0,
	}
end

local function build(index, count, plane)
	local fields = {}
	for _ = 1, count do
		local field = plane(index)
		if not field then
			break
		end
		table.insert(fields, field)
	end
	if #fields < count then
		for _, field in ipairs(fields) do
			field:Destroy()
		end
		return nil
	end
	return fields
end

local function undress(sheet, owner)
	for place, worn in pairs(sheet.wears) do
		if worn then
			Looks.give(owner, sheet.stored[place], worn)
		end
		sheet.wears[place] = nil
		sheet.stored[place] = nil
	end
	sheet.shown = nil
end

local function dress(sheet, from, frame)
	local stored = from.look(frame)
	if not stored and from.needsLook then
		return false
	end
	for place, field in ipairs(sheet.fields) do
		local worn = sheet.wears[place]
		if not worn or sheet.stored[place] ~= stored then
			if worn then
				Looks.give(from.owner, sheet.stored[place], worn)
			end
			local look = stored and Looks.take(from.owner, stored) or false
			if look then
				if from.backing then
					field.Color = from.backing
				end
				look.Parent = field
			end
			sheet.wears[place] = look
			sheet.stored[place] = stored or nil
		end
	end
	sheet.shown = frame
	sheet.color = nil
	return true
end

local function lay(sheet, viewport, cameraFrame, fieldOfView, aspect, distance, scale, spans, from, frame)
	local index, side, columns, rows = View.fit(fieldOfView, aspect, distance, scale, spans)
	if not sheet.fields or index ~= sheet.plane or columns ~= sheet.columns or rows ~= sheet.rows then
		local fields = build(index, columns * rows, from.plane)
		if fields then
			if sheet.fields then
				undress(sheet, from.owner)
				for _, field in ipairs(sheet.fields) do
					field:Destroy()
				end
			end
			for _, field in ipairs(fields) do
				field.CFrame = PARKED
				field.Parent = viewport
			end
			sheet.fields = fields
			sheet.plane = index
			sheet.columns = columns
			sheet.rows = rows
			sheet.side = 0
		end
	end
	local fields = sheet.fields
	if not fields then
		return
	end

	local laidOut = index == sheet.plane and columns == sheet.columns and rows == sheet.rows
	if laidOut and sheet.shown ~= frame then
		dress(sheet, from, frame)
	end
	if sheet.shown == nil then
		return
	end

	local places = sheet.places
	if laidOut then
		if side ~= sheet.side then
			sheet.side = side
			local lap = (#fields > 1) and LAP or 1
			local planeSize = Vector3.new(side * lap, side * lap, View.THICKNESS)
			for _, field in ipairs(fields) do
				field.Size = planeSize
			end
		end
		for row = 1, rows do
			for column = 1, columns do
				places[(row - 1) * columns + column] = View.tile(distance, side, column, columns, row, rows)
			end
		end
	end
	for place, field in ipairs(fields) do
		local kept = places[place]
		if kept then
			field.CFrame = cameraFrame * kept
		end
	end
	sheet.away = false
end

function Layer.place(layer, camera, sheet, reach, scale, spans, from, frame, mask, shrink)
	shrink = shrink or 1
	local size = camera.ViewportSize
	local visible = sheet ~= nil and size.Y >= 1 and size.X >= 1
	if visible ~= layer.shown then
		layer.shown = visible
		layer.gui.Enabled = visible
	end
	if not visible then
		return
	end
	local aspect = size.X / size.Y
	local fieldOfView = camera.FieldOfView
	local cameraFrame = camera.CFrame
	layer.eye.CFrame = sheet.eyeFrame
	layer.eye.FieldOfView = sheet.eyeFov
	layer.quad.Size = sheet.quadSize
	layer.quad.CFrame = sheet.quadFrame
	if sheet.canvasX ~= layer.canvasX or sheet.canvasY ~= layer.canvasY then
		layer.canvasX = sheet.canvasX
		layer.canvasY = sheet.canvasY
		layer.gui.CanvasSize = Vector2.new(sheet.canvasX, sheet.canvasY)
	end

	lay(layer.picture, layer.viewport, cameraFrame, fieldOfView, aspect, View.behind(reach) * shrink, scale, spans, from, frame)
	local cover = layer.mask
	if mask then
		if not cover then
			cover = newSheet()
			layer.mask = cover
		end
		lay(cover, layer.viewport, cameraFrame, fieldOfView, aspect, mask.distance * shrink, mask.scale, spans, mask.from, mask.frame)
	elseif cover and cover.fields and not cover.away then
		cover.away = true
		for _, field in ipairs(cover.fields) do
			field.CFrame = PARKED
		end
	end
end

function Layer.look(layer, brightness, transparency, color, edgeColor)
	if brightness ~= layer.brightness then
		layer.brightness = brightness
		layer.gui.Brightness = brightness
	end
	if transparency ~= layer.transparency then
		layer.transparency = transparency
		layer.viewport.ImageTransparency = transparency
	end
	local picture = layer.picture
	if picture.fields and picture.shown ~= nil and color ~= picture.color then
		picture.color = color
		for place, field in ipairs(picture.fields) do
			local worn = picture.wears[place]
			if not worn then
				field.Color = color
			elseif worn.Color ~= color then
				worn.Color = color
			end
		end
	end
	local cover = layer.mask
	if edgeColor ~= nil and cover and cover.fields and cover.shown ~= nil and edgeColor ~= cover.color then
		cover.color = edgeColor
		for place in ipairs(cover.fields) do
			local worn = cover.wears[place]
			if worn and worn.Color ~= edgeColor then
				worn.Color = edgeColor
			end
		end
	end
end

function Layer.rest(layer)
	layer.shown = false
	layer.gui.Enabled = false
end

function Layer.destroy(layer)
	layer.gui:Destroy()
	layer.quad:Destroy()
end

return Layer
