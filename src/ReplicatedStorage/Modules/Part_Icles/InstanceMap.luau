--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	InstanceMap: a table keyed by Instances whose entries go when their instance is destroyed.
	A weak-keyed table is no such thing in Roblox: it drops an Instance once no variable holds its
	handle though the instance lives on, and never drops one whose value refers to it (Luau's weak keys
	are not ephemerons). Here a key is held, so a lookup finds the same handle, and the instance's
	Destroying (its own Destroy or an ancestor's) clears the entry.
	  local map = InstanceMap.new()
	  map:get(inst) -> the value or nil
	  map:set(inst, value)       nil clears the entry
	  map:clear()
	An instance dropped without Destroy keeps its entry until cleared: whoever drops one that way clears
	it. Never in the engine step's inner loop: the first set of a key makes a connection.
]]

local InstanceMap = {}
InstanceMap.__index = InstanceMap

function InstanceMap.new()
	return setmetatable({ values = {}, watches = {} }, InstanceMap)
end

function InstanceMap:get(inst)
	return self.values[inst]
end

function InstanceMap:set(inst, value)
	if value == nil then
		local watch = self.watches[inst]
		if watch then
			watch:Disconnect()
		end
		self.values[inst] = nil
		self.watches[inst] = nil
		return
	end
	self.values[inst] = value
	if not self.watches[inst] then
		self.watches[inst] = inst.Destroying:Connect(function()
			self:set(inst, nil)
		end)
	end
end

function InstanceMap:clear()
	for _, watch in pairs(self.watches) do
		watch:Disconnect()
	end
	table.clear(self.values)
	table.clear(self.watches)
end

return InstanceMap
