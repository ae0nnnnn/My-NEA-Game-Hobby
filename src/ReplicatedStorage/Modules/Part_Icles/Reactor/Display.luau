--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Display  -  what a Reactor's play looks like: a stand-in for every piece out of place, its
	original hidden meanwhile. Reactor/Play calls wake, move, drop and restore.
	A block (Break = "Blocks") gets a stand-in its size, and the first block of a part to wake brings
	its siblings (the part hides whole). A shard gets a copy of its template in the part's look now,
	placed at frame * standOffset; a layered piece (Reactor/Layers) has one per fragment, moved
	together. The base under cracked ground is drawn darker.
	Only stand-ins move: unsaved copies marked _PartIcleEmit. An original is LIVE content, written one
	way only: hidden by LocalTransparencyModifier (never saved or replicated); on a server, where that
	does not exist, its Transparency, CanCollide, CanQuery and its Decals' Transparency are set and
	put back from values kept here. A piece marked own (Reactor/Owned) is a runtime copy and is its
	own stand-in.
	  Display.hide(part, onServer, staysSolid) -> kept; Display.show(part, onServer, kept)
	  Display.serverOnly(), Display.ownTransparency(instance), Display.unhidden(copy, original)
	  Display.new(pieces, folder, onServer, keepOriginals) -> display; display.clear()
]]

local RunService = game:GetService("RunService")

local EngineAttr = require(script.Parent.Parent.EngineAttr)
local Index = require(script.Parent.Index)

local CONFIG_NAME = "PartIcleProperties"
local BASE_SHADE = 0.6
local FACE_SLACK = 0.05

local Display = {}

local serverKept = setmetatable({}, { __mode = "k" })

function Display.serverOnly()
	return RunService:IsServer() and not RunService:IsClient()
end

function Display.ownTransparency(instance)
	local kept = serverKept[instance]
	if kept then
		return kept.Transparency
	end
	return instance.Transparency
end

function Display.unhidden(copy, original)
	EngineAttr.writeProp(copy, "LocalTransparencyModifier", 0)
	copy.Transparency = Display.ownTransparency(original)
end

function Display.travels(child)
	if child:IsA("BasePart") or child:FindFirstChildWhichIsA("BasePart", true) then
		return false
	end
	if child:IsA("JointInstance") or child:IsA("Constraint") or child:IsA("WeldConstraint") or child:IsA("NoCollisionConstraint") then
		return false
	end
	if child:IsA("LuaSourceContainer") or child:IsA("ValueBase") then
		return false
	end
	if child.Name == CONFIG_NAME or child:GetAttribute("Transformed") then
		return false
	end
	return true
end

function Display.cracked(piece)
	return piece.strike ~= nil or piece.fixed == true or piece.partStands == true
end

local function carryTextures(copy, piece, fragment)
	local cut = piece.cut
	local hiddenBase = piece.fixed and not piece.slash
	if not cut or hiddenBase or not piece.atFace or cut.face.axis ~= "Y" or cut.face.side ~= 1 then
		return
	end
	local part = piece.part
	local middle = piece.rest.Position
	local halfExt = piece.halfExt
	local plain = piece.plain
	if fragment then
		part = fragment.part
		middle = (piece.rest * fragment.offset).Position
		halfExt = fragment.halfExt
		plain = fragment.plain
		if fragment.offset.Position.Y + halfExt.Y < piece.halfExt.Y - FACE_SLACK then
			return
		end
	end
	if plain then
		return
	end
	local centre = part.CFrame:PointToObjectSpace(middle)
	local start = halfExt
	if copy:IsA("MeshPart") then
		start = Vector3.zero
	end
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("Texture") and child.Face == Enum.NormalId.Top then
			local texture = child:Clone()
			texture.OffsetStudsU = child.OffsetStudsU + part.Size.X / 2 - (centre.X + start.X)
			texture.OffsetStudsV = child.OffsetStudsV + part.Size.Z / 2 - (centre.Z + start.Z)
			Display.unhidden(texture, child)
			texture.Parent = copy
		end
	end
end

local function makeShard(piece, fragment)
	local part = piece.part
	local template = piece.shard
	if fragment then
		part = fragment.part
		template = fragment.shard
	end
	local copy = template:Clone()
	local own = copy.Color
	if not piece.baked then
		if copy:IsA("PartOperation") then
			copy.UsePartColor = true
		end
		own = part.Color
	end
	if piece.fixed and not piece.slash then
		own = Color3.new(own.R * BASE_SHADE, own.G * BASE_SHADE, own.B * BASE_SHADE)
	end
	copy.Color = own
	local appearance = part:IsA("MeshPart") and copy:IsA("MeshPart") and part:FindFirstChildWhichIsA("SurfaceAppearance")
	local skinned = piece.skin
	if fragment then
		skinned = fragment.skin
	end
	if appearance and not skinned then
		appearance:Clone().Parent = copy
	end
	copy.Material = part.Material
	copy.MaterialVariant = part.MaterialVariant
	copy.Transparency = Display.ownTransparency(part)
	copy.Reflectance = part.Reflectance
	copy.Archivable = false
	copy.Anchored = true
	copy.CanCollide = false
	copy.CanQuery = false
	copy.CanTouch = false
	copy.Locked = true
	copy:SetAttribute("_PartIcleEmit", true)
	carryTextures(copy, piece, fragment)
	return copy
end

local function makeStandIn(piece)
	if piece.shard then
		return makeShard(piece)
	end
	local part = piece.part
	local copy = Instance.fromExisting(part)
	copy.Transparency = Display.ownTransparency(part)
	copy.Archivable = false
	copy.Anchored = true
	copy.CanCollide = false
	copy.CanQuery = false
	copy.CanTouch = false
	copy.Locked = true
	Index.unmark(copy)
	copy:SetAttribute("_PartIcleEmit", true)
	if piece.blockSize then
		copy.Size = piece.blockSize
		return copy
	end
	for _, child in ipairs(part:GetChildren()) do
		if Display.travels(child) then
			local childCopy = child:Clone()
			if childCopy then
				if childCopy:IsA("Decal") then
					Display.unhidden(childCopy, child)
				end
				childCopy.Parent = copy
			end
		end
	end
	return copy
end

local function setLocalHidden(part, hidden)
	local modifier = 0
	if hidden then
		modifier = 1
	end
	EngineAttr.writeProp(part, "LocalTransparencyModifier", modifier)
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("Decal") then
			EngineAttr.writeProp(child, "LocalTransparencyModifier", modifier)
		end
	end
end

function Display.hide(part, onServer, staysSolid)
	if not onServer then
		setLocalHidden(part, true)
		return true
	end
	local kept = serverKept[part]
	if not kept then
		kept = { Transparency = part.Transparency, CanCollide = part.CanCollide, CanQuery = part.CanQuery, decals = {} }
		serverKept[part] = kept
		EngineAttr.writeProp(part, "Transparency", 1)
		for _, child in ipairs(part:GetChildren()) do
			if child:IsA("Decal") then
				table.insert(kept.decals, child)
				serverKept[child] = { Transparency = child.Transparency }
				EngineAttr.writeProp(child, "Transparency", 1)
			end
		end
	end
	if staysSolid then
		return kept
	end
	EngineAttr.writeProp(part, "CanCollide", false)
	EngineAttr.writeProp(part, "CanQuery", false)
	return kept
end

function Display.show(part, onServer, kept)
	if not onServer then
		if part.Parent then
			setLocalHidden(part, false)
		end
		return
	end
	serverKept[part] = nil
	for _, decal in ipairs(kept.decals) do
		local own = serverKept[decal]
		serverKept[decal] = nil
		if own then
			EngineAttr.writeProp(decal, "Transparency", own.Transparency)
		end
	end
	EngineAttr.writeProp(part, "Transparency", kept.Transparency)
	EngineAttr.writeProp(part, "CanCollide", kept.CanCollide)
	EngineAttr.writeProp(part, "CanQuery", kept.CanQuery)
end

function Display.quiet(copy)
	for _, descendant in ipairs(copy:GetDescendants()) do
		if descendant:IsA("ParticleEmitter") or descendant:IsA("Trail") or descendant:IsA("Beam")
			or descendant:IsA("Light") or descendant:IsA("Highlight") then
			descendant.Enabled = false
		end
	end
end

function Display.unhide(part)
	setLocalHidden(part, false)
end

function Display.new(pieces, folder, onServer, keepOriginals)
	local standIns = {}
	local extras = nil
	local extraFrames = {}
	local dropped = {}
	local hidden = {}
	local moveParts = {}
	local moveCount = 0
	local display = {}
	local offsetFrames = nil

	local function hideOriginal(part, staysSolid)
		if keepOriginals or hidden[part] then
			return
		end
		hidden[part] = Display.hide(part, onServer, staysSolid)
	end

	local function showOriginal(part)
		local kept = hidden[part]
		if not kept then
			return
		end
		hidden[part] = nil
		Display.show(part, onServer, kept)
	end

	local function place(index)
		local piece = pieces[index]
		if piece.own then
			if piece.standOffset then
				offsetFrames = offsetFrames or {}
			end
			standIns[index] = piece.part
			dropped[index] = nil
			return 1
		end
		local layered = piece.layered
		if layered then
			extras = extras or {}
			local more = table.create(#layered - 1)
			for position, fragment in ipairs(layered) do
				local copy = makeShard(piece, fragment)
				copy.CFrame = piece.rest * fragment.standOffset
				copy.Parent = folder
				if position == 1 then
					standIns[index] = copy
				else
					more[position - 1] = copy
				end
			end
			extras[index] = more
			dropped[index] = nil
			return #layered
		end
		local copy = makeStandIn(piece)
		if piece.standOffset then
			offsetFrames = offsetFrames or {}
			copy.CFrame = piece.rest * piece.standOffset
		else
			copy.CFrame = piece.rest
		end
		copy.Parent = folder
		standIns[index] = copy
		dropped[index] = nil
		return 1
	end

	local function dropExtras(index)
		local more = extras and extras[index]
		if more then
			for _, copy in ipairs(more) do
				copy:Destroy()
			end
			extras[index] = nil
		end
	end

	function display.wake(index)
		local piece = pieces[index]
		local made = 0
		if piece.siblings then
			for _, sibling in ipairs(piece.siblings) do
				if not standIns[sibling] and (sibling == index or not dropped[sibling]) then
					made += place(sibling)
				end
			end
		elseif not standIns[index] then
			made = place(index)
		end
		if not piece.own then
			hideOriginal(piece.part, Display.cracked(piece))
		end
		return made
	end

	function display.move(indices, frames, count)
		if extras then
			local total = 0
			for position = 1, count do
				local index = indices[position]
				local piece = pieces[index]
				local frame = frames[position]
				total += 1
				moveParts[total] = standIns[index]
				if piece.standOffset then
					extraFrames[total] = frame * piece.standOffset
				else
					extraFrames[total] = frame
				end
				local more = extras[index]
				if more then
					local layered = piece.layered
					for place = 1, #more do
						total += 1
						moveParts[total] = more[place]
						extraFrames[total] = frame * layered[place + 1].standOffset
					end
				end
			end
			for position = total + 1, moveCount do
				moveParts[position] = nil
				extraFrames[position] = nil
			end
			moveCount = total
			workspace:BulkMoveTo(moveParts, extraFrames, Enum.BulkMoveMode.FireCFrameChanged)
			return
		end
		for position = 1, count do
			moveParts[position] = standIns[indices[position]]
		end
		for position = count + 1, moveCount do
			moveParts[position] = nil
		end
		if offsetFrames then
			for position = 1, count do
				local standOffset = pieces[indices[position]].standOffset
				if standOffset then
					offsetFrames[position] = frames[position] * standOffset
				else
					offsetFrames[position] = frames[position]
				end
			end
			for position = count + 1, moveCount do
				offsetFrames[position] = nil
			end
			frames = offsetFrames
		end
		moveCount = count
		workspace:BulkMoveTo(moveParts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	function display.drop(index)
		local copy = standIns[index]
		if copy then
			if pieces[index].own then
				Display.hide(copy, onServer, false)
				Display.quiet(copy)
			else
				copy:Destroy()
			end
			dropExtras(index)
			standIns[index] = nil
			dropped[index] = true
		end
	end

	function display.restore(index)
		local piece = pieces[index]
		if piece.own then
			standIns[index] = nil
			dropped[index] = nil
			return
		end
		if piece.siblings then
			for _, sibling in ipairs(piece.siblings) do
				display.drop(sibling)
				dropped[sibling] = nil
			end
		else
			display.drop(index)
			dropped[index] = nil
		end
		showOriginal(piece.part)
	end

	function display.clear()
		for index, copy in pairs(standIns) do
			if not pieces[index].own then
				copy:Destroy()
			end
			dropExtras(index)
			standIns[index] = nil
		end
		for part in pairs(table.clone(hidden)) do
			showOriginal(part)
		end
	end

	function display.original(index)
		return pieces[index].part
	end

	return display
end

return Display
