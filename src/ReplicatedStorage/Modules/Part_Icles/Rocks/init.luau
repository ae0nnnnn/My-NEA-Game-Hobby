--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Rocks Mixin  -  Emit + Animate + Update for debris bursts.

	Playback is fully predetermined (Rocks/Trajectory.luau): the whole path (arcs, bounces, roll-out,
	rest pose) is computed at emit with up to 18 raycasts per chunk; every frame evaluates
	pose(t) and BulkMoveTo's. Nothing integrates, so Timescale (including reverse) replays the path
	exactly and the game's physics never touches the chunks.

	Path building is spread over frames (TRAJ_BUILD_BUDGET chunks per frame); a chunk flies a
	ballistic placeholder until its path lands.

	OnHit fires from the precomputed first impact (once per burst, or per chunk with HitPerChunk). The
	generic Events.afterUpdate raycast must NOT run here: the Model pivot is the live bounding-box
	center and moves with the chunks. pData._ownsOnHit gates it off (set in Rocks/PDataBuilder;
	checked at the top of Events.afterUpdate).
]]

local GraphMod = require(script.Parent.Graph)
local ContainerFade = require(script.Parent.Container.Fade)
local RangeMod = require(script.Parent.Range)
local Pool = require(script.Parent.Pool)
local EventsMod = require(script.Parent.Events)
local NestedEmit = require(script.Parent.NestedEmit)
local ParticlesMod = require(script.Parent.Particles)
local Trajectory = require(script.Trajectory)
local PDataBuilder = require(script.PDataBuilder)

local MAX_CHUNKS = 32
local TRAJ_BUILD_BUDGET = 8
local FAR_CFRAME = CFrame.new(1e9, 1e9, 1e9)
local SINK_START = 0.85

local Rigs = setmetatable({}, { __mode = "k" })

return function(Particle)

function Particle._isRocks(item)
	return item:IsA("BasePart") and item:GetAttribute("IsRocks") == true
end

local function buildChunk(rt)
	local chunk = Pool.copyBare(rt)
	chunk.Anchored = true
	chunk.CanCollide = false
	chunk.CanQuery = false
	chunk.CanTouch = false
	chunk.Massless = false
	chunk.Locked = true
	chunk.Archivable = false
	chunk.CastShadow = true
	chunk.Transparency = 0
	local decal = chunk:FindFirstChildWhichIsA("Decal") or chunk:FindFirstChildWhichIsA("Texture")
	return chunk, decal
end

local function chunkCapFor(data)
	return math.clamp(math.floor((data.ChunkCount and data.ChunkCount.Max or 10) + 0.5), 1, MAX_CHUNKS)
end

local function buildRig(data)
	local cap = chunkCapFor(data)
	local model = Instance.new("Model")
	model.Name = "RockBurst"
	model.Archivable = false
	local rig = {
		chunkCap = cap,
		parts = table.create(cap),
		decals = table.create(cap),
		baseSize = table.create(cap),
		halfExt = table.create(cap),
		bounciness = table.create(cap),
		gravity = table.create(cap),
		friction = table.create(cap),
		launchVel = table.create(cap),
		launchAng = table.create(cap),
		spawnPos = table.create(cap),
		spawnRot = table.create(cap),
		trajs = table.create(cap),
		touched = table.create(cap),
		hitDone = table.create(cap),
		writeCFs = table.create(cap),
	}
	for i = 1, cap do
		local chunk, decal = buildChunk(data.RenderTemplate)
		chunk.Name = "Chunk" .. i
		chunk.CFrame = FAR_CFRAME
		chunk.Parent = model
		rig.parts[i] = chunk
		rig.decals[i] = decal
		rig.baseSize[i] = chunk.Size
		rig.writeCFs[i] = FAR_CFRAME
	end
	Rigs[model] = rig
	return model, rig
end

local function acquireRocks(data)
	local expected = chunkCapFor(data)
	if data.Pool ~= false then
		local model = Pool.acquire(data.RenderTemplate, "Rocks")
		if model then
			local rig = Rigs[model]
			if rig and rig.chunkCap == expected and rig.parts[1] and rig.parts[1].Parent == model then
				model:SetAttribute("_PartIcleEmit", true)
				return model, rig
			end
			pcall(function() model:Destroy() end)
		end
	end
	local model, rig = buildRig(data)
	model:SetAttribute("_PartIcleEmit", true)
	return model, rig
end

local function writeVisuals(pData, t)
	local graphs, seeds = pData.Graphs, pData.Seeds
	local trans = graphs.Transparency and GraphMod.QueryPointsWithTime(t, graphs.Transparency, seeds.Transparency) or 0
	if pData.SkipTransparency then trans = pData._curTrans or trans end
	local bright = graphs.Brightness and GraphMod.QueryPointsWithTime(t, graphs.Brightness, seeds.Brightness) or 1
	local color
	if graphs.Color and not pData.SkipColor then
		local c = GraphMod.QueryColorPointWithTime(t, graphs.Color)
		color = Color3.new(math.min(c.R * bright, 1), math.min(c.G * bright, 1), math.min(c.B * bright, 1))
	end
	local scale = graphs.Scale and GraphMod.QueryPointsWithTime(t, graphs.Scale, seeds.Scale)
	local rig = pData._rig
	local scaleChanged = scale and scale ~= pData._curScale
	if scale then pData._curScale = scale end
	pData._curTrans = trans
	local shown = ContainerFade.number(trans, ContainerFade.of(pData._drive))
	for i = 1, rig.chunkCap do
		local chunk = rig.parts[i]
		chunk.Transparency = shown
		if color then chunk.Color = color end
		local decal = rig.decals[i]
		if decal then
			decal.Transparency = shown
			if color then decal.Color3 = color end
		end
		if scaleChanged then
			chunk.Size = rig.baseSize[i] * math.max(scale, 0.01)
		end
	end
end

local function buildRockParams(self, pData)
	local p = EventsMod.makeHitParams(pData)
	p.RespectCanCollide = true
	pcall(function()
		p:AddToFilter(self:GetFolder())
		p:AddToFilter(self:GetPoolFolder())
	end)
	pData._rockParams = p
	pData._raycastFn = function(origin, disp)
		return workspace:Raycast(origin, disp, p)
	end
end

local function buildTrajectories(pData, budget)
	local rig = pData._rig
	local rayFn = pData._raycastFn
	local scale = pData._curScale or 1
	local first = pData._trajBuilt + 1
	local last = math.min(pData._chunkCount, pData._trajBuilt + budget)
	for i = first, last do
		local traj = Trajectory.build(rig.spawnPos[i], rig.launchVel[i], rig.spawnRot[i], rig.launchAng[i],
			rig.halfExt[i], scale, rig.gravity[i], rig.bounciness[i], rig.friction[i], rayFn)
		rig.trajs[i] = traj
		if traj.impactT and traj.impactT < pData._firstImpactT then
			pData._firstImpactT = traj.impactT
			pData._firstHitInfo = traj.hit
		end
		if traj.restT == math.huge then
			pData._trajAnyEndless = true
		elseif traj.restT > pData._trajMaxRest then
			pData._trajMaxRest = traj.restT
		end
	end
	pData._trajBuilt = last
	if last >= pData._chunkCount then
		pData._maxRestT = (pData._trajMaxRest > 0 and not pData._trajAnyEndless) and pData._trajMaxRest or math.huge
	end
end

local function startPhysics(self, pData)
	buildRockParams(self, pData)
	local rig = pData._rig
	pData._trajBuilt = 0
	pData._firstImpactT = math.huge
	pData._firstHitInfo = nil
	pData._trajMaxRest = 0
	pData._trajAnyEndless = false
	pData._maxRestT = math.huge
	pData._restWritten = false
	pData._hitsPending = pData._hitPerChunk and pData._chunkCount or 0
	for i = 1, pData._chunkCount do
		rig.trajs[i] = Trajectory.ballistic(rig.spawnPos[i], rig.launchVel[i], rig.spawnRot[i], rig.launchAng[i])
		rig.hitDone[i] = false
	end
	buildTrajectories(pData, TRAJ_BUILD_BUDGET)
end

local function fireChunkHit(self, pData, hit)
	local payload = EventsMod.makePayload(self, pData, "OnHit", nil)
	payload.HitInstance = hit.Instance
	payload.Other = hit.Instance
	payload.HitPosition = hit.Position
	payload.HitNormal = hit.Normal
	EventsMod.fire(self, pData, "OnHit", pData.EventChainCtx, payload)
end

function Particle:EmitRocks(item, link, emitCtx)
	if not item or not item.Parent then return end
	local data = self:GetEmitData(item, emitCtx)
	if not data or not data.RenderTemplate then return end

	local lifeTime = RangeMod.RandomValueFromRange(data.Lifetime)
	if lifeTime <= 0 then lifeTime = 0.001 end

	local model, rig = acquireRocks(data)
	local pData = PDataBuilder.build(item, data, model, rig, lifeTime, emitCtx, link)

	Particle._seedTsOverride(pData, item)
	if data.Pool ~= false then
		pData._sourceRT, pData._poolKind = data.RenderTemplate, "Rocks"
	end
	self:_matteCarry(emitCtx, pData, rig.parts)

	writeVisuals(pData, 0)
	model.Parent = data.EmitParent or self:GetFolder()
	startPhysics(self, pData)
	Pool.restoreTrails(model, "Rocks")
	ParticlesMod.EnableEmit(model, self:_makeAliveCheck())

	pData._nestedAlive = { true }
	self:_registerEmit(pData, emitCtx)
	NestedEmit.walk(self, data.RenderTemplate, model, pData._nestedAlive, emitCtx)
end

function Particle:EmitRocksAnimate(item, link, emitCtx)
	if not item or not item.Parent then return end
	if self.ActiveAnimates[item] then return end
	local data = self:GetEmitData(item, emitCtx)
	if not data or not data.RenderTemplate then return end

	local lifeTime = RangeMod.RandomValueFromRange(data.Lifetime)
	if lifeTime <= 0 then lifeTime = 0.001 end

	local model, rig = buildRig(data)
	model:SetAttribute("_PartIcleEmit", true)
	local pData = PDataBuilder.build(item, data, model, rig, lifeTime, emitCtx, link)
	pData.IsAnimate = true
	pData.AnimateItem = item
	pData._animateLink = link

	Particle._seedTsOverride(pData, item)
	writeVisuals(pData, 0)
	model.Parent = data.EmitParent or self:GetFolder()
	startPhysics(self, pData)
	ParticlesMod.EnableEmit(model, self:_makeAliveCheck())

	pData._nestedAlive = { true }
	self.ActiveAnimates[item] = pData
	self:_registerEmit(pData, emitCtx)
	NestedEmit.walk(self, data.RenderTemplate, model, pData._nestedAlive, emitCtx)
end

function Particle:UpdateRocks(pData, dt, currentTime)
	local real_i = math.min(math.max((currentTime - pData.StartTime) / pData.LifeTime, 0), 1)
	local ts
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		ts = pData._tsOverride
	else
		ts = pData.Graphs.Timescale and GraphMod.QueryPointsWithTime(real_i, pData.Graphs.Timescale, pData.Seeds.Timescale) or 1
	end
	local dtTs = dt * ts
	local lifeTime = pData.LifeTime
	local newEff = (pData._effectiveElapsed or 0) + (pData._timeFrozen and 0 or dtTs)
	if newEff < 0 then newEff = 0 end
	if newEff > lifeTime then newEff = lifeTime end
	pData._effectiveElapsed = newEff

	local model = pData.VisualPart
	if not model or not model.Parent then return true end
	if pData.TotalKeyFrames <= 0 then return true end
	local isDying = real_i >= 1 and (newEff >= lifeTime or newEff <= 0)

	if not isDying then
		local rig = pData._rig
		if pData._trajBuilt < pData._chunkCount then buildTrajectories(pData, TRAJ_BUILD_BUDGET) end
		local sinkPhase = pData._sinkOut and (newEff / lifeTime) > SINK_START
		if newEff < pData._maxRestT or sinkPhase or not pData._restWritten then
			local sinkEase = 0
			if sinkPhase then
				local e = ((newEff / lifeTime) - SINK_START) / (1 - SINK_START)
				sinkEase = e * e
			end
			for i = 1, pData._chunkCount do
				local traj = rig.trajs[i]
				if traj then
					local cf = Trajectory.evaluate(traj, newEff, rig.gravity[i])
					if sinkEase > 0 and newEff > traj.restT then
						local sz = rig.baseSize[i]
						local depth = math.max(sz.X, sz.Y, sz.Z) * math.max(pData._curScale or 1, 0.01) * 1.5
						cf = cf.Rotation + (cf.Position - (traj.restNormal or Vector3.yAxis) * (depth * sinkEase))
					end
					rig.writeCFs[i] = cf
					if pData._inheritFloor and not rig.touched[i] and traj.impactT and newEff >= traj.impactT and traj.hit then
						rig.touched[i] = true
						local part = rig.parts[i]
						pcall(function()
							part.Material = traj.hit.Instance.Material
							part.Color = traj.hit.Instance.Color
						end)
						pData.SkipColor = true
					end
				end
			end
			workspace:BulkMoveTo(rig.parts, rig.writeCFs, Enum.BulkMoveMode.FireCFrameChanged)
			pData._restWritten = newEff >= pData._maxRestT and not sinkPhase
		end
		if pData.Events and pData.Events.OnHit then
			if pData._hitPerChunk then
				if pData._hitsPending > 0 then
					for i = 1, pData._chunkCount do
						local traj = rig.trajs[i]
						if not rig.hitDone[i] and traj.impactT and traj.hit and newEff >= traj.impactT then
							rig.hitDone[i] = true
							pData._hitsPending -= 1
							fireChunkHit(self, pData, traj.hit)
						end
					end
				end
			elseif not pData._hitFired and pData._trajBuilt >= pData._chunkCount
				and pData._firstHitInfo and newEff >= pData._firstImpactT then
				pData._hitFired = true
				fireChunkHit(self, pData, pData._firstHitInfo)
			end
		end
	end

	local targetStep = math.floor(math.min(math.max(newEff / lifeTime, 0), 1) * pData.TotalKeyFrames)
	if targetStep ~= pData.CurrentStep then
		pData.CurrentStep = targetStep
		writeVisuals(pData, targetStep / pData.TotalKeyFrames)
	end

	return isDying
end

function Particle:_refreshRocksAnimate(pData, freshData)
	pData.Link = nil
	pData._sinkOut = freshData.SinkOut ~= false
	pData._inheritFloor = freshData.InheritFloor == true
	pData._hitPerChunk = freshData.HitPerChunk == true
	pData._hitFired = false
	pData.SkipColor = nil

	local expected = chunkCapFor(freshData)
	if expected ~= pData._rig.chunkCap and freshData.RenderTemplate then
		local oldModel = pData.VisualPart
		local parent = oldModel and oldModel.Parent
		local model, rig = buildRig(freshData)
		model:SetAttribute("_PartIcleEmit", true)
		pData.VisualPart = model
		pData._rig = rig
		model.Parent = parent or self:GetFolder()
		if oldModel then pcall(function() oldModel:Destroy() end) end
	end

	local originCF = PDataBuilder.cloneOrigin(pData, pData._animateLink)
	local src = pData.AnimateItem
	if not originCF and src and src.Parent then originCF = src.CFrame end
	if originCF then pcall(function() pData.VisualPart.WorldPivot = originCF end) end

	local rig = pData._rig
	PDataBuilder.rollChunks(pData, freshData, rig, originCF or CFrame.new())
	writeVisuals(pData, 0)
	startPhysics(self, pData)
end

end
