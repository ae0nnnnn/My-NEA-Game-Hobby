--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	DragModel: which drag an item's stored Drag number means, and the rate the motion code uses.
	Motion scales a particle's speed by e ^ (-rate * t). Two models give the rate:
	  Roblox (config attribute DragModel = "Roblox")  rate = ln(2) * Drag. Speed halves every 1 / Drag
	          seconds, as a native ParticleEmitter's does. Every item Transform makes.
	  first  (no DragModel attribute)                 rate = Drag. An older item keeps its motion until
	          Fix converts its number and marks it (Modules/Migrate/Drag).
	Drag slows the Speed graph only; Acceleration is not dragged (a native emitter drags that too, Part/NativeMotion).
	  DragModel.rate(config, key) -> number    key: "Drag", or "ImgDrag" for image particles
	  DragModel.isRoblox(config) -> boolean
	  DragModel.mark(config)                   puts a config on the Roblox model
	  DragModel.toRoblox(drag) -> number       the Roblox Drag that moves as this first-model Drag did
	The rate is proportional to the stored Drag in both models; Retime relies on that (typeDef.retime
	multiplyNumbers, Modules/QOL). Resize leaves Drag alone. No requires. Lightning and Rope keep their
	own Drag (damping), not read here.
	Consumers: GetData (rate), Transform (mark), Modules/Migrate/Drag (isRoblox, toRoblox, mark).
]]

local DragModel = {}

DragModel.ATTRIBUTE = "DragModel"
DragModel.ROBLOX = "Roblox"

local LN2 = math.log(2)
local CONVERTED_DECIMALS = 4

function DragModel.isRoblox(config)
	return config:GetAttribute(DragModel.ATTRIBUTE) == DragModel.ROBLOX
end

function DragModel.rate(config, key)
	local drag = config:GetAttribute(key)
	if type(drag) ~= "number" then
		return 0
	end
	if DragModel.isRoblox(config) then
		return drag * LN2
	end
	return drag
end

function DragModel.mark(config)
	config:SetAttribute(DragModel.ATTRIBUTE, DragModel.ROBLOX)
end

function DragModel.toRoblox(drag)
	local scale = 10 ^ CONVERTED_DECIMALS
	return math.floor(drag / LN2 * scale + 0.5) / scale
end

return DragModel
