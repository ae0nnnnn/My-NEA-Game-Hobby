--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Support: which pieces of a Reactor hold each other up, so a piece left with nothing under or beside
	it can fall. Numbers only, no instances.

	Two pieces are neighbours when their boxes meet face to face: world-axis boxes around each piece at
	rest, no farther apart than a small margin along one axis and overlapping by a good part of the
	smaller box along the other two. Boxes meeting only at an edge or corner do not hold each other. The
	two sides of a blade's cut hold each other across its kerf (piece.slash, Reactor/Carve). A piece is
	anchored when the caller says so (Reactor/Entries: something that is not the Reactor lies right under
	it). A piece is supported when a chain of standing neighbours leads from it to a standing anchored piece.

	  Support.build(pieces, isAnchored) -> graph; graph.supported[index] is true for every piece
	    supported while everything stands. A piece that floats from the start is not, and never falls.
	  Support.unsupported(graph, isStanding) -> the pieces that were supported at rest, still stand,
	    and have lost their last chain to an anchor.
]]

local Support = {}

local TOUCH_MARGIN = 0.15
local FACE_SHARE = 0.25
local LEAST_CELL = 2

function Support.worldHalf(piece)
	local rest = piece.rest
	local half = piece.halfExt
	local right, up, back = rest.XVector, rest.YVector, rest.ZVector
	return Vector3.new(
		math.abs(right.X) * half.X + math.abs(up.X) * half.Y + math.abs(back.X) * half.Z,
		math.abs(right.Y) * half.X + math.abs(up.Y) * half.Y + math.abs(back.Y) * half.Z,
		math.abs(right.Z) * half.X + math.abs(up.Z) * half.Y + math.abs(back.Z) * half.Z
	)
end

local function contact(offset, firstHalf, secondHalf)
	local overlap = firstHalf + secondHalf - math.abs(offset)
	if overlap >= FACE_SHARE * 2 * math.min(firstHalf, secondHalf) then
		return 2
	elseif overlap >= -TOUCH_MARGIN then
		return 1
	end
	return 0
end

function Support.touching(firstCentre, firstHalf, secondCentre, secondHalf)
	local alongX = contact(firstCentre.X - secondCentre.X, firstHalf.X, secondHalf.X)
	local alongY = contact(firstCentre.Y - secondCentre.Y, firstHalf.Y, secondHalf.Y)
	local alongZ = contact(firstCentre.Z - secondCentre.Z, firstHalf.Z, secondHalf.Z)
	if alongX == 0 or alongY == 0 or alongZ == 0 then
		return false
	end
	return alongX + alongY + alongZ >= 5
end

local function reached(graph, isStanding)
	local seen = {}
	local queue = {}
	for index in pairs(graph.anchored) do
		if isStanding(index) then
			seen[index] = true
			table.insert(queue, index)
		end
	end
	local head = 1
	while head <= #queue do
		local index = queue[head]
		head += 1
		for _, neighbour in ipairs(graph.neighbours[index]) do
			if not seen[neighbour] and isStanding(neighbour) then
				seen[neighbour] = true
				table.insert(queue, neighbour)
			end
		end
	end
	return seen
end

function Support.build(pieces, isAnchored)
	local count = #pieces
	local centres = table.create(count)
	local halves = table.create(count)
	local cell = LEAST_CELL
	for index, piece in ipairs(pieces) do
		centres[index] = piece.rest.Position
		local half = Support.worldHalf(piece)
		local slash = piece.slash
		if slash then
			local normal = slash.normal
			half += Vector3.new(math.abs(normal.X), math.abs(normal.Y), math.abs(normal.Z)) * (slash.kerf / 2)
		end
		halves[index] = half
		cell = math.max(cell, half.X * 2, half.Y * 2, half.Z * 2)
	end

	local cells = {}
	local neighbours = table.create(count)
	local paired = {}
	for index = 1, count do
		neighbours[index] = {}
		local centre, half = centres[index], halves[index]
		for x = math.floor((centre.X - half.X - TOUCH_MARGIN) / cell), math.floor((centre.X + half.X + TOUCH_MARGIN) / cell) do
			for y = math.floor((centre.Y - half.Y - TOUCH_MARGIN) / cell), math.floor((centre.Y + half.Y + TOUCH_MARGIN) / cell) do
				for z = math.floor((centre.Z - half.Z - TOUCH_MARGIN) / cell), math.floor((centre.Z + half.Z + TOUCH_MARGIN) / cell) do
					local key = x .. "," .. y .. "," .. z
					local members = cells[key]
					if not members then
						members = {}
						cells[key] = members
					end
					for _, other in ipairs(members) do
						local pair = other * (count + 1) + index
						if not paired[pair] then
							paired[pair] = true
							if Support.touching(centre, half, centres[other], halves[other]) then
								table.insert(neighbours[index], other)
								table.insert(neighbours[other], index)
							end
						end
					end
					table.insert(members, index)
				end
			end
		end
	end

	local anchored = {}
	for index = 1, count do
		if isAnchored(index) then
			anchored[index] = true
		end
	end
	local graph = { neighbours = neighbours, anchored = anchored, supported = {} }
	graph.supported = reached(graph, function()
		return true
	end)
	return graph
end

function Support.unsupported(graph, isStanding)
	local held = reached(graph, isStanding)
	local fallen = {}
	for index in pairs(graph.supported) do
		if not held[index] and isStanding(index) then
			table.insert(fallen, index)
		end
	end
	table.sort(fallen)
	return fallen
end

return Support
