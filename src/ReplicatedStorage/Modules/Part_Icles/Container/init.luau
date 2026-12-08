--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Container Mixin  -  Emit + Update for Containers: a transformed Part or Attachment that draws
	nothing itself and drives the ParticleEmitters, Beams and Trails it holds.

	Each emit copies the RenderTemplate, fires every emitter the copy holds, at any depth (each
	with its own EmitCount / EmitDelay / EmitDuration) and, for the length of the play, writes their
	Rate, Size, TimeScale, Brightness, SpreadAngle, LightInfluence and LightEmission from the
	Container's graphs, and their Color from its colour by its Color Mode (Container/Drive,
	Container/Colors), at the position its Mode gives each emitter (Container/Clock). Only the
	COPY is written, so two plays never share a timeline. A graph's random envelope is rolled once
	per play and shared by every emitter.
	An Attachment copy rides a carrier that mirrors the source's part; a Part copy is moved to
	its source every frame. The parts under the copy's root are kept where the RenderTemplate
	has them from its own root (a part's CFrame does not move the parts under it).
	The copy is destroyed on release (no pool kind).
	Emit only: Lifecycle's Animate dispatch sends a Container here, because Animate plays the
	real RenderTemplate.
	Transformed items inside the RenderTemplate are carried: fired from the source (NestedEmit)
	with the copy as their link, each where it stands in the RenderTemplate. Each gets a record
	of what the Container asks of its particles (Drive.collectCarried), handed down as
	emitCtx._containerDrive. The native emitters, Beams and Trails inside a carried item's
	emitted copy are adopted (Particle:_adoptIntoContainer, called by those emits before they
	fire the copy) and driven like the Container's own. A transformed Beam or Trail reads its
	record in its own update (Container/Lines).
	Transparency (Container/Fade) reaches everything that draws: the copy's emitters, lines,
	plain parts, decals, Highlights and lights (Drive.collectSurfaces, taken only when the play
	fades), what a carried item's copy holds (Drive.adopt), and each carried part-icle through
	its record. A Container carried by another folds the outer one's fade into its own
	(pData._outer), all the way down.
	Pending emits stop when the copy is released, so the play is kept at least as long as they need.
]]

local GraphMod = require(script.Parent.Graph)
local RangeMod = require(script.Parent.Range)
local Constants = require(script.Parent.PartConstants)
local Pool = require(script.Parent.Pool)
local NestedEmit = require(script.Parent.NestedEmit)
local ParticlesMod = require(script.Parent.Particles)
local VisualHost = require(script.Parent.VisualHost)
local TypeRegistry = require(script.Parent.TypeRegistry)
local Clock = require(script.Clock)
local Colors = require(script.Colors)
local Drive = require(script.Drive)

local STALLED_PLAY_SECONDS = 180

return function(Particle)

function Particle._isContainer(item)
	return (item:IsA("BasePart") or item:IsA("Attachment")) and item:GetAttribute("IsContainer") == true
end

local function basePartAncestor(instance)
	local parent = instance.Parent
	while parent do
		if parent:IsA("BasePart") then
			return parent
		end
		parent = parent.Parent
	end
	return nil
end

local function hostAttachment(particle, item, copy, data, link, emitCtx)
	local worldCFrame = Constants.playOrigin(item.WorldCFrame, emitCtx)
	local parent = data.EmitParent or NestedEmit.resolveCloneParent(item, link, emitCtx)
	local carrier = nil
	if not parent then
		local anchor = basePartAncestor(item)
		if anchor then
			carrier = VisualHost.acquireCarrier(anchor)
			parent = carrier
		else
			parent = VisualHost.worldCarrier()
		end
	end
	local parentCFrame = CFrame.new()
	if parent:IsA("BasePart") then
		parentCFrame = parent.CFrame
	end
	copy.CFrame = parentCFrame:ToObjectSpace(worldCFrame)
	copy.Parent = parent
	return carrier
end

local function hostPart(particle, item, copy, data, link, emitCtx)
	local worldCFrame, tiedToSource = Constants.playOrigin(item.CFrame, emitCtx)
	copy.CFrame = worldCFrame
	copy.Parent = data.EmitParent or NestedEmit.resolveCloneParent(item, link, emitCtx) or particle:GetFolder()
	return tiedToSource
end

local function layoutOf(copy, template)
	local map = Pool.cloneMapOf(copy)
	if not map then
		return nil
	end
	local rootFrame = Constants.resolveLinkCFrame(template)
	local layout = nil
	for source, clone in pairs(map) do
		if clone ~= copy and clone:IsA("BasePart") then
			layout = layout or {}
			table.insert(layout, { part = clone, offset = rootFrame:ToObjectSpace(source.CFrame) })
		end
	end
	return layout
end

local function placeLayout(pData)
	local layout = pData._layout
	if not layout then
		return
	end
	local rootFrame = Constants.resolveLinkCFrame(pData.VisualPart)
	if rootFrame == pData._layoutFrame then
		return
	end
	pData._layoutFrame = rootFrame
	for _, entry in ipairs(layout) do
		entry.part.CFrame = rootFrame * entry.offset
	end
end

function Particle:UpdateContainer(pData, dt, currentTime)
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
	placeLayout(pData)

	if pData._drives then
		Drive.step(pData, elapsed)
	end
	return elapsed >= pData.LifeTime
end

function Particle:_adoptIntoContainer(pData, emitCtx)
	local record = emitCtx and emitCtx._containerDrive
	if record then
		Drive.adopt(record, pData)
	end
end

function Particle:EmitContainer(item, link, emitCtx)
	if not item or not item.Parent then return end
	local data = self:GetEmitData(item, emitCtx)
	if not data or not data.RenderTemplate then return end

	local copy = Pool.acquireOrCopyBare(data.RenderTemplate, "Container", false)
	copy.Archivable = false
	for _, descendant in ipairs(copy:GetDescendants()) do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = false
		end
	end

	local driven = Drive.collect(copy)
	local lines = Drive.collectLines(copy)
	local activeGraphs = Drive.activeGraphs(data.DriveGraphs)
	local colorGraph = Drive.colorGraph(data.DriveColor, data.ColorMode)
	local colorReference = nil
	if colorGraph then
		colorReference = Colors.referenceHue(colorGraph)
	end
	local seeds = {}
	for key, graph in pairs(activeGraphs) do
		seeds[key] = GraphMod.GenerateSeed(graph)
	end
	local timings = {}
	for index, record in ipairs(driven) do
		timings[index] = record.timing
	end
	local containerLife = math.max(RangeMod.RandomValueFromRange(data.Lifetime), 0.001)
	local carried, carriedByItem = Drive.collectCarried(data.RenderTemplate, function(carriedItem)
		return TypeRegistry.read(carriedItem, "Lifetime")
	end, TypeRegistry.getTypeName)
	local outer = emitCtx and emitCtx._containerDrive
	local fades = activeGraphs.DriveTransparency ~= nil or outer ~= nil
	local surfaces = {}
	if fades then
		surfaces = Drive.collectSurfaces(copy, nil)
	end
	local carriedTimings = {}
	for index, record in ipairs(carried) do
		carriedTimings[index] = record.timing
	end
	local lineTimings = {}
	for index, record in ipairs(lines) do
		lineTimings[index] = record.timing
	end
	local playLength = math.max(
		Clock.playLength(containerLife, timings, Drive.slowestTimescale(driven, activeGraphs)),
		Clock.playLength(containerLife, lineTimings, Drive.lowestTimescale(activeGraphs)),
		Clock.playLength(containerLife, carriedTimings, 1)
	)

	local carrier = nil
	local followItem = nil
	if copy:IsA("Attachment") then
		carrier = hostAttachment(self, item, copy, data, link, emitCtx)
	elseif hostPart(self, item, copy, data, link, emitCtx) then
		followItem = item
	end

	local pData = {
		Type = "Container",
		VisualPart = copy,
		_carrier = carrier,
		Events = data.Events,
		StartTime = os.clock(),
		TotalKeyFrames = 1,
		CurrentStep = -1,
		LifeTime = playLength,
		PartLife = 0,
		Graphs = {},
		Seeds = seeds,
		_effectiveElapsed = 0,

		Mode = data.Mode,
		ContainerLife = containerLife,
		Driven = driven,
		Lines = lines,
		Carried = carried,
		Surfaces = surfaces,
		SurfaceTiming = { delay = 0, duration = 0, life = containerLife },
		ActiveGraphs = activeGraphs,
		ColorGraph = colorGraph,
		ColorMode = data.ColorMode,
		ColorReference = colorReference,
		Skips = data.DriveSkips,
		_outer = outer,
		_fades = fades,
		_drives = (next(activeGraphs) ~= nil or colorGraph ~= nil or outer ~= nil) and (#driven > 0 or #lines > 0 or #carried > 0 or #surfaces > 0),
		_values = {},
		_color = nil,
		_sampledPosition = nil,
		_followItem = followItem,
		_layout = layoutOf(copy, data.RenderTemplate),
		_layoutFrame = nil,
	}
	pData._sourceItem = item
	placeLayout(pData)
	for _, record in ipairs(carried) do
		record.play = pData
	end
	pData._onReclaim = function()
		pData._released = true
	end
	pData._parentAlive = NestedEmit.parentAliveFor(data, emitCtx)
	Particle._seedTsOverride(pData, item)

	if pData._drives then
		Drive.step(pData, 0)
	end

	pData._nestedAlive = { true }
	self:_registerEmit(pData, emitCtx)

	local alive = self:_makeAliveCheck()
	for _, descendant in ipairs(copy:GetDescendants()) do
		ParticlesMod.EnableEmitSingle(descendant, alive)
	end

	NestedEmit.walk(self, data.RenderTemplate, copy, pData._nestedAlive, emitCtx, nil, function(carriedItem, carriedCtx)
		carriedCtx._containerDrive = carriedByItem[carriedItem]
		NestedEmit.keepPlace(carriedItem, carriedCtx, data.RenderTemplate)
	end)
end

end
