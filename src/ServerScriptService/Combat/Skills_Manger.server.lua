local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")

local SSModules = SS.Modules
local HelpfullModule = require(SSModules.Other.Helpful)
local ServerCombatModule = require(SSModules.CombatModule)
local SkillInfo = require(SSModules.Dictionaries.SkillInfo)
local IntentService = require(SSModules.Combat.IntentService)
local plrModule = require(SSModules.Objects.plr)


local Events = RS.Events
local MoveEvent = Events.SkillEvent

local SlotMap = {
	["Z Move"] = "Z",
	["X Move"] = "X",
	["C Move"] = "C",
	["R Move"] = "R",
	["V Move"] = "V",
}

local function GetMode(char)
	if char:GetAttribute("Mode2") then
		return "Mode2"
	elseif char:GetAttribute("Mode1") then
		return "Mode1"
	end
	return nil
end

local function ResolveIntentType(element, slot, mode)
	local elementData = SkillInfo.Elements[element]
	if not elementData then return nil end

	local slotData = elementData[slot]
	if not slotData then return nil end

	if mode then
		local skillData = slotData[mode]
		if skillData and skillData.Type then
			if skillData.Type == "Heavy" then
				return "HeavySkill"
			elseif skillData.Type == "Light" then
				return "LightSkill"
			end
		end
	end

	return nil
end


MoveEvent.OnServerEvent:Connect(function(plr, action)

	local char = plr.Character
	if not char then return end

	local plrObj = plrModule.GetPLRFromPlayer(plr)
	if not plrObj or not plrObj.Element then return end

	-- Hoisted above the gate (§2.5): the Time-R branch needs slot/mode to
	-- decide which gate applies. Pure reads, nothing here can mutate state.
	local slot = SlotMap[action]
	if not slot then return end
	local mode = GetMode(char)

	-- §2.5 stun bypass: Time Mode1 R (WeaponSwap) passes only hard states.
	-- Stun/attack/swing/casting are deliberately NOT gated here -- the swap
	-- must land mid-stun, mid-swing (queue) and mid-Casting (queue), and
	-- during the Attacking recovery gap; Mode1_R owns all of that via its
	-- CooldownManager gate + queue. Every other move keeps the full gate,
	-- which now also blocks on an active Casting window (11th arg).
	if slot == "R" and mode == "Mode1" and plrObj.Element.Name == "Time" then
		if HelpfullModule.CheckForAttributes(char, false, false, false, true, true, true, true, nil, true) then
			return
		end
	else
		if HelpfullModule.CheckForAttributes(char, true, true, true, nil, true, true, true, nil, true, true) then
			warn("CheckForAttributes blocked the move")
			return
		end
	end

	-- Punish-cancel (skills): an accepted skill kills leftover parry flavor
	-- just like an M1 does — ParryLanded track + parry slow must not outlive
	-- the punish. Guards ran first so a refused skill keeps its window.
	-- EXCEPTION: Time Mode1 R is a utility weapon swap, not a punish skill.
	-- It must NOT stopAnims (which would stop the swing anim, fire Stopped,
	-- trigger cleanupSwing, end swing early, drain M1 buffer, reset combo).
	local isTimeMode1R = (slot == "R" and mode == "Mode1" and plrObj.Element.Name == "Time")
	if not isTimeMode1R then
		do
			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum then
				pcall(function()
					ServerCombatModule.stopAnims(hum)
				end)
			end
			local ok, parryMod = pcall(require, SSModules.Parrying)
			if ok and parryMod and parryMod.ClearParryState then
				pcall(function()
					parryMod.ClearParryState(char, nil)
				end)
			end
		end
	end

	local intentType = ResolveIntentType(plrObj.Element.Name, slot, mode)
	if intentType then
		IntentService.SetIntent(char, nil, intentType)
	end

	if action == "Z Move" then
		plrObj.Element:Z(char)
	elseif action == "X Move" then
		plrObj.Element:X(char)
	elseif action == "C Move" then
		plrObj.Element:C(char)
	elseif action == "R Move" then
		plrObj.Element:R(char)
	elseif action == "V Move" then
		plrObj.Element:V(char)
	end
end)
