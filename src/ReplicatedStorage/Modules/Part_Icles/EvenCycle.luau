--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EvenCycle  -  rolling-cycle math for rate-mode EvenDistribution sampling.
	Per-property cycle length sampled from a NumberRange attribute at every cycle
	wrap. Sign of N drives direction: positive = forward (idx walks 1..|N|), negative
	= reverse (|N|..1). 0 or default zero-range falls back to current cfg.Rate (forward).
]]

local EvenCycle = {}
local EngineAttr = require(script.Parent.EngineAttr)

function EvenCycle.resolve(config, attrName, fallbackRate)
	local r = config and config:GetAttribute(attrName)
	if typeof(r) ~= "NumberRange" or (r.Min == 0 and r.Max == 0) then
		return math.max(1, math.floor(fallbackRate or 12))
	end
	local n = r.Min + (r.Max - r.Min) * math.random()
	n = math.floor(n + (n >= 0 and 0.5 or -0.5))
	if n == 0 then return math.max(1, math.floor(fallbackRate or 12)) end
	return n
end

function EvenCycle.step(idx, signedN, config, attrName, fallbackRate)
	local absN = math.abs(signedN)
	local function reroll()
		signedN = EvenCycle.resolve(config, attrName, fallbackRate)
		absN = math.abs(signedN)
		if signedN > 0 then idx = 1 else idx = absN end
	end
	if absN == 0 or idx == 0 then
		reroll()
	elseif signedN > 0 then
		idx = idx + 1
		if idx > absN then reroll() end
	else
		idx = idx - 1
		if idx < 1 then reroll() end
	end
	return idx, signedN, absN
end

function EvenCycle.evenFlags(config)
	if not config then return false, false end
	local hasPos = (config:GetAttribute("PosXEven") or config:GetAttribute("PosYEven") or config:GetAttribute("PosZEven")) == true
	local hasRot = (config:GetAttribute("RotXEven") or config:GetAttribute("RotYEven") or config:GetAttribute("RotZEven")) == true
	return hasPos, hasRot
end

function EvenCycle.advance(store, key, config, currentRate, hasPosEven, hasRotEven)
	local slot = store[key]
	if not slot then
		slot = { 0, 0, 0, 0 }
		store[key] = slot
	end
	local posIdx, posAbs, rotIdx, rotAbs = 0, 0, 0, 0
	if hasPosEven and EvenCycle.isSet(config, "PositionEvenCycle") then
		slot[1], slot[2], posAbs = EvenCycle.step(slot[1], slot[2], config, "PositionEvenCycle", currentRate)
		posIdx = slot[1]
	end
	if hasRotEven and EvenCycle.isSet(config, "RotationEvenCycle") then
		slot[3], slot[4], rotAbs = EvenCycle.step(slot[3], slot[4], config, "RotationEvenCycle", currentRate)
		rotIdx = slot[3]
	end
	return posIdx, posAbs, rotIdx, rotAbs
end

function EvenCycle.isSet(config, attrName)
	local r = config and config:GetAttribute(attrName)
	return typeof(r) == "NumberRange" and not (r.Min == 0 and r.Max == 0)
end

function EvenCycle.clear(store, key)
	if store and key ~= nil then
		store[key] = nil
	end
end

function EvenCycle.ensureIds(item)
	if item:GetAttribute("_EvenCycleId") then return end
	local HttpService = game:GetService("HttpService")
	EngineAttr.write(item, "_EvenCycleId", HttpService:GenerateGUID(false))
	local rt = item:FindFirstChild("RenderTemplate")
	if not rt then return end
	for _, desc in ipairs(rt:GetDescendants()) do
		if desc:GetAttribute("Transformed") and not desc:GetAttribute("_EvenCycleId") then
			EngineAttr.write(desc, "_EvenCycleId", HttpService:GenerateGUID(false))
		end
	end
end

return EvenCycle
