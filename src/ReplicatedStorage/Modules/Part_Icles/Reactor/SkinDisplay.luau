--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	SkinDisplay: what is left intact of a skin (Reactor/Layers: a thin mesh part or union lying on a
	ground) while that ground has open cracks: a copy of the skin with the wounds taken out, while the
	skin itself is hidden. A skin has any outline, so the rest cannot be drawn as boxes (Reactor/GroundDisplay).

	The copy is the engine's (Reactor/Shards.without, handed in), which YIELDS for a frame or more, and
	no frame may show ground that is intact but not drawn. So until the new copy is there the last one
	stays, and when a wound has closed the skin itself is shown again beside it: grass may lie over an
	open wound for those frames, never a hole over whole ground.

	The skin is LIVE user content, written only by Reactor/Display's hide and show. The copies are not
	saved (Archivable off, under the runtime's folder, marked _PartIcleEmit) and nothing collides with them.

	  SkinDisplay.new(folder, onServer, without) -> skins
	  skins.draw(ground, layer, rectangles, face)
	    ground: a stacked ground; layer: its skin's layer; rectangles: the intact rest of the ground's
	    face `face` (Reactor/Ground), or nil: the skin is whole again.
	  skins.clear()   every skin whole again
	  SkinDisplay.holes(size, rectangles, face) -> { { minU, minV, maxU, maxV }, ... }
	    What of the face of a box of that size the rectangles leave open. Maths only.
]]

local Display = require(script.Parent.Display)
local Index = require(script.Parent.Index)
local Sites = require(script.Parent.Sites)

local SAME = 0.01
local THROUGH = 4

local SkinDisplay = {}

local function edgesOf(low, high, rectangles, fromKey, toKey)
	local edges = { low, high }
	for _, rectangle in ipairs(rectangles) do
		table.insert(edges, math.clamp(rectangle[fromKey], low, high))
		table.insert(edges, math.clamp(rectangle[toKey], low, high))
	end
	table.sort(edges)
	local distinct = { edges[1] }
	for position = 2, #edges do
		if edges[position] - distinct[#distinct] > SAME then
			table.insert(distinct, edges[position])
		end
	end
	return distinct
end

function SkinDisplay.holes(size, rectangles, face)
	local uAxis, vAxis = Sites.faceAxes(face.axis)
	local us = edgesOf(-size[uAxis] / 2, size[uAxis] / 2, rectangles, "minU", "maxU")
	local vs = edgesOf(-size[vAxis] / 2, size[vAxis] / 2, rectangles, "minV", "maxV")
	local holes = {}
	for row = 1, #vs - 1 do
		local v = (vs[row] + vs[row + 1]) / 2
		local run = nil
		for column = 1, #us - 1 do
			local u = (us[column] + us[column + 1]) / 2
			local covered = false
			for _, rectangle in ipairs(rectangles) do
				if u > rectangle.minU and u < rectangle.maxU and v > rectangle.minV and v < rectangle.maxV then
					covered = true
					break
				end
			end
			if covered then
				run = nil
			elseif run then
				run.maxU = us[column + 1]
			else
				run = { minU = us[column], minV = vs[row], maxU = us[column + 1], maxV = vs[row + 1] }
				table.insert(holes, run)
			end
		end
	end
	return holes
end

local function stillOpen(before, now)
	for _, hole in ipairs(before) do
		local u = (hole.minU + hole.maxU) / 2
		local v = (hole.minV + hole.maxV) / 2
		local open = false
		for _, other in ipairs(now) do
			if u >= other.minU and u <= other.maxU and v >= other.minV and v <= other.maxV then
				open = true
				break
			end
		end
		if not open then
			return false
		end
	end
	return true
end

function SkinDisplay.new(folder, onServer, without)
	local drawn = {}
	local skins = {}

	local function whole(part)
		local state = drawn[part]
		if not state then
			return
		end
		drawn[part] = nil
		if state.copy then
			state.copy:Destroy()
		end
		if state.kept then
			Display.show(part, onServer, state.kept)
		end
	end

	local function dress(copy, part)
		copy.Name = "SkinRest"
		copy.Archivable = false
		copy.Anchored = true
		copy.CanCollide = false
		copy.CanQuery = false
		copy.CanTouch = false
		copy.Locked = true
		if copy:IsA("PartOperation") and part:IsA("PartOperation") then
			copy.UsePartColor = part.UsePartColor
		end
		copy.Transparency = Display.ownTransparency(part)
		Index.unmark(copy)
		copy:SetAttribute("_PartIcleEmit", true)
	end

	function skins.draw(ground, layer, rectangles, face)
		local part = layer.part
		local holes = rectangles and SkinDisplay.holes(ground.size, rectangles, face) or {}
		if #holes == 0 then
			whole(part)
			return
		end
		local state = drawn[part]
		if not state then
			state = { copy = nil, kept = nil, holes = {}, version = 0 }
			drawn[part] = state
		end
		if state.kept and not stillOpen(state.holes, holes) then
			Display.show(part, onServer, state.kept)
			state.kept = nil
		end
		state.holes = holes
		state.version += 1
		local version = state.version
		local boxes = table.create(#holes)
		local through = ground.size[face.axis] + 2 * THROUGH
		for position, hole in ipairs(holes) do
			local centre = Sites.alongFace(face.axis, (hole.minU + hole.maxU) / 2, (hole.minV + hole.maxV) / 2, 0)
			boxes[position] = {
				frame = ground.frame * CFrame.new(centre.X, centre.Y, centre.Z),
				size = Sites.alongFace(face.axis, hole.maxU - hole.minU, hole.maxV - hole.minV, through),
			}
		end
		task.spawn(function()
			local copy = without(part, boxes)
			if drawn[part] ~= state or state.version ~= version then
				if copy then
					copy:Destroy()
				end
				return
			end
			if not copy then
				return
			end
			dress(copy, part)
			copy.Parent = folder
			if state.copy then
				state.copy:Destroy()
			end
			state.copy = copy
			if not state.kept then
				state.kept = Display.hide(part, onServer, true)
			end
		end)
	end

	function skins.clear()
		for part in pairs(table.clone(drawn)) do
			whole(part)
		end
	end

	return skins
end

return SkinDisplay
