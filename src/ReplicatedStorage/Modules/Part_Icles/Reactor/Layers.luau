--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Layers: plain blocks of a Reactor that lie on each other crack as ONE ground (a grass slab on
	the earth under it). Every piece is all that lies nearest one point of the crack: a fragment of
	each layer the point's cell passes through, moved as one piece.

	The engine cuts a part by the cells of all the points given, outside points included, so each
	layer is cut around the same points and the fragments of one point (told by Index) form one
	piece. A patch's template is first cut into layer slabs (a plane a border); a fragment keeps the
	CFrame of what it was cut from, so every slab has the patch's own frame.

	A stacked ground is { part, frame, size, axis, layers }: frame and size are the box around all
	layers in the first block's turn; axis is the box axis the layers lie along; layers, in order
	along it, are { part, low, high, aligned, slice }: low and high from the box's middle, aligned
	when the part is turned as the box is (a Texture is carried from such a part alone), slice the
	layer's share as a ground of its own for Reactor/GroundDisplay ({ part, frame, size, plain }).
	Stacked means one footprint, face on face, turned alike but for quarter turns. Blocks that only
	overlap in part crack each on its own.

	A skin is a thin non-block part (mesh, union: grass over a baseplate) lying flush on an end of a
	block or stack. Its layer has `skin = true`; the ground keeps the blocks' footprint, so what
	overhangs is never opened. A skin's share of a patch is what the engine finds of it inside that
	share (Reactor/LayerCuts); intact skin is drawn by Reactor/SkinDisplay.

	Layers.grounds(parts, others) -> grounds, skins
	  The Reactor's plain blocks as grounds: a block in no stack and under no skin is
	  { part, frame, size }. others: parts that may be skins, or nil; skins: those that are, as a set.
	Layers.inPatch(ground, centre, size) -> shares
	  The layers' shares of a patch box (centre, size in the ground's space):
	  { { index, offset, size, skin } }, offset from the patch middle, skin the part when a skin.
	Layers.clip(ground, layer, rectangles, face) -> rectangles
	  Rectangles of the ground's face `face` as rectangles of that layer's slice.
	The cut itself is Reactor/LayerCuts. Maths only: reads each part's CFrame and Size.
]]

local Sites = require(script.Parent.Sites)

local FLUSH = 0.05
local SQUARE = 0.9998
local THIN = 0.01
local MOST_BLOCKS = 400
local SKIN_THIN = 0.2
local SKIN_COVER = 0.25
local AXES = { "X", "Y", "Z" }

local Layers = {}

local function along(axis, value)
	if axis == "X" then
		return Vector3.new(value, 0, 0)
	elseif axis == "Y" then
		return Vector3.new(0, value, 0)
	end
	return Vector3.new(0, 0, value)
end

local function withAxis(vector, axis, value)
	if axis == "X" then
		return Vector3.new(value, vector.Y, vector.Z)
	elseif axis == "Y" then
		return Vector3.new(vector.X, value, vector.Z)
	end
	return Vector3.new(vector.X, vector.Y, value)
end

local function sizeAlong(relative, size)
	local turned = { relative.XVector, relative.YVector, relative.ZVector }
	local lengths = {}
	for position, vector in ipairs(turned) do
		local found = nil
		for _, axis in ipairs(AXES) do
			if math.abs(vector[axis]) >= SQUARE then
				found = axis
			end
		end
		if not found or lengths[found] then
			return nil
		end
		lengths[found] = size[AXES[position]]
	end
	return Vector3.new(lengths.X, lengths.Y, lengths.Z)
end

local function inLine(root, parts, taken)
	local byAxis = {}
	local frame = root.CFrame
	local own = root.Size
	for _, other in ipairs(parts) do
		if other ~= root and not taken[other] then
			local relative = frame:ToObjectSpace(other.CFrame)
			local offset = relative.Position
			local axis = nil
			local apart = 0
			for _, name in ipairs(AXES) do
				if math.abs(offset[name]) > FLUSH then
					axis = name
					apart += 1
				end
			end
			local size = apart == 1 and sizeAlong(relative, other.Size)
			if size then
				local same = true
				for _, name in ipairs(AXES) do
					if name ~= axis and math.abs(own[name] - size[name]) > FLUSH then
						same = false
					end
				end
				if same then
					local list = byAxis[axis]
					if not list then
						list = {}
						byAxis[axis] = list
					end
					table.insert(list, {
						part = other,
						low = offset[axis] - size[axis] / 2,
						high = offset[axis] + size[axis] / 2,
						aligned = relative.XVector.X >= SQUARE and relative.YVector.Y >= SQUARE and relative.ZVector.Z >= SQUARE,
					})
				end
			end
		end
	end
	return byAxis
end

local function stackOf(root, axis, candidates)
	local half = root.Size[axis] / 2
	local members = { { part = root, low = -half, high = half, aligned = true } }
	local low, high = -half, half
	local grew = true
	while grew do
		grew = false
		for position = #candidates, 1, -1 do
			local candidate = candidates[position]
			if math.abs(candidate.low - high) <= FLUSH then
				high = candidate.high
				table.insert(members, candidate)
				table.remove(candidates, position)
				grew = true
			elseif math.abs(candidate.high - low) <= FLUSH then
				low = candidate.low
				table.insert(members, candidate)
				table.remove(candidates, position)
				grew = true
			end
		end
	end
	if #members < 2 then
		return nil
	end
	table.sort(members, function(first, second)
		return first.low < second.low
	end)
	return members, low, high
end

local function skinOn(root, axis, low, high, others, taken)
	local frame = root.CFrame
	local own = root.Size
	for _, other in ipairs(others) do
		if not taken[other] then
			local relative = frame:ToObjectSpace(other.CFrame)
			local size = sizeAlong(relative, other.Size)
			if size then
				local offset = relative.Position
				local from = offset[axis] - size[axis] / 2
				local to = offset[axis] + size[axis] / 2
				if math.abs(from - high) <= FLUSH or math.abs(to - low) <= FLUSH then
					local cover = 1
					local narrow = math.huge
					for _, name in ipairs(AXES) do
						if name ~= axis then
							local shared = math.min(offset[name] + size[name] / 2, own[name] / 2) - math.max(offset[name] - size[name] / 2, -own[name] / 2)
							cover *= math.max(shared, 0) / own[name]
							narrow = math.min(narrow, size[name])
						end
					end
					if cover >= SKIN_COVER and size[axis] <= narrow * SKIN_THIN then
						return { part = other, low = from, high = to, aligned = false, skin = true }
					end
				end
			end
		end
	end
	return nil
end

local function stacked(root, axis, members, low, high)
	local middle = (low + high) / 2
	local frame = root.CFrame * CFrame.new(along(axis, middle))
	local size = withAxis(root.Size, axis, high - low)
	local layers = table.create(#members)
	for position, member in ipairs(members) do
		local from = member.low - middle
		local to = member.high - middle
		layers[position] = {
			part = member.part,
			low = from,
			high = to,
			aligned = member.aligned,
			skin = member.skin,
			slice = {
				part = member.part,
				frame = frame * CFrame.new(along(axis, (from + to) / 2)),
				size = withAxis(size, axis, to - from),
				plain = not member.aligned,
			},
		}
	end
	return { part = root, frame = frame, size = size, axis = axis, layers = layers }
end

local function withSkin(root, axis, members, low, high, others, skins)
	local skin = skinOn(root, axis, low, high, others, skins)
	if not skin then
		return false, low, high
	end
	skins[skin.part] = true
	table.insert(members, skin)
	table.sort(members, function(first, second)
		return first.low < second.low
	end)
	return true, math.min(low, skin.low), math.max(high, skin.high)
end

function Layers.grounds(parts, others)
	local grounds = table.create(#parts)
	local taken = {}
	local skins = {}
	local looks = #parts > 1 and #parts <= MOST_BLOCKS
	local skinned = others ~= nil and #others > 0 and #parts <= MOST_BLOCKS
	for _, root in ipairs(parts) do
		if not taken[root] then
			taken[root] = true
			local ground = nil
			if looks then
				local byAxis = inLine(root, parts, taken)
				for _, axis in ipairs(AXES) do
					local candidates = byAxis[axis]
					if candidates and not ground then
						local members, low, high = stackOf(root, axis, candidates)
						if members then
							for _, member in ipairs(members) do
								taken[member.part] = true
							end
							if skinned then
								local _
								_, low, high = withSkin(root, axis, members, low, high, others, skins)
							end
							ground = stacked(root, axis, members, low, high)
						end
					end
				end
			end
			if not ground and skinned then
				for _, axis in ipairs(AXES) do
					if not ground then
						local half = root.Size[axis] / 2
						local members = { { part = root, low = -half, high = half, aligned = true } }
						local found, low, high = withSkin(root, axis, members, -half, half, others, skins)
						if found then
							ground = stacked(root, axis, members, low, high)
						end
					end
				end
			end
			table.insert(grounds, ground or { part = root, frame = root.CFrame, size = root.Size })
		end
	end
	return grounds, skins
end

function Layers.inPatch(ground, centre, size)
	local axis = ground.axis
	local low = centre[axis] - size[axis] / 2
	local high = centre[axis] + size[axis] / 2
	local shares = {}
	for index, layer in ipairs(ground.layers) do
		local from = math.max(low, layer.low)
		local to = math.min(high, layer.high)
		if to - from > THIN then
			table.insert(shares, {
				index = index,
				offset = along(axis, (from + to) / 2 - centre[axis]),
				size = withAxis(size, axis, to - from),
				skin = layer.skin and layer.part or nil,
			})
		end
	end
	return shares
end

function Layers.clip(ground, layer, rectangles, face)
	if face.axis == ground.axis then
		return rectangles
	end
	local uAxis = Sites.faceAxes(face.axis)
	local middle = (layer.low + layer.high) / 2
	local clipped = {}
	for _, rectangle in ipairs(rectangles) do
		local minU, minV, maxU, maxV = rectangle.minU, rectangle.minV, rectangle.maxU, rectangle.maxV
		if uAxis == ground.axis then
			minU = math.max(minU, layer.low) - middle
			maxU = math.min(maxU, layer.high) - middle
		else
			minV = math.max(minV, layer.low) - middle
			maxV = math.min(maxV, layer.high) - middle
		end
		if maxU - minU > THIN and maxV - minV > THIN then
			table.insert(clipped, { minU = minU, minV = minV, maxU = maxU, maxV = maxV })
		end
	end
	return clipped
end

return Layers
