--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Looks  -  what a Matte's planes wear. A plane shows a frame of the picture, or of the mask,
	by the SurfaceAppearance parented to it, and a layer has ONE plane a sheet whose appearance
	is changed with the frame (Matte/Layer). The appearances are copies of the ones the plugin
	stored on the item (Matte/Field), since a game script cannot write a ColorMap, and a copy can
	be on one plane at a time. A copy taken off a plane waits here, with no parent, for the next
	plane of the item that shows that frame.

	Looks.take(item, stored) -> appearance   a copy of `stored`, with no parent
	Looks.give(item, stored, appearance)     takes it off its plane and keeps it
	Looks.drop(item)     the item's picture or mask was stored anew: its copies are of the old one
	Looks.sweep()        destroys the copies of items that took and gave none for KEEP seconds.
	                     Called every frame; does nothing while none is kept
	Looks.flush()        destroys them all (the runtime stops)
	Looks.kept() -> count

	Cross-file: Particle:SyncMatteField (Matte/init) must call drop wherever it stores a
	picture, a mask or their frames, as it does for Matte/LayerPool.
]]

local KEEP = 20
local MOST_OF_ONE = 96

local Looks = {}

local pools = {}
local total = 0

function Looks.take(item, stored)
	local pool = pools[item]
	if pool then
		pool.at = os.clock()
		local list = pool.lists[stored]
		local kept = list and table.remove(list)
		if kept then
			total -= 1
			return kept
		end
	end
	local appearance = stored:Clone()
	appearance.Archivable = false
	return appearance
end

function Looks.give(item, stored, appearance)
	appearance.Parent = nil
	local pool = pools[item]
	if not pool then
		pool = { at = 0, lists = {} }
		pools[item] = pool
	end
	pool.at = os.clock()
	local list = pool.lists[stored]
	if not list then
		list = {}
		pool.lists[stored] = list
	end
	if #list >= MOST_OF_ONE then
		appearance:Destroy()
		return
	end
	table.insert(list, appearance)
	total += 1
end

local function empty(pool)
	for _, list in pairs(pool.lists) do
		for _, appearance in ipairs(list) do
			appearance:Destroy()
			total -= 1
		end
	end
end

function Looks.drop(item)
	local pool = pools[item]
	if pool then
		pools[item] = nil
		empty(pool)
	end
end

function Looks.sweep()
	if total == 0 then
		return
	end
	local now = os.clock()
	for item, pool in pairs(pools) do
		if now - pool.at > KEEP then
			pools[item] = nil
			empty(pool)
		end
	end
end

function Looks.flush()
	for item, pool in pairs(pools) do
		pools[item] = nil
		empty(pool)
	end
	total = 0
end

function Looks.kept()
	return total
end

return Looks
