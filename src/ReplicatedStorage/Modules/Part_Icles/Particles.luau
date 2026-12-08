--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

-- Particles: fires native ParticleEmitters/Trails inside a transformed item from the EmitCount /
-- EmitDelay / EmitDuration attributes. Per-instance gen tokens stop stale delayed-off closures from
-- clobbering newer emit sessions.
-- Particle.fireEmitter is the one place a native ParticleEmitter is fired from (EnableEmit,
-- EnableEmitSingle, the raw-emitter branch of Absolute.luau, the plugin's Emit button via
-- EmitDispatch), so its EmitMode attribute means the same everywhere.
local Range = require(script.Parent.Range)
local EngineAttr = require(script.Parent.EngineAttr)
local EmitterBursts = require(script.Parent.EmitterBursts)
local RollLock = require(script.Parent.RollLock)

local Particle = {}

local function parseDuration(raw)
	if raw == nil then return nil end
	if typeof(raw) == "number" then return raw end
	local text = tostring(raw)
	local vals = {}
	for v in text:gmatch("[^,]+") do local n = tonumber(v:match("^%s*(.-)%s*$")); if n then table.insert(vals, n) end end
	if #vals == 0 then return nil end
	if #vals == 1 then return vals[1] end
	local mn, mx = math.min(vals[1], vals[2]), math.max(vals[1], vals[2])
	return Range.RandomValueFromRange(NumberRange.new(mn, mx))
end
Particle.parseDuration = parseDuration

local function _hasTransformedAncestor(desc, root)
	local p = desc.Parent
	while p and p ~= root do
		if p:GetAttribute("Transformed") then return true end
		p = p.Parent
	end
	return false
end

local function _alive(alive)
	return (not alive) or alive()
end

local CANCEL_GEN_ATTR = "_PartIcleNativeEmitGen"
local DURATION_GEN_ATTR = "_PartIcleNativeDurationGen"

local function _readCancelGen(v)
	return v:GetAttribute(CANCEL_GEN_ATTR) or 0
end
local function _bumpCancelGen(v)
	local gen = _readCancelGen(v) + 1
	EngineAttr.write(v, CANCEL_GEN_ATTR, gen)
	return gen
end
local function _cancelGenStillCurrent(v, gen)
	return v.Parent ~= nil and _readCancelGen(v) == gen
end

local function _readDurationGen(v)
	return v:GetAttribute(DURATION_GEN_ATTR) or 0
end
local function _bumpDurationGen(v)
	local gen = _readDurationGen(v) + 1
	EngineAttr.write(v, DURATION_GEN_ATTR, gen)
	return gen
end
local function _durationGenStillCurrent(v, gen)
	return v.Parent ~= nil and _readDurationGen(v) == gen
end

Particle.SetEnabledForDuration = function(v, duration)
	local durGen = _bumpDurationGen(v)
	EngineAttr.writeProp(v, "Enabled", true)
	task.delay(duration, function()
		if _durationGenStillCurrent(v, durGen) then EngineAttr.writeProp(v, "Enabled", false) end
	end)
end

Particle.ReadNativeGen = _readCancelGen
Particle.IsNativeGenCurrent = _cancelGenStillCurrent

Particle.CancelNative = function(v)
	_bumpCancelGen(v)
	_bumpDurationGen(v)
	pcall(function() EngineAttr.writeProp(v, "Enabled", false) end)
end

Particle.fireEmitter = function(emitter, alive)
	local count = tonumber(emitter:GetAttribute("EmitCount")) or 1
	local emitDelay = tonumber(emitter:GetAttribute("EmitDelay")) or 0
	local emitDuration = tonumber(emitter:GetAttribute("EmitDuration")) or 0
	local bursts = emitter:GetAttribute("EmitMode") == "Burst"
	if count <= 0 and (bursts or emitDuration <= 0) then return end
	local cancelGen = _readCancelGen(emitter)
	local locked = RollLock.applies(emitter)
	local emit = locked and RollLock.emit or nil
	local function start()
		if not _alive(alive) or not _cancelGenStillCurrent(emitter, cancelGen) then return end
		if bursts or (locked and emitDuration > 0) then
			local durationGen = _bumpDurationGen(emitter)
			if emitter.Enabled then EngineAttr.writeProp(emitter, "Enabled", false) end
			local function stillCurrent()
				return _alive(alive) and _durationGenStillCurrent(emitter, durationGen)
			end
			if bursts then
				EmitterBursts.start(emitter, count, emitDuration, stillCurrent, emit)
			else
				if count > 0 then RollLock.emit(emitter, count) end
				EmitterBursts.start(emitter, 1, emitDuration, stillCurrent, emit, true)
			end
			return
		end
		if count > 0 then
			if locked then RollLock.emit(emitter, count) else emitter:Emit(count) end
		end
		if emitDuration > 0 then Particle.SetEnabledForDuration(emitter, emitDuration) end
	end
	if emitDelay > 0 then task.delay(emitDelay, start) else start() end
end

Particle.EnableEmit = function(part, alive)
	for i, v in part:GetDescendants() do
		if _hasTransformedAncestor(v, part) then continue end
		if v:IsA('ParticleEmitter') then
			Particle.fireEmitter(v, alive)
		end
		if v:IsA('Trail') and not v:GetAttribute('Transformed') then
			local dur = parseDuration(v:GetAttribute('EmitDuration'))
			if dur and dur > 0 then
				local cancelGen = _readCancelGen(v)
				task.delay(tonumber(v:GetAttribute('EmitDelay')) or 0.001, function()
					if not _alive(alive) or not _cancelGenStillCurrent(v, cancelGen) then return end
					local durGen = _bumpDurationGen(v)
					EngineAttr.writeProp(v, "Enabled", true)
					task.delay(dur, function()
						if _durationGenStillCurrent(v, durGen) then EngineAttr.writeProp(v, "Enabled", false) end
					end)
				end)
			end
		end
		if v:IsA('Beam') and not v:GetAttribute('Transformed') then
			local emitDuration = tonumber(v:GetAttribute('EmitDuration')) or 0
			local emitDelay = tonumber(v:GetAttribute('EmitDelay')) or 0
			if emitDuration > 0 then
				local cancelGen = _readCancelGen(v)
				local function doEmit()
					if not _alive(alive) or not _cancelGenStillCurrent(v, cancelGen) then return end
					local durGen = _bumpDurationGen(v)
					EngineAttr.writeProp(v, "Enabled", true)
					task.delay(emitDuration, function()
						if _durationGenStillCurrent(v, durGen) then EngineAttr.writeProp(v, "Enabled", false) end
					end)
				end
				if emitDelay > 0 then task.delay(emitDelay, doEmit) else doEmit() end
			end
		end
	end
end

Particle.EnableEmitSingle = function(v: Instance, alive)
	if v:GetAttribute('Transformed') then return end
	if v:IsA('Trail') then
		local dur = parseDuration(v:GetAttribute('EmitDuration'))
		if dur and dur > 0 then
			local cancelGen = _readCancelGen(v)
			local emitDelay = tonumber(v:GetAttribute('EmitDelay')) or 0
			local function doEnable()
				if not _alive(alive) or not _cancelGenStillCurrent(v, cancelGen) then return end
				local durGen = _bumpDurationGen(v)
				EngineAttr.writeProp(v, "Enabled", true)
				task.delay(dur, function()
					if _durationGenStillCurrent(v, durGen) then EngineAttr.writeProp(v, "Enabled", false) end
				end)
			end
			if emitDelay > 0 then task.delay(emitDelay, doEnable) else doEnable() end
		end
	end
	if v:IsA('ParticleEmitter') then
		Particle.fireEmitter(v, alive)
	end
end

Particle.EnableEmitChildrenAndRepeatForAttachments = function(part, alive)
	for i, v in part:GetChildren() do
		Particle.EnableEmitSingle(v, alive)
		if v:IsA('Attachment') and not v:GetAttribute('Transformed') then
			Particle.EnableEmitChildrenAndRepeatForAttachments(v, alive)
		end
	end
end

return Particle
