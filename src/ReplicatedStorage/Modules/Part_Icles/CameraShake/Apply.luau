--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	CameraShake/Apply  -  module-level camera-offset accumulator.
	Every live CameraShake pData adds its frame contribution via accumulate(); Engine calls
	applyFrame() ONCE per step after the update loop, composing
	cam.CFrame = cam.CFrame * prevApplied:Inverse() * newOffset.

	Removal ALWAYS composes, even when something else moved the camera since our last write: Studio's
	edit-mode camera controller builds each new pose on the current CFrame (our offset baked in), so
	unconditional removal keeps the camera level after the shake. Never compare CFrames for equality
	here: the engine orthonormalizes on write, so read-back is not bit-identical and an equality
	guard would skip removal every frame (offsets then random-walk into a permanent tilt). Play-mode
	camera scripts rewrite the camera wholesale each frame BEFORE this (priority 200 vs Last+1), so
	the stale removal there is a bounded one-frame error.

	Studio's edit-mode camera also re-aims at Camera.Focus every frame, which would turn each offset
	into a rotation and leave the removal off. So outside a running game the Focus moves with the
	camera. In a game the camera script owns it.
]]

local RunService = game:GetService("RunService")

local Apply = {}

local sumX, sumY, sumZ = 0, 0, 0
local rotX, rotY, rotZ = 0, 0, 0
local prevApplied = CFrame.identity
local hasApplied = false
local appliedCam = nil

function Apply.accumulate(dx, dy, dz, rx, ry, rz)
	sumX += dx; sumY += dy; sumZ += dz
	rotX += rx; rotY += ry; rotZ += rz
end

local function moveCamera(cam, cframe)
	if not RunService:IsRunning() then
		cam.Focus = cframe * cam.CFrame:ToObjectSpace(cam.Focus)
	end
	cam.CFrame = cframe
end

local function clearState()
	sumX, sumY, sumZ, rotX, rotY, rotZ = 0, 0, 0, 0, 0, 0
	prevApplied = CFrame.identity
	hasApplied = false
	appliedCam = nil
end

function Apply.applyFrame()
	local active = sumX ~= 0 or sumY ~= 0 or sumZ ~= 0 or rotX ~= 0 or rotY ~= 0 or rotZ ~= 0
	if not hasApplied and not active then return end
	local cam = workspace.CurrentCamera
	if not cam then
		clearState()
		return
	end
	if appliedCam and appliedCam ~= cam then
		if hasApplied and appliedCam.Parent then
			pcall(moveCamera, appliedCam, appliedCam.CFrame * prevApplied:Inverse())
		end
		prevApplied = CFrame.identity
		hasApplied = false
	end
	local newOffset = CFrame.new(sumX, sumY, sumZ) * CFrame.fromOrientation(rotX, rotY, rotZ)
	moveCamera(cam, cam.CFrame * prevApplied:Inverse() * newOffset)
	prevApplied = newOffset
	hasApplied = active
	appliedCam = cam
	sumX, sumY, sumZ, rotX, rotY, rotZ = 0, 0, 0, 0, 0, 0
end

function Apply.reset()
	if hasApplied and appliedCam and appliedCam.Parent then
		pcall(moveCamera, appliedCam, appliedCam.CFrame * prevApplied:Inverse())
	end
	clearState()
end

return Apply
