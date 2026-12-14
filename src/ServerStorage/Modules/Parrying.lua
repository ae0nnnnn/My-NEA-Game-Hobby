local ParryModule = {}
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local Events = RS.Events
local SSModule = SS.Modules
local WeaponAnimsFolder = RS.Animations.Weapons
-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
local VFX = require(RS.Modules.Net.VFX)
local Net = require(RS.Modules.Net.NetworkModule)
local MovementEvent: RemoteEvent = Events.Movement

local HelpfullModule = require(SSModule.Other.Helpful)
local BlockModule = require(SSModule.BlockModule)
local Combat_Data = require(SSModule.Combat.Data.CombatData)
local IntentService = require(SSModule.Combat.IntentService)

-- Tables
local ParryAnims = Combat_Data.ParryAnims
local Success = Combat_Data.SuccessfulParry
local HyprSucess = Combat_Data.SuccessfulHyprParry

local ParryCD = {
	Hypr = {},
	Reg = {},
}

function ParryModule.CleanupForPlayer(identifier)
	ParryCD.Hypr[identifier] = nil
	ParryCD.Reg[identifier] = nil
end

function ParryModule.ParryAttempt(char, npc)
	local Identifer = Players:GetPlayerFromCharacter(char) or npc
	local hum = char.Humanoid
	local currentWeapon = char:GetAttribute("CurrentWeapon")
	local WeaponModel = char:FindFirstChild(currentWeapon)
	-- Demon tuning: NPC whiff lockouts are shorter (one whiff must not donate
	-- a whole multi-hit window). Players untouched.
	local regLock = if npc then 0.5 else 1.2
	local hyprLock = if npc then 0.8 else 1.325
	if ParryCD.Reg[Identifer] and tick() - ParryCD.Reg[Identifer] < regLock then
		return
	end

	if char:GetAttribute("Parrying") or char:GetAttribute("HyprParry") then
		return
	end

	if HelpfullModule.CheckForAttributes(char, true, true, false, true, true, true, true) then
		return
	end

	

	char:SetAttribute("Parrying", true)
	char:SetAttribute("Stunned", true)
	-- StatesViewer stamp (display-only): parry 12f, hypr 6f @60 nominal.
	-- Clears stay marker-driven below; stamps over-read only when the
	-- attribute is already gone (viewer hides cleared states).
	char:SetAttribute("ParryExpire", tick() + 12 / 60)

	local plr = Players:GetPlayerFromCharacter(char)
	if plr then
		MovementEvent:FireClient(plr, "ForceAction", "StopSprint")
	else
		-- NPC keeps Flow-aware slow via GlobalSpeedMult (stacked, so Astral not clobbered)
		HelpfullModule.ApplyGlobalMult(char, "parry", 1 / 2.5) 
		hum.JumpHeight = 0
	end
	if plr then
		-- Player slow removed entirely: sprint-off remote is sufficient; keep jump lock if desired
		hum.JumpHeight = 0
	end
	IntentService.SetIntent(char, npc, "Parry")
	
	ParryAnims[Identifer] = hum:LoadAnimation(WeaponAnimsFolder[currentWeapon].Blocking.TryParry)
	ParryAnims[Identifer]:Play()
	
	if not ParryCD.Hypr[Identifer] or tick() - ParryCD.Hypr[Identifer] > hyprLock then -- Reversing the if statment to see if that works
		char:SetAttribute("HyprParry", true)
		char:SetAttribute("HyprExpire", tick() + 6 / 60)
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp then
			Net.HighlightBlink({
				target = WeaponModel,
				fill = Color3.new(0.980392, 0.572549, 0.003922),
				duration = 0.1,
				blinkSpeed = 0.1,
			}, hrp.CFrame)
		end
		print(char:GetAttribute("HyprParry"))
	end



	ParryAnims[Identifer]:GetMarkerReachedSignal("HyprParryOver"):Connect(function()
		char:SetAttribute("HyprParry", false)
		ParryCD.Hypr[Identifer] = tick()
	end)

	ParryAnims[Identifer]:GetMarkerReachedSignal("ParryOver"):Connect(function()
		char:SetAttribute("Parrying", false)
		ParryCD.Reg[Identifer] = tick()
	end)

	ParryAnims[Identifer].Ended:Connect(function()
		IntentService.SetIntent(char, npc, "None")

		if HyprSucess[Identifer] then
			if not plr then HelpfullModule.RemoveGlobalMult(char, "parry") end
			HelpfullModule.ResetMobility(char)
			char:SetAttribute("Parrying", false)
			char:SetAttribute("HyprParry", false)
			char:SetAttribute("Stunned", false)
			ParryCD.Reg[Identifer] = nil
			ParryCD.Hypr[Identifer] = nil
			HyprSucess[Identifer] = nil
			return
		end
    

		if Success[Identifer] then
			if not plr then HelpfullModule.RemoveGlobalMult(char, "parry") end
			HelpfullModule.ResetMobility(char)
			char:SetAttribute("Parrying", false)
			char:SetAttribute("Stunned", false)
			ParryCD.Reg[Identifer] = nil
			Success[Identifer] = nil
			return
		end

	
		if not plr then HelpfullModule.RemoveGlobalMult(char, "parry") end
		HelpfullModule.ResetMobility(char)
		char:SetAttribute("Stunned", false)
		char:SetAttribute("HyprParry", false)
		char:SetAttribute("Parrying", false)

		if char:GetAttribute("HoldingBlock") then
			BlockModule.ActivateBlocking(char)
		end
	end)
end

-- Explicit success cleanup: do NOT rely on TryParry.Ended firing after a
-- manual Stop() (Ended is documented for natural finish; Stopped is the
-- manual-stop signal). Safe to call twice; .Ended stays as whiff backstop.
-- Preserves chain-parry behavior (both CDs reset to nil, matching Ended).
function ParryModule.ClearParryState(char, npc)
	local identifier = Players:GetPlayerFromCharacter(char) or npc
	if ParryAnims[identifier] then
		pcall(function()
			ParryAnims[identifier]:Stop()
		end)
		ParryAnims[identifier] = nil
	end
	char:SetAttribute("Parrying", false)
	char:SetAttribute("HyprParry", false)
	char:SetAttribute("Stunned", false)
	ParryCD.Reg[identifier] = nil
	ParryCD.Hypr[identifier] = nil
	if not Players:GetPlayerFromCharacter(char) then
		HelpfullModule.RemoveGlobalMult(char, "parry")
	end
	HelpfullModule.ResetMobility(char)
	if char:GetAttribute("HoldingBlock") then
		BlockModule.ActivateBlocking(char)
	end
end

return ParryModule
