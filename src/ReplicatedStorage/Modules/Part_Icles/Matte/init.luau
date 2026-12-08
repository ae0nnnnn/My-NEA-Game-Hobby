--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Matte mixin  -  Emit and Update for Mattes: a transformed Part that draws nothing itself and turns
	the part-icles nested in it into windows onto one picture.
	Each shape has a layer (Matte/Layer): a picture on a sheet where the shape is, hidden and covering
	as the world dictates (View.sheet). That is View Mode Tilted; the other modes share one layer.
	A shape is the part of a nested emit: a mesh copy (EmitPart: _matteFor, _matteJoin), or a debris
	burst, bolt, rope or Model copy (_matteCarry: one shape for one emit). It plays hidden in the world
	while a Glass twin stands in the layer's ViewportFrame (Matte/Twins), showing the field
	(Matte/Field: the Matte's texture, square, Texture Scale view heights tall, repeated over the
	view). A DoubleSided mesh gets a mirrored twin (Matte/Sides). Shapes move by their own settings
	but drop their own look; emitters, beams, trails, lights and Highlights play in the world.
	Over the Lifetime: Brightness, Transparency and Color; a flipbook on Flipbook's clock, its Timeline
	graph that clock's time. A mask cuts the shapes where it is opaque, Edge Color / Edge Brightness
	tinting its rim (View.glow). Client or plugin only.
	Mutates its own copy of the RenderTemplate and its layers; a shape is a CLONE of its own play,
	never pooled. Field.store (plugin only) writes the LIVE item's stored field.
	Cross-file: Emit.luau calls _matteFor before reading a copy's decals and _matteJoin before
	parenting it; Rocks, Lightning, Rope and EmitModel call _matteCarry before parenting; NestedEmit.walk
	forwards emitCtx._matte; Engine calls _placeMattes at the END of its step.
]]

local GraphMod = require(script.Parent.Graph)
local RangeMod = require(script.Parent.Range)
local Constants = require(script.Parent.PartConstants)
local Pool = require(script.Parent.Pool)
local NestedEmit = require(script.Parent.NestedEmit)
local ParticlesMod = require(script.Parent.Particles)
local FlipbookMod = require(script.Parent.Flipbook)
local Preload = require(script.Parent.Preload)
local GuiHost = require(script.Parent.GuiHost)
local Log = require(script.Parent.Log)
local Field = require(script.Field)
local Layer = require(script.Layer)
local LayerPool = require(script.LayerPool)
local Looks = require(script.Looks)
local Place = require(script.Place)
local Twins = require(script.Twins)
local View = require(script.View)

local STALLED_PLAY_SECONDS = 180

local IS_PLUGIN = pcall(function()
	return game:GetService("Selection"):Get()
end)

return function(Particle)

local warnedNoScreen = false
local playing = {}
local preloaded = setmetatable({}, { __mode = "k" })

function Particle._isMatte(item)
	return item:IsA("BasePart") and item:GetAttribute("IsMatte") == true
end

function Particle:SyncMatteField(item)
	local config = item:FindFirstChild("PartIcleProperties")
	if not config then
		return false
	end
	local stored = true
	local changed = false
	local texture = config:GetAttribute("Texture") or ""
	if not Field.inStep(item, texture) then
		stored = Field.store(item, texture)
		changed = true
	end
	local frames = Field.flipbookTextures(item)
	if not Field.framesInStep(item, frames) then
		stored = Field.storeFrames(item, frames) and stored
		changed = true
	end
	local mask = config:GetAttribute("MaskTexture") or ""
	if not Field.maskInStep(item, mask) then
		stored = Field.storeMask(item, mask) and stored
		changed = true
	end
	local maskFrames = Field.flipbookTextures(item, Field.MASK_FLIPBOOK)
	if not Field.maskFramesInStep(item, maskFrames) then
		stored = Field.storeMaskFrames(item, maskFrames) and stored
		changed = true
	end
	if changed then
		LayerPool.drop(item)
		Looks.drop(item)
	end
	return stored
end

function Particle:_dropMatteLayers()
	LayerPool.flush()
	Looks.flush()
end

function Particle:_matteFor(emitCtx, visualPart)
	local matte = emitCtx and emitCtx._matte
	if not matte or matte._released then
		return nil
	end
	for _, child in ipairs(visualPart:GetChildren()) do
		if child:IsA("Decal") or child:IsA("SurfaceAppearance") then
			child:Destroy()
		elseif child:IsA("SpecialMesh") then
			child.TextureId = ""
		end
	end
	if visualPart:IsA("MeshPart") then
		visualPart.TextureID = ""
	end
	return matte
end

local function seat(matte, record)
	record.layer = matte._layer or table.remove(matte._spare) or LayerPool.take(matte._sourceItem, matte._host, matte._folder)
	record.sheet = record.layer.sheet
	Twins.settle(record, record.layer.viewport)
	table.insert(matte._shapes, record)
end

function Particle:_matteJoin(matte, pData)
	local visualPart = pData.VisualPart
	pData.SkipTransparency = true
	pData.SkipColor = true
	pData._noPool = true
	Twins.hide(visualPart)
	seat(matte, Twins.single(visualPart, matte.BackFaces))
end

function Particle:_matteCarry(emitCtx, pData, parts, axes, spine)
	local matte = emitCtx and emitCtx._matte
	if not matte or matte._released then
		return false
	end
	local holder = pData.VisualPart
	parts = parts or Twins.partsOf(holder)
	pData._noPool = true
	pData._matteCarried = true
	for _, part in ipairs(parts) do
		Twins.hide(part)
	end
	seat(matte, Twins.group(holder, parts, matte.BackFaces, axes, spine))
	return true
end

function Particle:UpdateMatte(pData, dt, currentTime)
	local copy = pData.VisualPart
	if not copy or not copy.Parent then return true end
	if currentTime - pData.StartTime > STALLED_PLAY_SECONDS then return true end

	local timescale = 1
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		timescale = pData._tsOverride
	end
	local elapsed = pData._effectiveElapsed
	if not pData._timeFrozen then
		elapsed = math.clamp(elapsed + dt * timescale, 0, pData.LifeTime)
		pData._effectiveElapsed = elapsed
	end

	local followed = pData._followItem
	if followed and followed.Parent then
		copy.CFrame = followed.CFrame
	end
	return elapsed >= pData.LifeTime and #pData._shapes == 0
end

function Particle:_placeMattes()
	LayerPool.sweep()
	Looks.sweep()
	if #playing == 0 then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	Place.begin()
	for _, pData in ipairs(playing) do
		Place.frame(pData, camera)
	end
	Place.finish()
end

function Particle:EmitMatte(item, link, emitCtx)
	if not item or not item.Parent then return end
	local data = self:GetEmitData(item, emitCtx)
	if not data or not data.RenderTemplate then return end

	local host = GuiHost.resolveContainer()
	local camera = workspace.CurrentCamera
	if not host or not camera then
		if not warnedNoScreen then
			warnedNoScreen = true
			Log.warn("[Part-Icles] a Matte draws on a player's screen: emit it from a LocalScript. Nothing was emitted.")
		end
		return
	end
	if IS_PLUGIN then
		self:SyncMatteField(item)
	end

	local copy = Pool.acquireOrCopyBare(data.RenderTemplate, "Matte", false)
	copy.Archivable = false
	for _, descendant in ipairs(copy:GetDescendants()) do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = false
		end
	end
	local worldCFrame, tiedToSource = Constants.playOrigin(item.CFrame, emitCtx)
	copy.CFrame = worldCFrame
	copy.Parent = data.EmitParent or NestedEmit.resolveCloneParent(item, link, emitCtx) or self:GetFolder()

	local graphs = {
		Brightness = data.Brightness,
		Transparency = data.Transparency,
		Color = data.Color,
		EdgeBrightness = data.MaskEdgeBrightness,
		EdgeColor = data.MaskEdgeColor,
		FlipbookTime = data.FlipbookTime,
		MaskFlipbookTime = data.MaskFlipbookTime,
	}
	local pData = {
		Type = "Matte",
		VisualPart = copy,
		Events = data.Events,
		StartTime = os.clock(),
		TotalKeyFrames = 1,
		CurrentStep = -1,
		LifeTime = math.max(RangeMod.RandomValueFromRange(data.Lifetime), 0.001),
		PartLife = 0,
		Graphs = graphs,
		Seeds = {
			Brightness = GraphMod.GenerateSeed(graphs.Brightness),
			Transparency = GraphMod.GenerateSeed(graphs.Transparency),
			EdgeBrightness = GraphMod.GenerateSeed(graphs.EdgeBrightness),
			FlipbookTime = graphs.FlipbookTime and GraphMod.GenerateSeed(graphs.FlipbookTime),
			MaskFlipbookTime = graphs.MaskFlipbookTime and GraphMod.GenerateSeed(graphs.MaskFlipbookTime),
		},
		_effectiveElapsed = 0,
		TextureScale = data.TextureScale,
		BackFaces = data.BackFaces,
		ViewMode = data.ViewMode,
		_host = host,
		_folder = self:GetFolder(),
		_layer = nil,
		_sheet = {},
		_group = {},
		_lead = nil,
		_shapes = {},
		_spare = {},
		_picture = nil,
		_flip = nil,
		_mask = nil,
		_maskFlip = nil,
		_followItem = tiedToSource and item or nil,
		_drive = emitCtx and emitCtx._containerDrive or nil,
	}
	pData._sourceItem = item
	local pooled = data.Pool ~= false
	if not pooled then
		LayerPool.drop(item)
		Looks.drop(item)
	end
	if data.ViewMode ~= View.MODES.Tilted then
		pData._layer = LayerPool.take(item, host, pData._folder)
		pData._sheet = pData._layer.sheet
	end

	local frames = data.FlipbookMode ~= "None" and Field.frames(item) or {}
	if #frames > 0 then
		pData._flip = FlipbookMod.layerState(nil, frames, data.FlipbookMode,
			RangeMod.RandomValueFromRange(data.FlipbookFramerate), data.FlipbookStartRandom, data.FlipbookReverse)
		if not preloaded[frames[1]] then
			preloaded[frames[1]] = true
			Preload.ask(frames)
		end
	end
	pData._picture = {
		owner = item,
		backing = Field.BACKING,
		needsLook = false,
		plane = function(index)
			return Field.bare(index, "Field")
		end,
		look = function(frame)
			return frames[frame] or Field.still(item)
		end,
	}

	local maskFrames = data.MaskFlipbookMode ~= "None" and Field.maskFrames(item) or {}
	local maskStill = Field.maskStill(item)
	if #maskFrames > 0 then
		pData._maskFlip = FlipbookMod.layerState(nil, maskFrames, data.MaskFlipbookMode,
			RangeMod.RandomValueFromRange(data.MaskFlipbookFramerate), data.MaskFlipbookStartRandom, data.MaskFlipbookReverse)
		if not preloaded[maskFrames[1]] then
			preloaded[maskFrames[1]] = true
			Preload.ask(maskFrames)
		end
	end
	if #maskFrames > 0 or maskStill then
		pData._mask = {
			distance = Place.MASK_NEAREST,
			scale = data.MaskScale,
			frame = 0,
			from = {
				owner = item,
				needsLook = true,
				plane = function(index)
					return Field.bare(index, "Mask")
				end,
				look = function(frame)
					return maskFrames[frame] or maskStill
				end,
			},
		}
	end

	pData._onReclaim = function()
		pData._released = true
		local listed = table.find(playing, pData)
		if listed then
			playing[listed] = playing[#playing]
			playing[#playing] = nil
		end
		local function done(layer)
			if pooled then
				LayerPool.give(item, layer)
			else
				Layer.destroy(layer)
			end
		end
		for _, record in ipairs(pData._shapes) do
			Twins.destroy(record)
			if not pData._layer then
				done(record.layer)
			end
			Pool.dropCloneMap(record.holder or record.source)
			Twins.dismiss(record)
		end
		if pData._layer then
			done(pData._layer)
		end
		for _, layer in ipairs(pData._spare) do
			done(layer)
		end
		if not pooled then
			Looks.drop(item)
		end
	end
	pData._parentAlive = NestedEmit.parentAliveFor(data, emitCtx)
	Particle._seedTsOverride(pData, item)

	pData._nestedAlive = { true }
	self:_registerEmit(pData, emitCtx)
	table.insert(playing, pData)

	local alive = self:_makeAliveCheck()
	for _, descendant in ipairs(copy:GetDescendants()) do
		ParticlesMod.EnableEmitSingle(descendant, alive)
	end

	NestedEmit.walk(self, data.RenderTemplate, copy, pData._nestedAlive, emitCtx, nil, function(carriedItem, carriedCtx)
		carriedCtx._matte = pData
		NestedEmit.keepPlace(carriedItem, carriedCtx, data.RenderTemplate)
	end)
end

end
