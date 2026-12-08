--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Events: helper module (not a mixin) for per-event Modules and event dispatch.
	  Events.compile(moduleScript)  cached clone-and-require, recompiled on Source change
	  Events.fire(...)  dispatcher with per-event chain depth limit and a per-frame burst cap
	  Events.makePayload / getWorldCF / makeHitParams  payload, world position, OnHit raycast filter
	  Events.withEmitIndex / withEmitIndexAndCount / withEvenOffset / descendCtx  emitCtx copies
	  Events.cleanup()  releases Module connections

	Cross-file:
	  - pData.Events is frozen at emit (EventsSchema.readEnabled snapshot); the hot path never re-reads.
	  - pData.EventChainCtx (ChainId + Depth) propagates through _registerEmit and every event fire.
	  - Engine teardown calls Events.cleanup().
	  - Mixins: EmitTarget.luau (emitTargetInstance), Hit.luau (afterUpdate).
]]

local TypeRegistry = require(script.Parent.TypeRegistry)
local EventsPayload = require(script.Parent.EventsPayload)
local HitFilter = require(script.Parent.HitFilter)
local Log = require(script.Parent.Log)

local Events = {}

local MAX_EVENT_FIRES_PER_FRAME = 256
local DEFAULT_CHAIN_DEPTH_LIMIT = 4
local HARD_CHAIN_DEPTH_CEILING  = 32
Events.DEFAULT_CHAIN_DEPTH_LIMIT = DEFAULT_CHAIN_DEPTH_LIMIT
local CONFIG_NAME = TypeRegistry.CONFIG_NAME
local EVENTS_FOLDER_NAME = "Events"

local cache = {}

Events._frameCount = 0
Events._burstDropped = 0
Events._burstReportPending = false

local _depthDropPending = false
local _depthDropped = 0

local _reportGeneration = 0

local _unsupportedOriginWarned = {}
local _nilOriginWarned = {}
Events._unsupportedOriginWarned = _unsupportedOriginWarned
Events._nilOriginWarned = _nilOriginWarned

local _nextChainId = 0
local function nextChainId()
	_nextChainId += 1
	return _nextChainId
end

function Events.newChainCtx()
	return { ChainId = nextChainId(), Depth = 0 }
end

function Events.withEmitIndex(emitCtx, i)
	if not emitCtx then return { EmitIndex = i } end
	local out = { EmitIndex = i }
	for k, v in pairs(emitCtx) do
		if k ~= "EmitIndex" then out[k] = v end
	end
	return out
end

function Events.withEmitIndexAndCount(emitCtx, i, n)
	if not emitCtx then return { EmitIndex = i, EmitCount = n } end
	local out = { EmitIndex = i, EmitCount = n }
	for k, v in pairs(emitCtx) do
		if k ~= "EmitIndex" and k ~= "EmitCount" then out[k] = v end
	end
	return out
end

function Events.withEvenOffset(emitCtx, i, count, posIdx, posN, rotIdx, rotN)
	local out = { EmitIndex = i, EmitCount = count }
	if emitCtx then
		for k, v in pairs(emitCtx) do
			if k ~= "EmitIndex" and k ~= "EmitCount"
				and k ~= "EvenOffsetIdx_Pos" and k ~= "EvenOffsetN_Pos"
				and k ~= "EvenOffsetIdx_Rot" and k ~= "EvenOffsetN_Rot" then
				out[k] = v
			end
		end
	end
	if posN and posN > 0 then
		out.EvenOffsetIdx_Pos = posIdx
		out.EvenOffsetN_Pos = posN
	end
	if rotN and rotN > 0 then
		out.EvenOffsetIdx_Rot = rotIdx
		out.EvenOffsetN_Rot = rotN
	end
	return out
end

function Events.descendCtx(emitCtx)
	if not emitCtx then return nil end
	if emitCtx.EventOriginCF == nil and emitCtx.IgnoreLink == nil
		and emitCtx.UseFullOrigin == nil and emitCtx.EventOriginResolver == nil then
		return emitCtx
	end
	return {
		ChainCtx  = emitCtx.ChainCtx,
		EmitIndex = emitCtx.EmitIndex,
		EmitCount = emitCtx.EmitCount,
	}
end

local _isPluginContext = pcall(function() return (Instance.new("ModuleScript")).Source end)

function Events._compile(moduleScript)
	if not _isPluginContext then
		local ok, fn = pcall(require, moduleScript)
		if not ok then return nil, fn elseif type(fn) ~= "function" then return nil, "module must return function(payload)" end
		return fn, nil, nil
	end
	local clone = moduleScript:Clone()
	clone.Name = "_CompiledEventModule"
	clone.Archivable = false
	clone.Parent = moduleScript.Parent
	local ok, fn = pcall(require, clone)
	if not ok then
		clone:Destroy()
		return nil, fn
	end
	if type(fn) ~= "function" then
		clone:Destroy()
		return nil, "module must return function(payload)"
	end
	return fn, nil, clone
end

function Events._isCacheValid(cacheEntry, moduleScript)
	if not cacheEntry or not moduleScript or not moduleScript:IsA("ModuleScript") then return false end
	if moduleScript.Name ~= "Module" then return false end
	local eventCfg = cacheEntry.expectedEventCfg
	if not eventCfg or not eventCfg.Parent then return false end
	if eventCfg.Name ~= cacheEntry.expectedEventName then return false end
	if not eventCfg.Parent or eventCfg.Parent.Name ~= EVENTS_FOLDER_NAME then return false end
	return moduleScript.Parent == eventCfg
end

function Events._invalidate(moduleScript)
	local entry = cache[moduleScript]
	if not entry then return end
	if entry.sourceConn then entry.sourceConn:Disconnect(); entry.sourceConn = nil end
	if entry.ancestryConn then entry.ancestryConn:Disconnect(); entry.ancestryConn = nil end
	if entry.nameConn then entry.nameConn:Disconnect(); entry.nameConn = nil end
	if entry.compiledClone then
		pcall(function() entry.compiledClone:Destroy() end)
		entry.compiledClone = nil
	end
	cache[moduleScript] = nil
end

function Events.compile(moduleScript)
	if not moduleScript or not moduleScript:IsA("ModuleScript") then return nil end
	local entry = cache[moduleScript]
	if entry and not entry.dirty and Events._isCacheValid(entry, moduleScript) then
		return entry.fn
	end
	if entry then Events._invalidate(moduleScript) end

	local fn, err, clone = Events._compile(moduleScript)
	if not fn then
		Events.reportScriptError(moduleScript, err)
		return nil
	end

	local eventCfg = moduleScript.Parent
	if not eventCfg or not eventCfg:IsA("Configuration") then
		clone:Destroy()
		return nil
	end

	local newEntry = {
		fn = fn,
		expectedEventCfg = eventCfg,
		expectedEventName = eventCfg.Name,
		dirty = false,
		compiledClone = clone,
	}
	if _isPluginContext then
		newEntry.sourceConn = moduleScript:GetPropertyChangedSignal("Source"):Connect(function()
			if cache[moduleScript] then cache[moduleScript].dirty = true end
		end)
	end
	newEntry.ancestryConn = moduleScript.AncestryChanged:Connect(function()
		if not Events._isCacheValid(cache[moduleScript], moduleScript) then
			Events._invalidate(moduleScript)
		end
	end)
	newEntry.nameConn = moduleScript:GetPropertyChangedSignal("Name"):Connect(function()
		if moduleScript.Name ~= "Module" then
			pcall(function() moduleScript.Name = "Module" end)
		end
	end)
	cache[moduleScript] = newEntry
	return fn
end

function Events.cleanup()
	local keys = {}
	for moduleScript in pairs(cache) do table.insert(keys, moduleScript) end
	for _, moduleScript in ipairs(keys) do Events._invalidate(moduleScript) end
	_reportGeneration += 1
	Events._frameCount = 0
	Events._burstDropped = 0
	Events._burstReportPending = false
	_depthDropped = 0
	_depthDropPending = false
	table.clear(_unsupportedOriginWarned)
	table.clear(_nilOriginWarned)
end

function Events._reportBurst()
	Events._burstDropped += 1
	if not Events._burstReportPending then
		Events._burstReportPending = true
		local gen = _reportGeneration
		task.delay(1, function()
			if gen ~= _reportGeneration then return end
			if Events._burstDropped > 0 then
				Log.warn(("[Part-Icles Events] dropped %d event fires this second."):format(Events._burstDropped))
			end
			Events._burstDropped = 0
			Events._burstReportPending = false
		end)
	end
end

function Events.reserveFrameFire()
	if Events._frameCount >= MAX_EVENT_FIRES_PER_FRAME then
		Events._reportBurst()
		return false
	end
	Events._frameCount += 1
	return true
end

function Events.tickFrame()
	Events._frameCount = 0
end

function Events.dropDepth(eventName)
	_depthDropped += 1
	if not _depthDropPending then
		_depthDropPending = true
		local gen = _reportGeneration
		task.delay(1, function()
			if gen ~= _reportGeneration then return end
			if _depthDropped > 0 then
				Log.warn(("[Part-Icles Events] dropped %d event fire(s) this second (chain depth limit reached%s)."):format(
					_depthDropped, eventName and (" on " .. eventName) or ""))
			end
			_depthDropped = 0
			_depthDropPending = false
		end)
	end
end

function Events.reportScriptError(moduleScript, err)
	local path = moduleScript and moduleScript:GetFullName() or "<destroyed>"
	Log.warn(("[Part-Icles Events] %s\n  %s"):format(path, tostring(err)))
end

function Events.getWorldCF(pData)
	if pData.Type == "Distortion" then
		if pData._lastOriginPos then return CFrame.new(pData._lastOriginPos) end
		return Events.getSourceWorldCF(pData._sourceItem)
	end
	if pData.Type == "CameraShake" then
		local cam = workspace.CurrentCamera
		return cam and cam.CFrame or nil
	end
	local v = pData.VisualPart
	if not v or not v.Parent then return nil end
	if v:IsA("BasePart") then return v.CFrame end
	if v:IsA("Attachment") then return v.WorldCFrame end
	if v:IsA("Model") then return v:GetPivot() end
	if v:IsA("Light") or v:IsA("Sound") then
		local p = v.Parent
		if p and p:IsA("BasePart") then return p.CFrame end
		if p and p:IsA("Attachment") then return p.WorldCFrame end
		return nil
	end
	if v:IsA("Beam") then
		local a0 = v.Attachment0
		if a0 then
			local a1 = v.Attachment1
			if a1 then return CFrame.new((a0.WorldPosition + a1.WorldPosition) * 0.5) end
			return CFrame.new(a0.WorldPosition)
		end
		return nil
	end
	return nil
end

function Events.getWorldPosition(pData)
	local cf = Events.getWorldCF(pData)
	return cf and cf.Position or nil
end

function Events.getSourceWorldCF(sourceItem)
	if not sourceItem or not sourceItem.Parent then return nil end
	if sourceItem:IsA("BasePart") then return sourceItem.CFrame end
	if sourceItem:IsA("Attachment") then return sourceItem.WorldCFrame end
	if sourceItem:IsA("Model") then return sourceItem:GetPivot() end
	if sourceItem:IsA("Beam") then
		local a0 = sourceItem.Attachment0
		if a0 then
			local a1 = sourceItem.Attachment1
			if a1 then return CFrame.new((a0.WorldPosition + a1.WorldPosition) * 0.5) end
			return CFrame.new(a0.WorldPosition)
		end
		return nil
	end
	if sourceItem:IsA("Light") or sourceItem:IsA("Sound") then
		local p = sourceItem.Parent
		if p and p:IsA("BasePart") then return p.CFrame end
		if p and p:IsA("Attachment") then return p.WorldCFrame end
		return nil
	end
	return nil
end

function Events.makeHitParams(pData)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	local filter = {}
	if pData.VisualPart then table.insert(filter, pData.VisualPart) end
	if pData._sourceItem then table.insert(filter, pData._sourceItem) end
	if pData._sourceItem then
		local rt = pData._sourceItem:FindFirstChild("RenderTemplate")
		if rt then table.insert(filter, rt) end
		local ep = pData._sourceItem:FindFirstChild("EmitParent")
		if ep and ep:IsA("ObjectValue") and ep.Value then
			table.insert(filter, ep.Value)
		end
	end
	if pData.VisualPart and pData.VisualPart:IsA("Attachment") and pData.VisualPart.Parent then
		table.insert(filter, pData.VisualPart.Parent)
	end
	if pData._sourceItem then
		local group, excludes = HitFilter.read(pData._sourceItem)
		if group ~= "" then
			pcall(function() p.CollisionGroup = group end)
		end
		for _, inst in ipairs(excludes) do table.insert(filter, inst) end
	end
	p.FilterDescendantsInstances = filter
	p.IgnoreWater = true
	return p
end

function Events.makePayload(particle, pData, eventName, emitCtx)
	return EventsPayload.build(pData, eventName, emitCtx, Events.getWorldCF(pData))
end

local ONHIT_SPAWN_NORMAL_OFFSET = 0.1

function Events.resolveEmitModeCF(mode, payload, pData)
	if mode == "AtPosition" then
		if payload and payload._eventName == "OnEmit" then
			local cf = Events.getWorldCF(pData)
			if cf then return cf end
			if pData.CurrentPosition then return CFrame.new(pData.CurrentPosition) end
		end
		local pos = payload.HitPosition or payload.DeathPosition or payload.EmitPosition
		if pos and payload._eventName == "OnHit" and payload.HitNormal then
			pos = pos + payload.HitNormal * ONHIT_SPAWN_NORMAL_OFFSET
		end
		return pos and CFrame.new(pos) or nil
	elseif mode == "AtSource" then
		return Events.getSourceWorldCF(pData._sourceItem)
	elseif mode == "AtCFrame" then
		if payload and payload._eventName == "OnEmit" then
			local cf = Events.getWorldCF(pData)
			if cf then return cf end
		end
		local cf = payload and payload.WorldCFrame
		if cf and payload._eventName == "OnHit" and payload.HitNormal then
			cf = cf + payload.HitNormal * ONHIT_SPAWN_NORMAL_OFFSET
		end
		return cf or nil
	end
	return nil
end


function Events.fire(particle, pData, eventName, chainCtx, payload)
	chainCtx = chainCtx or Events.newChainCtx()
	local cfg = pData.Events and pData.Events[eventName]
	if not cfg or not cfg.Enabled then return end

	local depthLimit = math.clamp(math.floor(tonumber(cfg.ChainDepthLimit) or DEFAULT_CHAIN_DEPTH_LIMIT), 1, HARD_CHAIN_DEPTH_CEILING)
	if chainCtx.Depth >= depthLimit then
		Events.dropDepth(eventName)
		return
	end

	if not cfg.EmitTarget and not cfg.Module then return end

	if not payload then
		payload = Events.makePayload(particle, pData, eventName, nil)
	end
	payload._eventName = payload._eventName or eventName

	if not Events.reserveFrameFire() then return end

	payload.Source = payload.Source or pData._sourceItem
	payload.Particle = payload.Particle or pData.VisualPart
	payload.RenderTemplate = payload.RenderTemplate or payload.Particle

	if cfg.Module then
		payload.Emit = function(target, mode)
			Events.emitTargetInstance(particle, target, mode or cfg.EmitMode, payload, pData, chainCtx, depthLimit)
		end
		payload.Kill = function()
			if particle._killParticle then
				particle:_killParticle(pData, { fireOnDeath = false })
			end
		end
		EventsPayload.attachSkipSetters(payload, pData)
		payload.SetColor = function(color) EventsPayload.applyColor(pData, color) end
		payload.SetTransparency = function(amount) EventsPayload.applyTransparency(pData, amount) end
		payload.Teleport = function(cf) EventsPayload.applyTeleport(pData, cf) end
		EventsPayload.attachAdvancedSetters(payload, pData)
		payload.SetSpeedMultiplier = function(scalar)
			if type(scalar) == "number" then pData.SpeedMultiplier = scalar end
		end
		payload.SetLifetime = function(seconds)
			if type(seconds) == "number" then pData.LifeTime = math.max(0.001, seconds) end
		end
	end

	local capHit = #particle.ActiveEmits + (particle._lingerVisualCount or 0) >= (particle.MAX_ACTIVE_PARTICLES or 1000)
	if capHit and cfg.EmitTarget and not Events._capSkipWarned then
		Events._capSkipWarned = true
		Log.warn("[Part-Icles Events] active-particle cap reached; event EmitTargets are being skipped")
	end

	if cfg.EmitTarget and not capHit then
		Events.emitTargetInstance(particle, cfg.EmitTarget, cfg.EmitMode, payload, pData, chainCtx, depthLimit)
	end

	if cfg.Module then
		local fn = Events.compile(cfg.Module)
		if fn then
			task.spawn(function()
				local ok, err = xpcall(fn, debug.traceback, payload)
				if not ok then Events.reportScriptError(cfg.Module, err) end
			end)
		end
	end
end

require(script.EmitTarget)(Events)
require(script.Hit)(Events)

return Events
