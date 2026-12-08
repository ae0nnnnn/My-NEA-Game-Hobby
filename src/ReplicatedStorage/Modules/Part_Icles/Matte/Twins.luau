--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte/Twins  -  what a Matte's layer shows of a part.

	A part a Matte carries plays in the world as it does anywhere, hidden, and a twin of it
	stands in a layer's ViewportFrame as Glass, where Glass shows the layer's field. So
	whatever moves, sizes or reshapes the part knows nothing of the Matte, and what a
	ViewportFrame cannot draw (emitters, beams, trails, lights, a Highlight) plays in the
	world at the shape's own place. The twins are set to their parts once a frame.

	Engine facts:
	  A part is hidden by LocalTransparencyModifier 1 on itself and on each of its Decals
	  (the part's own does not reach them). It still casts a shadow, so that is switched off.
	  A Highlight draws on a hidden part only when the part is Glass, so the hidden part is
	  made Glass.
	  As Glass in a ViewportFrame a Part of any shape, a MeshPart and a union show the field. A
	  MeshPart with a TextureID shows nothing, and ApplyMesh brings the texture along. A
	  SpecialMesh shows the field as a Brick, Sphere, Cylinder or Wedge; a FileMesh one shows
	  nothing, so its twin is a MeshPart of the same mesh (AssetService:CreateMeshPartAsync,
	  once per mesh; nothing shows until it is there).

	  Twins.hide(part)                    hides a play's own copy in the world, as above
	  Twins.partsOf(holder) -> { BasePart }    the parts under a holder that draw something
	  Twins.single(source, backFaces) -> record
	      one mesh: its twin and, for a DoubleSided MeshPart, the mirrored twin that shows
	      its other side (Matte/Sides). record.shape is the twin, nil while its mesh loads.
	  Twins.group(holder, parts, backFaces, axes, spine) -> record
	      the pieces of one emit (a debris burst, a bolt, a rope, a Model's parts), shown
	      together. `axes` (Twins.AXES) names the box around them: World, Pivot (the holder
	      Model's own frame) or Spine (along the line from the first to the last piece that
	      shows among the first `spine` of them).
	  Twins.settle(record, viewport)      parents the twins there; later ones follow
	  Twins.follow(record) -> CFrame, Vector3
	      sets every twin to its part and gives the box the record is shown by, kept as
	      record.frame and record.size; nil while nothing of it shows. A piece that stands
	      Twins.FAR studs off is parked by its rig and counts for nothing.
	  Twins.alive(record) -> boolean      the part, or the holder, is still in the place
	  Twins.destroy(record)               the twins
	  Twins.dismiss(record)               the hidden part or holder itself

	Mutates: the hidden parts (copies a play owns, never pooled afterwards) and the twins
	(CLONES made here, without children).
	Cross-file: Matte/init makes the records (_matteJoin, _matteCarry) and Matte/Place
	follows them at the end of the engine's step, after every play has moved its parts.
]]

local AssetService = game:GetService("AssetService")
local Sides = require(script.Parent.Sides)
local View = require(script.Parent.View)

local Twins = {}

Twins.AXES = { World = "World", Pivot = "Pivot", Spine = "Spine" }
Twins.FAR = 1e8
local SHAPE_TRANSPARENCY = 0.99
local RETRY_SECONDS = 5

local SCALED = {
	[Enum.MeshType.Brick] = true,
	[Enum.MeshType.Sphere] = true,
	[Enum.MeshType.Cylinder] = true,
	[Enum.MeshType.Wedge] = true,
}

function Twins.hide(part)
	part.Material = Enum.Material.Glass
	part.LocalTransparencyModifier = 1
	part.CastShadow = false
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("Decal") then
			child.LocalTransparencyModifier = 1
		end
	end
end

function Twins.partsOf(holder)
	local parts = {}
	for _, descendant in ipairs(holder:GetDescendants()) do
		if descendant:IsA("BasePart") and descendant.Transparency < 1 then
			table.insert(parts, descendant)
		end
	end
	return parts
end

local function dress(twin)
	twin.Name = "Shape"
	twin.Archivable = false
	twin.Material = Enum.Material.Glass
	twin.Transparency = SHAPE_TRANSPARENCY
	twin.LocalTransparencyModifier = 0
	twin.CastShadow = false
	if twin:IsA("MeshPart") then
		twin.TextureID = ""
	end
end

local meshParts = {}

local function meshPart(meshId)
	local entry = meshParts[meshId]
	if not entry then
		entry = { part = nil, loading = false, failedAt = nil }
		meshParts[meshId] = entry
	end
	if entry.part then
		return entry.part
	end
	if entry.loading or (entry.failedAt and os.clock() - entry.failedAt < RETRY_SECONDS) then
		return nil
	end
	entry.loading = true
	task.spawn(function()
		local ok, made = pcall(function()
			return AssetService:CreateMeshPartAsync(Content.fromUri(meshId))
		end)
		entry.loading = false
		if ok and made then
			made.Anchored = true
			made.CanCollide = false
			made.CanQuery = false
			made.CanTouch = false
			dress(made)
			entry.part = made
		else
			entry.failedAt = os.clock()
		end
	end)
	return nil
end

local sceneEye = Vector3.zero
local sceneShrink = 1

function Twins.scene(eye, shrink)
	sceneEye = eye
	sceneShrink = shrink
end

local function seated(frame)
	if sceneShrink == 1 then
		return frame
	end
	return frame + (frame.Position - sceneEye) * (sceneShrink - 1)
end

local function sceneMoved(unit)
	return unit.shrink ~= sceneShrink or (sceneShrink ~= 1 and unit.eye ~= sceneEye)
end

local function reshape(twin, source)
	pcall(function()
		twin:ApplyMesh(source)
	end)
	twin.TextureID = ""
end

local function followPlain(unit)
	local source = unit.source
	local moved = sceneMoved(unit)
	local frame = source.CFrame
	if frame ~= unit.frame or moved then
		unit.frame = frame
		local seat = seated(frame)
		unit.twin.CFrame = seat
		if unit.other then
			unit.other.CFrame = seat * unit.mirror
		end
	end
	local size = source.Size
	if size ~= unit.size or unit.shrink ~= sceneShrink then
		unit.size = size
		unit.box = size
		unit.twin.Size = size * sceneShrink
		if unit.other then
			unit.other.Size = size * sceneShrink
		end
	end
	unit.shrink = sceneShrink
	unit.eye = sceneEye
	if unit.watch then
		local meshId = source.MeshId
		local meshSize = source.MeshSize
		if meshId ~= unit.meshId or meshSize ~= unit.meshSize then
			unit.meshId = meshId
			unit.meshSize = meshSize
			reshape(unit.twin, source)
			if unit.other then
				reshape(unit.other, source)
			end
		end
	end
	unit.live = math.abs(frame.X) < Twins.FAR
end

local function followScaled(unit)
	followPlain(unit)
	local scale = unit.mesh.Scale
	if scale ~= unit.scale then
		unit.scale = scale
		unit.twinMesh.Scale = scale
	end
	unit.box = unit.size * scale
end

local function followFile(unit)
	local mesh = unit.mesh
	local meshId = mesh.MeshId
	if meshId ~= unit.meshId then
		unit.meshId = meshId
		if unit.twin then
			unit.twin:Destroy()
			unit.twin = nil
		end
	end
	local twin = unit.twin
	if not twin then
		local template = meshId ~= "" and meshPart(meshId) or nil
		if not template then
			unit.live = false
			return
		end
		twin = Instance.fromExisting(template)
		unit.twin = twin
		unit.meshSize = template.MeshSize
		unit.frame = nil
		unit.size = nil
		twin.Parent = unit.viewport
	end
	local frame = unit.source.CFrame
	if unit.offset then
		frame = frame * unit.offset
	end
	if frame ~= unit.frame or sceneMoved(unit) then
		unit.frame = frame
		twin.CFrame = seated(frame)
	end
	local size = unit.meshSize * mesh.Scale
	if size ~= unit.size or unit.shrink ~= sceneShrink then
		unit.size = size
		unit.box = size
		twin.Size = size * sceneShrink
	end
	unit.shrink = sceneShrink
	unit.eye = sceneEye
	unit.live = math.abs(frame.X) < Twins.FAR
end

local function newUnit(source, backFaces, watch)
	local unit = {
		source = source,
		twin = nil,
		other = nil,
		mirror = nil,
		viewport = nil,
		frame = nil,
		size = nil,
		box = nil,
		live = false,
		watch = false,
		meshId = nil,
		mesh = nil,
		twinMesh = nil,
		scale = nil,
		meshSize = nil,
		offset = nil,
		follow = followPlain,
	}
	local mesh = not source:IsA("MeshPart") and source:FindFirstChildOfClass("SpecialMesh") or nil
	if mesh and mesh.MeshType == Enum.MeshType.FileMesh then
		unit.mesh = mesh
		unit.follow = followFile
		local offset = mesh.Offset
		if offset.Magnitude > 0 then
			unit.offset = CFrame.new(offset)
		end
		return unit
	end

	local twin = Instance.fromExisting(source)
	dress(twin)
	unit.twin = twin
	unit.frame = source.CFrame
	unit.size = source.Size
	unit.box = unit.size
	unit.live = math.abs(unit.frame.X) < Twins.FAR
	if mesh and SCALED[mesh.MeshType] then
		local twinMesh = Instance.fromExisting(mesh)
		twinMesh.TextureId = ""
		twinMesh.Parent = twin
		unit.mesh = mesh
		unit.twinMesh = twinMesh
		unit.scale = mesh.Scale
		unit.box = unit.size * unit.scale
		unit.follow = followScaled
	elseif source:IsA("MeshPart") then
		unit.watch = watch
		unit.meshId = source.MeshId
		unit.meshSize = source.MeshSize
		local axis = Sides.wanted(source) and Sides.axis(backFaces, source.Size)
		if axis then
			unit.other, unit.mirror = Sides.twin(twin, axis)
		end
	end
	return unit
end

function Twins.single(source, backFaces)
	local unit = newUnit(source, backFaces, true)
	return { source = source, unit = unit, shape = unit.twin, frame = nil, size = nil }
end

function Twins.group(holder, parts, backFaces, axes, spine)
	local units = table.create(#parts)
	for index, part in ipairs(parts) do
		units[index] = newUnit(part, backFaces, false)
	end
	return {
		holder = holder,
		units = units,
		axes = axes or Twins.AXES.World,
		spine = spine or #parts,
		box = {},
		frame = nil,
		size = nil,
	}
end

local function settleUnit(unit, viewport)
	unit.viewport = viewport
	if unit.twin then
		unit.twin.Parent = viewport
	end
	if unit.other then
		unit.other.Parent = viewport
	end
end

function Twins.settle(record, viewport)
	if record.unit then
		settleUnit(record.unit, viewport)
		return
	end
	for _, unit in ipairs(record.units) do
		settleUnit(unit, viewport)
	end
end

local function followGroup(record)
	local units = record.units
	local spine = record.spine
	local first = nil
	local last = nil
	local live = 0
	for index = 1, #units do
		local unit = units[index]
		unit.follow(unit)
		if unit.live then
			live += 1
			if index <= spine then
				first = first or unit
				last = unit
			end
		end
	end
	if live == 0 then
		record.frame = nil
		record.size = nil
		return nil
	end

	local box = record.box
	if record.axes == Twins.AXES.Pivot then
		View.groupStart(box, record.holder:GetPivot())
	elseif record.axes == Twins.AXES.Spine and first and last ~= first then
		View.groupAlong(box, first.frame.Position, last.frame.Position)
	else
		View.groupWorld(box)
	end
	for index = 1, #units do
		local unit = units[index]
		if unit.live then
			View.groupAdd(box, unit.frame, unit.box)
		end
	end
	record.frame, record.size = View.groupBox(box)
	return record.frame, record.size
end

function Twins.follow(record)
	if record.units then
		return followGroup(record)
	end
	local unit = record.unit
	unit.follow(unit)
	record.shape = unit.twin
	if not unit.live then
		record.frame = nil
		record.size = nil
		return nil
	end
	record.frame = unit.frame
	record.size = unit.box
	return unit.frame, unit.box
end

function Twins.alive(record)
	local held = record.holder or record.source
	return held.Parent ~= nil
end

local function destroyUnit(unit)
	if unit.twin then
		unit.twin:Destroy()
		unit.twin = nil
	end
	if unit.other then
		unit.other:Destroy()
		unit.other = nil
	end
	unit.live = false
end

function Twins.destroy(record)
	if record.unit then
		destroyUnit(record.unit)
		record.shape = nil
		return
	end
	for _, unit in ipairs(record.units) do
		destroyUnit(unit)
	end
end

function Twins.dismiss(record)
	local held = record.holder or record.source
	if held.Parent then
		held:Destroy()
	end
end

return Twins
