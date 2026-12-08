--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Container/Drive  -  the driven ParticleEmitters, Beams and Trails of ONE emitted copy of a
	Container's RenderTemplate: what each started with, and what the Container's graphs write.
	Writes the COPY only; the RenderTemplate is never written.
	  Drive.collect(copy) -> { { emitter, timing = { delay, duration, life }, base } }
	  Drive.collectLines(copy) -> line records { line, kind = "Beam" | "Trail", timing, base, state }
	  Drive.collectSurfaces(root, leaveOut) -> plain parts, decals, lights and highlights to fade
	  Drive.collectCarried(renderTemplate, readLifetime, typeOf) -> records, byItem
	      One record per outermost transformed item carried, read (never written) by its own code
	      through pData._drive / emitCtx._containerDrive: kind ("Mesh", "Beam", "Trail", "Reactor"),
	      rate, scale, timescale, brightness (multipliers), spreadX, spreadY, lightInfluence,
	      lightEmission (added), look and colorStamp, transparency, fadeByKind and fadeStamp (a
	      carried Container's), play, emitters, lines.
	  Drive.stream(record, rate, dt) -> rate, streamDt   a carried item's Enable loop under the graphs
	  Drive.adopt(record, carriedPlay) -> count   a carried play's native emitters join this play;
	      the play is marked _noPool, as its copy now holds written values
	  Drive.activeGraphs(graphs), Drive.slowestTimescale(records, graphs), Drive.lowestTimescale(graphs)
	  Drive.colorGraph(sequence, mode), Drive.apply(record, values, play), Drive.fadeFor(play, kind, values)
	  Drive.step(play, elapsed)   every record to where the play's clock holds it
	Size and Color affect particles already out, Rate and SpreadAngle only new ones. A sequence write
	allocates, so Size and Color are rebuilt only when they moved by a step.
]]

local Clock = require(script.Parent.Clock)
local Colors = require(script.Parent.Colors)
local Fade = require(script.Parent.Fade)
local Lines = require(script.Parent.Lines)
local GraphMod = require(script.Parent.Parent.Graph)
local TypeData = require(script.Parent.Parent.TypeRegistry.TypeData)

local DRIVE_GRAPHS = TypeData.ContainerDriveGraphs

local SCALE_STEP = 0.005
local COLOR_STEP = 1 / 128
local NO_SKIPS = {}
local NO_RECORDS = {}

local Drive = {}

local function hasTransformedAncestor(instance, root)
	local parent = instance.Parent
	while parent and parent ~= root do
		if parent:GetAttribute("Transformed") then
			return true
		end
		parent = parent.Parent
	end
	return false
end

function Drive.collect(copy)
	local records = {}
	for _, descendant in ipairs(copy:GetDescendants()) do
		if descendant:IsA("ParticleEmitter") and not hasTransformedAncestor(descendant, copy) then
			table.insert(records, {
				emitter = descendant,
				timing = {
					delay = math.max(tonumber(descendant:GetAttribute("EmitDelay")) or 0, 0),
					duration = Clock.maxDuration(descendant:GetAttribute("EmitDuration")),
					life = descendant.Lifetime.Max,
				},
				base = {
					rate = descendant.Rate,
					size = descendant.Size,
					transparency = descendant.Transparency,
					timeScale = descendant.TimeScale,
					brightness = descendant.Brightness,
					color = descendant.Color,
					spread = descendant.SpreadAngle,
					lightInfluence = descendant.LightInfluence,
					lightEmission = descendant.LightEmission,
				},
			})
		end
	end
	return records
end

local function newAsked(kind, instance, life, fadeKind)
	return {
		kind = kind,
		fadeKind = fadeKind,
		timing = {
			delay = math.max(tonumber(instance:GetAttribute("EmitDelay")) or 0, 0),
			duration = Clock.maxDuration(instance:GetAttribute("EmitDuration")),
			life = life,
		},
		rate = 1,
		scale = 1,
		timescale = 1,
		brightness = 1,
		spreadX = 0,
		spreadY = 0,
		lightInfluence = 0,
		lightEmission = 0,
		look = nil,
		colorStamp = 0,
		transparency = 0,
	}
end

function Drive.collectLines(copy)
	local records = {}
	for _, descendant in ipairs(copy:GetDescendants()) do
		local kind = Lines.kindOf(descendant)
		if kind and not descendant:GetAttribute("Transformed") and not hasTransformedAncestor(descendant, copy) then
			local life = 0
			if kind == "Trail" then
				life = descendant.Lifetime
			end
			local record = newAsked(kind, descendant, life, kind)
			record.line = descendant
			record.base = Lines.base(descendant, kind)
			record.state = {}
			table.insert(records, record)
		end
	end
	return records
end

local function surfaceKind(instance)
	if instance:IsA("BasePart") or instance:IsA("Decal") then
		return "Part"
	end
	if instance:IsA("Light") or instance:IsA("Highlight") then
		return "Effect"
	end
	return nil
end

function Drive.collectSurfaces(root, leaveOut)
	local records = {}
	local function take(instance)
		local kind = surfaceKind(instance)
		if not kind or (leaveOut and leaveOut[instance]) or hasTransformedAncestor(instance, root) then
			return
		end
		local base = {}
		if instance:IsA("Light") then
			base.brightness = instance.Brightness
		elseif instance:IsA("Highlight") then
			base.fill = instance.FillTransparency
			base.outline = instance.OutlineTransparency
		else
			base.transparency = instance.Transparency
		end
		table.insert(records, { surface = instance, kind = kind, base = base })
	end
	take(root)
	for _, descendant in ipairs(root:GetDescendants()) do
		take(descendant)
	end
	return records
end

local function fadeSurface(record, fade)
	if not Fade.moved(record.appliedFade or 0, fade) then
		return
	end
	record.appliedFade = fade
	local surface = record.surface
	local base = record.base
	if base.brightness then
		surface.Brightness = Fade.light(base.brightness, fade)
	elseif base.fill then
		surface.FillTransparency = Fade.number(base.fill, fade)
		surface.OutlineTransparency = Fade.number(base.outline, fade)
	else
		surface.Transparency = Fade.number(base.transparency, fade)
	end
end

function Drive.collectCarried(renderTemplate, readLifetime, typeOf)
	local records = {}
	local byItem = {}
	local function visit(node)
		for _, child in ipairs(node:GetChildren()) do
			if child:GetAttribute("Transformed") then
				local lifetime = readLifetime(child)
				local life = 0
				if typeof(lifetime) == "NumberRange" then
					life = lifetime.Max
				end
				local kind = Lines.kindOf(child) or "Mesh"
				if child:GetAttribute("IsForce") == true then
					kind = "Reactor"
				end
				local fadeKind = kind
				if typeOf then
					fadeKind = Fade.KIND_OF_TYPE[typeOf(child)]
				elseif kind == "Reactor" then
					fadeKind = nil
				end
				local record = newAsked(kind, child, life, fadeKind)
				record.item = child
				if child:GetAttribute("IsContainer") == true then
					record.isContainer = true
					record.fadeByKind = {}
					record.fadeStamp = 0
				end
				table.insert(records, record)
				byItem[child] = record
			else
				visit(child)
			end
		end
	end
	visit(renderTemplate)
	return records, byItem
end

local function isNeutral(graph, neutral)
	for _, keypoint in ipairs(graph.Keypoints) do
		if keypoint.Value ~= neutral or keypoint.Envelope ~= 0 then
			return false
		end
	end
	return true
end

function Drive.activeGraphs(graphs)
	local active = {}
	for key, kind in pairs(DRIVE_GRAPHS) do
		local graph = graphs[key]
		local neutral = 0
		if kind == "multiply" then
			neutral = 1
		end
		if graph and not isNeutral(graph, neutral) then
			active[key] = graph
		end
	end
	return active
end

function Drive.lowestTimescale(graphs)
	local lowestFactor = 1
	local graph = graphs.DriveTimescale
	if graph then
		for _, keypoint in ipairs(graph.Keypoints) do
			lowestFactor = math.min(lowestFactor, math.max(keypoint.Value - keypoint.Envelope, 0))
		end
	end
	return lowestFactor
end

function Drive.slowestTimescale(records, graphs)
	local lowestFactor = Drive.lowestTimescale(graphs)
	local slowest = 1
	for _, record in ipairs(records) do
		slowest = math.min(slowest, record.base.timeScale * lowestFactor)
	end
	return slowest
end

function Drive.colorGraph(sequence, mode)
	if typeof(sequence) ~= "ColorSequence" or Colors.isNeutral(sequence, mode) then
		return nil
	end
	return sequence
end

local function colorMoved(last, now)
	return math.abs(now.R - last.R) > COLOR_STEP or math.abs(now.G - last.G) > COLOR_STEP or math.abs(now.B - last.B) > COLOR_STEP
end

function Drive.fadeFor(play, kind, values)
	local own = 0
	local skips = play.Skips and play.Skips[kind]
	if not (skips and skips.DriveTransparency) then
		own = math.clamp(values.DriveTransparency or 0, 0, 1)
	end
	local outer = play._outer
	local outerFade = outer and outer.fadeByKind and outer.fadeByKind[kind]
	if outerFade then
		return Fade.combine(own, outerFade)
	end
	return own
end

function Drive.apply(record, values, play)
	local emitter = record.emitter
	local base = record.base
	local skips = NO_SKIPS
	if play and play.Skips then
		skips = play.Skips.Emitter
	end

	if play then
		local fade = Drive.fadeFor(play, "Emitter", values)
		if Fade.moved(record.appliedFade or 0, fade) then
			record.appliedFade = fade
			emitter.Transparency = Fade.sequence(base.transparency, fade)
		end
	end

	local rateFactor = values.DriveRate
	if rateFactor and not skips.DriveRate then
		emitter.Rate = base.rate * math.max(rateFactor, 0)
	end

	local scale = values.DriveScale
	if scale and not skips.DriveScale then
		scale = math.max(scale, 0)
		local last = record.appliedScale
		if last == nil or math.abs(scale - last) > SCALE_STEP * math.max(last, SCALE_STEP) then
			record.appliedScale = scale
			emitter.Size = Lines.scaled(base.size, scale)
		end
	end

	local timeFactor = values.DriveTimescale
	if timeFactor and not skips.DriveTimescale then
		emitter.TimeScale = math.clamp(base.timeScale * timeFactor, 0, 1)
	end

	local brightnessFactor = values.DriveBrightness
	if brightnessFactor and not skips.DriveBrightness then
		emitter.Brightness = base.brightness * math.max(brightnessFactor, 0)
	end

	local driven = play and play._color
	if driven and not skips.DriveColor then
		local last = record.appliedColor
		if last == nil or colorMoved(last, driven) then
			record.appliedColor = driven
			emitter.Color = Colors.apply(base.color, driven, play.ColorMode, play.ColorReference)
		end
	end

	local spreadX = values.DriveSpreadX
	local spreadY = values.DriveSpreadY
	if (spreadX or spreadY) and not skips.DriveSpreadX then
		emitter.SpreadAngle = Vector2.new(base.spread.X + (spreadX or 0), base.spread.Y + (spreadY or 0))
	end

	local influence = values.DriveLightInfluence
	if influence and not skips.DriveLightInfluence then
		emitter.LightInfluence = math.clamp(base.lightInfluence + influence, 0, 1)
	end

	local emission = values.DriveLightEmission
	if emission and not skips.DriveLightEmission then
		emitter.LightEmission = math.clamp(base.lightEmission + emission, 0, 1)
	end
end

local function sampleAt(play, position)
	if play._sampledPosition == position then
		return
	end
	play._sampledPosition = position
	local values = play._values
	for key, graph in pairs(play.ActiveGraphs) do
		values[key] = GraphMod.QueryPointsWithTime(position, graph, play.Seeds[key])
	end
	if play.ColorGraph then
		play._color = GraphMod.QueryColorPointWithTime(position, play.ColorGraph)
	end
end

local function ask(record, values, play)
	local skips = NO_SKIPS
	if play.Skips then
		skips = play.Skips[record.kind or "Mesh"] or NO_SKIPS
	end
	record.rate = 1
	record.scale = 1
	record.timescale = 1
	record.brightness = 1
	record.spreadX = 0
	record.spreadY = 0
	record.lightInfluence = 0
	record.lightEmission = 0
	record.slowed = values.DriveTimescale ~= nil and not skips.DriveTimescale
	if not skips.DriveLightInfluence then
		record.lightInfluence = values.DriveLightInfluence or 0
	end
	if not skips.DriveLightEmission then
		record.lightEmission = values.DriveLightEmission or 0
	end
	if not skips.DriveRate then
		record.rate = math.max(values.DriveRate or 1, 0)
	end
	if not skips.DriveScale then
		record.scale = math.max(values.DriveScale or 1, 0)
	end
	if not skips.DriveTimescale then
		record.timescale = values.DriveTimescale or 1
	end
	if not skips.DriveBrightness then
		record.brightness = math.max(values.DriveBrightness or 1, 0)
	end
	if not skips.DriveSpreadX then
		record.spreadX = values.DriveSpreadX or 0
		record.spreadY = values.DriveSpreadY or 0
	end
	local driven = play._color
	if skips.DriveColor then
		driven = nil
	end
	if driven and (record.asked == nil or colorMoved(record.asked, driven)) then
		record.asked = driven
		record.look = Colors.prepare(record.look or {}, driven, play.ColorMode, play.ColorReference)
		record.colorStamp += 1
	end
	record.transparency = 0
	if record.fadeKind then
		record.transparency = Drive.fadeFor(play, record.fadeKind, values)
	end
	local byKind = record.fadeByKind
	if byKind then
		local changed = false
		for _, fadeKind in ipairs(Fade.KINDS) do
			local fade = Drive.fadeFor(play, fadeKind, values)
			if byKind[fadeKind] ~= fade then
				byKind[fadeKind] = fade
				changed = true
			end
		end
		if changed then
			record.fadeStamp += 1
		end
	end
end

local function driveLine(record, play)
	record.play = play
	ask(record, play._values, play)
	Lines.write(record.line, record.kind, record.base, record, record.state)
end

local function driveAdopted(list, moved, play)
	local index = 1
	while index <= #list do
		local adopted = list[index]
		local instance = adopted.emitter or adopted.line or adopted.surface
		if instance.Parent == nil then
			list[index] = list[#list]
			list[#list] = nil
		else
			if adopted.line and (moved or adopted.kind == "Trail") then
				driveLine(adopted, play)
			elseif moved and adopted.emitter then
				Drive.apply(adopted, play._values, play)
			elseif moved and adopted.surface then
				fadeSurface(adopted, Drive.fadeFor(play, adopted.kind, play._values))
			end
			index += 1
		end
	end
end

function Drive.stream(record, rate, dt)
	if not record then
		return rate, dt
	end
	return rate * record.rate, dt * math.max(record.timescale, 0)
end

function Drive.adopt(record, carriedPlay)
	local play = record and record.play
	if not play or play._released or not play._drives then
		return 0
	end
	if carriedPlay.IsAnimate or carriedPlay.Type == "Container" or not carriedPlay.VisualPart then
		return 0
	end
	local visual = carriedPlay.VisualPart
	local found = Drive.collect(visual)
	local lines = Drive.collectLines(visual)
	local leaveOut = nil
	if carriedPlay.Type == "Part" then
		leaveOut = { [visual] = true }
		for _, child in ipairs(visual:GetChildren()) do
			if child:IsA("Decal") then
				leaveOut[child] = true
			end
		end
	end
	local surfaces = NO_RECORDS
	if play._fades then
		surfaces = Drive.collectSurfaces(visual, leaveOut)
	end
	if #found + #lines + #surfaces == 0 then
		return 0
	end
	sampleAt(play, record.position or 0)
	record.emitters = record.emitters or {}
	for _, adopted in ipairs(found) do
		Drive.apply(adopted, play._values, play)
		table.insert(record.emitters, adopted)
	end
	record.lines = record.lines or {}
	for _, adopted in ipairs(lines) do
		adopted.timing = record.timing
		driveLine(adopted, play)
		table.insert(record.lines, adopted)
	end
	record.surfaces = record.surfaces or {}
	for _, adopted in ipairs(surfaces) do
		fadeSurface(adopted, Drive.fadeFor(play, adopted.kind, play._values))
		table.insert(record.surfaces, adopted)
	end
	carriedPlay._noPool = true
	return #found + #lines + #surfaces
end

function Drive.step(play, elapsed)
	play._stepAt = elapsed
	local outer = play._outer
	local refresh = false
	if outer and outer.fadeStamp ~= play._outerStamp then
		play._outerStamp = outer.fadeStamp
		refresh = true
	end
	for _, record in ipairs(play.Driven) do
		local position = Clock.position(play.Mode, elapsed, play.ContainerLife, record.timing)
		if refresh or position ~= record.position then
			record.position = position
			sampleAt(play, position)
			Drive.apply(record, play._values, play)
		end
	end
	for _, record in ipairs(play.Lines) do
		local position = Clock.position(play.Mode, elapsed, play.ContainerLife, record.timing)
		if refresh or position ~= record.position or record.kind == "Trail" then
			record.position = position
			sampleAt(play, position)
			driveLine(record, play)
		end
	end
	for _, record in ipairs(play.Surfaces or NO_RECORDS) do
		local position = Clock.position(play.Mode, elapsed, play.ContainerLife, play.SurfaceTiming)
		if refresh or position ~= record.position then
			record.position = position
			sampleAt(play, position)
			fadeSurface(record, Drive.fadeFor(play, record.kind, play._values))
		end
	end
	for _, record in ipairs(play.Carried) do
		local position = Clock.position(play.Mode, elapsed, play.ContainerLife, record.timing)
		local moved = refresh or position ~= record.position
		if moved then
			record.position = position
			sampleAt(play, position)
			ask(record, play._values, play)
		end
		if record.emitters then
			driveAdopted(record.emitters, moved, play)
		end
		if record.surfaces then
			if not moved then
				sampleAt(play, position)
			end
			driveAdopted(record.surfaces, moved, play)
		end
		if record.lines then
			if not moved then
				sampleAt(play, position)
			end
			driveAdopted(record.lines, moved, play)
		end
	end
end

return Drive
