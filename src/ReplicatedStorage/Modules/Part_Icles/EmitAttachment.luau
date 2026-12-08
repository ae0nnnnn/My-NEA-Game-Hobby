--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EmitAttachment mixin: one-shot emit for Attachment particles. Composes in the nearest BasePart
	ancestor's space; motion math is shared with Motion Preview via PreSimulateAttachmentForward.
]]

local GraphMod = require(script.Parent.Graph)
local RangeMod = require(script.Parent.Range)
local AxisLinksMod = require(script.Parent.AxisLinks)
local ParticlesMod = require(script.Parent.Particles)
local Constants = require(script.Parent.PartConstants)
local Pool = require(script.Parent.Pool)
local NestedEmit = require(script.Parent.NestedEmit)
local NestedScale = require(script.Parent.NestedScale)
local StaticPass = require(script.Parent.StaticPass)
local LinkCF = require(script.Parent.LinkCF)
local Turbulence = require(script.Parent.Turbulence)
local VisualHost = require(script.Parent.VisualHost)
local RollLock = require(script.Parent.RollLock)
local DirectionVectors = Constants.DirectionVectors

local function _findBasePartAncestor(inst)
	local p = inst.Parent
	while p do
		if p:IsA("BasePart") then return p end
		p = p.Parent
	end
	return nil
end

return function(Particle)

function Particle:EmitAttachment(attachment, link, emitCtx)
	if not attachment or not attachment.Parent then return end
	local data = self:GetEmitData(attachment, emitCtx)
	if not data or not data.RenderTemplate then return end
	if emitCtx and emitCtx.IgnoreLink then
		link = nil
	else
		link = link or data.Link
	end

	local Time = RangeMod.RandomValueFromRange(data.Lifetime)
	if Time <= 0 then Time = 0.001 end

	local sourceWorldCF = attachment.WorldCFrame
	local spawnAxes = LinkCF.spawnAxes(data, emitCtx)
	local worldCF
	local originOverrideCF
	if emitCtx then
		if emitCtx.EventOriginResolver then originOverrideCF = emitCtx.EventOriginResolver() end
		if not originOverrideCF then originOverrideCF = emitCtx.EventOriginCF end
	end
	if originOverrideCF then
		if emitCtx and emitCtx.UseFullOrigin then
			worldCF = originOverrideCF
		else
			worldCF = CFrame.new(originOverrideCF.Position) * sourceWorldCF.Rotation
		end
	elseif link then
		worldCF = LinkCF.spawnFrame(data.LinkMode, link, attachment, sourceWorldCF, emitCtx and emitCtx._linkLocal, emitCtx and emitCtx._sourceParentCF, spawnAxes)
	else
		worldCF = sourceWorldCF
	end
	local actualParent = data.EmitParent or NestedEmit.resolveCloneParent(attachment, link, emitCtx)
	local carrier = nil
	if not actualParent then
		local anchor = _findBasePartAncestor(attachment)
		if anchor then
			carrier = VisualHost.acquireCarrier(anchor)
			actualParent = carrier
		else
			actualParent = VisualHost.worldCarrier()
		end
	end
	local actualParentCF = (actualParent and actualParent:IsA("BasePart")) and actualParent.CFrame or CFrame.new()
	local localCF = actualParentCF:ToObjectSpace(worldCF)
	local dirInfo = DirectionVectors[data.EmissionDirection] or DirectionVectors[Enum.NormalId.Top]

	local dirMode = data.DirMode or "RigidLocal"
	local rotS = AxisLinksMod.sampleRangeAxes(data, data.AxisLinks, {"RotX","RotY","RotZ"}, RangeMod, emitCtx)
	local RX, RY, RZ = rotS.RotX, rotS.RotY, rotS.RotZ
	local rotXYZ = Constants.composeRotation(data.RotOrder or "Global", RX, RY, RZ)
	local rotatedLocalCF = localCF * rotXYZ

	local baseDirection
	if dirMode == "Local" then
		baseDirection = rotatedLocalCF[dirInfo.vector] * dirInfo.multiplier
	elseif dirMode == "Global" then
		local worldAxis = CFrame.new()[dirInfo.vector] * dirInfo.multiplier
		if actualParent and actualParent:IsA("BasePart") then
			baseDirection = actualParent.CFrame:VectorToObjectSpace(worldAxis)
		else
			baseDirection = worldAxis
		end
	else
		baseDirection = localCF[dirInfo.vector] * dirInfo.multiplier
	end

	localCF = rotatedLocalCF

	local posScale = 1
	local psInfo = emitCtx and emitCtx.ParentScale
	if psInfo and psInfo.ScaleMotion ~= false then
		posScale = Constants.getParentScaleFactor(psInfo, os.clock(), GraphMod)
	end
	localCF = Constants.applyPositionOffset(localCF, data, link, attachment, RangeMod, AxisLinksMod, emitCtx, actualParentCF, posScale)

	if dirMode == "Global" then
		if actualParent and actualParent:IsA("BasePart") then
			localCF = CFrame.new(localCF.Position) * actualParent.CFrame.Rotation:Inverse() * rotXYZ
		else
			localCF = CFrame.new(localCF.Position) * rotXYZ
		end
	end

	local randomX, randomY = 0, 0
	if data.ParticleData.SpreadAngle.X > 0 or data.ParticleData.SpreadAngle.Y > 0 then
		randomX = (math.random() * 2 - 1) * data.ParticleData.SpreadAngle.X
		randomY = (math.random() * 2 - 1) * data.ParticleData.SpreadAngle.Y
	end
	local spreadRotation = CFrame.Angles(math.rad(randomX), math.rad(randomY), 0)

	local cf = CFrame.lookAt(Vector3.new(), baseDirection)
	cf = cf * spreadRotation
	baseDirection = cf.LookVector

	local seeds = {
		Speed = GraphMod.GenerateSeed(data.Speed),
		RotSpeedX = GraphMod.GenerateSeed(data.RotSpeedX),
		RotSpeedY = GraphMod.GenerateSeed(data.RotSpeedY),
		RotSpeedZ = GraphMod.GenerateSeed(data.RotSpeedZ),
		PosOffsetX = GraphMod.GenerateSeed(data.PosOffsetX),
		PosOffsetY = GraphMod.GenerateSeed(data.PosOffsetY),
		PosOffsetZ = GraphMod.GenerateSeed(data.PosOffsetZ),
		Timescale = GraphMod.GenerateSeed(data.Timescale),
	}
	AxisLinksMod.applyGraphAxisAliases(data, seeds, data.AxisLinks)

	local invertMotion = data.InvertMotion
	local simLocalCFrames = nil
	local simEffectiveTKF = nil

	if invertMotion then
		simLocalCFrames, simEffectiveTKF = self:PreSimulateAttachmentForward(data, seeds, localCF, baseDirection, spreadRotation, Time, nil, localCF.Rotation * rotXYZ:Inverse())
	end

	local visualAttachment = Pool.acquireOrCopyBare(data.RenderTemplate, "Attachment", data.Pool)
	visualAttachment.Archivable = false
	local scaledContent = psInfo and NestedScale.start(visualAttachment, psInfo, Constants.getParentScaleFactor(psInfo, os.clock(), GraphMod))

	if invertMotion and simLocalCFrames then
		local endLocalCF = simLocalCFrames[simEffectiveTKF or data.TotalKeyFrames] or simLocalCFrames[0]
		localCF = endLocalCF
	end


	visualAttachment.CFrame = localCF
	visualAttachment.Parent = actualParent
	if emitCtx and emitCtx._parentCloneMap then Pool.registerEmitted(emitCtx._parentCloneMap, attachment, visualAttachment) end

	Pool.restoreTrails(visualAttachment, "Attachment")

	local pDataLocalCF = localCF
	if link then
		pDataLocalCF = LinkCF.emitAttachmentParentFrame(data.LinkMode, link, actualParent, emitCtx and emitCtx._linkLocal, spawnAxes, sourceWorldCF):ToObjectSpace(localCF)
	end

	local rigidLocalSnapshot = LinkCF.rigidWorldSnapshot(data.LinkMode, link, emitCtx and emitCtx._linkLocal, spawnAxes, sourceWorldCF)

	local pData = {
		Type = "Attachment",
		VisualPart = visualAttachment,
		_carrier = carrier,
		Link = link,
		LinkMode = data.LinkMode,
		LinkAxes = data.LinkAxes,
		_linkLocal = emitCtx and emitCtx._linkLocal or nil,
		_rigidLocalParentCF = rigidLocalSnapshot,
		Events = data.Events,

		StartTime = os.clock(),
		TotalKeyFrames = invertMotion and simEffectiveTKF or math.max(1, data.TotalKeyFrames),
		CurrentStep = 0,
		AccumulatedDT = 0,
		LifeTime = Time,
		PartLife = data.PartLife,
		LocalCF = pDataLocalCF,
		_localWorldCF = pDataLocalCF,
		BaseDirection = baseDirection,
		_accelVel = Vector3.zero,
		SpeedMultiplier = 1,
		_spinRate = Vector3.zero,
		_spinAccumX = 0, _spinAccumY = 0, _spinAccumZ = 0,
		EmissionDirection = data.EmissionDirection,
		SpreadRotation = spreadRotation,
		Acceleration = data.ParticleData.Acceleration,
		Drag = data.ParticleData.Drag,
		VelocityVectored = data.VelocityVectored,

		InvertMotion = invertMotion,
		SimLocalCFrames = simLocalCFrames,

		RotMode = data.RotMode or "OverLife",
		RotOrder = data.RotOrder or "Global",
		AccRotX = 0, AccRotY = 0, AccRotZ = 0,

		Orientation = data.Orientation,
		ZOffset = data.ZOffset,

		SpawnRotation = pDataLocalCF.Rotation,
		SpawnEmitterRotation = pDataLocalCF.Rotation * rotXYZ:Inverse(),
		DisplacementMode = data.DisplacementMode,
		_sleepRadius = 1.0,
		_prevWorldOff = Vector3.zero,
		HasPosOffsetGraphs = data.PosOffsetX ~= nil or data.PosOffsetY ~= nil or data.PosOffsetZ ~= nil,

		NeedsFullIteration = data.VelocityVectored,
		NeedsRotAccum = (data.RotMode == "Speed") and not data.VelocityVectored,
		HasDrag = data.ParticleData.Drag ~= 0,
		HasAccel = data.ParticleData.Acceleration.Magnitude > 0,

		Graphs = {
			Speed = data.Speed,
			RotSpeedX = data.RotSpeedX, RotSpeedY = data.RotSpeedY, RotSpeedZ = data.RotSpeedZ,
			PosOffsetX = data.PosOffsetX, PosOffsetY = data.PosOffsetY, PosOffsetZ = data.PosOffsetZ,
			Timescale = data.Timescale,
		},
		Seeds = seeds,
		_effectiveElapsed = GraphMod.InitialEffectiveElapsed(data.Timescale, seeds.Timescale, Time),
	}

	if pData.HasPosOffsetGraphs then
		local oX = pData.Graphs.PosOffsetX and GraphMod.QueryPointsWithTime(0, pData.Graphs.PosOffsetX, pData.Seeds.PosOffsetX) or 0
		local oY = pData.Graphs.PosOffsetY and GraphMod.QueryPointsWithTime(0, pData.Graphs.PosOffsetY, pData.Seeds.PosOffsetY) or 0
		local oZ = pData.Graphs.PosOffsetZ and GraphMod.QueryPointsWithTime(0, pData.Graphs.PosOffsetZ, pData.Seeds.PosOffsetZ) or 0
		local worldOff = Constants.resolveDisplacement(Vector3.new(oX, oY, oZ),
			data.DisplacementMode or "Global", pData.SpawnRotation, pData.SpawnEmitterRotation)
		pData._prevWorldOff = worldOff
		if oX ~= 0 or oY ~= 0 or oZ ~= 0 then
			pData.LocalCF = pData.LocalCF + worldOff
			pData.VisualPart.CFrame = pData.VisualPart.CFrame + worldOff
		end
	end
	Turbulence.buildInto(pData, data)

	pData._sourceItem = attachment
	Particle._seedTsOverride(pData, attachment)
	if emitCtx and emitCtx.ParentScale then
		pData.ParentScale = emitCtx.ParentScale
		pData._scaledContent = scaledContent
	end
	if data.Pool ~= false then pData._sourceRT, pData._poolKind = data.RenderTemplate, "Attachment" end
	StaticPass.apply(pData)
	self:_applyEmitVisualPasses(pData)
	pData._nestedAlive = { true }
	self:_registerEmit(pData, emitCtx)

	for _, desc in visualAttachment:GetDescendants() do
		if desc:IsA("ParticleEmitter") then desc.Enabled = false end
	end
	self:_adoptIntoContainer(pData, emitCtx)
	RollLock.trackSpin(pData)
	local aliveAtt = self:_makeAliveCheck()
	for _, child in visualAttachment:GetChildren() do
		if child:IsA("Attachment") then ParticlesMod.EnableEmitChildrenAndRepeatForAttachments(child, aliveAtt) end
		ParticlesMod.EnableEmitSingle(child, aliveAtt)
	end

	NestedEmit.walk(self, data.RenderTemplate, visualAttachment, pData._nestedAlive, emitCtx, pData.ParentScale)
end

end
