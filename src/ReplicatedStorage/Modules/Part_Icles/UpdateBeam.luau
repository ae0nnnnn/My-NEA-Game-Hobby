--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	UpdateBeam mixin: per-frame update for Beam particles (no spatial motion).
	GraphBlender lerps between authored Transparency/Color states; the pair index is cached for O(1) search.
	The Animate-loop reset must clear _lastTransIdx/_lastColorIdx (EngineReplay.luau does).
	TextureSpeed is an integral-based offset (the engine's rate accumulator is FPS-dependent).
	ParentScale multiplies Width/CurveSize/Segments by the nested Model's scale, and TextureLength where
	it is a length (NestedScale.textureScales).
	Carried by a Container (pData._drive, set by EmitBeam through Container/Lines.carry): the Container's
	Timescale runs this beam's clock, and Lines.driveBeam, LAST in the update, lays the rest of what it
	asks over what the beam's own graphs wrote this frame.
]]

local GraphMod = require(script.Parent.Graph)
local ContainerLines = require(script.Parent.Container.Lines)
local EMPTY_SEED = {}
local Constants = require(script.Parent.PartConstants)
local NestedScale = require(script.Parent.NestedScale)

return function(Particle)

function Particle:UpdateBeam(pData, dt, currentTime)
	local real_i = math.min(math.max((currentTime - pData.StartTime) / pData.LifeTime, 0), 1)
	local ts
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		ts = pData._tsOverride
	else
		ts = pData.Graphs.Timescale and GraphMod.QueryPointsWithTime(real_i, pData.Graphs.Timescale, pData.Seeds.Timescale) or 1
	end
	local drive = pData._drive
	if drive then ts = ts * drive.timescale end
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
	local graphFinished = real_i >= 1
	local isDying = graphFinished and (atForwardEnd or atBackwardEnd)
	i = math.min(math.max(i, 0), 1)

	local t = i

	local transStates = pData.TransStates
	local colorStates = pData.ColorStates

	if not pData.SkipTransparency then
		if transStates and #transStates >= 2 then
			local lastTrans = pData._lastTransIdx or 1
			if t < transStates[lastTrans].Time then lastTrans = 1 end
			local pairIdx = #transStates - 1
			for idx = lastTrans, #transStates - 1 do
				if t >= transStates[idx].Time and t <= transStates[idx + 1].Time then
					pairIdx = idx; break
				end
			end
			pData._lastTransIdx = pairIdx
			local lower = transStates[pairIdx]
			local upper = transStates[pairIdx + 1] or transStates[#transStates]
			local range = upper.Time - lower.Time
			local segmentAlpha = range > 0 and ((t - lower.Time) / range) or 0
			if upper.Transition then segmentAlpha = GraphMod.QueryPointsWithTime(segmentAlpha, upper.Transition, EMPTY_SEED) end
			local mergedTimes = pData.TransMergedTimes[pairIdx]
			if mergedTimes then
				pData.VisualPart.Transparency = GraphMod.LerpGraphFast(lower.Graph, upper.Graph, segmentAlpha, mergedTimes)
			else
				pData.VisualPart.Transparency = GraphMod.LerpGraph(lower.Graph, upper.Graph, segmentAlpha)
			end
		elseif transStates and #transStates == 1 then
			pData.VisualPart.Transparency = transStates[1].Graph
		end
	end

	if not pData.SkipColor then
		if colorStates and #colorStates >= 2 then
			local lastColor = pData._lastColorIdx or 1
			if t < colorStates[lastColor].Time then lastColor = 1 end
			local pairIdx = #colorStates - 1
			for idx = lastColor, #colorStates - 1 do
				if t >= colorStates[idx].Time and t <= colorStates[idx + 1].Time then
					pairIdx = idx; break
				end
			end
			pData._lastColorIdx = pairIdx
			local lower = colorStates[pairIdx]
			local upper = colorStates[pairIdx + 1] or colorStates[#colorStates]
			local range = upper.Time - lower.Time
			local segmentAlpha = range > 0 and ((t - lower.Time) / range) or 0
			if upper.Transition then segmentAlpha = GraphMod.QueryPointsWithTime(segmentAlpha, upper.Transition, EMPTY_SEED) end
			local mergedTimes = pData.ColorMergedTimes[pairIdx]
			if mergedTimes then
				pData.VisualPart.Color = GraphMod.LerpColorGraphFast(lower.Graph, upper.Graph, segmentAlpha, mergedTimes)
			else
				pData.VisualPart.Color = GraphMod.LerpColorGraph(lower.Graph, upper.Graph, segmentAlpha)
			end
		elseif colorStates and #colorStates == 1 then
			pData.VisualPart.Color = colorStates[1].Graph
		end
	end

	local tsAnim = pData.AnimatedProps.TextureSpeed
	if tsAnim then
		local integral = GraphMod.IntegrateUpTo(t, tsAnim.Sequence, tsAnim.Seed)
		pData.VisualPart:SetTextureOffset((-integral * pData.LifeTime) % 1)
	end

	for name, animData in pairs(pData.AnimatedProps) do
		if name ~= "TextureSpeed" then
			local val = GraphMod.QueryPointsWithTime(t, animData.Sequence, animData.Seed)
			if name == "Segments" then val = math.max(20, math.round(val)) end
			pData.VisualPart[name] = val
		end
	end

	if pData.ParentScale then
		local ps = pData.ParentScale
		local pFactor = Constants.getParentScaleFactor(ps, currentTime, GraphMod)
		local vb = pData.VisualPart
		local ap = pData.AnimatedProps
		vb.Width0 = (ap.Width0 and vb.Width0 or pData._baseWidth0) * pFactor
		vb.Width1 = (ap.Width1 and vb.Width1 or pData._baseWidth1) * pFactor
		vb.CurveSize0 = (ap.CurveSize0 and vb.CurveSize0 or pData._baseCurveSize0) * pFactor
		vb.CurveSize1 = (ap.CurveSize1 and vb.CurveSize1 or pData._baseCurveSize1) * pFactor
		if ps.ScaleTextureLength ~= false and NestedScale.textureScales(vb) then
			vb.TextureLength = (ap.TextureLength and vb.TextureLength or pData._baseTextureLength) * pFactor
		end
		vb.Segments = math.max(20, math.round((ap.Segments and vb.Segments or pData._baseSegments) * pFactor))
	end

	if drive then ContainerLines.driveBeam(pData) end

	return isDying
end

end
