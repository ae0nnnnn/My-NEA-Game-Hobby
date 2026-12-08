--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EmitModel Mixin  -  Emit + Animate for Model emitters.
	Whole-model clone, :PivotTo for position, :ScaleTo for size (cascades to children).
]]

local GraphMod = require(script.Parent.Graph)
local RangeMod = require(script.Parent.Range)
local AxisLinksMod = require(script.Parent.AxisLinks)
local ParticlesMod = require(script.Parent.Particles)
local Constants = require(script.Parent.PartConstants)
local LinkCF = require(script.Parent.LinkCF)
local Pool = require(script.Parent.Pool)
local NestedEmit = require(script.Parent.NestedEmit)
local StaticPass = require(script.Parent.StaticPass)
local Turbulence = require(script.Parent.Turbulence)
local AtRest = require(script.Parent.AtRest)
local DirectionVectors = Constants.DirectionVectors

return function(Particle)

function Particle:EmitModel(model, link, emitCtx)
	if not model or not model.Parent then return end
	local data = self:GetEmitData(model, emitCtx)
	if not data or not data.RenderTemplate then return end
	if emitCtx and emitCtx.IgnoreLink then
		link = nil
	else
		link = link or data.Link
	end

	local Time = RangeMod.RandomValueFromRange(data.Lifetime)
	if Time <= 0 then Time = 0.001 end

	local pivotCF = model:GetPivot()
	local spawnAxes = LinkCF.spawnAxes(data, emitCtx)
	local originOverrideCF
	if emitCtx then
		if emitCtx.EventOriginResolver then originOverrideCF = emitCtx.EventOriginResolver() end
		if not originOverrideCF then originOverrideCF = emitCtx.EventOriginCF end
	end
	local unrotatedCF
	if originOverrideCF then
		if emitCtx and emitCtx.UseFullOrigin then
			unrotatedCF = originOverrideCF
		else
			unrotatedCF = CFrame.new(originOverrideCF.Position) * pivotCF.Rotation
		end
	elseif link then
		unrotatedCF = LinkCF.spawnFrame(data.LinkMode, link, model, pivotCF, emitCtx and emitCtx._linkLocal, emitCtx and emitCtx._sourceParentCF, spawnAxes)
	else
		unrotatedCF = pivotCF
	end
	local dirInfo = DirectionVectors[data.EmissionDirection] or DirectionVectors[Enum.NormalId.Top]
	local rawWorldDirection = unrotatedCF[dirInfo.vector] * dirInfo.multiplier

	local initialCF = unrotatedCF

	local dirMode = data.DirMode or "RigidLocal"
	local rotS = AxisLinksMod.sampleRangeAxes(data, data.AxisLinks, {"RotX","RotY","RotZ"}, RangeMod, emitCtx)
	local RX, RY, RZ = rotS.RotX, rotS.RotY, rotS.RotZ
	local rotXYZ = Constants.composeRotation(data.RotOrder or "Global", RX, RY, RZ)
	initialCF = initialCF * rotXYZ

	initialCF = Constants.applyPositionOffset(initialCF, data, link, model, RangeMod, AxisLinksMod, emitCtx)

	if dirMode == "Global" then
		initialCF = CFrame.new(initialCF.Position) * rotXYZ
	end

	local baseDirection
	if dirMode == "Local" then
		baseDirection = initialCF[dirInfo.vector] * dirInfo.multiplier
	elseif dirMode == "Global" then
		baseDirection = CFrame.new()[dirInfo.vector] * dirInfo.multiplier
	else
		baseDirection = rawWorldDirection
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
		RotSpeedX = GraphMod.GenerateSeed(data.RotSpeedX),
		RotSpeedY = GraphMod.GenerateSeed(data.RotSpeedY),
		RotSpeedZ = GraphMod.GenerateSeed(data.RotSpeedZ),
		PosOffsetX = GraphMod.GenerateSeed(data.PosOffsetX),
		PosOffsetY = GraphMod.GenerateSeed(data.PosOffsetY),
		PosOffsetZ = GraphMod.GenerateSeed(data.PosOffsetZ),
		Speed = GraphMod.GenerateSeed(data.Speed),
		Scale = GraphMod.GenerateSeed(data.Scale),
		Timescale = GraphMod.GenerateSeed(data.Timescale),
	}
	AxisLinksMod.applyGraphAxisAliases(data, seeds, data.AxisLinks)

	local invertMotion = data.InvertMotion
	local simLocalCFrames = nil
	local simEffectiveTKF = nil

	if invertMotion then
		simLocalCFrames, simEffectiveTKF = self:PreSimulateForward(data, seeds, initialCF, baseDirection, spreadRotation, link, Time, nil, initialCF.Rotation * rotXYZ:Inverse(), emitCtx and emitCtx._linkLocal, spawnAxes and model:GetPivot() or nil)
	end

	local visualModel = Pool.acquireOrCopyBare(data.RenderTemplate, "Model", data.Pool)
	visualModel.Archivable = false
	do
		local rt = data.RenderTemplate
		if rt and visualModel:GetAttribute("_pooledModelScale") == nil then
			local ok, s = pcall(function() return rt:GetScale() end)
			if ok and s then visualModel:SetAttribute("_pooledModelScale", s) end
		end
		local priorScale = visualModel:GetAttribute("_pooledModelScale")
		if priorScale then pcall(function() visualModel:ScaleTo(priorScale) end) end
	end
	local parentCF_now = LinkCF.emitParentFrame(data.LinkMode, link, emitCtx and emitCtx._linkLocal, spawnAxes, model:GetPivot())
	local localCF

	if invertMotion and simLocalCFrames then
		local endLocalCF = simLocalCFrames[simEffectiveTKF or data.TotalKeyFrames] or simLocalCFrames[0]
		localCF = endLocalCF
		visualModel:PivotTo(parentCF_now * localCF)
	else
		localCF = link and parentCF_now:ToObjectSpace(initialCF) or initialCF
		visualModel:PivotTo(parentCF_now * localCF)
	end

	local pData = {
		Type = "Model",
		VisualPart = visualModel,
		Link = link,
		LinkMode = data.LinkMode,
		LinkAxes = data.LinkAxes,
		_linkLocal = emitCtx and emitCtx._linkLocal or nil,
		_rigidLocalParentCF = LinkCF.rigidSnapshot(data.LinkMode, link, parentCF_now),
		Events = data.Events,

		StartTime = os.clock(),
		TotalKeyFrames = invertMotion and simEffectiveTKF or math.max(1, data.TotalKeyFrames),
		CurrentStep = 0,
		AccumulatedDT = 0,
		LifeTime = Time,
		PartLife = data.PartLife,
		CurrentPosition = visualModel:GetPivot().Position,
		LocalCF = localCF,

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
		_localWorldCF = localCF,

		SpawnRotation = localCF.Rotation,
		SpawnEmitterRotation = localCF.Rotation * rotXYZ:Inverse(),
		DisplacementMode = data.DisplacementMode,
		_sleepRadius = 1.0,
		_prevWorldOff = Vector3.zero,
		HasPosOffsetGraphs = data.PosOffsetX ~= nil or data.PosOffsetY ~= nil or data.PosOffsetZ ~= nil,

		NeedsFullIteration = data.VelocityVectored,
		NeedsRotAccum = (data.RotMode == "Speed") and not data.VelocityVectored,
		HasDrag = data.ParticleData.Drag ~= 0,
		HasAccel = data.ParticleData.Acceleration.Magnitude > 0,

		Graphs = {
			RotSpeedX = data.RotSpeedX, RotSpeedY = data.RotSpeedY, RotSpeedZ = data.RotSpeedZ,
			PosOffsetX = data.PosOffsetX, PosOffsetY = data.PosOffsetY, PosOffsetZ = data.PosOffsetZ,
			Speed = data.Speed, Scale = data.Scale,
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
			pData.VisualPart:PivotTo(pData.VisualPart:GetPivot() + worldOff)
		end
	end
	Turbulence.buildInto(pData, data)

	local vBeams = {}
	for _, desc in visualModel:GetDescendants() do
		if desc:IsA("Beam") and not desc:GetAttribute("Transformed") then table.insert(vBeams, desc) end
	end
	if #vBeams > 0 then pData._visualBeams = vBeams end

	if emitCtx and emitCtx.ParentScale then
		pData.ParentScale = emitCtx.ParentScale
	end

	local startScale = math.max(0.001, GraphMod.QueryPointsWithTime(0, pData.Graphs.Scale, pData.Seeds.Scale))
	startScale = startScale * Constants.getParentScaleFactor(pData.ParentScale, pData.StartTime, GraphMod)
	visualModel:ScaleTo(startScale)
	for _, beam in ipairs(vBeams) do if beam.Segments < 20 then beam.Segments = 20 end end

	self:_matteCarry(emitCtx, pData, nil, "Pivot")
	visualModel.Parent = data.EmitParent or self:GetFolder()

	Pool.restoreTrails(visualModel, "Model")

	for _, desc in visualModel:GetDescendants() do
		if desc:IsA("ParticleEmitter") then desc.Enabled = false end
	end
	self:_adoptIntoContainer(pData, emitCtx)
	local alive = self:_makeAliveCheck()
	for _, desc in visualModel:GetDescendants() do
		ParticlesMod.EnableEmitSingle(desc, alive)
	end

	pData._sourceItem = model
	Particle._seedTsOverride(pData, model)
	if data.Pool ~= false then pData._sourceRT, pData._poolKind = data.RenderTemplate, "Model" end
	StaticPass.apply(pData)
	self:_applyEmitVisualPasses(pData)
	pData._nestedAlive = { true }
	self:_registerEmit(pData, emitCtx)

	local parentScaleInfo = {
		Owner = pData,
		ScaleTextureLength = data.ScaleTextureLength ~= false,
		ScaleMotion = data.ScaleMotion ~= false,
		ScaleRotation = data.ScaleRotation == true,
		Parent = pData.ParentScale,
	}
	pData._scaleNode = parentScaleInfo
	NestedEmit.walk(self, data.RenderTemplate, visualModel, pData._nestedAlive, emitCtx, parentScaleInfo)
end

function Particle:EmitModelAnimate(model, link, emitCtx)
	if not model or not model.Parent then return end
	local data = self:GetEmitData(model, emitCtx)
	if not data or not data.RenderTemplate then return end
	link = link or data.Link

	local Time = RangeMod.RandomValueFromRange(data.Lifetime)
	if Time <= 0 then Time = 0.001 end

	local visualModel = data.RenderTemplate
	local initialAnchorCF = visualModel:GetPivot()
	local spawnAxes = LinkCF.spawnAxes(data, emitCtx)

	local unrotatedCF = model:GetPivot()
	local dirInfo = DirectionVectors[data.EmissionDirection] or DirectionVectors[Enum.NormalId.Top]
	local rawWorldDirection = unrotatedCF[dirInfo.vector] * dirInfo.multiplier

	local initialCF = unrotatedCF

	local dirMode = data.DirMode or "RigidLocal"
	local rotS = AxisLinksMod.sampleRangeAxes(data, data.AxisLinks, {"RotX","RotY","RotZ"}, RangeMod, emitCtx)
	local RX, RY, RZ = rotS.RotX, rotS.RotY, rotS.RotZ
	local rotXYZ = Constants.composeRotation(data.RotOrder or "Global", RX, RY, RZ)
	initialCF = initialCF * rotXYZ

	initialCF = Constants.applyPositionOffset(initialCF, data, link, model, RangeMod, AxisLinksMod, emitCtx)

	if dirMode == "Global" then
		initialCF = CFrame.new(initialCF.Position) * rotXYZ
	end

	local baseDirection
	if dirMode == "Local" then
		baseDirection = initialCF[dirInfo.vector] * dirInfo.multiplier
	elseif dirMode == "Global" then
		baseDirection = CFrame.new()[dirInfo.vector] * dirInfo.multiplier
	else
		baseDirection = rawWorldDirection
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
		RotSpeedX = GraphMod.GenerateSeed(data.RotSpeedX),
		RotSpeedY = GraphMod.GenerateSeed(data.RotSpeedY),
		RotSpeedZ = GraphMod.GenerateSeed(data.RotSpeedZ),
		PosOffsetX = GraphMod.GenerateSeed(data.PosOffsetX),
		PosOffsetY = GraphMod.GenerateSeed(data.PosOffsetY),
		PosOffsetZ = GraphMod.GenerateSeed(data.PosOffsetZ),
		Speed = GraphMod.GenerateSeed(data.Speed),
		Scale = GraphMod.GenerateSeed(data.Scale),
		Timescale = GraphMod.GenerateSeed(data.Timescale),
	}
	AxisLinksMod.applyGraphAxisAliases(data, seeds, data.AxisLinks)

	local invertMotion = data.InvertMotion
	local simLocalCFrames = nil
	local simEffectiveTKF = nil
	if invertMotion then
		simLocalCFrames, simEffectiveTKF = self:PreSimulateForward(data, seeds, initialCF, baseDirection, spreadRotation, link, Time, nil, initialCF.Rotation * rotXYZ:Inverse(), emitCtx and emitCtx._linkLocal, spawnAxes and model:GetPivot() or nil)
	end

	local parentCF_now = LinkCF.emitParentFrame(data.LinkMode, link, emitCtx and emitCtx._linkLocal, spawnAxes, model:GetPivot())
	local localCF
	if invertMotion and simLocalCFrames then
		local endLocalCF = simLocalCFrames[simEffectiveTKF or data.TotalKeyFrames] or simLocalCFrames[0]
		localCF = endLocalCF
	else
		localCF = link and parentCF_now:ToObjectSpace(initialCF) or initialCF
	end
	visualModel:PivotTo(parentCF_now * localCF)

	local pData = {
		Type = "Model",
		VisualPart = visualModel,
		Link = link,
		LinkMode = data.LinkMode,
		LinkAxes = data.LinkAxes,
		_linkLocal = emitCtx and emitCtx._linkLocal or nil,
		_rigidLocalParentCF = LinkCF.rigidSnapshot(data.LinkMode, link, parentCF_now),
		Events = data.Events,

		StartTime = os.clock(),
		TotalKeyFrames = invertMotion and simEffectiveTKF or math.max(1, data.TotalKeyFrames),
		CurrentStep = 0, AccumulatedDT = 0,
		LifeTime = Time, PartLife = data.PartLife or 0,
		CurrentPosition = visualModel:GetPivot().Position,
		LocalCF = localCF,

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
		_localWorldCF = localCF,

		SpawnRotation = localCF.Rotation,
		SpawnEmitterRotation = localCF.Rotation * rotXYZ:Inverse(),
		DisplacementMode = data.DisplacementMode,
		_sleepRadius = 1.0,
		_prevWorldOff = Vector3.zero,
		HasPosOffsetGraphs = data.PosOffsetX ~= nil or data.PosOffsetY ~= nil or data.PosOffsetZ ~= nil,

		NeedsFullIteration = data.VelocityVectored,
		NeedsRotAccum = (data.RotMode == "Speed") and not data.VelocityVectored,
		HasDrag = data.ParticleData.Drag ~= 0,
		HasAccel = data.ParticleData.Acceleration.Magnitude > 0,

		Graphs = {
			RotSpeedX = data.RotSpeedX, RotSpeedY = data.RotSpeedY, RotSpeedZ = data.RotSpeedZ,
			PosOffsetX = data.PosOffsetX, PosOffsetY = data.PosOffsetY, PosOffsetZ = data.PosOffsetZ,
			Speed = data.Speed, Scale = data.Scale,
			Timescale = data.Timescale,
		},
		Seeds = seeds,
		_effectiveElapsed = GraphMod.InitialEffectiveElapsed(data.Timescale, seeds.Timescale, Time),

		IsAnimate = true, AnimateItem = model,
		InitialAnchorCF = initialAnchorCF, InitialLocalCF = localCF,
		InitialScale = (function() local ok, s = pcall(function() return model:GetScale() end); return ok and s or 1 end)(),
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
			pData.VisualPart:PivotTo(pData.VisualPart:GetPivot() + worldOff)
		end
	end
	Turbulence.buildInto(pData, data)

	local vBeams = {}
	for _, desc in visualModel:GetDescendants() do
		if desc:IsA("Beam") and not desc:GetAttribute("Transformed") then table.insert(vBeams, desc) end
	end
	if #vBeams > 0 then pData._visualBeams = vBeams end

	if emitCtx and emitCtx.ParentScale then
		pData.ParentScale = emitCtx.ParentScale
	end
	local startScale = math.max(0.001, GraphMod.QueryPointsWithTime(0, pData.Graphs.Scale, pData.Seeds.Scale))
	startScale = startScale * Constants.getParentScaleFactor(pData.ParentScale, pData.StartTime, GraphMod)
	visualModel:ScaleTo(startScale)
	for _, beam in ipairs(vBeams) do if beam.Segments < 20 then beam.Segments = 20 end end

	local aliveAnim = self:_makeAliveCheck()
	for _, desc in visualModel:GetDescendants() do
		ParticlesMod.EnableEmitSingle(desc, aliveAnim)
	end

	pData._sourceItem = model
	Particle._seedTsOverride(pData, model)
	StaticPass.apply(pData)
	self.ActiveAnimates[model] = pData
	self:_applyEmitVisualPasses(pData)
	pData._nestedAlive = { true }
	self:_registerEmit(pData, emitCtx)
	if self.ActiveAnimates[model] == pData then AtRest.wake(visualModel) end

	local parentScaleInfo = {
		Owner = pData,
		ScaleTextureLength = data.ScaleTextureLength ~= false,
		ScaleMotion = data.ScaleMotion ~= false,
		ScaleRotation = data.ScaleRotation == true,
		Parent = pData.ParentScale,
	}
	pData._scaleNode = parentScaleInfo
	NestedEmit.walk(self, visualModel, visualModel, pData._nestedAlive, emitCtx, parentScaleInfo)
end

end
