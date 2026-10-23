--[[
	CameraLocks - client bridge into the (forked) PlayerModule's
	non-rotational shiftlock. Non-rotational lock = full shiftlock CAMERA
	(locked mouse, cursor, camera offset) but the rig does NOT yaw to face
	the camera, because slide/wallrun/dodge drive character orientation
	with aligns / velocity movers. Exposed as PlayerModule:SetNonRotationalLock.

	Lives in ReplicatedStorage because Movement mechanics modules sit there and
	also get required on the server for NPC characters — hence the guards: the
	PlayerModule fork only exists under the LocalPlayer's PlayerScripts.

	AutoRotate management:
	SetNonRotationalLock(true) disables Humanoid.AutoRotate on the player's
	character (first caller wins). SetNonRotationalLock(false) re-enables it
	once the last caller releases it. This centralises rig fixation across all
	states — slide, wallrun, dodge, parry — rather than leaving each module
	to remember the line.

	Re-assertion:
	Other systems write Humanoid.AutoRotate on the replicated humanoid from the
	SERVER (MovementServer writes true when a ledge-hold/vault/climb ends), and
	those writes land on the client and silently defeat the refcount. While a
	lock is held we therefore re-assert AutoRotate = false whenever anything
	else flips it, and re-attach the guard after a respawn.
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local CameraLocks = {}

-- Per-player refcount so overlapping states don't clobber each other's
-- AutoRotate settings. Indexed by UserId.
local autoRotateRefCounts: {[number]: number} = {}

-- The humanoid currently guarded, plus the listener that re-asserts the lock
local trackedHumanoid: Humanoid? = nil
local autoRotateConn: RBXScriptConnection? = nil
local reasserting = false

local function lockCount(): number
	local player = Players.LocalPlayer
	if not player then
		return 0
	end
	return autoRotateRefCounts[player.UserId] or 0
end

local function applyAutoRotate(hum: Humanoid)
	if reasserting then
		return
	end
	reasserting = true
	hum.AutoRotate = lockCount() <= 0
	reasserting = false
end

local function detachHumanoid()
	if autoRotateConn then
		autoRotateConn:Disconnect()
		autoRotateConn = nil
	end
	trackedHumanoid = nil
end

local function attachHumanoid(hum: Humanoid)
	if trackedHumanoid == hum then
		applyAutoRotate(hum)
		return
	end
	detachHumanoid()
	trackedHumanoid = hum
	autoRotateConn = hum.Changed:Connect(function(propertyName)
		-- Something else flipped AutoRotate (server replication, another module).
		-- While a lock is held the rig must stay fixed, so put it straight back.
		if propertyName == "AutoRotate" and not reasserting and lockCount() > 0 then
			reasserting = true
			hum.AutoRotate = false
			reasserting = false
		end
	end)
	applyAutoRotate(hum)
end

function CameraLocks.SetNonRotationalLock(state: boolean)
	local player = Players.LocalPlayer
	if RunService:IsServer() or not player then
		return
	end

	local uid = player.UserId
	autoRotateRefCounts[uid] = math.max(0, (autoRotateRefCounts[uid] or 0) + (state and 1 or -1))

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if autoRotateRefCounts[uid] > 0 then
		-- still locked, keep AutoRotate false and guard against outside writers
		if hum then
			attachHumanoid(hum)
		end
	else
		-- fully released, restore AutoRotate and stop guarding
		if hum then
			applyAutoRotate(hum)
		end
		detachHumanoid()
	end

	local ok, err = pcall(function()
		local playerModule = require(player.PlayerScripts:WaitForChild("PlayerModule")) :: any
		playerModule:SetNonRotationalLock(state)
	end)
	if not ok then
		warn("[CameraLocks] SetNonRotationalLock failed:", err)
	end
end

-- A respawn brings a fresh Humanoid with AutoRotate on by default; if a lock
-- is still held across the respawn, re-attach the guard to the new humanoid.
if not RunService:IsServer() then
	local player = Players.LocalPlayer
	if player then
		player.CharacterAdded:Connect(function(char)
			if lockCount() <= 0 then
				return
			end
			local hum = char:WaitForChild("Humanoid", 5)
			if hum then
				attachHumanoid(hum)
			end
		end)
	end
end

return CameraLocks
