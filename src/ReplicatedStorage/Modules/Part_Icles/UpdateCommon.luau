--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	UpdateCommon  -  per-frame displacement helpers shared by the Part, Attachment and Model update
	mixins (Update.luau, UpdateAttachment.luau, UpdateModel.luau).
]]

local GraphMod = require(script.Parent.Graph)
local Constants = require(script.Parent.PartConstants)
local Turbulence = require(script.Parent.Turbulence)

local TURNING = Constants.TURNING_DISPLACEMENT

local function _rawOffset(pData, steppedI)
	local oX = pData._staticPosOffsetX or (pData.Graphs.PosOffsetX and GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.PosOffsetX, pData.Seeds.PosOffsetX)) or 0
	local oY = pData._staticPosOffsetY or (pData.Graphs.PosOffsetY and GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.PosOffsetY, pData.Seeds.PosOffsetY)) or 0
	local oZ = pData._staticPosOffsetZ or (pData.Graphs.PosOffsetZ and GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.PosOffsetZ, pData.Seeds.PosOffsetZ)) or 0
	return oX, oY, oZ
end

local function _posOffsetFrameDelta(pData, steppedI, useVOS)
	if not (pData.HasPosOffsetGraphs or pData.HasTurbulence) then return Vector3.zero, false end
	local delta = Vector3.zero
	if pData.HasPosOffsetGraphs then
		local oX, oY, oZ = _rawOffset(pData, steppedI)
		local worldOff = Constants.resolveDisplacement(Vector3.new(oX, oY, oZ),
			pData.DisplacementMode or "Global", pData.SpawnRotation, pData.SpawnEmitterRotation,
			pData._displacementMirrorX, pData._displacementMirrorY, pData._displacementMirrorZ)
		delta = worldOff - pData._prevWorldOff
		pData._prevWorldOff = worldOff
	end
	if pData.HasTurbulence then
		delta = delta + Turbulence.frameDelta(pData, steppedI)
	end
	local isLinkLocal = useVOS and (pData.DisplacementMode or "Global") ~= "Global"
	return delta, isLinkLocal
end

local function _turnsDisplacement(pData)
	return pData.HasPosOffsetGraphs == true and pData.DisplacementMode == TURNING
end

local function _startAngles(pData, rotDamp)
	local rotX = (pData._staticRotSpeedX or GraphMod.QueryPointsWithTime(0, pData.Graphs.RotSpeedX, pData.Seeds.RotSpeedX)) * rotDamp
	local rotY = (pData._staticRotSpeedY or GraphMod.QueryPointsWithTime(0, pData.Graphs.RotSpeedY, pData.Seeds.RotSpeedY)) * rotDamp
	local rotZ = (pData._staticRotSpeedZ or GraphMod.QueryPointsWithTime(0, pData.Graphs.RotSpeedZ, pData.Seeds.RotSpeedZ)) * rotDamp
	return rotX, rotY, rotZ
end

local function _turnedFrameDelta(pData, steppedI, useVOS, stepDir, rotDamp, rotSpeedX, rotSpeedY, rotSpeedZ)
	local lastX, lastY, lastZ = pData._turnX, pData._turnY, pData._turnZ
	local turnX, turnY, turnZ = rotSpeedX, rotSpeedY, rotSpeedZ
	if pData.RotMode == "Speed" then
		local stepSeconds = pData.LifeTime / pData.TotalKeyFrames * stepDir
		lastX = lastX or 0
		lastY = lastY or 0
		lastZ = lastZ or 0
		turnX = lastX + rotSpeedX * stepSeconds
		turnY = lastY + rotSpeedY * stepSeconds
		turnZ = lastZ + rotSpeedZ * stepSeconds
	elseif not lastX then
		lastX, lastY, lastZ = _startAngles(pData, rotDamp)
	end
	pData._turnX, pData._turnY, pData._turnZ = turnX, turnY, turnZ
	local spinX = pData._spinAccumX or 0
	local spinY = pData._spinAccumY or 0
	local spinZ = pData._spinAccumZ or 0
	local turn = Constants.midRotation(pData.RotOrder or "Global",
		lastX + spinX, lastY + spinY, lastZ + spinZ, turnX + spinX, turnY + spinY, turnZ + spinZ)

	local oX, oY, oZ = _rawOffset(pData, steppedI)
	local raw = Vector3.new(oX, oY, oZ)
	local last = pData._prevRawOff
	if not last then
		last = Vector3.new(_rawOffset(pData, 0))
	end
	pData._prevRawOff = raw
	local delta = (pData.SpawnRotation * turn):VectorToWorldSpace(raw - last)
	local mirrorX = pData._displacementMirrorX
	if mirrorX then
		delta = mirrorX * delta.X + pData._displacementMirrorY * delta.Y + pData._displacementMirrorZ * delta.Z
	end
	if pData.HasTurbulence then
		delta = delta + Turbulence.frameDelta(pData, steppedI)
	end
	return delta, useVOS
end

local function _composeLocalDelta(parentCF, useVOS, velWorld, posDelta, posIsLinkLocal, motionFactor)
	if not useVOS then return (velWorld + posDelta) * motionFactor end
	local velLocal = parentCF:VectorToObjectSpace(velWorld)
	local posLocal = posIsLinkLocal and posDelta or parentCF:VectorToObjectSpace(posDelta)
	return (velLocal + posLocal) * motionFactor
end

local UpdateCommon = {}
UpdateCommon._posOffsetFrameDelta = _posOffsetFrameDelta
UpdateCommon._composeLocalDelta = _composeLocalDelta
UpdateCommon._turnsDisplacement = _turnsDisplacement
UpdateCommon._turnedFrameDelta = _turnedFrameDelta

return UpdateCommon
