
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local uis = game:GetService("UserInputService")


local Movement = require(RS.Modules.Movement.Objects.Movement)
local Dodge = require(RS.Modules.Movement.Mechnanics.Dodge)
local Dive = require(RS.Modules.Movement.Mechnanics.Dive)

local debounce = nil


local Events = RS.Events


local blockingEvent =  Events.Blocking
local Transform = Events.Tranform
local WeaponsEvent= Events.WeaponsEvent
local combatEvent:RemoteEvent = Events.Combat
local Moves_Event = Events.SkillEvent
local updateEvent = Events.UpdateMovement
local InventoryEvent = Events.InventoryEvent


local plr = game:GetService("Players").LocalPlayer
local char = plr.Character
local moveentobj = nil
plr.CharacterAdded:Connect(function(newChar)
	char = newChar
	moveentobj = nil
end)

local MOVE_KEYS = {
	[Enum.KeyCode.W] = "W",
	[Enum.KeyCode.A] = "A",
	[Enum.KeyCode.S] = "S",
	[Enum.KeyCode.D] = "D"
}

local heldKeys = {} 
local lastSentKey = "None"


local function isActuallyTyping()
	return uis:GetFocusedTextBox() ~= nil
end

local function updateMovementAttribute()
	local currentKey = "None"
	
	if #heldKeys > 0 then
		local key = heldKeys[1]
		-- W is the lowest-priority dodge key: it only resolves forward when it is
		-- the ONLY key held. Any held strafe/back key beats it regardless of order.
		if key == "W" and #heldKeys > 1 then
			for _, k in ipairs(heldKeys) do
				if k ~= "W" then
					key = k
					break
				end
			end
		end
		currentKey = key
	end

	if currentKey ~= lastSentKey then
		lastSentKey = currentKey
		updateEvent:FireServer(currentKey)
	end
end

local function getEquippedTool(char)
	for _, child in ipairs(char:GetChildren()) do
		if child:IsA("Tool") then
			return child
		end
	end
	return nil
end





local hl = Instance.new("Highlight")
hl.FillTransparency = 1
hl.OutlineColor = Color3.new(1, 1, 1)
hl.OutlineTransparency = 0.5
hl.DepthMode = Enum.HighlightDepthMode.Occluded


local enemy = nil

local AirBorneStates = {
	[Enum.HumanoidStateType.Jumping] = true,
	[Enum.HumanoidStateType.Freefall] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
}




--------------------------------------------------------------------------------------
-- Misc Keybinds
--------------------------------------------------------------------------------------

uis.InputBegan:Connect(function(input,isTyping)
	if isTyping  then return end
	local Tool = getEquippedTool(char)

	if input.KeyCode == Enum.KeyCode.Backspace then
		if Tool then 
			InventoryEvent:FireServer("Drop", Tool.Name, 1)
		end 
		
	end

end)

--------------------------------------------------------------------------------------
-- Movement  Tracking
--------------------------------------------------------------------------------------
uis.InputBegan:Connect(function(input, isTyping)
	if isTyping then return end 
	
	local keyName = MOVE_KEYS[input.KeyCode]
	if keyName then
		
		for _, v in ipairs(heldKeys) do
			if v == keyName then return end
		end
		
		table.insert(heldKeys, 1, keyName)
		updateMovementAttribute()
	end
end)

-- Detect Key Releases
uis.InputEnded:Connect(function(input)
	local keyName = MOVE_KEYS[input.KeyCode]
	if keyName then
		-- Remove the key from the table
		for i, v in ipairs(heldKeys) do
			if v == keyName then
				table.remove(heldKeys, i)
				break
			end
		end
		updateMovementAttribute()
	end
end)


--------------------------------------------------------------------------------------
-- Defence Mechanics
--------------------------------------------------------------------------------------
local function startBlocking()

	debounce = true
	blockingEvent:FireServer("Blocking")
	task.wait(1)
	debounce =false
	
end


local function stopBlocking()
	blockingEvent:FireServer("UnBlocking")
end





uis.InputBegan:Connect(function(input)
    if isActuallyTyping() then return end

    if input.UserInputType == Enum.UserInputType.MouseButton2 then
        if char:GetAttribute("Dodging") then
            Dodge.DodgeCancel(moveentobj)
        elseif char:GetAttribute("Swing") then
			combatEvent:FireServer("Feint")      
        end
    end
end)



-- Queue boost dodges while Q is held: fire first at threshold, then repeat
-- every ~0.55s (DodgeCooldown) until released or charges/stamina exhausted.
-- Dodge.Dodge internally gates on Astral charge bank + stamina.
local qPressTime = 0
local qBoostFired = false
local qHeldConn = nil
local qRepeatConn = nil
local qBoostActive = false

local function fireQDodge(isBoost)
	if not moveentobj then
		moveentobj = Movement.GetMovementObj(plr)
	end
	Dodge.Dodge(moveentobj, isBoost)
end

uis.InputBegan:Connect(function(input, gp)
    if gp or isActuallyTyping() then return end

    if input.KeyCode == Enum.KeyCode.Q then
		if not moveentobj then
			moveentobj = Movement.GetMovementObj(plr)
		end
		qPressTime = os.clock()
		qBoostFired = false
		qBoostActive = true

		-- First boost at threshold (0.20s)
		qHeldConn = task.delay(0.20, function()
			if qPressTime > 0 and qBoostActive and not qBoostFired then
				qBoostFired = true
				fireQDodge(true) -- first boost

				-- Repeat queue: fire every DodgeCooldown (~0.55s) while held
				-- Stop when charges exhausted (Dodge.GetDodgeCharges returns 0)
				qRepeatConn = task.spawn(function()
					while qBoostActive do
						task.wait(0.55) -- Data.DodgeCooldown
						if not qBoostActive then break end
						local charges = Dodge.GetDodgeCharges(moveentobj)
						if charges <= 0 then
							qBoostActive = false -- exhausted, stop queue
							break
						end
						fireQDodge(true)
					end
				end)
			end
		end)
    end
end)

uis.InputEnded:Connect(function(input, gp)
    if gp or isActuallyTyping() then return end

    if input.KeyCode == Enum.KeyCode.Q then
		qBoostActive = false

		if qHeldConn then
			task.cancel(qHeldConn)
			qHeldConn = nil
		end
		if qRepeatConn then
			task.cancel(qRepeatConn)
			qRepeatConn = nil
		end

		if not qBoostFired and qPressTime > 0 then
			-- Released before threshold = tap (regular dodge)
			fireQDodge(false)
		end
		qPressTime = 0
		qBoostFired = false
    end
end)


uis.InputBegan:Connect(function(key, istyping)
	if isActuallyTyping()  then  return end

	if char:GetAttribute("IsTransforming") then
		return
	end
	
	if key.KeyCode == Enum.KeyCode.F then
		blockingEvent:FireServer("Parry")
		startBlocking()
	end
end)

uis.InputEnded:Connect(function(key,IsTyping)
	if IsTyping then return end
	if char:GetAttribute("IsTransforming") then return end
	if key.KeyCode == Enum.KeyCode.F then
		stopBlocking()
	end
	
end)


char:GetAttributeChangedSignal("Blocking"):Connect(function()
	if char:GetAttribute("Blocking") > 100 then
		stopBlocking()
	end
end)

---------------------------------------------------------------------------------------
-- Transform Mechanics
---------------------------------------------------------------------------------------


uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 

	if input.KeyCode == Enum.KeyCode.G and not char:GetAttribute("Mode1") then
		if char:GetAttribute("Mode1") or char:GetAttribute("Mode2")  then return end
		Transform:FireServer("Mode 1")
	elseif input.KeyCode == Enum.KeyCode.G and char:GetAttribute("Mode1")  then
		if char:GetAttribute("Mode2") then return end
		Transform:FireServer("Mode 2")
	end
	
	

end)
-----------------------------------------------------------------------------------------
--- Attack Mechanics (Swinging, Blink and Skills)
-----------------------------------------------------------------------------------------
--- Swinging and Blink

local function MouseCast()
	local mousePos = uis:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(mousePos.X, mousePos.Y)

	local raycastParams = RaycastParams.new()
	raycastParams.FilterDescendantsInstances = {char}
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude

	local result = workspace:Raycast(ray.Origin, ray.Direction * 100, raycastParams)

	if not result then
		return nil
	end

	local model = result.Instance:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then
		return model
	end

	return nil
end


local function EnemyCheck(character)
	if not character then
		return false
	end

	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum then
		return false
	end

	local enemyPlayer = Players:GetPlayerFromCharacter(character)

	-- Player
	if enemyPlayer then
		if enemyPlayer == plr then
			return false
		end

		local movementObj = Movement.GetMovementObj(enemyPlayer)
		if not movementObj then
			return false
		end

		if movementObj.IsActing.Climbing then
			return true
		end

		if movementObj.IsActing.WallRunning then
			return true
		end

		if movementObj.IsActing.Dodging
			and movementObj.InfoTable.Dodge.Type == "Airdodge" then
			return true
		end

	

		return false
	end

	-- NPC
	if character:GetAttribute("IsWallRunning") then
		return true
	end

	if character:GetAttribute("IsClimbing") then
		return true
	end

	if character:GetAttribute("Dodging")
		and character:GetAttribute("DodgeType") == "Airdodge" then
		return true
	end


	return false
end


RunService.RenderStepped:Connect(function()
	if char:GetAttribute("IsTransforming") then
		return
	end

	local target = MouseCast()
	local newEnemy = nil

	if target and EnemyCheck(target) then
		newEnemy = target
	end

	-- Only update the highlight when the target changes.
	if newEnemy ~= enemy then
		enemy = newEnemy

		if enemy then
			hl.Parent = enemy
			hl.Adornee = enemy
		else
			hl.Parent = RS
			hl.Adornee = nil
		end
	end
end)
	

-- M1 hold state for the hold-to-swing resend loop below.
local m1Held = false

uis.InputBegan:Connect(function(input)
	if isActuallyTyping() then return end
	if char:GetAttribute("IsTransforming") then return end

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		m1Held = true

		if moveentobj == nil then moveentobj = Movement.GetMovementObj(plr) end

		if EnemyCheck(enemy) and AirBorneStates[char.Humanoid:GetState()] then
			combatEvent:FireServer("Blink", enemy)
		elseif moveentobj.States.IsCrouching then

		else
			combatEvent:FireServer("Swing")
		end

	end
end)

uis.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		m1Held = false
	end
end)

-- Hold-to-swing (Type Soul pattern): while M1 is held, resend at 0.1s. The
-- server single-slot queue turns resends into chained swings; release stops
-- them with no stuck state. Plain Swing only — no hold-to-blink spam.
-- Run-token guarded like StaminaBars: this script re-runs every spawn, stale
-- loops exit instead of idling forever.
local keybindsRunId = (script:GetAttribute("RunId") or 0) + 1
script:SetAttribute("RunId", keybindsRunId)
task.spawn(function()
	while true do
		task.wait(0.1)
		if script:GetAttribute("RunId") ~= keybindsRunId then
			return
		end
		if m1Held and not isActuallyTyping() and char and char.Parent then
			local h = char:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 and not char:GetAttribute("IsTransforming") then
				combatEvent:FireServer("Swing")
			end
		end
	end
end)


-- R Z X C V  Skills (Theese can be changed to any keys you want later on)
---Comments indicate which move each key corresponds to so I dont get confused when add key rebind options later on

uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 

	if input.KeyCode == Enum.KeyCode.R then
		Moves_Event:FireServer("R Move") --- This is the moveset's Special Move
	end

end)

uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 

	if input.KeyCode == Enum.KeyCode.Z then
		Moves_Event:FireServer("Z Move") -- This is the moveset's First Move
	end

end)


uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 

	if input.KeyCode == Enum.KeyCode.X then
		Moves_Event:FireServer("X Move") -- This is the moveset's Second Move
	end

end)

uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 

	if input.KeyCode == Enum.KeyCode.C then
		Moves_Event:FireServer("C Move")-- This is the moveset's Third Move
	end

end)

uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 

	if input.KeyCode == Enum.KeyCode.V then
		Moves_Event:FireServer("V Move") --This is the moveset's ultimate Move
	end

end)


------------------------------------------------------------------------------------------
-- Weapon Equip/Unequip and Revert Transformations
------------------------------------------------------------------------------------------

uis.InputBegan:Connect(function(input, gp)
	if gp or isActuallyTyping() then return end 
	
	if input.KeyCode == Enum.KeyCode.E then
		if char:GetAttribute("CanInteract") then
			return  --- The interacion stuff is going to be handled by the prox script as the it has the parrams needed for the remote event
		end

		-- Dive wins mid-air: E + IsInAir dives, never equips/reverts.
		-- Grounded E falls through to the equip logic 100% unchanged.
		if not moveentobj then
			moveentobj = Movement.GetMovementObj(plr)
		end
		if moveentobj and moveentobj.States.IsInAir then
			if not moveentobj:StateChecker("Dive", false) then
				Dive.Start(moveentobj)
			end
			return
		end

		if char:GetAttribute("Mode2") then return end

		if char:GetAttribute("Mode1") then 
			Transform:FireServer("Revert")
		else
           WeaponsEvent:FireServer("Equip/UnEquip")
		end
		
		
	end

end)





