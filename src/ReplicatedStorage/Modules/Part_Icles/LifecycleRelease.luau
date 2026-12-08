--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	LifecycleRelease Mixin  -  end-of-life helpers shared by Engine reclaim paths and finishAnimate:
	_fireOnDeath / _fireOnDestruction (event dispatch) and _releaseOrDestroy (pool release vs Destroy).
]]

local TypeRegistry = require(script.Parent.TypeRegistry)
local Events = require(script.Parent.Events)
local Pool = require(script.Parent.Pool)
local VisualHost = require(script.Parent.VisualHost)
local NestedScale = require(script.Parent.NestedScale)

return function(Particle)

	function Particle:_isLiveRTAnimate(pData)
		if not pData.IsAnimate then return false end
		local t = pData.Type
		return t == "Part" or t == "Attachment" or t == "Beam" or t == "Model" or t == "Highlight" or t == "TrailEmitter"
	end

	function Particle:_reclaimPData(pData)
		if pData._nestedAlive then pData._nestedAlive[1] = false end
		pData._reclaimed = true
		if pData._onReclaim then pData._onReclaim(pData) end
	end

	function Particle:_fireOnDeath(pData)
		if pData.Events and pData.Events.OnDeath
			and (not pData._killedManually or pData._fireOnDeathOverride) then
			Events.fire(self, pData, "OnDeath", pData.EventChainCtx, nil)
		end
	end

	function Particle:_fireOnDestruction(pData, visualPart)
		if not (pData.Events and pData.Events.OnDestruction) then return end
		local hasOrigin = (visualPart and visualPart.Parent) or (not visualPart and Events.getWorldCF(pData) ~= nil)
		if hasOrigin then
			Events.fire(self, pData, "OnDestruction", pData.EventChainCtx, nil)
		end
	end

	function Particle:_releaseOrDestroy(pData, visualPart)
		self:_releaseVisual(pData, visualPart)
		if pData._carrier then
			VisualHost.releaseCarrier(pData._carrier)
			pData._carrier = nil
		end
	end

	function Particle:_releaseVisual(pData, visualPart)
		if pData._extraLights then
			for _, extraLight in ipairs(pData._extraLights) do
				pcall(function() extraLight:Destroy() end)
			end
			pData._extraLights = nil
		end
		if pData._impactDisk then
			pcall(function() pData._impactDisk:Destroy() end)
			pData._impactDisk = nil
		end
		if self:_isLiveRTAnimate(pData) then
			if pData.AnimateItem then self:_cancelAnimation(pData.AnimateItem) end
			return
		end
		if not visualPart then return end
		if not visualPart.Parent then return end
		if pData.IsAnimate or pData._noPool or not pData._sourceRT or not pData._poolKind then
			Pool.dropCloneMap(visualPart)
			pcall(function() visualPart:Destroy() end)
			return
		end
		if pData._scaledContent then NestedScale.restore(pData._scaledContent) end
		local rate
		local source = pData._sourceItem
		if source and source.Parent then
			local cfg = TypeRegistry.getConfig(source)
			if cfg then rate = cfg:GetAttribute("Rate") end
		end
		Pool.release(visualPart, pData._sourceRT, pData._poolKind, rate)
	end

end
