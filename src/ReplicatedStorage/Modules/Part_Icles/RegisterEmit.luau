--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	RegisterEmit Mixin  -  Particle:_registerEmit, the universal pData insertion chokepoint.
	Every EmitX type funnels fresh pData through here: cap check, chain-id stamp, ActiveEmits
	insert, OnHit raycast seed, OnEmit fire. Also stamps the per-play "ghost" token
	(emitCtx._playToken) onto pData so AbsoluteEmitAt's PlayHandle can scope Disable /
	SetTimescale / GetParticles to one play, and inherits that play's live timescale window
	onto new emits without writing _tsOverride attributes to the shared source.

	Must be applied (require(script.RegisterEmit)(Particle)) before any emit runs.
]]

local Events = require(script.Parent.Events)
local Pool = require(script.Parent.Pool)
local LinkCF = require(script.Parent.LinkCF)
local NestedEmit = require(script.Parent.NestedEmit)

return function(Particle)

	function Particle:_registerEmit(pData, emitCtx)
		local cap = self.MAX_ACTIVE_PARTICLES or 1000
		if #self.ActiveEmits + (self._lingerVisualCount or 0) >= cap then
			local liveRTAnimate = self:_isLiveRTAnimate(pData)
			if pData.IsAnimate and pData._sourceItem then self.ActiveAnimates[pData._sourceItem] = nil end
			self:_reclaimPData(pData)
			if not liveRTAnimate and pData.VisualPart and pData.VisualPart.Parent then
				self:_releaseOrDestroy(pData, pData.VisualPart)
			end
			return
		end
		pData.EventChainCtx = (emitCtx and emitCtx.ChainCtx) or pData.EventChainCtx or Events.newChainCtx()

		local token = emitCtx and emitCtx._playToken
		if token then
			pData._playToken = token
			if token.TsOverride ~= nil and token.TsUntil and os.clock() < token.TsUntil then
				pData._tsOverride = token.TsOverride
				pData._tsOverrideUntil = token.TsUntil
			end
		end

		if emitCtx then
			pData._playOverrides = emitCtx.Overrides
			pData._playLink = emitCtx._playLink
		end

		if pData.Link then pData._linkGen = Pool.linkGen(pData.Link) end
		if emitCtx and emitCtx._parentAlive ~= nil then pData._nestedDriven = true end
		if pData._parentAlive == nil and not pData.IsAnimate then
			pData._parentAlive = NestedEmit.emitIntoAlive(pData._sourceItem, emitCtx)
		end
		LinkCF.captureEmitFrame(pData)
		table.insert(self.ActiveEmits, pData)
		if pData.Events and pData.Events.OnHit then
			pData.LastHitCheckPos = Events.getWorldPosition(pData)
			pData.HitParams = Events.makeHitParams(pData)
			pData._hitFired = false
		end
		if pData.Events and pData.Events.OnEmit then
			local payload = Events.makePayload(self, pData, "OnEmit", emitCtx)
			Events.fire(self, pData, "OnEmit", pData.EventChainCtx, payload)
		end
	end

end
