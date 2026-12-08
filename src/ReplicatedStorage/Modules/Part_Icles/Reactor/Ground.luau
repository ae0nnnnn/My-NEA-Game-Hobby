--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Ground  -  one face of a block-shaped part as rectangles: what of it open cracks hold
	(Reactor/Wounds) and what is left intact. Numbers only, no instances.

	A place is (u, v) on the face, in studs from its middle. A rectangle is
	{ minU, minV, maxU, maxV }.

	Ground.new(halfU, halfV, snap) -> ground
	    snap: the least width of anything this makes. An edge nearer than that to an edge
	    already there is laid onto it, so no strip thinner than `snap` is ever left.
	ground:claim(owner, centreU, centreV, half) -> { rectangle }
	    The square of half-side `half` around the centre, cut to the face, less what is held
	    already. The rectangles returned are no longer intact ground: they are `owner`'s until
	    released. Empty when the square holds nothing intact.
	ground:claimArea(owner, minU, minV, maxU, maxV) -> { rectangle }
	    The same for any rectangle of the face: a split along a line needs a strip, not a square.
	ground:release(owner)
	ground:held(owner) -> { rectangle }: what `owner` holds, or nil
	ground:touching(minU, minV, maxU, maxV) -> { owner }: whose rectangles overlap that area,
	    in the order they claimed
	ground:remainder(unshown) -> { rectangle }: the intact ground, as few large rectangles
	    unshown: nil, or a set of owners (owner -> true) whose rectangles still count as
	    intact: a crack that holds its ground while its pieces are being cut.
	ground:isWhole() -> boolean: nothing is held
]]

local Ground = {}
Ground.__index = Ground

function Ground.new(halfU, halfV, snap)
	local self = setmetatable({}, Ground)
	self.halfU = halfU
	self.halfV = halfV
	self.snap = snap
	self.rectangles = {}
	self.owners = {}
	return self
end

local function edgesOf(self, minKey, maxKey, half)
	local edges = { -half, half }
	for _, owner in ipairs(self.owners) do
		for _, rectangle in ipairs(self.rectangles[owner]) do
			table.insert(edges, rectangle[minKey])
			table.insert(edges, rectangle[maxKey])
		end
	end
	return edges
end

local function snapped(value, edges, snap)
	local best = value
	local least = snap
	for _, edge in ipairs(edges) do
		local distance = math.abs(edge - value)
		if distance < least then
			least = distance
			best = edge
		end
	end
	return best
end

local function cuts(edges, low, high)
	local within = { low, high }
	for _, edge in ipairs(edges) do
		if edge > low and edge < high then
			table.insert(within, edge)
		end
	end
	table.sort(within)
	local distinct = {}
	local placeOf = {}
	for _, edge in ipairs(within) do
		if distinct[#distinct] ~= edge then
			table.insert(distinct, edge)
			placeOf[edge] = #distinct
		end
	end
	return distinct, placeOf
end

local function freeIn(self, minU, minV, maxU, maxV, unshown)
	local us, columnOf = cuts(edgesOf(self, "minU", "maxU", self.halfU), minU, maxU)
	local vs, rowOf = cuts(edgesOf(self, "minV", "maxV", self.halfV), minV, maxV)
	local columns = #us - 1
	local rows = #vs - 1

	local taken = {}
	for _, owner in ipairs(self.owners) do
		local counted = self.rectangles[owner]
		if unshown and unshown[owner] then
			counted = {}
		end
		for _, rectangle in ipairs(counted) do
			local overlaps = rectangle.minU < maxU and rectangle.maxU > minU and rectangle.minV < maxV and rectangle.maxV > minV
			if overlaps then
				local firstColumn = columnOf[math.max(rectangle.minU, minU)]
				local lastColumn = columnOf[math.min(rectangle.maxU, maxU)] - 1
				local firstRow = rowOf[math.max(rectangle.minV, minV)]
				local lastRow = rowOf[math.min(rectangle.maxV, maxV)] - 1
				for row = firstRow, lastRow do
					for column = firstColumn, lastColumn do
						taken[(row - 1) * columns + column] = true
					end
				end
			end
		end
	end

	local rectangles = {}
	for row = 1, rows do
		for column = 1, columns do
			if not taken[(row - 1) * columns + column] then
				local lastColumn = column
				while lastColumn < columns and not taken[(row - 1) * columns + lastColumn + 1] do
					lastColumn += 1
				end
				local lastRow = row
				local grows = true
				while grows and lastRow < rows do
					for across = column, lastColumn do
						if taken[lastRow * columns + across] then
							grows = false
							break
						end
					end
					if grows then
						lastRow += 1
					end
				end
				for filled = row, lastRow do
					for across = column, lastColumn do
						taken[(filled - 1) * columns + across] = true
					end
				end
				table.insert(rectangles, { minU = us[column], minV = vs[row], maxU = us[lastColumn + 1], maxV = vs[lastRow + 1] })
			end
		end
	end
	return rectangles
end

function Ground:claim(owner, centreU, centreV, half)
	return self:claimArea(owner, centreU - half, centreV - half, centreU + half, centreV + half)
end

function Ground:claimArea(owner, lowU, lowV, highU, highV)
	local snap = self.snap
	local uEdges = edgesOf(self, "minU", "maxU", self.halfU)
	local vEdges = edgesOf(self, "minV", "maxV", self.halfV)
	local minU = snapped(math.max(lowU, -self.halfU), uEdges, snap)
	local maxU = snapped(math.min(highU, self.halfU), uEdges, snap)
	local minV = snapped(math.max(lowV, -self.halfV), vEdges, snap)
	local maxV = snapped(math.min(highV, self.halfV), vEdges, snap)
	if maxU - minU < snap or maxV - minV < snap then
		return {}
	end
	local rectangles = freeIn(self, minU, minV, maxU, maxV)
	if #rectangles == 0 then
		return rectangles
	end
	local own = self.rectangles[owner]
	if not own then
		self.rectangles[owner] = rectangles
		table.insert(self.owners, owner)
		return rectangles
	end
	for _, rectangle in ipairs(rectangles) do
		table.insert(own, rectangle)
	end
	return rectangles
end

function Ground:release(owner)
	if not self.rectangles[owner] then
		return
	end
	self.rectangles[owner] = nil
	table.remove(self.owners, table.find(self.owners, owner))
end

function Ground:held(owner)
	return self.rectangles[owner]
end

function Ground:touching(minU, minV, maxU, maxV)
	local found = {}
	for _, owner in ipairs(self.owners) do
		for _, rectangle in ipairs(self.rectangles[owner]) do
			if rectangle.minU < maxU and rectangle.maxU > minU and rectangle.minV < maxV and rectangle.maxV > minV then
				table.insert(found, owner)
				break
			end
		end
	end
	return found
end

function Ground:remainder(unshown)
	return freeIn(self, -self.halfU, -self.halfV, self.halfU, self.halfV, unshown)
end

function Ground:isWhole()
	return #self.owners == 0
end

return Ground
