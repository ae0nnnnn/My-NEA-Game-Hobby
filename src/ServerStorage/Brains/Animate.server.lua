-- NPC Animate — Movement-driven walk/sprint + face-player flank strafe
-- Cloned per NPC by npc.new, replaces default Roblox Animate.
-- Uses MovementObj WalkCycleAnims and reuses Movement/Animations folder.

task.wait(0.5)

local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")

local SSModules = SS.Modules
local RSModules = RS.Modules

local npcModule = require(SSModules.Objects.npc)
local Movement = require(RSModules.Movement.Objects.Movement)
local SprintingModule = require(RSModules.Movement.Mechnanics.Sprinting)

local npcCharacter = script.Parent :: Model
local humanoidRootPart = npcCharacter:WaitForChild("HumanoidRootPart") :: BasePart
local humanoidInstance = npcCharacter:WaitForChild("Humanoid") :: Humanoid

-- Resolve MovementObj (created in npc.new)
local function getMovementObject(): any
	local characterNpc = npcModule.GetNpcFromCharacter(npcCharacter)
	if characterNpc and characterNpc.MovementObj then
		return characterNpc.MovementObj
	end
	local success, movementObjectResult = pcall(function()
		return Movement.GetMovementObj(npcCharacter)
	end)
	if success and movementObjectResult then
		return movementObjectResult
	end
	return nil
end

local movementObject = getMovementObject()
if not movementObject then
	warn("[NPC Animate] no MovementObj for", npcCharacter.Name)
	return
end

-- Keep walk tracks synced with weapon/IsLow/InCombat
local function refreshWalkTracks()
	local walkSuccess = pcall(function()
		movementObject:UpdateWalkTracks()
	end)
	if not walkSuccess then
		warn("[NPC Animate] UpdateWalkTracks failed for", npcCharacter.Name)
	end
end

refreshWalkTracks()

local equippedChangedConnection = npcCharacter:GetAttributeChangedSignal("Equipped"):Connect(refreshWalkTracks)
local weaponChangedConnection = npcCharacter:GetAttributeChangedSignal("CurrentWeapon"):Connect(refreshWalkTracks)
local isLowChangedConnection = npcCharacter:GetAttributeChangedSignal("IsLow"):Connect(refreshWalkTracks)
local inCombatChangedConnection = npcCharacter:GetAttributeChangedSignal("InCombat"):Connect(refreshWalkTracks)

-- Sprint helpers — range-gated: walk when within 1/4 AggroRange for precise flank, sprint otherwise
local function shouldSprintForDistance(distanceToTarget: number, aggroRange: number): boolean
	return distanceToTarget > (aggroRange * 0.25)
end

local function isFlankerForSprint(): boolean
	local characterNpcForFlankCheck = npcModule.GetNpcFromCharacter(npcCharacter)
	if not characterNpcForFlankCheck then return false end
	local groupNameForFlankCheck = characterNpcForFlankCheck:GetGroupName()
	if not groupNameForFlankCheck then return false end
	local activeGroupsForFlankCheck = npcModule.GetActiveGroups()
	local groupDataForFlankCheck = activeGroupsForFlankCheck[groupNameForFlankCheck]
	return groupDataForFlankCheck and groupDataForFlankCheck.Aggressor and groupDataForFlankCheck.Aggressor ~= characterNpcForFlankCheck or false
end

local function updateSprintStateForFlanker(distanceToTarget: number, aggroRangeValue: number)
	-- Flankers walk while orbiting — no sprint even outside 1/4 AggroRange
	if isFlankerForSprint() then
		local isCurrentlySprintingForFlank = npcCharacter:GetAttribute("Sprinting") == true or movementObject.IsActing.IsSprinting or movementObject.IsActing.IsEXSprinting
		if isCurrentlySprintingForFlank then
			pcall(function() SprintingModule.ForceStopAllSprinting(movementObject) end)
		end
		return
	end
	local wantsSprint = shouldSprintForDistance(distanceToTarget, aggroRangeValue)
	local isCurrentlySprinting = npcCharacter:GetAttribute("Sprinting") == true or movementObject.IsActing.IsSprinting
	if wantsSprint and not isCurrentlySprinting then
		pcall(function() SprintingModule.NormalToggle(movementObject) end)
	elseif not wantsSprint and isCurrentlySprinting then
		pcall(function() SprintingModule.ForceStopAllSprinting(movementObject) end)
	end
end

-- Flanker face-player lock — AlignOrientation (not CFrame jam, so MoveTo keeps velocity)
local isFacingLockedForFlank = false
local flankAlignOrientation: AlignOrientation? = nil
local flankAttachment: Attachment? = nil

local function ensureFlankConstraint()
	if flankAlignOrientation and flankAlignOrientation.Parent then return end
	local attachmentForFlank = Instance.new("Attachment")
	attachmentForFlank.Name = "FlankAttachment"
	attachmentForFlank.Parent = humanoidRootPart
	local alignForFlank = Instance.new("AlignOrientation")
	alignForFlank.Name = "FlankAlign"
	alignForFlank.Attachment0 = attachmentForFlank
	alignForFlank.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignForFlank.RigidityEnabled = false
	alignForFlank.Responsiveness = 200
	alignForFlank.MaxTorque = 500000
	alignForFlank.MaxAngularVelocity = math.huge
	alignForFlank.Parent = humanoidRootPart
	flankAttachment = attachmentForFlank
	flankAlignOrientation = alignForFlank
end

local function destroyFlankConstraint()
	if flankAlignOrientation then
		pcall(function() flankAlignOrientation:Destroy() end)
		flankAlignOrientation = nil
	end
	if flankAttachment then
		pcall(function() flankAttachment:Destroy() end)
		flankAttachment = nil
	end
end

-- Combat face-lock — AlignOrientation while in Combat/Parrying so M1s land
-- on strafing players. Mirrors the flank lock; separate instances so the two
-- never destroy each other. Flank wins when both want it (already facing).
local isFacingLockedForCombat = false
local combatAlignOrientation: AlignOrientation? = nil
local combatAttachment: Attachment? = nil

local function ensureCombatConstraint()
	if combatAlignOrientation and combatAlignOrientation.Parent then return end
	local attachmentForCombat = Instance.new("Attachment")
	attachmentForCombat.Name = "CombatAttachment"
	attachmentForCombat.Parent = humanoidRootPart
	local alignForCombat = Instance.new("AlignOrientation")
	alignForCombat.Name = "CombatAlign"
	alignForCombat.Attachment0 = attachmentForCombat
	alignForCombat.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignForCombat.RigidityEnabled = false
	alignForCombat.Responsiveness = 200
	alignForCombat.MaxTorque = 500000
	alignForCombat.MaxAngularVelocity = math.huge
	alignForCombat.Parent = humanoidRootPart
	combatAttachment = attachmentForCombat
	combatAlignOrientation = alignForCombat
end

local function destroyCombatConstraint()
	if combatAlignOrientation then
		pcall(function() combatAlignOrientation:Destroy() end)
		combatAlignOrientation = nil
	end
	if combatAttachment then
		pcall(function() combatAttachment:Destroy() end)
		combatAttachment = nil
	end
end

local function releaseCombatLock()
	if isFacingLockedForCombat then
		isFacingLockedForCombat = false
		if not isFacingLockedForFlank then
			pcall(function() humanoidInstance.AutoRotate = true end)
		end
		destroyCombatConstraint()
	end
end

local function updateFacingForCombat(aiObject: any, currentTarget: Model?)
	-- Flank lock already faces the player — don't double-torque.
	if isFacingLockedForFlank then
		releaseCombatLock()
		return
	end
	local state = aiObject and aiObject._sm and aiObject._sm.Current or nil
	local wantsLock = (state == "Combat" or state == "Parrying")
		and currentTarget ~= nil
		and currentTarget.Parent ~= nil
		and npcCharacter:GetAttribute("IsTransforming") ~= true
	if wantsLock then
		-- Skip while wallrun/slide owns movement (Addendum A future).
		local acting = movementObject and movementObject.IsActing or nil
		local states = movementObject and movementObject.States or nil
		if acting and (acting.WallRunning == true) then
			releaseCombatLock()
			return
		end
		if states and (states.ISSliding == true) then
			releaseCombatLock()
			return
		end
		local targetRootPart = (currentTarget :: Model):FindFirstChild("HumanoidRootPart") :: BasePart?
		if not targetRootPart then
			releaseCombatLock()
			return
		end
		if not isFacingLockedForCombat then
			isFacingLockedForCombat = true
			pcall(function() humanoidInstance.AutoRotate = false end)
			ensureCombatConstraint()
		end
		local npcPositionForLook = humanoidRootPart.Position
		local targetPositionForLook = targetRootPart.Position
		local flatLookPosition = Vector3.new(targetPositionForLook.X, npcPositionForLook.Y, targetPositionForLook.Z)
		if (flatLookPosition - npcPositionForLook).Magnitude > 0.5 and combatAlignOrientation then
			local lookCFrame = CFrame.lookAt(npcPositionForLook, flatLookPosition)
			pcall(function()
				(combatAlignOrientation :: AlignOrientation).CFrame = lookCFrame.Rotation
			end)
		end
	else
		releaseCombatLock()
	end
end

local function updateFacingForFlanker(currentTarget: Model?)
	if not currentTarget or not currentTarget.Parent then
		if isFacingLockedForFlank then
			isFacingLockedForFlank = false
			pcall(function() humanoidInstance.AutoRotate = true end)
			destroyFlankConstraint()
		end
		return
	end
	local targetRootPart = currentTarget:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not targetRootPart then return end
	local characterNpcObject = npcModule.GetNpcFromCharacter(npcCharacter)
	if not characterNpcObject then return end
	local groupNameForNpc = characterNpcObject:GetGroupName()
	if not groupNameForNpc then
		if isFacingLockedForFlank then
			isFacingLockedForFlank = false
			pcall(function() humanoidInstance.AutoRotate = true end)
			destroyFlankConstraint()
		end
		return
	end
	local activeGroupsTable = npcModule.GetActiveGroups()
	local groupDataForNpc = activeGroupsTable[groupNameForNpc]
	if groupDataForNpc and groupDataForNpc.Aggressor and groupDataForNpc.Aggressor ~= characterNpcObject then
		if not isFacingLockedForFlank then
			isFacingLockedForFlank = true
			pcall(function() humanoidInstance.AutoRotate = false end)
			ensureFlankConstraint()
		end
		-- Yaw-only look at player via AlignOrientation (no position teleport)
		local npcPositionForLook = humanoidRootPart.Position
		local targetPositionForLook = targetRootPart.Position
		local flatLookPosition = Vector3.new(targetPositionForLook.X, npcPositionForLook.Y, targetPositionForLook.Z)
		if (flatLookPosition - npcPositionForLook).Magnitude > 0.5 and flankAlignOrientation then
			local lookCFrame = CFrame.lookAt(npcPositionForLook, flatLookPosition)
			pcall(function()
				flankAlignOrientation.CFrame = lookCFrame.Rotation
			end)
		end
	else
		if isFacingLockedForFlank then
			isFacingLockedForFlank = false
			pcall(function() humanoidInstance.AutoRotate = true end)
			destroyFlankConstraint()
		end
	end
end

-- Main heartbeat — WalkCycle + sprint gate + strafe facing
local heartbeatConnection: RBXScriptConnection? = nil
heartbeatConnection = RunService.Heartbeat:Connect(function()
	if not npcCharacter.Parent or humanoidInstance.Health <= 0 then
		if heartbeatConnection then heartbeatConnection:Disconnect() end
		return
	end

	-- Drive walk blend weights from MovementObj
	pcall(function() movementObject:WalkCycle() end)

	-- Range-gated sprint + face-player update
	local characterNpcObjectForSprint = npcModule.GetNpcFromCharacter(npcCharacter)
	local aiObjectForSprint = characterNpcObjectForSprint and characterNpcObjectForSprint.AIObject or nil
	local currentTargetForSprint: Model? = aiObjectForSprint and aiObjectForSprint.Target or nil
	if currentTargetForSprint and currentTargetForSprint.Parent and currentTargetForSprint:FindFirstChild("HumanoidRootPart") then
		local targetRootPartForDistance = currentTargetForSprint.HumanoidRootPart :: BasePart
		local distanceToTargetForSprint = (targetRootPartForDistance.Position - humanoidRootPart.Position).Magnitude
		local aggroRangeForSprint = aiObjectForSprint and aiObjectForSprint.AggroRange or 30
		updateSprintStateForFlanker(distanceToTargetForSprint, aggroRangeForSprint)
		updateFacingForFlanker(currentTargetForSprint)
		updateFacingForCombat(aiObjectForSprint, currentTargetForSprint)
	else
		updateFacingForFlanker(nil)
		updateFacingForCombat(aiObjectForSprint, nil)
	end
end)

humanoidInstance.Died:Connect(function()
	if heartbeatConnection then heartbeatConnection:Disconnect() end
	if equippedChangedConnection then equippedChangedConnection:Disconnect() end
	if weaponChangedConnection then weaponChangedConnection:Disconnect() end
	if isLowChangedConnection then isLowChangedConnection:Disconnect() end
	if inCombatChangedConnection then inCombatChangedConnection:Disconnect() end
	if isFacingLockedForFlank then
		pcall(function() humanoidInstance.AutoRotate = true end)
	end
	destroyFlankConstraint()
	releaseCombatLock()
	pcall(function() movementObject:ClearWalkAnims() end)
end)
