--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	PreSimulate mixin: forward motion pre-simulation.
	  :PreSimulateForward / :PreSimulateAttachmentForward return local CFrames per step without
	  emitting. Used by Motion Preview, by Emit for InvertMotion's SimLocalCFrames cache, and by
	  EngineReplay's per-cycle cache rebuild.
]]

local GraphMod = require(script.Parent.Graph)
local Constants = require(script.Parent.PartConstants)
local LinkCF = require(script.Parent.LinkCF)
local Turbulence = require(script.Parent.Turbulence)
local DirectionVectors = Constants.DirectionVectors

local function rawOffset(data, seeds, steppedI)
	local oX = data.PosOffsetX and GraphMod.QueryPointsWithTime(steppedI, data.PosOffsetX, seeds.PosOffsetX) or 0
	local oY = data.PosOffsetY and GraphMod.QueryPointsWithTime(steppedI, data.PosOffsetY, seeds.PosOffsetY) or 0
	local oZ = data.PosOffsetZ and GraphMod.QueryPointsWithTime(steppedI, data.PosOffsetZ, seeds.PosOffsetZ) or 0
	return Vector3.new(oX, oY, oZ)
end

local function startAngles(data, seeds, rotMode)
	if rotMode == "Speed" then
		return 0, 0, 0
	end
	local rotX = GraphMod.QueryPointsWithTime(0, data.RotSpeedX, seeds.RotSpeedX)
	local rotY = GraphMod.QueryPointsWithTime(0, data.RotSpeedY, seeds.RotSpeedY)
	local rotZ = GraphMod.QueryPointsWithTime(0, data.RotSpeedZ, seeds.RotSpeedZ)
	return rotX, rotY, rotZ
end

return function(Particle)

function Particle:PreSimulateForward(data, seeds, initialCF, baseDirection, spreadRotation, link, lifetime, previewMaxSteps, spawnEmitterRotation, linkLocal, maskRefCF)
	local linkMode = data.LinkMode or "Follow"
	local parentCF = LinkCF.emitParentFrame(linkMode, link, linkLocal, maskRefCF and data.LinkAxes or nil, maskRefCF)
	local useVOS = LinkCF.usesLinkSpace(linkMode, link)
	local INVERT_MAX_STEPS = 500
	local totalKeyFrames = math.max(1, data.TotalKeyFrames)
	if previewMaxSteps and totalKeyFrames > previewMaxSteps then
		totalKeyFrames = previewMaxSteps
	elseif data.InvertMotion and totalKeyFrames > INVERT_MAX_STEPS then
		totalKeyFrames = INVERT_MAX_STEPS
	end
	local stepDT = lifetime / totalKeyFrames

	local currentPosition = initialCF.Position
	local localCF = parentCF:ToObjectSpace(initialCF)
	local baseDir = baseDirection
	local emissionDirection = data.EmissionDirection
	local rotMode = data.RotMode or "OverLife"
	local accRotX, accRotY, accRotZ = 0, 0, 0

	local hasTargetAccel = data.AccelerationTowardsInstance == true and data.AccelTarget ~= nil and data.AccelStrength ~= nil and not data.InvertMotion
	local targetWorldPos
	if hasTargetAccel then
		local t = data.AccelTarget
		if t:IsA("Bone") then targetWorldPos = t.TransformedWorldCFrame.Position
		elseif t:IsA("BasePart") then targetWorldPos = t.Position
		elseif t:IsA("Attachment") then targetWorldPos = t.WorldPosition
		elseif t:IsA("Model") then local ok, cf = pcall(t.GetPivot, t); if ok and cf then targetWorldPos = cf.Position end
		end
		if not targetWorldPos then hasTargetAccel = false end
	end
	local targetVel = Vector3.zero
	local accelStrengthSeed = seeds.AccelStrength or {}

	local hasPosOffset = data.PosOffsetX ~= nil or data.PosOffsetY ~= nil or data.PosOffsetZ ~= nil
	local spawnRotation = useVOS and (parentCF:ToObjectSpace(initialCF)).Rotation or initialCF.Rotation
	local prevWorldOff = Vector3.zero
	local rotOrder = data.RotOrder or "Global"

	local turns = hasPosOffset and data.DisplacementMode == Constants.TURNING_DISPLACEMENT
	local prevRaw = Vector3.zero
	local startOff = Vector3.zero
	local lastRotX, lastRotY, lastRotZ = 0, 0, 0
	if turns then
		prevRaw = rawOffset(data, seeds, 0)
		startOff = spawnRotation:VectorToWorldSpace(prevRaw)
		lastRotX, lastRotY, lastRotZ = startAngles(data, seeds, rotMode)
	end

	local turbGraph = Turbulence.isLive(data.Turbulence)
	local prevTurbOff = Vector3.zero
	if turbGraph then
		seeds.Turbulence = seeds.Turbulence or GraphMod.GenerateSeed(turbGraph)
		seeds._turbSeed = seeds._turbSeed or (math.random() * 997 + 0.5)
		prevTurbOff = Constants.resolveDisplacement(
			Turbulence.sampleRaw(turbGraph, seeds.Turbulence, seeds._turbSeed, data.TurbulenceFrequency or 1, lifetime, 0),
			data.DisplacementMode or "Global", spawnRotation, spawnEmitterRotation or spawnRotation)
	end

	local localCFrames = {}
	localCFrames[0] = parentCF:ToObjectSpace(initialCF)

	for step = 1, totalKeyFrames do
		local steppedI = step / totalKeyFrames
		local elapsedSec = steppedI * lifetime

		local speed = GraphMod.QueryPointsWithTime(steppedI, data.Speed, seeds.Speed)
		local draggedSpeed = speed * math.exp(-data.ParticleData.Drag * elapsedSec)

		local accelVelocity = data.ParticleData.Acceleration * elapsedSec

		local displacement = (baseDir * draggedSpeed + accelVelocity) * stepDT

		if hasTargetAccel then
			local toTarget = targetWorldPos - currentPosition
			local dist = toTarget.Magnitude
			if dist > 1e-4 then
				local mag = GraphMod.QueryPointsWithTime(steppedI, data.AccelStrength, accelStrengthSeed)
				if mag and mag ~= 0 then
					targetVel = targetVel + toTarget * (mag * stepDT / dist)
					displacement = displacement + targetVel * stepDT
				end
			end
		end

		local rotSpeedX = GraphMod.QueryPointsWithTime(steppedI, data.RotSpeedX, seeds.RotSpeedX)
		local rotSpeedY = GraphMod.QueryPointsWithTime(steppedI, data.RotSpeedY, seeds.RotSpeedY)
		local rotSpeedZ = GraphMod.QueryPointsWithTime(steppedI, data.RotSpeedZ, seeds.RotSpeedZ)
		local rotX, rotY, rotZ = rotSpeedX, rotSpeedY, rotSpeedZ
		if rotMode == "Speed" then
			accRotX = accRotX + rotSpeedX * stepDT
			accRotY = accRotY + rotSpeedY * stepDT
			accRotZ = accRotZ + rotSpeedZ * stepDT
			rotX, rotY, rotZ = accRotX, accRotY, accRotZ
		end

		local posDelta = Vector3.zero
		if turns then
			local raw = rawOffset(data, seeds, steppedI)
			local turn = Constants.midRotation(rotOrder, lastRotX, lastRotY, lastRotZ, rotX, rotY, rotZ)
			posDelta = startOff + (spawnRotation * turn):VectorToWorldSpace(raw - prevRaw)
			startOff = Vector3.zero
			prevRaw = raw
			lastRotX, lastRotY, lastRotZ = rotX, rotY, rotZ
		elseif hasPosOffset then
			local worldOff = Constants.resolveDisplacement(rawOffset(data, seeds, steppedI),
				data.DisplacementMode or "Global", spawnRotation,
				spawnEmitterRotation or spawnRotation)
			posDelta = worldOff - prevWorldOff
			prevWorldOff = worldOff
		end
		if turbGraph then
			local turbOff = Constants.resolveDisplacement(
				Turbulence.sampleRaw(turbGraph, seeds.Turbulence, seeds._turbSeed, data.TurbulenceFrequency or 1, lifetime, steppedI),
				data.DisplacementMode or "Global", spawnRotation, spawnEmitterRotation or spawnRotation)
			posDelta = posDelta + (turbOff - prevTurbOff)
			prevTurbOff = turbOff
		end

		local posIsLinkLocal = useVOS and (turns or (data.DisplacementMode or "Global") == "Local")
		local velLocal = useVOS and parentCF:VectorToObjectSpace(displacement) or displacement
		local posLocal = (useVOS and not posIsLinkLocal) and parentCF:VectorToObjectSpace(posDelta) or posDelta
		localCF = CFrame.new(velLocal + posLocal) * localCF

		local rotCF = Constants.composeRotation(rotOrder, rotX, rotY, rotZ)
		local worldCF = (parentCF * localCF) * rotCF
		currentPosition = worldCF.Position

		if data.VelocityVectored then
			local dirInfo = DirectionVectors[emissionDirection] or DirectionVectors[Enum.NormalId.Top]
			baseDir = (worldCF * spreadRotation)[dirInfo.vector] * dirInfo.multiplier
		end

		localCFrames[step] = parentCF:ToObjectSpace(worldCF)
	end

	return localCFrames, totalKeyFrames
end

function Particle:PreSimulateAttachmentForward(data, seeds, initialCF, baseDirection, spreadRotation, lifetime, previewMaxSteps, spawnEmitterRotation)
	local INVERT_MAX_STEPS = 500
	local totalKeyFrames = math.max(1, data.TotalKeyFrames)
	if previewMaxSteps and totalKeyFrames > previewMaxSteps then
		totalKeyFrames = previewMaxSteps
	elseif data.InvertMotion and totalKeyFrames > INVERT_MAX_STEPS then
		totalKeyFrames = INVERT_MAX_STEPS
	end
	local stepDT = lifetime / totalKeyFrames

	local localCF = initialCF
	local baseDir = baseDirection
	local emissionDirection = data.EmissionDirection
	local rotMode = data.RotMode or "OverLife"
	local accRotX, accRotY, accRotZ = 0, 0, 0

	local hasPosOffset = data.PosOffsetX ~= nil or data.PosOffsetY ~= nil or data.PosOffsetZ ~= nil
	local spawnRotation = initialCF.Rotation
	local prevWorldOff = Vector3.zero
	local rotOrder = data.RotOrder or "Global"

	local turns = hasPosOffset and data.DisplacementMode == Constants.TURNING_DISPLACEMENT
	local prevRaw = Vector3.zero
	local startOff = Vector3.zero
	local lastRotX, lastRotY, lastRotZ = 0, 0, 0
	if turns then
		prevRaw = rawOffset(data, seeds, 0)
		startOff = spawnRotation:VectorToWorldSpace(prevRaw)
		lastRotX, lastRotY, lastRotZ = startAngles(data, seeds, rotMode)
	end

	local turbGraph = Turbulence.isLive(data.Turbulence)
	local prevTurbOff = Vector3.zero
	if turbGraph then
		seeds.Turbulence = seeds.Turbulence or GraphMod.GenerateSeed(turbGraph)
		seeds._turbSeed = seeds._turbSeed or (math.random() * 997 + 0.5)
		prevTurbOff = Constants.resolveDisplacement(
			Turbulence.sampleRaw(turbGraph, seeds.Turbulence, seeds._turbSeed, data.TurbulenceFrequency or 1, lifetime, 0),
			data.DisplacementMode or "Global", spawnRotation, spawnEmitterRotation or spawnRotation)
	end

	local localCFrames = {}
	localCFrames[0] = initialCF

	for step = 1, totalKeyFrames do
		local steppedI = step / totalKeyFrames
		local elapsedSec = steppedI * lifetime

		local speed = GraphMod.QueryPointsWithTime(steppedI, data.Speed, seeds.Speed)
		local draggedSpeed = speed * math.exp(-data.ParticleData.Drag * elapsedSec)

		local accelVelocity = data.ParticleData.Acceleration * elapsedSec
		local displacement = (baseDir * draggedSpeed + accelVelocity) * stepDT

		local rotSpeedX = GraphMod.QueryPointsWithTime(steppedI, data.RotSpeedX, seeds.RotSpeedX)
		local rotSpeedY = GraphMod.QueryPointsWithTime(steppedI, data.RotSpeedY, seeds.RotSpeedY)
		local rotSpeedZ = GraphMod.QueryPointsWithTime(steppedI, data.RotSpeedZ, seeds.RotSpeedZ)
		local rotX, rotY, rotZ = rotSpeedX, rotSpeedY, rotSpeedZ
		if rotMode == "Speed" then
			accRotX = accRotX + rotSpeedX * stepDT
			accRotY = accRotY + rotSpeedY * stepDT
			accRotZ = accRotZ + rotSpeedZ * stepDT
			rotX, rotY, rotZ = accRotX, accRotY, accRotZ
		end

		if turns then
			local raw = rawOffset(data, seeds, steppedI)
			local turn = Constants.midRotation(rotOrder, lastRotX, lastRotY, lastRotZ, rotX, rotY, rotZ)
			displacement = displacement + startOff + (spawnRotation * turn):VectorToWorldSpace(raw - prevRaw)
			startOff = Vector3.zero
			prevRaw = raw
			lastRotX, lastRotY, lastRotZ = rotX, rotY, rotZ
		elseif hasPosOffset then
			local worldOff = Constants.resolveDisplacement(rawOffset(data, seeds, steppedI),
				data.DisplacementMode or "Global", spawnRotation,
				spawnEmitterRotation or spawnRotation)
			displacement = displacement + (worldOff - prevWorldOff)
			prevWorldOff = worldOff
		end
		if turbGraph then
			local turbOff = Constants.resolveDisplacement(
				Turbulence.sampleRaw(turbGraph, seeds.Turbulence, seeds._turbSeed, data.TurbulenceFrequency or 1, lifetime, steppedI),
				data.DisplacementMode or "Global", spawnRotation, spawnEmitterRotation or spawnRotation)
			displacement = displacement + (turbOff - prevTurbOff)
			prevTurbOff = turbOff
		end

		localCF = CFrame.new(displacement) * localCF

		local rotCF = Constants.composeRotation(rotOrder, rotX, rotY, rotZ)
		local worldCF = localCF * rotCF

		if data.VelocityVectored then
			local dirVecInfo = DirectionVectors[emissionDirection] or DirectionVectors[Enum.NormalId.Top]
			baseDir = (worldCF * spreadRotation)[dirVecInfo.vector] * dirVecInfo.multiplier
		end

		localCFrames[step] = worldCF
	end

	return localCFrames, totalKeyFrames
end

end
