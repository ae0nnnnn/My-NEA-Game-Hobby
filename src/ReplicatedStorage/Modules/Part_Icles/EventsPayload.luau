--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EventsPayload  -  the payload an event's Module receives, and its setters.
	  build(pData, eventName, emitCtx, cf) -> payload (Events.fire / afterUpdate add the per-event extras)
	  applyColor, applyTransparency, applyTeleport, applyAddSpin, applyAddImpulse, applyFreezeTime,
	  applyPause, applySetSize, applySetVelocity, applyResurrect: work on the pData
	  attachSkipSetters, attachAdvancedSetters: put the setters on a payload
	A Set* on a graphed channel turns on its pData.Skip*, so the graph does not write over it next frame.
]]

local LinkCF = require(script.Parent.LinkCF)

local EventsPayload = {}

function EventsPayload.build(pData, eventName, emitCtx, cf)
	local pos = cf and cf.Position or nil
	local now = os.clock()
	local elapsed = pData.StartTime and math.max(0, now - pData.StartTime) or 0
	local lifeTime = pData.LifeTime or 0
	local lifeProgress = (lifeTime > 0) and math.min(1, elapsed / lifeTime) or 0
	local timeRemaining = math.max(0, lifeTime - elapsed)
	local speedMult = pData.SpeedMultiplier or 1
	local p = {
		SourceItem      = pData._sourceItem,
		Source          = pData._sourceItem,
		Particle        = pData.VisualPart,
		RenderTemplate  = pData.VisualPart,
		WorldCFrame     = cf,
		WorldPosition   = pos,
		LifeProgress    = lifeProgress,
		TimeRemaining   = timeRemaining,
		StartTime       = pData.StartTime,
		LifeTime        = lifeTime,
		SpeedMultiplier = speedMult,
		ChainDepth      = pData.EventChainCtx and pData.EventChainCtx.Depth or 0,
		EmitCount       = emitCtx and emitCtx.EmitCount,
		_eventName      = eventName,
	}
	if eventName == "OnEmit" then
		p.EmitPosition = pos
		p.EmitIndex = emitCtx and emitCtx.EmitIndex
	elseif eventName == "OnDeath" then
		p.DeathPosition = pos
		if pData.StartTime then
			p.Age = math.max(0, now - pData.StartTime)
		else
			p.Age = pData.LifeTime
		end
	elseif eventName == "OnDestruction" then
		p.DeathPosition = pos
		if pData._lingerStartTime then
			p.LingerElapsed = math.max(0, now - pData._lingerStartTime)
		else
			p.LingerElapsed = 0
		end
	end
	return p
end

function EventsPayload.applyColor(pData, color)
	if typeof(color) ~= "Color3" then return end
	pData.SkipColor = true
	local v = pData.VisualPart
	if not v or not v.Parent then return end
	local t = pData.Type
	if t == "Part" or t == "Model" then
		if v:IsA("BasePart") then pcall(function() v.Color = color end) end
		local sa = v.FindFirstChildOfClass and v:FindFirstChildOfClass("SurfaceAppearance")
		if sa then pcall(function() sa.Color = color end) end
	elseif t == "Beam" or t == "TrailEmitter" or t == "BeamNative" then
		pcall(function() v.Color = ColorSequence.new(color) end)
	elseif t == "PointLight" then
		pcall(function() v.Color = color end)
	elseif t == "Highlight" then
		pcall(function() v.FillColor = color end)
		pcall(function() v.OutlineColor = color end)
	elseif t == "ImageLabel" then
		pcall(function() v.ImageColor3 = color end)
	elseif t == "Screen" then
		if pData.Kind == "CC" then
			pcall(function() v.TintColor = color end)
		elseif pData.Kind == "Atmosphere" then
			pcall(function() v.Color = color end)
		end
	elseif t == "Lightning" or t == "Rocks" or t == "Rope" then
		local rig = pData._rig
		if rig then
			local n = rig.partCount or rig.chunkCap
			pcall(function()
				for i = 1, n do rig.parts[i].Color = color end
			end)
		end
	end
end

function EventsPayload.applyTransparency(pData, amount)
	if type(amount) ~= "number" then return end
	amount = math.max(0, math.min(1, amount))
	pData.SkipTransparency = true
	local v = pData.VisualPart
	if not v or not v.Parent then return end
	local t = pData.Type
	if t == "Part" or t == "Model" then
		if v:IsA("BasePart") then pcall(function() v.Transparency = amount end) end
		local d = v.FindFirstChildOfClass and v:FindFirstChildOfClass("Decal")
		if d then pcall(function() d.Transparency = amount end) end
	elseif t == "Beam" or t == "TrailEmitter" or t == "BeamNative" then
		pcall(function() v.Transparency = NumberSequence.new(amount) end)
	elseif t == "PointLight" then
		local base = pData._baseBrightness or v.Brightness
		pData._baseBrightness = base
		pcall(function() v.Brightness = base * (1 - amount) end)
	elseif t == "Highlight" then
		pcall(function() v.FillTransparency = amount end)
		pcall(function() v.OutlineTransparency = amount end)
	elseif t == "ImageLabel" then
		pcall(function() v.ImageTransparency = amount end)
	elseif t == "Lightning" or t == "Rocks" or t == "Rope" then
		pData._curTrans = amount
		local rig = pData._rig
		if rig then
			local n = rig.partCount or rig.chunkCap
			pcall(function()
				for i = 1, n do rig.parts[i].Transparency = amount end
			end)
		end
	end
end

function EventsPayload.attachSkipSetters(payload, pData)
	payload.SetSkipColor = function(value) pData.SkipColor = value == true end
	payload.SetSkipTransparency = function(value) pData.SkipTransparency = value == true end
	payload.SetSkipSize = function(value) pData.SkipSize = value == true end
end

local function _clearSettleState(pData)
	pData._settleEngaged = false
	pData._restTimer = 0
	pData._settleRotDamp = 1
	pData._settleContactPos = nil
	pData._settleSpawnHalf = nil
	pData._lastHitNormal = nil
	pData._collisionStopped = false
	pData._displacementMirrorX = nil
	pData._displacementMirrorY = nil
	pData._displacementMirrorZ = nil
end

function EventsPayload.applyTeleport(pData, cf)
	if typeof(cf) ~= "CFrame" then return end
	_clearSettleState(pData)
	local v = pData.VisualPart
	if not v or not v.Parent then return end
	local t = pData.Type
	if t == "Part" then
		pcall(function() v.CFrame = cf end)
	elseif t == "Attachment" then
		local parent = v.Parent
		if parent and parent:IsA("BasePart") then
			pcall(function() v.CFrame = parent.CFrame:ToObjectSpace(cf) end)
		else
			pcall(function() v.CFrame = cf end)
		end
	elseif t == "Model" then
		pcall(function() v:PivotTo(cf) end)
	else
		return
	end
	if t == "Attachment" then
		local visualParent = v.Parent
		local parentLocalCF = visualParent and LinkCF.toParentSpace(cf, visualParent) or cf
		local linkParentCF = LinkCF.attachmentParentFrame(pData)
		pData.LocalCF = linkParentCF:ToObjectSpace(parentLocalCF)
	else
		local parentCF = LinkCF.parentFrame(pData)
		pData.LocalCF = parentCF:ToObjectSpace(cf)
	end
	pData._localWorldCF = pData.LocalCF
	if t == "Attachment" then
		pData._postUpdateCF = v.CFrame
	elseif t == "Model" then
		pData._postUpdateCF = v:GetPivot()
	else
		pData._postUpdateCF = cf
	end
	pData.CurrentPosition = cf.Position
	pData.LastHitCheckPos = cf.Position
	pData._lastOrientPos = nil
end

function EventsPayload.applyAddSpin(pData, vec)
	if typeof(vec) ~= "Vector3" then return end
	pData._spinRate = (pData._spinRate or Vector3.zero) + vec
end

function EventsPayload.applyAddImpulse(pData, vec)
	if typeof(vec) ~= "Vector3" then return end
	_clearSettleState(pData)
	pData._accelVel = (pData._accelVel or Vector3.zero) + vec
end

function EventsPayload.applyFreezeTime(pData, on)
	pData._timeFrozen = on == true
	pData._freezeTimeExplicit = on == true
end

function EventsPayload.applyPause(pData, seconds)
	if type(seconds) ~= "number" or seconds <= 0 then return end
	pData._timeFrozen = true
	local gen = (pData._pauseGen or 0) + 1
	pData._pauseGen = gen
	task.delay(seconds, function()
		if pData._pauseGen == gen and not pData._freezeTimeExplicit then
			pData._timeFrozen = false
		end
	end)
end

function EventsPayload.applySetSize(pData, size)
	pData.SkipSize = true
	local v = pData.VisualPart
	if not v or not v.Parent then return end
	local t = pData.Type
	if t == "Part" or t == "Model" then
		if typeof(size) == "Vector3" and v:IsA("BasePart") then
			pcall(function() v.Size = size end)
		elseif typeof(size) == "Vector3" and t == "Model" then
			pcall(function() v:ScaleTo(math.max(0.001, size.X)) end)
		end
	elseif t == "ImageLabel" then
		if typeof(size) == "UDim2" then pcall(function() v.Size = size end) end
	end
end

function EventsPayload.applySetVelocity(pData, vec)
	if vec == nil then
		pData._speedOverride = nil
		return
	end
	if typeof(vec) ~= "Vector3" then return end
	_clearSettleState(pData)
	local mag = vec.Magnitude
	if mag < 1e-4 then
		pData.SpeedMultiplier = 0
		pData._speedOverride = 0
		return
	end
	pData.BaseDirection = vec / mag
	pData._speedOverride = mag
end

function EventsPayload.applyResurrect(pData)
	pData._killedManually = false
	pData._forceDead = false
end

function EventsPayload.attachAdvancedSetters(payload, pData)
	payload.AddSpin = function(vec) EventsPayload.applyAddSpin(pData, vec) end
	payload.AddImpulse = function(vec) EventsPayload.applyAddImpulse(pData, vec) end
	payload.FreezeTime = function(on) EventsPayload.applyFreezeTime(pData, on) end
	payload.Pause = function(seconds) EventsPayload.applyPause(pData, seconds) end
	payload.SetSize = function(size) EventsPayload.applySetSize(pData, size) end
	payload.SetVelocity = function(vec) EventsPayload.applySetVelocity(pData, vec) end
	payload.Resurrect = function() EventsPayload.applyResurrect(pData) end
end

return EventsPayload
