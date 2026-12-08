--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Highlight mixin: Emit + Update for Highlight particles. Non-spatial. Animates FillColor /
	FillTransparency / OutlineColor / OutlineTransparency over Lifetime via NumberSequence and
	ColorSequence graphs. Adornee is resolved at emit: ObjectValue child, then link (a nested emit
	adorns the emitted parent clone), then source.Adornee, then source.Parent.
]]

local GraphMod = require(script.Parent.Graph)
local ContainerFade = require(script.Parent.Container.Fade)
local RangeMod = require(script.Parent.Range)
local Pool = require(script.Parent.Pool)

return function(Particle)

function Particle:UpdateHighlight(pData, dt, currentTime)
	local real_i = math.min(math.max((currentTime - pData.StartTime) / pData.LifeTime, 0), 1)
	local ts
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		ts = pData._tsOverride
	else
		ts = pData.Graphs.Timescale and GraphMod.QueryPointsWithTime(real_i, pData.Graphs.Timescale, pData.Seeds.Timescale) or 1
	end
	local dtTs = dt * ts
	local lifeTime = pData.LifeTime
	local priorEff = pData._effectiveElapsed or 0
	local newEff = priorEff + (pData._timeFrozen and 0 or dtTs)
	if newEff < 0 then newEff = 0 end
	if newEff > lifeTime then newEff = lifeTime end
	pData._effectiveElapsed = newEff
	local atForwardEnd = newEff >= lifeTime
	local atBackwardEnd = newEff <= 0
	local elapsedTime = newEff
	local i = elapsedTime / lifeTime

	if not pData.VisualPart or not pData.VisualPart.Parent then return true end
	if pData.TotalKeyFrames <= 0 then return true end
	local graphFinished = real_i >= 1
	local isDying = graphFinished and (atForwardEnd or atBackwardEnd)
	i = math.min(math.max(i, 0), 1)

	local targetStep = math.floor(i * pData.TotalKeyFrames)

	if targetStep ~= pData.CurrentStep then
		pData.CurrentStep = targetStep
		local steppedI = pData.CurrentStep / pData.TotalKeyFrames

		if pData.Graphs.HLFillColor and not pData.SkipColor then
			pData.VisualPart.FillColor = GraphMod.QueryColorPointWithTime(steppedI, pData.Graphs.HLFillColor)
		end
		local fade = ContainerFade.of(pData._drive)
		local faded = fade ~= 0 or pData._hlFaded
		pData._hlFaded = fade ~= 0
		if (pData.Graphs.HLFillTransparency or faded) and not pData.SkipTransparency then
			local fill = pData._fillBase
			if pData.Graphs.HLFillTransparency then
				fill = GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.HLFillTransparency, pData.Seeds.HLFillTransparency)
			end
			pData.VisualPart.FillTransparency = ContainerFade.number(fill, fade)
		end
		if pData.Graphs.HLOutlineColor and not pData.SkipColor then
			pData.VisualPart.OutlineColor = GraphMod.QueryColorPointWithTime(steppedI, pData.Graphs.HLOutlineColor)
		end
		if (pData.Graphs.HLOutlineTransparency or faded) and not pData.SkipTransparency then
			local outline = pData._outlineBase
			if pData.Graphs.HLOutlineTransparency then
				outline = GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.HLOutlineTransparency, pData.Seeds.HLOutlineTransparency)
			end
			pData.VisualPart.OutlineTransparency = ContainerFade.number(outline, fade)
		end
	end

	return isDying
end

local function _resolveAdornee(data, source, link)
	if data.Adornee then return data.Adornee end
	if link then
		if link:IsA("BasePart") or link:IsA("Model") then return link end
		if link:IsA("Attachment") then
			local holder = link.Parent
			if holder and (holder:IsA("BasePart") or holder:IsA("Model")) then return holder end
		end
	end
	local cur = source.Adornee
	if cur then return cur end
	local p = source.Parent
	if p and (p:IsA("BasePart") or p:IsA("Model")) then return p end
	return nil
end

function Particle:EmitHighlight(highlight, link, emitCtx)
	if not highlight or not highlight.Parent then return end
	local data = self:GetEmitData(highlight, emitCtx)
	if not data or not data.RenderTemplate then return end

	local visual = Pool.acquireOrClone(data.RenderTemplate, "Highlight", data.Pool)
	visual.Archivable = false
	visual.Enabled = true
	if data.HLDepthMode then visual.DepthMode = data.HLDepthMode end
	visual.Adornee = _resolveAdornee(data, highlight, link)
	local parentInstance = data.EmitParent or link or self:GetFolder()

	local safeLifeTime = RangeMod.RandomValueFromRange(data.Lifetime)
	if safeLifeTime <= 0 then safeLifeTime = 0.001 end

	local seedFillTrans = data.HLFillTransparency and GraphMod.GenerateSeed(data.HLFillTransparency) or {}
	local seedOutlineTrans = data.HLOutlineTransparency and GraphMod.GenerateSeed(data.HLOutlineTransparency) or {}
	local seedTimescale = GraphMod.GenerateSeed(data.HLTimescale)

	if data.HLFillColor then
		visual.FillColor = GraphMod.QueryColorPointWithTime(0, data.HLFillColor)
	end
	if data.HLFillTransparency then
		visual.FillTransparency = GraphMod.QueryPointsWithTime(0, data.HLFillTransparency, seedFillTrans)
	end
	if data.HLOutlineColor then
		visual.OutlineColor = GraphMod.QueryColorPointWithTime(0, data.HLOutlineColor)
	end
	if data.HLOutlineTransparency then
		visual.OutlineTransparency = GraphMod.QueryPointsWithTime(0, data.HLOutlineTransparency, seedOutlineTrans)
	end
	local containerDrive = emitCtx and emitCtx._containerDrive
	local fillBase, outlineBase = visual.FillTransparency, visual.OutlineTransparency
	if containerDrive then
		visual.FillTransparency = ContainerFade.number(fillBase, containerDrive.transparency)
		visual.OutlineTransparency = ContainerFade.number(outlineBase, containerDrive.transparency)
	end

	visual.Parent = parentInstance

	local pData = {
		Type = "Highlight",
		VisualPart = visual,
		Events = data.Events,
		StartTime = os.clock(),
		TotalKeyFrames = math.max(1, data.TotalKeyFrames),
		CurrentStep = 0,
		LifeTime = safeLifeTime,
		PartLife = data.PartLife or 0,

		Graphs = {
			HLFillColor = data.HLFillColor,
			HLFillTransparency = data.HLFillTransparency,
			HLOutlineColor = data.HLOutlineColor,
			HLOutlineTransparency = data.HLOutlineTransparency,
			Timescale = data.HLTimescale,
		},
		Seeds = {
			HLFillTransparency = seedFillTrans,
			HLOutlineTransparency = seedOutlineTrans,
			Timescale = seedTimescale,
		},
		_effectiveElapsed = GraphMod.InitialEffectiveElapsed(data.HLTimescale, seedTimescale, safeLifeTime),
	}

	pData._sourceItem = highlight
	pData._drive = containerDrive
	pData._fillBase = fillBase
	pData._outlineBase = outlineBase
	pData._hlFaded = containerDrive ~= nil and containerDrive.transparency ~= 0
	if ContainerFade.fading(containerDrive) then pData._noPool = true end
	Particle._seedTsOverride(pData, highlight)
	if data.Pool ~= false then pData._sourceRT, pData._poolKind = data.RenderTemplate, "Highlight" end
	self:_registerEmit(pData, emitCtx)
end

function Particle:EmitHighlightAnimate(highlight, link, emitCtx)
	if not highlight or not highlight.Parent then return end
	if self.ActiveAnimates[highlight] then return end
	local data = self:GetEmitData(highlight, emitCtx)
	if not data or not data.RenderTemplate then return end

	local visual = data.RenderTemplate

	local snapshot = {
		FillColor = visual.FillColor,
		FillTransparency = visual.FillTransparency,
		OutlineColor = visual.OutlineColor,
		OutlineTransparency = visual.OutlineTransparency,
		DepthMode = visual.DepthMode,
		Adornee = visual.Adornee,
		Enabled = visual.Enabled,
	}

	visual.Enabled = true
	if data.HLDepthMode then visual.DepthMode = data.HLDepthMode end
	visual.Adornee = _resolveAdornee(data, highlight, link)

	local safeLifeTime = RangeMod.RandomValueFromRange(data.Lifetime)
	if safeLifeTime <= 0 then safeLifeTime = 0.001 end

	local seedFillTrans = data.HLFillTransparency and GraphMod.GenerateSeed(data.HLFillTransparency) or {}
	local seedOutlineTrans = data.HLOutlineTransparency and GraphMod.GenerateSeed(data.HLOutlineTransparency) or {}
	local seedTimescale = GraphMod.GenerateSeed(data.HLTimescale)

	local pData = {
		Type = "Highlight",
		VisualPart = visual,
		Events = data.Events,
		StartTime = os.clock(),
		TotalKeyFrames = math.max(1, data.TotalKeyFrames),
		CurrentStep = 0,
		LifeTime = safeLifeTime,
		PartLife = data.PartLife or 0,
		IsAnimate = true,
		AnimateItem = highlight,
		HighlightSnapshot = snapshot,

		Graphs = {
			HLFillColor = data.HLFillColor,
			HLFillTransparency = data.HLFillTransparency,
			HLOutlineColor = data.HLOutlineColor,
			HLOutlineTransparency = data.HLOutlineTransparency,
			Timescale = data.HLTimescale,
		},
		Seeds = {
			HLFillTransparency = seedFillTrans,
			HLOutlineTransparency = seedOutlineTrans,
			Timescale = seedTimescale,
		},
		_effectiveElapsed = GraphMod.InitialEffectiveElapsed(data.HLTimescale, seedTimescale, safeLifeTime),
	}

	pData._sourceItem = highlight
	Particle._seedTsOverride(pData, highlight)
	self.ActiveAnimates[highlight] = pData
	self:_registerEmit(pData, emitCtx)
end

end
