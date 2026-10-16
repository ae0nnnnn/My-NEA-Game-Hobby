-- Credits to ApprenticeOfMadara

--[[
	Very simple to use stun module:
	Simply send a humanoid object and the amount of seconds you want the stun to last for to the function
	
	Example:
		local StunHandler = require(path.to.module)
		
		StunHandler.Stun(humanoid, 5)	-->>	stuns for 5 seconds
		
	The function saves the current speed and jump power of the humanoid before setting them to 0
	Once the specified duration passes, it will reset the speed and jump power back to what was stored
	
	If the function tries to stun an already stunned humanoid, it will compare the duration sent with the time left
	from the previous stun
	If there is less time left, the stun duration will update to the new one
	
	An attribute with the name "Stunned" is added to the humanoid's parent (character) and set to true whilst
	the humanoid is stunned
	It is set to false again once the stun wears off
	
	Note: The function does not yield whilst the humanoid has been stunned
]]

--//Private variables & functions
local heartbeat = game:GetService("RunService").Heartbeat
local StarterPlayer = game:GetService("StarterPlayer")

local Stunned = {}

local clock = os.clock
local isChecking = false
local checkConnection
local currentTime
local stunnedHumanoids

local function stunChecker()
	currentTime = clock()
	stunnedHumanoids = 0
	
	for humanoid, data in pairs(Stunned) do
		if not data.stunned then continue end
		
		if currentTime >= data.duration then
			data.stunned = false

			data.changedConn:Disconnect()
			data.changedConn = nil

			if humanoid:IsDescendantOf(workspace) then
				humanoid.WalkSpeed = data.speed
				humanoid.JumpPower = data.jumpPower
				humanoid.JumpHeight = data.jumpHeight

				humanoid.Parent:SetAttribute("Stunned", false)
			end
		end
		
		stunnedHumanoids += 1
		-- print(string.format("waiting: %f", data.duration - currentTime))
	end
	
	if stunnedHumanoids == 0 then
		checkConnection:Disconnect()
		isChecking = false
	end
end


--//Stun Handler
-- Armour backstop (see Helpful.CheckForStatus): a defender holding HyprArmour
-- eats the stun without dropping their action; SuperArmour eats one stun and
-- is consumed. Pierce args default to respecting armour; punish stuns (parry
-- punish, guard break) pass pierceHypr = true -- earned punishes pierce
-- armour by design. pierceHypr implies Super pierced (cascade).
return {Stun = function (humanoid, duration, customWalkSpeed,customJumpHeight, pierceHypr, pierceSuper, kind)
	if humanoid.Health <= 0 then return end

	do
		local char = humanoid.Parent
		if char then
			local respectHypr = not pierceHypr
			local respectSuper = (not pierceHypr) and (not pierceSuper)
			if respectHypr and char:GetAttribute("HyprArmour") then
				return
			end
			if respectSuper and char:GetAttribute("SuperArmour") then
				char:SetAttribute("SuperArmour", false)
				return
			end
		end
	end

	if not Stunned[humanoid] then
		Stunned[humanoid] = {}
	end

	local data = Stunned[humanoid]
	currentTime = clock()

	-- Bank live speeds BEFORE the defaults overwrite below (restores Flow/GlobalSpeedMult on release, :52-54)
	if not data.stunned then
		data.speed = humanoid.WalkSpeed
		data.jumpPower = humanoid.JumpPower
		data.jumpHeight = humanoid.JumpHeight
	end

	humanoid.WalkSpeed = StarterPlayer.CharacterWalkSpeed
	humanoid.JumpPower = StarterPlayer.CharacterJumpPower
	humanoid.JumpHeight = StarterPlayer.CharacterJumpHeight
	humanoid.Parent:SetAttribute("Attacking",false)
	humanoid.Parent:SetAttribute("Swing",false)
	humanoid.Parent:SetAttribute("IsBlocking",false)
	-- Banked dodge-punish dies on stun (pass §3). Placed after the armour
	-- guard above: an EATEN stun is not a stun, the mark survives it.
	humanoid.Parent:SetAttribute("PostDodgeMark", nil)
	
	if not data.stunned then -- not stunned (speeds banked above, pre-overwrite)
		data.stunned = true
		data.duration = currentTime + duration
		
		humanoid.WalkSpeed = customWalkSpeed or 0
		humanoid.JumpPower = 0
		humanoid.JumpHeight =  customJumpHeight or 0
		
		humanoid.Parent:SetAttribute("Stunned", true)
		-- StatesViewer stamps (display-only, tick() base so clients can count
		-- down across the replication boundary; data.duration stays os.clock).
		humanoid.Parent:SetAttribute("StunKind", kind or "Reg")
		humanoid.Parent:SetAttribute("StunExpire", tick() + duration)
		
	elseif data.duration - currentTime < duration then -- update duration if less time left
		data.duration = currentTime + duration
		-- Keep the display stamp in lockstep with the max-wins extension.
		if humanoid.Parent then
			humanoid.Parent:SetAttribute("StunExpire", tick() + (data.duration - currentTime))
		end
	end
	
	if not data.changedConn then
		data.changedConn = humanoid.Changed:Connect(function()
			humanoid.WalkSpeed = customWalkSpeed or 0
			humanoid.JumpPower = 0
			humanoid.JumpHeight = customJumpHeight or 0
		end)
	end
	
	if not data.diedConn then
		data.diedConn = humanoid.AncestryChanged:Connect(function()
			data.diedConn:Disconnect()
			
			if data.changedConn then data.changedConn:Disconnect() end
			
			Stunned[humanoid] = nil
		end)
	end
	
	if not isChecking then
		isChecking = true
		checkConnection = heartbeat:Connect(stunChecker)
	end
end}
