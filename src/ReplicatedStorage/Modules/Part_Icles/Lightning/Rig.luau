--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Lightning/Rig  -  bolt Model + rig-buffer construction and pool acquire.
	Owns the weak-keyed Rigs map so buffers survive pool release/acquire cycles and gc with the model.
]]

local Pool = require(script.Parent.Parent.Pool)
local GraphMod = require(script.Parent.Parent.Graph)
local BoltGen = require(script.Parent.BoltGen)

local MAX_BOLT_PARTS = 64
local FAR_CFRAME = CFrame.new(1e9, 1e9, 1e9)

local Rig = {}

Rig.MAX_BOLT_PARTS = MAX_BOLT_PARTS
Rig.FAR_CFRAME = FAR_CFRAME

Rig.Rigs = setmetatable({}, { __mode = "k" })

local function buildSegment(rt)
	local seg = Pool.copyBare(rt)
	seg.Anchored = true
	seg.CanCollide = false
	seg.CanQuery = false
	seg.CanTouch = false
	seg.Massless = true
	seg.Locked = true
	seg.Archivable = false
	seg.Transparency = 0
	local decal = seg:FindFirstChildWhichIsA("Decal") or seg:FindFirstChildWhichIsA("Texture")
	return seg, decal
end

function Rig.layoutFor(data)
	return BoltGen.layout(data.SegmentCount.Max, data.ForkDepth.Max, data.ForkChance.Max, MAX_BOLT_PARTS)
end

function Rig.buildRig(data)
	local partCount, mainSegs, forkSegs, forkSlots = Rig.layoutFor(data)
	local model = Instance.new("Model")
	model.Name = "LightningBolt"
	model.Archivable = false
	model:SetAttribute("_lightningBolt", true)
	local rig = {
		partCount = partCount, mainSegs = mainSegs,
		forkSegs = forkSegs, forkSlots = forkSlots,
		parts = table.create(partCount),
		rollCFs = table.create(partCount),
		writeCFs = table.create(partCount),
		segLen = table.create(partCount),
		revealDist = table.create(partCount),
		revealOrder = table.create(partCount),
		widthScale = table.create(partCount),
		decals = table.create(partCount),
		slotDepth = table.create(math.max(forkSlots, 1)),
		ptBuf = table.create(mainSegs + 1),
		basePtBuf = table.create(mainSegs + 1),
		forkPtBuf = table.create(forkSegs + 1),
		forkAnchorPos = {}, forkAnchorDir = {}, forkAnchorReveal = {},
		forkAnchorSlot = {}, forkAnchorPtIdx = {},
		forkOriginIdx = {}, forkParentSlot = {}, forkParentPtIdx = {},
		forkLen = {}, forkU = {}, forkV = {}, forkSeedU = {}, forkSeedV = {},
		forkStartReveal = {}, forkStartFrac = {},
		forkLocalPts = {}, forkWorldPts = {},
		prevLive = table.create(partCount),
		lastWrittenLen = table.create(partCount),
		sizeWriteIdx = table.create(partCount),
		newlyLiveIdx = table.create(partCount),
		gradColor = table.create(partCount),
		taper = table.create(partCount),
	}
	for slot = 1, forkSlots do
		rig.forkLocalPts[slot] = table.create(forkSegs + 1)
		rig.forkWorldPts[slot] = table.create(forkSegs + 1)
		rig.forkOriginIdx[slot] = 0
		rig.forkParentSlot[slot] = 0
	end
	local depth1Slots = forkSlots > 0 and math.max(1, math.ceil(forkSlots / 2)) or 0
	for slot = 1, forkSlots do
		rig.slotDepth[slot] = slot <= depth1Slots and 1 or 2
	end
	local lenScale = math.max(0.45, data.ForkLengthScale and data.ForkLengthScale.Max or 0.4)
	for i = 1, partCount do
		local seg, decal = buildSegment(data.RenderTemplate)
		seg.Name = "Seg" .. i
		seg.CFrame = FAR_CFRAME
		seg.Parent = model
		rig.parts[i] = seg
		rig.decals[i] = decal
		rig.rollCFs[i] = FAR_CFRAME
		rig.writeCFs[i] = FAR_CFRAME
		rig.segLen[i] = 0.05
		rig.revealDist[i] = math.huge
		rig.revealOrder[i] = i
		rig.prevLive[i] = false
		rig.lastWrittenLen[i] = -1
		rig.taper[i] = 1
		if i <= mainSegs then
			rig.widthScale[i] = 1
		else
			local slot = math.floor((i - mainSegs - 1) / forkSegs) + 1
			rig.widthScale[i] = lenScale ^ (rig.slotDepth[slot] or 1)
		end
	end
	Rig.Rigs[model] = rig
	return model, rig
end

function Rig.applyTaper(rig, profile, seed, mainLen)
	local invMain = 1 / math.max(mainLen or 0, 1e-4)
	for i = 1, rig.partCount do
		local revealDist = rig.revealDist[i]
		local value = 1
		if profile and revealDist ~= math.huge then
			local frac
			if i <= rig.mainSegs then
				frac = (revealDist + rig.segLen[i] * 0.5) * invMain
			else
				local slot = math.floor((i - rig.mainSegs - 1) / rig.forkSegs) + 1
				local startFrac = rig.forkStartFrac[slot] or 0
				local along = revealDist - (rig.forkStartReveal[slot] or 0) + rig.segLen[i] * 0.5
				local localFrac = math.clamp(along / math.max(rig.forkLen[slot] or 1, 1e-4), 0, 1)
				frac = startFrac + localFrac * (1 - startFrac)
			end
			value = math.max(GraphMod.QueryPointsWithTime(math.clamp(frac, 0, 1), profile, seed), 0)
		end
		if value ~= rig.taper[i] then
			rig.taper[i] = value
			rig.lastWrittenLen[i] = -1
		end
	end
end

local function rebuildRevealMask(rig, tipDist, reversed)
	local ptr = 0
	local maxReveal = rig.maxReveal or 0
	for k = 1, rig.partCount do
		local idx = rig.revealOrder[k]
		local rd = rig.revealDist[idx]
		local visible
		if reversed then
			visible = rd ~= math.huge and (rd + rig.segLen[idx]) >= (maxReveal - tipDist)
		else
			visible = rd <= tipDist
		end
		if visible then
			rig.writeCFs[idx] = rig.rollCFs[idx]
			ptr = k
		else
			rig.writeCFs[idx] = FAR_CFRAME
		end
	end
	return ptr
end

function Rig.flushCFrames(pData, atEmit)
	local rig = pData._rig
	local useReveal = pData._lSpeed ~= 0
	if useReveal then
		pData._revealPtr = rebuildRevealMask(rig, pData._tipDist or 0, pData._growReversed)
	end
	local cfs = useReveal and rig.writeCFs or rig.rollCFs
	if atEmit then
		for i = 1, rig.partCount do rig.parts[i].CFrame = cfs[i] end
	else
		workspace:BulkMoveTo(rig.parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Rig.acquireBolt(data)
	local expected = Rig.layoutFor(data)
	if data.Pool ~= false then
		local model = Pool.acquire(data.RenderTemplate, "Lightning")
		if model then
			local rig = Rig.Rigs[model]
			if rig and rig.partCount == expected and rig.parts[1] and rig.parts[1].Parent == model then
				model:SetAttribute("_PartIcleEmit", true)
				return model, rig
			end
			pcall(function() model:Destroy() end)
		end
	end
	local model, rig = Rig.buildRig(data)
	model:SetAttribute("_PartIcleEmit", true)
	return model, rig
end

return Rig
