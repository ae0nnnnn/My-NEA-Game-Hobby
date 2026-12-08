--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Timescale Mixin  -  runtime timescale override for live particles + raw ParticleEmitters.

	Public API (after :Activate):
	  :SetTimescale(item, scale, duration, permanent)
	     scale      -  0 = time stop, <0 = reverse, >0 = speed multiplier.
	     duration   -  seconds before revert to original (ignored when permanent).
	     permanent  -  true: never expires; false: timed via duration;
	                false + duration=0 collapses to :ClearTimescale.
	  :ClearTimescale(item)
	  :AbsoluteSetTimescale / :AbsoluteClearTimescale (recursive; Absolute.luau).

	Dispatch:
	  - Transformed (Part-Icles) items: write `_tsOverride` + `_tsOverrideUntil` attrs;
	    SetTimescale walks `Particle.ActiveEmits` to flip existing pData; emit mixins call
	    `Particle._seedTsOverride(pData, src)` so new emits during the window inherit; Update
	    mixins gate on `currentTime < pData._tsOverrideUntil` and fall back to `Graphs.Timescale`.
	  - Raw `ParticleEmitter` instances: write `.TimeScale` directly. The original value is
	    stashed in `_origTimeScale` so concurrent calls don't lose it. `_tsGen` invalidates
	    stale `task.delay` restore closures so newer calls win.
]]

return function(Particle)

	function Particle._seedTsOverride(pData, src)
		if not src then return end
		pData._tsOverride = src:GetAttribute("_tsOverride")
		pData._tsOverrideUntil = src:GetAttribute("_tsOverrideUntil")
	end

	local function _setNativePE(pe, scale, duration, permanent)
		if pe:GetAttribute("_origTimeScale") == nil then
			pcall(function() pe:SetAttribute("_origTimeScale", pe.TimeScale) end)
		end
		pcall(function() pe.TimeScale = scale end)
		local gen = (pe:GetAttribute("_tsGen") or 0) + 1
		pcall(function() pe:SetAttribute("_tsGen", gen) end)
		if permanent == true then return end
		task.delay(duration, function()
			if not pe.Parent then return end
			if pe:GetAttribute("_tsGen") ~= gen then return end
			local orig = pe:GetAttribute("_origTimeScale")
			if orig ~= nil then
				pcall(function() pe.TimeScale = orig end)
				pcall(function() pe:SetAttribute("_origTimeScale", nil) end)
			end
			pcall(function() pe:SetAttribute("_tsGen", nil) end)
		end)
	end

	local function _clearNativePE(pe)
		local orig = pe:GetAttribute("_origTimeScale")
		if orig ~= nil then
			pcall(function() pe.TimeScale = orig end)
			pcall(function() pe:SetAttribute("_origTimeScale", nil) end)
		end
		local gen = (pe:GetAttribute("_tsGen") or 0) + 1
		pcall(function() pe:SetAttribute("_tsGen", gen) end)
		pcall(function() pe:SetAttribute("_tsGen", nil) end)
	end

	function Particle:SetTimescale(item, scale, duration, permanent)
		if not item then return end
		if typeof(scale) ~= "number" then return end
		local effectiveDuration
		if permanent == true then
			effectiveDuration = nil
		elseif typeof(duration) == "number" and duration > 0 then
			effectiveDuration = duration
		else
			self:ClearTimescale(item)
			return
		end
		if item:IsA("ParticleEmitter") then
			_setNativePE(item, scale, effectiveDuration, permanent)
			return
		end
		local until_ = (permanent == true) and math.huge or (os.clock() + effectiveDuration)
		pcall(function()
			item:SetAttribute("_tsOverride", scale)
			item:SetAttribute("_tsOverrideUntil", until_)
		end)
		local active = self.ActiveEmits
		for i = 1, #active do
			local pData = active[i]
			if pData and pData._sourceItem == item then
				pData._tsOverride = scale
				pData._tsOverrideUntil = until_
			end
		end
	end

	function Particle:ClearTimescale(item)
		if not item then return end
		if item:IsA("ParticleEmitter") then
			_clearNativePE(item)
			return
		end
		pcall(function()
			item:SetAttribute("_tsOverride", nil)
			item:SetAttribute("_tsOverrideUntil", nil)
		end)
		local active = self.ActiveEmits
		for i = 1, #active do
			local pData = active[i]
			if pData and pData._sourceItem == item then
				pData._tsOverride = nil
				pData._tsOverrideUntil = nil
			end
		end
	end


end
