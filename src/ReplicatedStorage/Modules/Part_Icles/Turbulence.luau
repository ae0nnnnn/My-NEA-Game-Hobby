--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Turbulence  -  Perlin-noise wander shared by Part / Attachment / Model / Lightning.
	Absolute offset at normalized life i:
	  turb(i) = amp(i) * (noise(t, seed, K0), noise(t, seed, K1), noise(t, seed, K2))
	with t = i * LifeTime * TurbulenceFrequency. Deterministic in i, so reverse Timescale and the
	InvertMotion pre-sim replay the same wander path. Consumers integrate a telescoping delta
	against pData._prevTurbOff, separate from _prevWorldOff because OnHit Bounce mirrors
	re-baseline only the PosOffset accumulator (EventsCollision.luau); noise is statistically
	symmetric so it never mirrors.
]]

local GraphMod = require(script.Parent.Graph)
local Constants = require(script.Parent.PartConstants)

local K0, K1, K2 = 0.17, 137.7, 291.3

local Turbulence = {}

function Turbulence.isLive(seq)
	if not seq then return nil end
	if GraphMod.IsStatic(seq) and GraphMod.GetStaticValue(seq, 0) == 0 then return nil end
	return seq
end

function Turbulence.sampleRaw(ampGraph, ampSeed, turbSeed, freq, lifeTime, i)
	local amp = GraphMod.QueryPointsWithTime(i, ampGraph, ampSeed)
	if amp == 0 then return Vector3.zero end
	local t = i * lifeTime * freq
	return Vector3.new(
		amp * math.noise(t, turbSeed, K0),
		amp * math.noise(t, turbSeed, K1),
		amp * math.noise(t, turbSeed, K2))
end

local function resolvedAt(pData, i)
	return Constants.resolveDisplacement(
		Turbulence.sampleRaw(pData.Graphs.Turbulence, pData.Seeds.Turbulence,
			pData._turbSeed, pData.TurbulenceFrequency, pData.LifeTime, i),
		pData.DisplacementMode or "Global", pData.SpawnRotation, pData.SpawnEmitterRotation)
end

function Turbulence.frameDelta(pData, steppedI)
	local worldOff = resolvedAt(pData, steppedI)
	local delta = worldOff - pData._prevTurbOff
	pData._prevTurbOff = worldOff
	return delta
end

function Turbulence.buildInto(pData, data)
	local seq = Turbulence.isLive(data.Turbulence)
	pData.HasTurbulence = seq ~= nil
	if not seq then
		pData.Graphs.Turbulence = nil
		return
	end
	pData.Graphs.Turbulence = seq
	pData.Seeds.Turbulence = pData.Seeds.Turbulence or GraphMod.GenerateSeed(seq)
	pData.TurbulenceFrequency = data.TurbulenceFrequency or 1
	pData._turbSeed = pData.Seeds._turbSeed or (math.random() * 997 + 0.5)
	pData._prevTurbOff = resolvedAt(pData, 0)
end

function Turbulence.reprime(pData)
	if not pData.HasTurbulence then return end
	pData._prevTurbOff = resolvedAt(pData, 0)
end

return Turbulence
