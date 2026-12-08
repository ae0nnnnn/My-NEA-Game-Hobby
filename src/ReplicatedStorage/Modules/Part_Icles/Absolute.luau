--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Absolute mixin: the recursive forms of Emit, Enable, Disable, SetTimescale and ClearTimescale;
	each acts on `item` and everything below it.
	  :AbsoluteEmit(item, _parentFiredPE?, emitCtx?) -> duration: number?
	  :AbsoluteEnable(item) / :AbsoluteDisable(item)
	  :AbsoluteSetTimescale(item, scale, duration?, permanent?) / :AbsoluteClearTimescale(item)
	One rule for all five: a transformed item is handed to its own method and ends the walk there;
	anything else is walked through at any depth. Emit, Enable and Disable reach the native emitters
	of a BasePart, Attachment or Model in one pass over its descendants and carry a flag down so none
	is reached twice.
	Consumers: EmitAt.luau calls :_absoluteEmitFire for raw Trail / Beam roots and its stripped clone;
	the plugin's Emit button and Emit Code tool call :AbsoluteEmit.
]]

local TypeRegistry = require(script.Parent.TypeRegistry)
local ParticlesMod = require(script.Parent.Particles)
local EngineAttr = require(script.Parent.EngineAttr)
local Duration = require(script.Parent.Duration)

local function hasTransformedAncestor(descendant, root)
	local parent = descendant.Parent
	while parent and parent ~= root do
		if parent:GetAttribute("Transformed") then return true end
		parent = parent.Parent
	end
	return false
end

local function holdsNatives(item)
	return item:IsA("BasePart") or item:IsA("Attachment") or item:IsA("Model")
end

local function isNative(item)
	return item:IsA("ParticleEmitter") or item:IsA("Trail") or item:IsA("Beam")
end

local function setNativesEnabled(holder, enabled)
	for _, descendant in ipairs(holder:GetDescendants()) do
		if isNative(descendant)
			and not descendant:GetAttribute("Transformed")
			and not hasTransformedAncestor(descendant, holder) then
			pcall(function() descendant.Enabled = enabled end)
		end
	end
end

return function(Particle)

	function Particle:_absoluteEmitFire(item, _parentFiredPE, emitCtx)
		if item:GetAttribute("Transformed") then
			self:EnableEmit(item, nil, emitCtx)
			return
		end

		local alive = self:_makeAliveCheck()

		if item:IsA("ParticleEmitter") then
			if _parentFiredPE then return end
			ParticlesMod.fireEmitter(item, alive)
			return
		end

		if item:IsA("Trail") then
			if _parentFiredPE then return end
			ParticlesMod.EnableEmitSingle(item, alive)
			return
		end

		if item:IsA("Beam") then
			if _parentFiredPE then return end
			local emitDuration = tonumber(item:GetAttribute("EmitDuration")) or 0
			local emitDelay = tonumber(item:GetAttribute("EmitDelay")) or 0
			if emitDuration > 0 then
				local scheduledGen = ParticlesMod.ReadNativeGen(item)
				local function doEmit()
					if not alive() or not ParticlesMod.IsNativeGenCurrent(item, scheduledGen) then return end
					ParticlesMod.SetEnabledForDuration(item, emitDuration)
				end
				if emitDelay > 0 then task.delay(emitDelay, doEmit) else doEmit() end
			end
			return
		end

		local firesNatives = holdsNatives(item) and not _parentFiredPE
		if firesNatives then ParticlesMod.EnableEmit(item, alive) end

		local covered = firesNatives or _parentFiredPE
		for _, child in item:GetChildren() do
			self:_absoluteEmitFire(child, covered, emitCtx)
		end
	end

	function Particle:AbsoluteEmit(item, _parentFiredPE, emitCtx)
		self:_warnIfNotActivated("AbsoluteEmit")
		if not item then return 0 end
		self:_absoluteEmitFire(item, _parentFiredPE, emitCtx)
		return Duration.computeMaxDuration(item, 0)
	end

	function Particle:AbsoluteEnable(item, _parentCovered)
		if not item then return end
		if item:GetAttribute("Transformed") then
			EngineAttr.write(item, "_PartIclePlaying", true)
			local config = TypeRegistry.getConfig(item)
			if config then EngineAttr.write(config, "Enabled", true) end
			self:Enable(item, nil, math.huge)
			return
		end
		if isNative(item) then
			if _parentCovered then return end
			pcall(function() item.Enabled = true end)
			return
		end
		local covers = holdsNatives(item) and not _parentCovered
		if covers then setNativesEnabled(item, true) end
		local covered = covers or _parentCovered
		for _, child in item:GetChildren() do
			self:AbsoluteEnable(child, covered)
		end
	end

	function Particle:AbsoluteDisable(item, _parentCovered)
		if not item then return end
		if item:GetAttribute("Transformed") then
			self:SoftDisable(item)
			return
		end
		if isNative(item) then
			if _parentCovered then return end
			pcall(function() item.Enabled = false end)
			return
		end
		local covers = holdsNatives(item) and not _parentCovered
		if covers then setNativesEnabled(item, false) end
		local covered = covers or _parentCovered
		for _, child in item:GetChildren() do
			self:AbsoluteDisable(child, covered)
		end
	end

	function Particle:AbsoluteSetTimescale(item, scale, duration, permanent)
		if not item then return end
		if item:GetAttribute("Transformed") or item:IsA("ParticleEmitter") then
			self:SetTimescale(item, scale, duration, permanent)
			return
		end
		for _, child in item:GetChildren() do
			self:AbsoluteSetTimescale(child, scale, duration, permanent)
		end
	end

	function Particle:AbsoluteClearTimescale(item)
		if not item then return end
		if item:GetAttribute("Transformed") or item:IsA("ParticleEmitter") then
			self:ClearTimescale(item)
			return
		end
		for _, child in item:GetChildren() do
			self:AbsoluteClearTimescale(child)
		end
	end

end
