--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	LinkCF: the one place LinkMode semantics are applied.
	Follow / Pivot inherit the link POSITION only; Weld / WeldWithoutRotation inherit the full frame;
	RigidLocal inherits the frame snapshotted at emit (pData._rigidLocalParentCF) and ignores live
	motion. Follow and Pivot differ only at spawn (Follow drops the link rotation, Pivot composes it).
	Cross-file: every emit / update / replay / bounce / preview site composes through these helpers;
	no other file branches on the mode strings (LinkService keeps its own reduced Weld/Follow set).
	Per-axis inheritance (item attrs LinkPosX..Z / LinkRotX..Z, absent = on): a masked axis never takes
	the link's value. A user link keeps the emitter's own pose from spawn on; a nested link masks against
	the link frame captured at emit. Rotation splits in YXZ order.
]]

local Constants = require(script.Parent.PartConstants)
local Pool = require(script.Parent.Pool)

local LinkCF = {}

local function linkFrame(link, linkLocal)
	local cf = Constants.resolveLinkCFrame(link)
	if linkLocal then return cf * linkLocal end
	return cf
end

local LINK_AXIS_ATTRS = { "LinkPosX", "LinkPosY", "LinkPosZ", "LinkRotX", "LinkRotY", "LinkRotZ" }

function LinkCF.readAxes(item)
	local axes = nil
	for _, name in ipairs(LINK_AXIS_ATTRS) do
		local on = item:GetAttribute(name) ~= false
		if not on then axes = axes or {} end
		if axes then axes[name] = on end
	end
	if axes then
		for _, name in ipairs(LINK_AXIS_ATTRS) do
			if axes[name] == nil then axes[name] = true end
		end
	end
	return axes
end

local function maskFrame(liveCF, refCF, axes)
	local livePos, emitPos = liveCF.Position, refCF.Position
	local pos = Vector3.new(
		axes.LinkPosX and livePos.X or emitPos.X,
		axes.LinkPosY and livePos.Y or emitPos.Y,
		axes.LinkPosZ and livePos.Z or emitPos.Z)
	local rot = liveCF.Rotation
	if not (axes.LinkRotX and axes.LinkRotY and axes.LinkRotZ) then
		local lx, ly, lz = liveCF:ToEulerAnglesYXZ()
		local ex, ey, ez = refCF:ToEulerAnglesYXZ()
		rot = CFrame.fromEulerAnglesYXZ(axes.LinkRotX and lx or ex, axes.LinkRotY and ly or ey, axes.LinkRotZ and lz or ez)
	end
	return CFrame.new(pos) * rot
end

local function maskReference(pData, linkCF)
	local source = pData._sourceItem
	if pData._nestedDriven or not source or not source.Parent then return linkCF end
	return Constants.resolveLinkCFrame(source)
end

function LinkCF.captureEmitFrame(pData)
	if pData.LinkAxes and pData.Link then
		pData._linkMaskRefCF = maskReference(pData, linkFrame(pData.Link, pData._linkLocal))
	end
end

function LinkCF.spawnAxes(data, emitCtx)
	if emitCtx and emitCtx._parentAlive ~= nil then return nil end
	return data.LinkAxes
end

local function maskedLinkFrame(link, linkLocal, axes, refCF)
	local frame = linkFrame(link, linkLocal)
	if axes and refCF then return maskFrame(frame, refCF, axes) end
	return frame
end

function LinkCF.positionOnly(mode)
	return mode == "Follow" or mode == "Pivot"
end

function LinkCF.usesLinkSpace(mode, link)
	return (mode == "Weld" or mode == "WeldWithoutRotation" or mode == "RigidLocal") and link ~= nil
end

function LinkCF.applyPositionRule(mode, frame)
	if LinkCF.positionOnly(mode) then return CFrame.new(frame.Position) end
	return frame
end

function LinkCF.spawnFrame(mode, link, emitter, sourceCF, linkLocal, sourceParentCF, axes)
	local linkCF = linkFrame(link, linkLocal)
	local frame
	if mode == "Follow" then
		frame = CFrame.new(linkCF.Position) * sourceCF.Rotation
	elseif link == emitter then
		frame = sourceCF
	else
		local relRot = sourceParentCF and (sourceParentCF.Rotation:Inverse() * sourceCF.Rotation) or sourceCF.Rotation
		frame = CFrame.new(linkCF.Position) * linkCF.Rotation * relRot
	end
	if axes then return maskFrame(frame, sourceCF, axes) end
	return frame
end

function LinkCF.originFrame(pData, link, emitter, sourceCF)
	local mode = pData.LinkMode
	if mode == "WeldWithoutRotation" then mode = "Follow" end
	if mode == "RigidLocal" and pData._originLinkCF then return pData._originLinkCF end
	if not link or link.Parent == nil then return pData._originLinkCF end
	local frame
	if mode == "Pivot" and pData._originPivotRot then
		local followed = LinkCF.spawnFrame("Follow", link, emitter, sourceCF, nil, nil, pData.LinkAxes)
		frame = CFrame.new(followed.Position) * pData._originPivotRot
	else
		frame = LinkCF.spawnFrame(mode, link, emitter, sourceCF, nil, nil, pData.LinkAxes)
		if mode == "Pivot" then pData._originPivotRot = frame.Rotation end
	end
	pData._originLinkCF = frame
	return frame
end

function LinkCF.emitParentFrame(mode, link, linkLocal, axes, refCF)
	if not link then return CFrame.new() end
	return LinkCF.applyPositionRule(mode, maskedLinkFrame(link, linkLocal, axes, refCF))
end

function LinkCF.toParentSpace(worldCF, visualParent)
	local convCF = CFrame.new()
	if visualParent then
		if visualParent:IsA("BasePart") then
			convCF = visualParent.CFrame
		elseif visualParent:IsA("Attachment") then
			convCF = visualParent.WorldCFrame
		end
	end
	return convCF:ToObjectSpace(worldCF)
end

function LinkCF.emitAttachmentParentFrame(mode, link, visualParent, linkLocal, axes, refCF)
	if not link then return CFrame.new() end
	return LinkCF.applyPositionRule(mode, LinkCF.toParentSpace(maskedLinkFrame(link, linkLocal, axes, refCF), visualParent))
end

function LinkCF.rigidSnapshot(mode, link, frame)
	if mode == "RigidLocal" and link then return frame end
	return nil
end

function LinkCF.rigidWorldSnapshot(mode, link, linkLocal, axes, refCF)
	if mode == "RigidLocal" and link then return maskedLinkFrame(link, linkLocal, axes, refCF) end
	return nil
end

function LinkCF.isValid(pData, link)
	if not link or link.Parent == nil then return false end
	return Pool.linkGen(link) == (pData._linkGen or 0)
end

function LinkCF.freeze(pData)
	pData._frozenLinkCF = pData._lastLinkCF or CFrame.new()
	pData.Link = nil
end

function LinkCF.worldFrame(pData, link)
	if pData.LinkMode == "RigidLocal" then
		return pData._rigidLocalParentCF or CFrame.new()
	end
	local cf = linkFrame(link, pData._linkLocal)
	local axes = pData.LinkAxes
	if axes then
		if not pData._linkMaskRefCF then pData._linkMaskRefCF = maskReference(pData, cf) end
		cf = maskFrame(cf, pData._linkMaskRefCF, axes)
	end
	pData._lastLinkCF = cf
	return cf
end

local function currentFrame(pData)
	if pData.LinkMode == "RigidLocal" then return pData._rigidLocalParentCF end
	local link = pData.Link
	if link then
		if LinkCF.isValid(pData, link) then return LinkCF.worldFrame(pData, link) end
		LinkCF.freeze(pData)
	end
	return pData._frozenLinkCF
end

function LinkCF.parentFrame(pData)
	local worldCF = currentFrame(pData)
	if not worldCF then return CFrame.new(), false end
	if LinkCF.positionOnly(pData.LinkMode) then return CFrame.new(worldCF.Position), false end
	return worldCF, true
end

function LinkCF.attachmentParentFrame(pData)
	local worldCF = currentFrame(pData)
	if not worldCF then return CFrame.new(), false, false end
	local visualParent = pData.VisualPart and pData.VisualPart.Parent
	if not visualParent then return CFrame.new(), false, false end
	local linkLocalCF = LinkCF.toParentSpace(worldCF, visualParent)
	if LinkCF.positionOnly(pData.LinkMode) then return CFrame.new(linkLocalCF.Position), false, true end
	return linkLocalCF, true, true
end

function LinkCF.reapplyFrame(mode, linkCF, localCF)
	if mode == "WeldWithoutRotation" then
		local worldOffset = linkCF:VectorToWorldSpace(localCF.Position)
		local rotOnly = localCF - localCF.Position
		return CFrame.new(linkCF.Position + worldOffset) * rotOnly
	end
	if LinkCF.positionOnly(mode) then return CFrame.new(linkCF.Position) * localCF end
	return linkCF * localCF
end

return LinkCF
