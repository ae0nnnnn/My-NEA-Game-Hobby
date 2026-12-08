--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	UpdateModel Mixin  -  per-frame update for Model particles.
	Same motion branches as UpdatePart; uses :PivotTo for position and :ScaleTo for size.
]]

local GraphMod = require(script.Parent.Graph)
local Constants = require(script.Parent.PartConstants)
local LinkCF = require(script.Parent.LinkCF)
local EventsCollision = require(script.Parent.EventsCollision)
local UpdateCommon = require(script.Parent.UpdateCommon)
local DirectionVectors = Constants.DirectionVectors
local _posOffsetFrameDelta = UpdateCommon._posOffsetFrameDelta
local _composeLocalDelta = UpdateCommon._composeLocalDelta
local _turnsDisplacement = UpdateCommon._turnsDisplacement
local _turnedFrameDelta = UpdateCommon._turnedFrameDelta

return function(Particle)

function Particle:UpdateModel(pData, dt, currentTime)
	local real_i = math.min(math.max((currentTime - pData.StartTime) / pData.LifeTime, 0), 1)
	local ts
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		ts = pData._tsOverride
	else
		ts = pData.Graphs.Timescale and GraphMod.QueryPointsWithTime(real_i, pData.Graphs.Timescale, pData.Seeds.Timescale) or 1
	end
	dt = dt * ts
	local lifeTime = pData.LifeTime
	local priorEff = pData._effectiveElapsed or 0
	local newEff = priorEff + (pData._timeFrozen and 0 or dt)
	if dt < 0 and pData._hitHistory and #pData._hitHistory > 0 then
		EventsCollision.restoreHitsOnReverse(pData, priorEff, newEff)
	end
	if newEff < 0 then newEff = 0 end
	if newEff > lifeTime then newEff = lifeTime end
	pData._effectiveElapsed = newEff
	dt = newEff - priorEff
	pData._lastEffectiveDt = dt
	local atForwardEnd = newEff >= lifeTime
	local atBackwardEnd = newEff <= 0
	local elapsedTime = newEff
	local i = elapsedTime / lifeTime

	if not pData.VisualPart or not pData.VisualPart.Parent then return true end
	if pData.TotalKeyFrames <= 0 then return true end
	local graphFinished = real_i >= 1
	if pData._collisionStopped then return graphFinished and (atForwardEnd or atBackwardEnd) end
	local isDying = graphFinished and (atForwardEnd or atBackwardEnd)
	i = math.min(math.max(i, 0), 1)

	pData.AccumulatedDT += dt
	local targetStep = math.floor(i * pData.TotalKeyFrames)

	if targetStep ~= pData.CurrentStep then
		local prevStep = pData.CurrentStep
		local stepDir = (targetStep > prevStep) and 1 or -1
		local stepsToProcess = math.abs(targetStep - prevStep)
		local frameDT = pData.AccumulatedDT
		local perStepDT = frameDT / stepsToProcess
		pData.AccumulatedDT = 0

		local spinRate = pData._spinRate
		if spinRate and (spinRate.X ~= 0 or spinRate.Y ~= 0 or spinRate.Z ~= 0) then
			pData._spinAccumX = (pData._spinAccumX or 0) + spinRate.X * frameDT
			pData._spinAccumY = (pData._spinAccumY or 0) + spinRate.Y * frameDT
			pData._spinAccumZ = (pData._spinAccumZ or 0) + spinRate.Z * frameDT
		end
		local speedMult = pData.SpeedMultiplier or 1
		local spinAddX = pData._spinAccumX or 0
		local spinAddY = pData._spinAccumY or 0
		local spinAddZ = pData._spinAccumZ or 0
		local rotOrder = pData.RotOrder or "Global"
		local turns = _turnsDisplacement(pData)

		if pData.InvertMotion then
			pData.CurrentStep = targetStep
			local reverseStep = pData.TotalKeyFrames - targetStep
			local localCF = pData.SimLocalCFrames[reverseStep] or pData.SimLocalCFrames[0]
			local parentCF_now = LinkCF.parentFrame(pData)
			pData.VisualPart:PivotTo(parentCF_now * localCF)
			pData._localWorldCF = localCF
			pData.CurrentPosition = pData.VisualPart:GetPivot().Position

		elseif pData.NeedsFullIteration or turns then
			local vectored = pData.NeedsFullIteration
			local hasDrag = pData.HasDrag
			local hasAccel = pData.HasAccel
			local accelVel = pData._accelVel or Vector3.zero
			for step = prevStep + stepDir, targetStep, stepDir do
				local si = step / pData.TotalKeyFrames
				local elapsedSec = si * pData.LifeTime

				local speed = pData._speedOverride or ((pData._staticSpeed or GraphMod.QueryPointsWithTime(si, pData.Graphs.Speed, pData.Seeds.Speed)) * speedMult)
				local draggedSpeed = hasDrag and (speed * math.exp(-pData.Drag * elapsedSec)) or speed

				local displacement
				if hasAccel then
					local effA = Constants.applyContactAccel(pData.Acceleration, pData, perStepDT)
					accelVel = accelVel + effA * perStepDT
					displacement = (pData.BaseDirection * draggedSpeed + accelVel) * perStepDT
				else
					displacement = pData.BaseDirection * (draggedSpeed * perStepDT)
				end

				local rotDamp = pData._settleRotDamp or 1
				local rotSpeedX = (pData._staticRotSpeedX or GraphMod.QueryPointsWithTime(si, pData.Graphs.RotSpeedX, pData.Seeds.RotSpeedX)) * rotDamp
				local rotSpeedY = (pData._staticRotSpeedY or GraphMod.QueryPointsWithTime(si, pData.Graphs.RotSpeedY, pData.Seeds.RotSpeedY)) * rotDamp
				local rotSpeedZ = (pData._staticRotSpeedZ or GraphMod.QueryPointsWithTime(si, pData.Graphs.RotSpeedZ, pData.Seeds.RotSpeedZ)) * rotDamp

				local rotX, rotY, rotZ
				if pData.RotMode == "Speed" then
					pData.AccRotX = pData.AccRotX + rotSpeedX * perStepDT
					pData.AccRotY = pData.AccRotY + rotSpeedY * perStepDT
					pData.AccRotZ = pData.AccRotZ + rotSpeedZ * perStepDT
					rotX, rotY, rotZ = pData.AccRotX + spinAddX, pData.AccRotY + spinAddY, pData.AccRotZ + spinAddZ
				else
					rotX, rotY, rotZ = rotSpeedX + spinAddX, rotSpeedY + spinAddY, rotSpeedZ + spinAddZ
				end

				local parentCF_now, useVOS = LinkCF.parentFrame(pData)
				local posDelta, posIsLL
				if turns then
					posDelta, posIsLL = _turnedFrameDelta(pData, si, useVOS, stepDir, rotDamp, rotSpeedX, rotSpeedY, rotSpeedZ)
				else
					posDelta, posIsLL = _posOffsetFrameDelta(pData, si, useVOS)
				end
				local parentLocalDelta = _composeLocalDelta(parentCF_now, useVOS, displacement, posDelta, posIsLL, 1)
				pData.LocalCF = CFrame.new(parentLocalDelta) * pData.LocalCF

				local rotationCFrame = Constants.composeRotation(rotOrder, rotX, rotY, rotZ)
				pData.VisualPart:PivotTo((parentCF_now * pData.LocalCF) * rotationCFrame)
				pData._localWorldCF = pData.LocalCF * rotationCFrame
				pData.CurrentPosition = pData.VisualPart:GetPivot().Position

				if vectored then
					local rotatedCF = pData.VisualPart:GetPivot() * pData.SpreadRotation
					local dirInfo = DirectionVectors[pData.EmissionDirection] or DirectionVectors[Enum.NormalId.Top]
					pData.BaseDirection = rotatedCF[dirInfo.vector] * dirInfo.multiplier
				end
			end
			pData._accelVel = accelVel
			pData.CurrentStep = targetStep

		elseif pData.NeedsRotAccum then
			local hasDrag = pData.HasDrag
			local hasAccel = pData.HasAccel
			local totalScalarDisp = 0
			local totalAccelDisp = Vector3.zero
			local accelVel = pData._accelVel or Vector3.zero

			for step = prevStep + stepDir, targetStep, stepDir do
				local si = step / pData.TotalKeyFrames
				local elapsedSec = si * pData.LifeTime
				local speed = pData._speedOverride or ((pData._staticSpeed or GraphMod.QueryPointsWithTime(si, pData.Graphs.Speed, pData.Seeds.Speed)) * speedMult)
				if hasDrag then speed = speed * math.exp(-pData.Drag * elapsedSec) end
				totalScalarDisp = totalScalarDisp + speed * perStepDT
				if hasAccel then
					local effA = Constants.applyContactAccel(pData.Acceleration, pData, perStepDT)
					accelVel = accelVel + effA * perStepDT
					totalAccelDisp = totalAccelDisp + accelVel * perStepDT
				end

				local rotDamp = pData._settleRotDamp or 1
				local rotSpeedX = (pData._staticRotSpeedX or GraphMod.QueryPointsWithTime(si, pData.Graphs.RotSpeedX, pData.Seeds.RotSpeedX)) * rotDamp
				local rotSpeedY = (pData._staticRotSpeedY or GraphMod.QueryPointsWithTime(si, pData.Graphs.RotSpeedY, pData.Seeds.RotSpeedY)) * rotDamp
				local rotSpeedZ = (pData._staticRotSpeedZ or GraphMod.QueryPointsWithTime(si, pData.Graphs.RotSpeedZ, pData.Seeds.RotSpeedZ)) * rotDamp
				pData.AccRotX = pData.AccRotX + rotSpeedX * perStepDT
				pData.AccRotY = pData.AccRotY + rotSpeedY * perStepDT
				pData.AccRotZ = pData.AccRotZ + rotSpeedZ * perStepDT
			end
			pData._accelVel = accelVel

			local totalDisplacement = pData.BaseDirection * totalScalarDisp + totalAccelDisp

			local parentCF_now, useVOS = LinkCF.parentFrame(pData)
			local posDelta, posIsLL = _posOffsetFrameDelta(pData, targetStep / pData.TotalKeyFrames, useVOS)
			local parentLocalDelta = _composeLocalDelta(parentCF_now, useVOS, totalDisplacement, posDelta, posIsLL, 1)
			pData.LocalCF = CFrame.new(parentLocalDelta) * pData.LocalCF
			local rotationCFrame = Constants.composeRotation(rotOrder, pData.AccRotX + spinAddX, pData.AccRotY + spinAddY, pData.AccRotZ + spinAddZ)

			pData.VisualPart:PivotTo((parentCF_now * pData.LocalCF) * rotationCFrame)
			pData._localWorldCF = pData.LocalCF * rotationCFrame
			pData.CurrentPosition = pData.VisualPart:GetPivot().Position
			pData.CurrentStep = targetStep

		else
			local hasDrag = pData.HasDrag
			local hasAccel = pData.HasAccel
			local totalScalarDisp = 0
			local totalAccelDisp = Vector3.zero
			local accelVel = pData._accelVel or Vector3.zero

			for step = prevStep + stepDir, targetStep, stepDir do
				local si = step / pData.TotalKeyFrames
				local elapsedSec = si * pData.LifeTime
				local speed = pData._speedOverride or ((pData._staticSpeed or GraphMod.QueryPointsWithTime(si, pData.Graphs.Speed, pData.Seeds.Speed)) * speedMult)
				if hasDrag then speed = speed * math.exp(-pData.Drag * elapsedSec) end
				totalScalarDisp = totalScalarDisp + speed * perStepDT
				if hasAccel then
					local effA = Constants.applyContactAccel(pData.Acceleration, pData, perStepDT)
					accelVel = accelVel + effA * perStepDT
					totalAccelDisp = totalAccelDisp + accelVel * perStepDT
				end
			end
			pData._accelVel = accelVel

			local totalDisplacement = pData.BaseDirection * totalScalarDisp + totalAccelDisp

			local parentCF_now, useVOS = LinkCF.parentFrame(pData)
			local posDelta, posIsLL = _posOffsetFrameDelta(pData, targetStep / pData.TotalKeyFrames, useVOS)
			local parentLocalDelta = _composeLocalDelta(parentCF_now, useVOS, totalDisplacement, posDelta, posIsLL, 1)
			pData.LocalCF = CFrame.new(parentLocalDelta) * pData.LocalCF

			local steppedI = targetStep / pData.TotalKeyFrames
			local rotDamp = pData._settleRotDamp or 1
			local rotX = (pData._staticRotSpeedX or GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.RotSpeedX, pData.Seeds.RotSpeedX)) * rotDamp
			local rotY = (pData._staticRotSpeedY or GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.RotSpeedY, pData.Seeds.RotSpeedY)) * rotDamp
			local rotZ = (pData._staticRotSpeedZ or GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.RotSpeedZ, pData.Seeds.RotSpeedZ)) * rotDamp
			local rotationCFrame = Constants.composeRotation(rotOrder, rotX + spinAddX, rotY + spinAddY, rotZ + spinAddZ)

			pData.VisualPart:PivotTo((parentCF_now * pData.LocalCF) * rotationCFrame)
			pData._localWorldCF = pData.LocalCF * rotationCFrame
			pData.CurrentPosition = pData.VisualPart:GetPivot().Position
			pData.CurrentStep = targetStep
		end

		local steppedI = targetStep / pData.TotalKeyFrames
		local scale = math.max(0.001, pData._staticScale or GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.Scale, pData.Seeds.Scale))
		pData._ownScale = scale
		scale = scale * Constants.getParentScaleFactor(pData.ParentScale, currentTime, GraphMod)
		pData.VisualPart:ScaleTo(scale)
		if pData._visualBeams then
			for _, beam in ipairs(pData._visualBeams) do
				if beam.Parent and beam.Segments < 20 then beam.Segments = 20 end
			end
		end
	end

	return isDying
end

end
