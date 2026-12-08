--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Events.Hit: mixin over Events. afterUpdate is the per-frame OnHit segment raycast (fires OnHit and
	delegates to EventsCollision).
]]

local EventsCollision = require(script.Parent.Parent.EventsCollision)

return function(Events)

	local HIT_MIN_DIST = 0.05

	function Events.afterUpdate(particle, pData, isDead, currentTime)
		if not pData.Events or not pData.Events.OnHit then return end
		if pData._ownsOnHit then return end
		if pData._lastEffectiveDt and pData._lastEffectiveDt < 0 then
			pData.LastHitCheckPos = Events.getWorldPosition(pData)
			pData.LastHitCheckTime = currentTime
			return
		end
		local newPos = Events.getWorldPosition(pData)
		if not newPos then return end
		if not pData.LastHitCheckPos then
			pData.LastHitCheckPos = newPos
			pData.LastHitCheckTime = currentTime
			return
		end

		local interval = pData.Events.OnHit.HitCheckInterval or 0
		if interval > 0 and currentTime - (pData.LastHitCheckTime or 0) < interval then
			if (newPos - pData.LastHitCheckPos).Magnitude <= (pData._sleepRadius or 1) then return end
		end

		local prevPos = pData.LastHitCheckPos
		local prevTime = pData.LastHitCheckTime or currentTime
		local segmentDT = currentTime - prevTime
		if segmentDT <= 0 then segmentDT = 1/60 end
		local dir = newPos - prevPos
		if dir.Magnitude > HIT_MIN_DIST then
			local hit = workspace:Raycast(prevPos, dir, pData.HitParams)
			if hit then
				if not pData._hitFired then
					local payload = Events.makePayload(particle, pData, "OnHit", nil)
					payload.HitInstance = hit.Instance
					payload.Other = hit.Instance
					payload.HitPosition = hit.Position
					payload.HitNormal = hit.Normal
					Events.fire(particle, pData, "OnHit", pData.EventChainCtx, payload)

					if EventsCollision.handle(particle, pData, hit, dir, segmentDT) == "snap" then return end
				end
			else
				if not pData._collisionStopped then
					pData._hitFired = false
				end
			end
			pData.LastHitCheckPos = newPos
			pData.LastHitCheckTime = currentTime
		end
	end

end
