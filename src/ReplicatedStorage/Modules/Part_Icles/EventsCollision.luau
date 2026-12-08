--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EventsCollision  -  OnHit's collision modes (Off, Kill, Stop, Bounce) for Parts, Attachments and
	Models. Bounce splits the velocity along the hit normal: restitution (Bounciness) on the normal,
	damping (Friction) on the tangent, spin from normal x tangent (Spin).
	Cross-file: Update and UpdateModel integrate SpeedMultiplier and _spinRate each frame.
]]

local Constants = require(script.Parent.PartConstants)
local LinkCF = require(script.Parent.LinkCF)
local GraphMod = require(script.Parent.Graph)

local EventsCollision = {}

local REST_VELOCITY_THRESHOLD = 1.0

local MIN_REST_VELOCITY = 0.5

local SLEEP_VELOCITY_THRESHOLD = 0.1

local TIME_BEFORE_SLEEP = 0.5

local ANGULAR_REST_DRAG = 6.0

local ROT_GRAPH_DAMP = 6.0

local BOUNCINESS_JITTER_RANGE = 0.4
local FRICTION_JITTER_RANGE = 0.4
local REST_CLAMP_JITTER_RANGE = 0.4
local SLEEP_TIME_JITTER_RANGE = 0.4

local TIPPING_GAIN = 0.5

local SPIN_FREEZE_EPSILON = 0.5
local ANGLE_FREEZE_EPSILON = 0.02

local _BODY_AXES = {
	Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0),
	Vector3.new(0, 1, 0), Vector3.new(0, -1, 0),
	Vector3.new(0, 0, 1), Vector3.new(0, 0, -1),
}

local HIT_HISTORY_CAP = 16

local function _snapshotPData(pData, kind)
	return {
		time = pData._effectiveElapsed or 0,
		kind = kind,
		BaseDirection = pData.BaseDirection,
		SpeedMultiplier = pData.SpeedMultiplier,
		_accelVel = pData._accelVel,
		TargetVel = pData.TargetVel,
		_spinRate = pData._spinRate,
		_spinAccumX = pData._spinAccumX,
		_spinAccumY = pData._spinAccumY,
		_spinAccumZ = pData._spinAccumZ,
		AccRotX = pData.AccRotX,
		AccRotY = pData.AccRotY,
		AccRotZ = pData.AccRotZ,
		LocalCF = pData.LocalCF,
		_localWorldCF = pData._localWorldCF,
		CurrentPosition = pData.CurrentPosition,
		_hitFired = pData._hitFired,
		LastHitCheckPos = pData.LastHitCheckPos,
		_collisionStopped = pData._collisionStopped,
		CurrentStep = pData.CurrentStep,
		AccumulatedDT = pData.AccumulatedDT,
		_displacementMirrorX = pData._displacementMirrorX,
		_displacementMirrorY = pData._displacementMirrorY,
		_displacementMirrorZ = pData._displacementMirrorZ,
		_prevWorldOff = pData._prevWorldOff,
		_prevTurbOff = pData._prevTurbOff,
		_settleEngaged = pData._settleEngaged,
		_restTimer = pData._restTimer,
		_settleRotDamp = pData._settleRotDamp,
		_settleContactPos = pData._settleContactPos,
		_settleSpawnHalf = pData._settleSpawnHalf,
		_lastHitNormal = pData._lastHitNormal,
	}
end

local function _pushHit(pData, snap)
	pData._hitHistory = pData._hitHistory or {}
	if #pData._hitHistory >= HIT_HISTORY_CAP then
		table.remove(pData._hitHistory, 1)
	end
	table.insert(pData._hitHistory, snap)
end

function EventsCollision.restoreHitsOnReverse(pData, priorEff, newEff)
	local history = pData._hitHistory
	if not history then return end
	for i = #history, 1, -1 do
		local h = history[i]
		if h.time > newEff and h.time <= priorEff then
			pData.BaseDirection = h.BaseDirection
			pData.SpeedMultiplier = h.SpeedMultiplier
			pData._accelVel = h._accelVel
			pData.TargetVel = h.TargetVel
			pData._spinRate = h._spinRate
			pData._spinAccumX = h._spinAccumX
			pData._spinAccumY = h._spinAccumY
			pData._spinAccumZ = h._spinAccumZ
			pData.AccRotX = h.AccRotX
			pData.AccRotY = h.AccRotY
			pData.AccRotZ = h.AccRotZ
			pData.LocalCF = h.LocalCF
			pData._localWorldCF = h._localWorldCF
			pData.CurrentPosition = h.CurrentPosition
			pData._hitFired = h._hitFired
			pData.LastHitCheckPos = h.LastHitCheckPos
			pData._collisionStopped = h._collisionStopped
			pData.CurrentStep = h.CurrentStep
			pData.AccumulatedDT = h.AccumulatedDT
			pData._displacementMirrorX = h._displacementMirrorX
			pData._displacementMirrorY = h._displacementMirrorY
			pData._displacementMirrorZ = h._displacementMirrorZ
			pData._prevWorldOff = h._prevWorldOff
			pData._prevTurbOff = h._prevTurbOff
			pData._settleEngaged = h._settleEngaged
			pData._restTimer = h._restTimer
			pData._settleRotDamp = h._settleRotDamp
			pData._settleContactPos = h._settleContactPos
			pData._settleSpawnHalf = h._settleSpawnHalf
			pData._lastHitNormal = h._lastHitNormal
			table.remove(history, i)
		end
	end
end

local function applySnapCFrame(pData, snapCF)
	local v = pData.VisualPart
	if not v or not v.Parent then return end
	if pData.Type == "Model" then v:PivotTo(snapCF); return end
	if pData.Type == "Attachment" then
		local parent = v.Parent
		v.CFrame = (parent and parent:IsA("BasePart")) and parent.CFrame:ToObjectSpace(snapCF) or snapCF
		return
	end
	v.CFrame = snapCF
end

local function readWorldCF(pData)
	local v = pData.VisualPart
	if not v or not v.Parent then return CFrame.new() end
	if pData.Type == "Model" then return v:GetPivot() end
	if pData.Type == "Attachment" then
		local p = v.Parent
		return (p and p:IsA("BasePart")) and (p.CFrame * v.CFrame) or v.CFrame
	end
	return v.CFrame
end

local function bounceParentCF(pData)
	return (LinkCF.parentFrame(pData))
end

local function attachmentBounceLocalPos(pData, snapPos)
	local visualAtt = pData.VisualPart
	local actualParent = visualAtt and visualAtt.Parent
	local convCF = (actualParent and actualParent:IsA("BasePart")) and actualParent.CFrame or CFrame.new()
	local parentCF_now = (LinkCF.attachmentParentFrame(pData))
	local snapInActualParent = convCF:PointToObjectSpace(snapPos)
	return parentCF_now:PointToObjectSpace(snapInActualParent)
end

local function handleKillOrStop(particle, pData, hit, mode)
	local stopSnap = (mode ~= "Kill") and _snapshotPData(pData, "Stop") or nil
	local existing = readWorldCF(pData)
	local snapCF = CFrame.new(hit.Position) * (existing - existing.Position)
	applySnapCFrame(pData, snapCF)
	pData.CurrentPosition = hit.Position
	if mode == "Kill" then
		if particle._killParticle then
			particle:_killParticle(pData, { fireOnDeath = true })
		end
	else
		if pData.LocalCF then
			local localPos
			if pData.Type == "Attachment" then
				localPos = attachmentBounceLocalPos(pData, hit.Position)
			else
				localPos = bounceParentCF(pData):PointToObjectSpace(hit.Position)
			end
			pData.LocalCF = CFrame.new(localPos) * (pData.LocalCF - pData.LocalCF.Position)
			pData._localWorldCF = pData.LocalCF
		end
		pData._postUpdateCF = snapCF
		pData._collisionStopped = true
		pData.LastHitCheckPos = hit.Position
		pData._hitFired = true
		if stopSnap then _pushHit(pData, stopSnap) end
	end
end

local function handleBounce(pData, hit, dir, segmentDT)
	local nrm = hit.Normal
	local oh = pData.Events.OnHit
	pData._bouncinessJitter = pData._bouncinessJitter or (1 + (math.random() - 0.5) * BOUNCINESS_JITTER_RANGE)
	pData._frictionJitter = pData._frictionJitter or (1 + (math.random() - 0.5) * FRICTION_JITTER_RANGE)
	pData._restClampJitter = pData._restClampJitter or (1 + (math.random() - 0.5) * REST_CLAMP_JITTER_RANGE)
	pData._sleepTimeJitter = pData._sleepTimeJitter or (1 + (math.random() - 0.5) * SLEEP_TIME_JITTER_RANGE)
	local e = (oh.Bounciness or 0.7) * pData._bouncinessJitter
	local mu = (oh.Friction or 0.2) * pData._frictionJitter
	local spinCoef = oh.Spin or 0.5
	if not segmentDT or segmentDT <= 0 then segmentDT = 1/60 end

	local hitSnap = _snapshotPData(pData, "Bounce")

	pData._lastHitNormal = nrm

	local v_normal_speed = math.abs((dir / segmentDT):Dot(nrm))
	local e_eff = e
	if v_normal_speed < MIN_REST_VELOCITY * (pData._restClampJitter or 1) then e_eff = 0 end

	local bd = pData.BaseDirection
	if bd then
		local bdN = bd:Dot(nrm) * nrm
		local bdT = bd - bdN
		local bdPost = -e_eff * bdN + (1 - mu) * bdT
		local mag = bdPost.Magnitude
		if mag > 1e-4 then
			pData.BaseDirection = bdPost.Unit
			pData.SpeedMultiplier = (pData.SpeedMultiplier or 1) * mag
		else
			pData.SpeedMultiplier = 0
		end
	end

	local av = pData._accelVel
	if av then
		local aN = av:Dot(nrm) * nrm
		local aT = av - aN
		pData._accelVel = -e_eff * aN + (1 - mu) * aT
	end

	local tv = pData.TargetVel
	if tv then
		local tN = tv:Dot(nrm) * nrm
		local tT = tv - tN
		pData.TargetVel = -e_eff * tN + (1 - mu) * tT
	end

	local existingSpin = pData._spinRate or Vector3.zero
	local v_t = (dir - dir:Dot(nrm) * nrm) / segmentDT
	local vMag = (dir / segmentDT).Magnitude
	local kick = Vector3.zero
	if v_t.Magnitude > 1e-4 then
		kick = nrm:Cross(v_t) * (spinCoef * 3.33)
	end
	local restFactor = math.min(1, vMag / REST_VELOCITY_THRESHOLD)
	pData._spinRate = existingSpin * (1 - mu) * restFactor + kick

	if vMag < REST_VELOCITY_THRESHOLD then
		if not pData._settleEngaged then
			local visual = pData.VisualPart
			if visual and visual:IsA("BasePart") then
				local halfExtent = visual.Size.Magnitude * 0.5
				pData._settleSpawnHalf = halfExtent
				pData._settleContactPos = visual.Position - nrm * halfExtent
			end
		end
		pData._settleEngaged = true
	end

	if pData.HasPosOffsetGraphs then
		local function _reflect(v) return v - 2 * v:Dot(nrm) * nrm end
		local mx = pData._displacementMirrorX or Vector3.xAxis
		local my = pData._displacementMirrorY or Vector3.yAxis
		local mz = pData._displacementMirrorZ or Vector3.zAxis
		pData._displacementMirrorX = _reflect(mx)
		pData._displacementMirrorY = _reflect(my)
		pData._displacementMirrorZ = _reflect(mz)
		local steppedI = (pData.CurrentStep or 0) / math.max(pData.TotalKeyFrames, 1)
		local oX = pData.Graphs.PosOffsetX and GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.PosOffsetX, pData.Seeds.PosOffsetX) or 0
		local oY = pData.Graphs.PosOffsetY and GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.PosOffsetY, pData.Seeds.PosOffsetY) or 0
		local oZ = pData.Graphs.PosOffsetZ and GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.PosOffsetZ, pData.Seeds.PosOffsetZ) or 0
		pData._prevWorldOff = Constants.resolveDisplacement(Vector3.new(oX, oY, oZ),
			pData.DisplacementMode or "Global", pData.SpawnRotation, pData.SpawnEmitterRotation,
			pData._displacementMirrorX, pData._displacementMirrorY, pData._displacementMirrorZ)
	end

	local snapPos = hit.Position + nrm * 0.05
	if pData.LocalCF then
		local localPos
		if pData.Type == "Attachment" then
			localPos = attachmentBounceLocalPos(pData, snapPos)
		else
			localPos = bounceParentCF(pData):PointToObjectSpace(snapPos)
		end
		pData.LocalCF = CFrame.new(localPos) * (pData.LocalCF - pData.LocalCF.Position)
		pData._localWorldCF = pData.LocalCF
	end
	local existing = readWorldCF(pData)
	local snapCF = CFrame.new(snapPos) * (existing - existing.Position)
	applySnapCFrame(pData, snapCF)
	pData._postUpdateCF = snapCF
	pData.CurrentPosition = snapPos
	pData.LastHitCheckPos = snapPos
	pData._hitFired = false

	_pushHit(pData, hitSnap)
end

function EventsCollision.applySettle(pData, dt)
	if not pData or pData._collisionStopped then return end
	if not pData._settleEngaged then return end
	if pData.NeedsFullIteration then return end
	if dt and dt > 0 then
		local decay = math.exp(-ANGULAR_REST_DRAG * dt)
		pData._spinRate = (pData._spinRate or Vector3.zero) * decay
		pData._settleRotDamp = (pData._settleRotDamp or 1) * math.exp(-ROT_GRAPH_DAMP * dt)
	end
	local nrm = pData._lastHitNormal
	if not nrm or nrm.Magnitude < 1e-4 then return end
	local visual = pData.VisualPart
	if not visual or not visual.Parent then return end

	local currentCF = readWorldCF(pData)
	local down = -nrm
	local bestAxis = _BODY_AXES[1]
	local bestDot = -math.huge
	for _, ax in ipairs(_BODY_AXES) do
		local worldAx = currentCF:VectorToWorldSpace(ax)
		local d = worldAx:Dot(down)
		if d > bestDot then
			bestDot = d
			bestAxis = ax
		end
	end
	local worldDownAxis = currentCF:VectorToWorldSpace(bestAxis)
	local tiltAngle = math.acos(math.clamp(worldDownAxis:Dot(down), -1, 1))
	local torqueAxisRaw = worldDownAxis:Cross(down)
	if torqueAxisRaw.Magnitude > 1e-4 and tiltAngle > 1e-4 and dt and dt > 0 then
		local accelVec = pData.Acceleration or Vector3.zero
		local gravityMag = accelVec.Magnitude
		if gravityMag > 1 then
			local torqueMag = math.sin(tiltAngle) * gravityMag * TIPPING_GAIN
			local torqueVec = torqueAxisRaw.Unit * torqueMag
			pData._spinRate = (pData._spinRate or Vector3.zero) + torqueVec * dt
		end
	end

	if pData._settleContactPos and pData._settleSpawnHalf and visual:IsA("BasePart") then
		local currentHalf = visual.Size.Magnitude * 0.5
		local newPos = pData._settleContactPos + nrm * currentHalf
		applySnapCFrame(pData, CFrame.new(newPos) * (currentCF - currentCF.Position))
	end

	local r = pData._sleepRadius or 1.0
	local spinMag = (pData._spinRate or Vector3.zero).Magnitude
	local angularPointVel = spinMag * r * (math.pi / 180)
	local linMag = math.abs(pData.SpeedMultiplier or 0) + (pData._accelVel or Vector3.zero).Magnitude
	local v_eff = linMag + angularPointVel
	if v_eff < SLEEP_VELOCITY_THRESHOLD then
		pData._restTimer = (pData._restTimer or 0) + dt
	else
		pData._restTimer = 0
	end
	if (pData._restTimer or 0) >= TIME_BEFORE_SLEEP * (pData._sleepTimeJitter or 1)
		and tiltAngle < ANGLE_FREEZE_EPSILON then
		pData._collisionStopped = true
		pData._spinRate = Vector3.zero
		pData._accelVel = Vector3.zero
		pData.SpeedMultiplier = 0
		pData.TargetVel = Vector3.zero
	end
end

function EventsCollision.handle(particle, pData, hit, dir, segmentDT)
	local mode = pData.Events.OnHit.Collision or "Off"
	if mode == "Bounce" and pData.InvertMotion then mode = "Kill" end
	if pData.IsAnimate and (mode == "Kill" or mode == "Stop" or mode == "Bounce") then
		mode = "Off"
	end

	if mode == "Kill" or mode == "Stop" then
		handleKillOrStop(particle, pData, hit, mode)
		return "snap"
	elseif mode == "Bounce" then
		handleBounce(pData, hit, dir, segmentDT)
		return "snap"
	end

	pData._hitFired = true
	return "off"
end

return EventsCollision
