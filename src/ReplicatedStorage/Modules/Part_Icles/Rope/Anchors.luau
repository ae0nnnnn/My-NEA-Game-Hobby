--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Rope/Anchors: live anchor resolution and pinning for the verlet chain.

	Start anchor: parent-clone link (nested emit), then source item, then frozen last pose. End anchor
	(PinMode BothEnds): the Target ObjectValue's instance; if Target is destroyed mid-life the rope
	degrades to StartOnly with a velocity kill, so the freed end swings from its pose instead of snapping.

	repin runs before EVERY substep (a moving source or Target drags the rope). A start-anchor jump
	over TELEPORT_DIST in one repin rigid-translates the whole chain.
]]

local Constants = require(script.Parent.Parent.PartConstants)
local VerletSim = require(script.Parent.VerletSim)

local TELEPORT_DIST = 50

local Anchors = {}

local function applySpawnOff(pData, cf)
	local off = pData._spawnOff
	if not off or off.Magnitude == 0 then return cf end
	if pData._spawnOffMode == "Global" then
		return cf + off
	end
	local rot = pData._spawnRot
	if rot then
		return cf + (cf.Rotation * rot):VectorToWorldSpace(off)
	end
	return cf * CFrame.new(off)
end

function Anchors.resolveStart(pData)
	local cf
	if pData._startCFOverride then
		cf = pData._startCFOverride
	else
		local link = pData._parentLink
		if link and link.Parent then
			cf = Constants.resolveLinkCFrame(link)
			if pData._parentOffset then
				cf = cf * pData._parentOffset
			end
		else
			local src = pData._sourceItem
			cf = (src and src.Parent) and src.CFrame or (pData._lastStartCF or CFrame.new())
		end
		pData._lastStartCF = cf
	end
	if pData._spawnTarget ~= "End" then
		cf = applySpawnOff(pData, cf)
	end
	return cf
end

function Anchors.resolveEnd(pData)
	if not pData._pinEnd then return nil end
	if pData._pinMode == "Launch" then
		return pData._launchPos or pData._launchOrigin
	end
	local target = pData._target
	if target and target.Parent then
		local cf = Constants.resolveLinkCFrame(target)
		if pData._spawnTarget == "End" then
			cf = applySpawnOff(pData, cf)
		end
		pData._lastEndPos = cf.Position
		return cf.Position
	end
	pData._pinEnd = false
	local rig = pData._rig
	VerletSim.calm(rig.posBuf, rig.prevPosBuf, pData._segCount)
	return nil
end

function Anchors.repin(pData)
	local rig = pData._rig
	local pos = rig.posBuf
	local prev = rig.prevPosBuf
	local n = pData._segCount
	local off = pData._anchorOffWorld

	if pData._pinStart ~= false then
		local startPos = Anchors.resolveStart(pData).Position
		if off and pData._motionTarget == "Start" then
			startPos = startPos + off
		end
		local jump = startPos - pos[1]
		if jump.Magnitude > TELEPORT_DIST then
			VerletSim.translate(pos, prev, n, jump)
		end
		pos[1] = startPos
		prev[1] = startPos
	end

	local endPos = Anchors.resolveEnd(pData)
	if endPos then
		if off and pData._motionTarget == "End" then
			endPos = endPos + off
		end
		pos[n + 1] = endPos
		prev[n + 1] = endPos
	end
end

function Anchors.seedPose(pData)
	local rig = pData._rig
	local pos = rig.posBuf
	local n = pData._segCount
	local startPos = Anchors.resolveStart(pData).Position

	if (pData._growIn or 0) > 0 and pData._pinMode ~= "Launch" then
		local dir = pData._motionDir or Vector3.new(0, -1, 0)
		local spacing = pData._restLen * 0.02
		for i = 1, n + 1 do
			pos[i] = startPos + dir * (spacing * (i - 1))
		end
		VerletSim.calm(pos, rig.prevPosBuf, n)
		return
	end

	if pData._pinMode == "Launch" then
		local dir = pData._launchVel
		dir = (dir and dir.Magnitude > 1e-4) and dir.Unit or Vector3.yAxis
		local spacing = pData._restLen * 0.05
		for i = 1, n + 1 do
			pos[i] = startPos + dir * (spacing * (i - 1))
		end
		VerletSim.calm(pos, rig.prevPosBuf, n)
		return
	end

	local endPos = Anchors.resolveEnd(pData)

	if endPos then
		local chord = endPos - startPos
		local surplus = math.max(pData._restLen * n - chord.Magnitude, 0)
		for i = 1, n + 1 do
			local t = (i - 1) / n
			pos[i] = startPos + chord * t - Vector3.new(0, surplus * 0.5 * 4 * t * (1 - t), 0)
		end
	else
		local dir = pData._motionDir or Vector3.new(0, -1, 0)
		for i = 1, n + 1 do
			pos[i] = startPos + dir * (pData._restLen * (i - 1))
		end
	end
	VerletSim.calm(pos, rig.prevPosBuf, n)
end

return Anchors
