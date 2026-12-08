--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	NestedEmit: source-walk dispatcher for nested transformed Part-Icles.

	Walks the SOURCE RenderTemplate (never clones nested-source subtrees). Each transformed leaf fires
	via particle:EnableEmit with link=clonedRoot, which EmitPart's link branch uses for the spawn pose
	and per-frame tracking. parentAlive cancels nested closures when the parent's pData is reclaimed.
]]

local Pool = require(script.Parent.Pool)
local Constants = require(script.Parent.PartConstants)

local NestedEmit = {}

local function nearestFrameAncestor(node, sourceRT)
	local cur = node.Parent
	while cur and cur ~= sourceRT do
		if cur:IsA("BasePart") or cur:IsA("Attachment") or cur:IsA("Model") then return cur end
		cur = cur.Parent
	end
	return sourceRT
end

function NestedEmit.walk(particle, sourceRT, clonedRoot, parentAlive, emitCtx, scaleNode, decorate)
	if parentAlive and parentAlive[1] == false then return end
	local parentCloneMap = Pool.cloneMapOf(clonedRoot)
	local grandMap = emitCtx and emitCtx._parentCloneMap
	if parentCloneMap and grandMap and grandMap ~= parentCloneMap then
		local mt = getmetatable(parentCloneMap)
		if mt then mt.__index = grandMap else setmetatable(parentCloneMap, { __index = grandMap }) end
	end
	local leaves = {}
	local function visit(node)
		if node:GetAttribute("Transformed") then
			leaves[#leaves + 1] = node
			return
		end
		for _, child in node:GetChildren() do visit(child) end
	end
	visit(sourceRT)
	if #leaves == 0 then return end
	local rootCF = Constants.resolveLinkCFrame(sourceRT)
	local function fire(node)
		local descCtx = { ParentScale = scaleNode }
		local parentNode = nearestFrameAncestor(node, sourceRT)
		local parentCF = (parentNode == sourceRT) and rootCF or Constants.resolveLinkCFrame(parentNode)
		descCtx._sourceParentCF = parentCF
		if parentNode ~= sourceRT then descCtx._linkLocal = rootCF:ToObjectSpace(parentCF) end
		if emitCtx then
			descCtx.ChainCtx  = emitCtx.ChainCtx
			descCtx.EmitIndex = emitCtx.EmitIndex
			descCtx.EmitCount = emitCtx.EmitCount
			descCtx._playToken = emitCtx._playToken
			descCtx._containerDrive = emitCtx._containerDrive
			descCtx._matte = emitCtx._matte
		end
		descCtx._parentAlive = parentAlive
		descCtx._parentCloneMap = parentCloneMap
		if decorate then decorate(node, descCtx) end
		particle:EnableEmit(node, clonedRoot, descCtx)
	end
	for _, node in ipairs(leaves) do
		if node:IsA("Attachment") then fire(node) end
	end
	for _, node in ipairs(leaves) do
		if not node:IsA("Attachment") then fire(node) end
	end
end

function NestedEmit.keepPlace(node, descCtx, sourceRT)
	if not (node:IsA("BasePart") or node:IsA("Attachment") or node:IsA("Model")) then
		return
	end
	local own = Constants.resolveLinkCFrame(node)
	descCtx._linkLocal = Constants.resolveLinkCFrame(sourceRT):ToObjectSpace(own)
	descCtx._rigPlace = descCtx._linkLocal
	descCtx._sourceParentCF = own
end

function NestedEmit.resolveCloneParent(sourceNode, link, emitCtx)
	if not emitCtx then return nil end
	local map = emitCtx._parentCloneMap
	if map then
		local node = sourceNode.Parent
		while node and node ~= workspace do
			local clone = map[node]
			if clone then
				if clone:IsA("BasePart") then return clone end
				break
			end
			node = node.Parent
		end
	end
	if emitCtx._parentAlive and link and link:IsA("BasePart") then return link end
	return nil
end

function NestedEmit.cloneOfHolder(sourceNode, emitCtx)
	local map = emitCtx and emitCtx._parentAlive and emitCtx._parentCloneMap
	if not map then return nil end
	local holder = sourceNode.Parent
	local clone = holder and map[holder]
	if clone and (clone:IsA("BasePart") or clone:IsA("Attachment")) then return clone end
	return nil
end

function NestedEmit.copyOf(target, emitCtx)
	local map = emitCtx and emitCtx._parentCloneMap
	if not map or not target then return nil end
	if not target:GetAttribute("Transformed") then
		return rawget(map, target)
	end
	local template = target:FindFirstChild("RenderTemplate")
	if not template then return nil end
	return rawget(map, template)
end

function NestedEmit.parentAliveFor(data, emitCtx)
	if not (emitCtx and emitCtx._parentAlive) then return nil end
	if data.EmitParent and not data.EmitIntoCopy then return nil end
	return emitCtx._parentAlive
end

function NestedEmit.emitIntoAlive(item, emitCtx)
	if not (item and emitCtx and emitCtx._parentAlive and emitCtx._parentCloneMap) then return nil end
	local emitInto = item:FindFirstChild("EmitParent")
	if not (emitInto and emitInto:IsA("ObjectValue")) then return nil end
	if not NestedEmit.copyOf(emitInto.Value, emitCtx) then return nil end
	return emitCtx._parentAlive
end

return NestedEmit
