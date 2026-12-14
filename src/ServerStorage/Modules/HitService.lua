local module = {}

local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")

local Events = RS.Events
local WeaponSounds = SoundService.SFX.Weapons
local SSModules = SS.Modules
local WeaponsAnimations = RS.Animations.Weapons

local CombatEvent = Events.Combat
local UI_Update = Events.UI_Update
-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
local VFX = require(RS.Modules.Net.VFX)
local Net = require(RS.Modules.Net.NetworkModule)
local MovementEvent = Events.Movement

local SoundsModule = require(RS.Modules.Combat.SoundsModule)
local ServerCombatModule = require(SSModules.CombatModule)
local WeaponsStatsModule = require(SSModules.Dictionaries.WeaponStats)
local HelpfulModule = require(SSModules.Other.Helpful)
local StatFormulas = require(RS.Modules.Other.StatFormulas)
local StunHandler = require(SSModules.Other.StunHandlerV2)
local PassiveManger = require(SSModules.Combat.PassiveManger)
local Threarts = require(SSModules.AI.ThreatTable)
local CombatTagService = require(SSModules.Combat.CombatTagService)

local function GetNPCFromCharacter(char)
	local plr = game.Players:GetPlayerFromCharacter(char)
	if plr then
		return nil
	end
	local npcModule = require(SSModules.Objects.npc)
	return npcModule.GetNpcFromCharacter(char)
end

function module.BodyVelocity(parent, hrp, Knockback, stayTime)
	local bv = Instance.new("BodyVelocity")
	bv.MaxForce = Vector3.new(math.huge, 0, math.huge)
	bv.P = 50000
	bv.Velocity = hrp.CFrame.LookVector * Knockback
	bv.Parent = parent
	Debris:AddItem(bv, stayTime)
end

function module.Normal_Hitbox(char, weapon, eHum, npc, Hit, ...)
	local hitAnim = ...
	local Truehit = hitAnim
	local plrModule = require(SSModules.Objects.plr)

	if eHum and eHum.Parent ~= char then
		local eChar = eHum.Parent
		local Eplr = game.Players:GetPlayerFromCharacter(eChar)
		local Enpc = GetNPCFromCharacter(eChar)
		local attackerNpcObject = GetNPCFromCharacter(char)

		local eHRP = eChar.HumanoidRootPart

		local WeaponStats = WeaponsStatsModule.getStats(weapon)
		-- Dmg Varibles
		local BaseDmg = WeaponStats.Damage
		local Scaling = WeaponStats.Scaling
		local WPN_Points = StatFormulas.GetStat(char, "WPN", npc and npc.WPN)
		local DEX_Points = StatFormulas.GetStat(char, "DEX", npc and npc.DEX)
		local SPT_Points = StatFormulas.GetStat(char, "SPT", npc and npc.SPT)

		local STAT_POINTS = {
			DEX = DEX_Points,
			WPN = WPN_Points,
			SPT = SPT_Points,
		}

		-- Resolve attacker's element object for dodge count
		local attackerPlr = game.Players:GetPlayerFromCharacter(char)
		local attackerObj = attackerPlr and plrModule.GetPLRFromPlayer(attackerPlr) or attackerNpcObject
	

		-- Resolve defender's element object for dodge count
		local defenderObj = Eplr and plrModule.GetPLRFromPlayer(Eplr) or Enpc
		local defenderDodges = 0
		if defenderObj and defenderObj.Element then
			local defState = defenderObj.Element:GetState(eChar)
			defenderDodges = defState and defState.Dodges or 0
		end

		local P_eff = StatFormulas.WeaponPoints(WPN_Points)

		local Truedamage = math.ceil(BaseDmg + P_eff * ((BaseDmg / 1000) * Scaling))

		--Misc Varibles
		local Knockback = WeaponStats.Knockback
		local stunTime = WeaponStats.StunTime


		-- Pack Tactics friendly-fire guard removed: same-group NPCs now
		-- damage each other. Pack AI coordination (ThreatTable, Aggressor
		-- election) below is untouched.

		-- All defences respected except Hypr: M1s don't participate in the 6f
		-- Hypr window (unreadable lottery on every trade) — fall through to
		-- regular parry/AP. Skills (Revenge/Blink/SlashStorm) keep Hypr.
		local stop, result =
			HelpfulModule.CheckForStatus(eChar, char, Enpc, BaseDmg, Hit.CFrame, { CheckHyprParry = false })
		if stop and result ~= "HyprArmoured" and result ~= "SuperArmoured" then
			-- Parried here: mint the parrier (victim-side tag + client pool).
			if result == "Parried" or result == "Hypr-Parried" then
				CombatTagService.TagCombat(eChar, char)
				if Eplr then
					MovementEvent:FireClient(Eplr, "ParryLanded")
				end
			end
			return result
		end
		local armoured = stop

		-- 4th return (hitConnected) separates "defender negated the hit"
		-- (Time dodge: no refund) from "damage deferred to a DoT" (Karma:
		-- the attack connected, refund still owed). See PassiveManger.
		local PassiveCheckDmg, isCrit, damageAlreadydealt, hitConnected =
			PassiveManger.M1LandedPassive(attackerObj, defenderObj, Truedamage, STAT_POINTS)

		-- PvE level bonus applies LAST: input is final damage after passives,
		-- crit and WPN points. NPC defenders only — PvP untouched.
		if Enpc then
			local pveBonus = char:GetAttribute("PveDmgBonus") or 0
			if pveBonus > 0 then
				PassiveCheckDmg = math.ceil(PassiveCheckDmg * (1 + pveBonus))
			end
		end

		if damageAlreadydealt == false then
			HelpfulModule.DamageDealer(eChar, PassiveCheckDmg)
		end

		-- M1-hit resources (DMC plan §2, MF corrected 2026-10-07): +10% stam /
		-- +9% mana / −5% MF (aggression vents fatigue). All percent-of-max so
		-- END/SPT builds aren't punished. Normal_Hitbox only (Revenge/Blink
		-- are separate functions); NPC attackers have no pools; normal MF
		-- timer bump so the touch never triggers the overflow punish.
		if attackerNpcObject == nil and hitConnected ~= false then
			local maxStam = char:GetAttribute("MaxStamina") or 100
			local maxMana = char:GetAttribute("MaxMana") or 100
			local maxMF = char:GetAttribute("MaxMF") or 100
			char:SetAttribute("Stamina", math.min(maxStam, (char:GetAttribute("Stamina") or 0) + math.ceil(maxStam * 0.10)))
			char:SetAttribute("Mana", math.min(maxMana, (char:GetAttribute("Mana") or 0) + math.ceil(maxMana * 0.09)))
			char:SetAttribute("MF", math.max(0, (char:GetAttribute("MF") or 0) - math.ceil(maxMF * 0.05)))
			HelpfulModule.BumpMFTimer(char)
		end

		if attackerNpcObject and attackerNpcObject.AIObject and attackerNpcObject.AIObject.Threats then
			Threarts.RegisterHit(attackerNpcObject.AIObject, eChar, PassiveCheckDmg)
		end

		if Enpc and Enpc.AIObject and Enpc.AIObject.Threats then
			Threarts.RegisterDamage(Enpc.AIObject, char, PassiveCheckDmg)
		end
		-- Pack Tactics: elect Aggressor by last hit (Addendum B) — lazy require to avoid npc -> HitService cycle
		if Enpc and Enpc.GetGroupName then
			local groupNameForPack = Enpc:GetGroupName()
			if groupNameForPack then
				local success, npcModuleForPack = pcall(require, SSModules.Objects.npc)
				if success and npcModuleForPack and npcModuleForPack.NotifyHit then
					pcall(function() npcModuleForPack.NotifyHit(groupNameForPack, Enpc, char) end)
				end
			end
		end
		CombatTagService.TagCombat(eChar, char)
		-- Attacker mints momentum for landing the hit (victim-only
		-- before: winning neutral never lit FightingMomentum).
		CombatTagService.TagCombat(char, eChar)
		if attackerPlr then
			MovementEvent:FireClient(attackerPlr, "HitLanded")
		end
		local KarmaDamage = 0
		if Eplr then
			UI_Update:FireClient(Eplr, KarmaDamage, eHum.Health, eHum.MaxHealth, PassiveCheckDmg)
		end

		

		-- Armoured defenders keep their action: no anim wipe, no hit-react.
		if not armoured then
			ServerCombatModule.stopAnims(eHum)
		end
		if defenderDodges and defenderDodges > 1 then -- not attacker
			print("Dodged hitbox VFX")
		else
			Net.CombatEffects({ effect = RS.Effects.Combat.Blood, cframe = Hit.CFrame, destroytime = 3 }, Hit.CFrame)
		end

		if isCrit then
			if char:GetAttribute("Element") == "Astral" then
				Net.Highlight({
					char = eChar,
					duration = 0.5,
					fill = Color3.fromRGB(255, 0, 0),
					outline = Color3.fromRGB(138, 0, 229),
				}, Hit.CFrame)
			else
				Net.Highlight({ char = eChar, duration = 0.5, fill = Color3.fromRGB(255, 0, 0), outline = Color3.fromRGB(255, 0, 0) }, Hit.CFrame)
			end
		else
			Net.Highlight({
				char = eChar,
				duration = 0.5,
				fill = Color3.fromRGB(255, 255, 255),
				outline = Color3.fromRGB(246, 211, 211),
			}, Hit.CFrame)
		end

		SoundsModule.PlaySound(WeaponSounds[weapon].Combat.Hit, eChar.Torso)

		if defenderDodges and defenderDodges > 1 then
			local hitAnim = WeaponsAnimations.TwinSpears.Dodge["Dodge" .. char:GetAttribute("Combo")]
			eHum.Animator:LoadAnimation(hitAnim):Play()
			Net.AfterImage({ char = eChar, anim = hitAnim }, Hit.CFrame)
		elseif not armoured then
			eHum.Animator:LoadAnimation(Truehit):Play()
		end

		module.BodyVelocity(char.HumanoidRootPart, char.HumanoidRootPart, Knockback, 0.2)

		if defenderDodges and defenderDodges > 1 and char:GetAttribute("Combo") >= 4 then
			-- BoneModule.DodgeRandomTP(eChar, char)
			-- TODO: Replace the aboove with the element object rather than a pure module
		elseif char:GetAttribute("Combo") >= 4 then
			Knockback = Knockback * 9
		end

		-- Displacement is part of the interrupt package: armoured defenders hold ground.
		if not armoured then
			module.BodyVelocity(eHRP, char.HumanoidRootPart, Knockback, 0.3)

			StunHandler.Stun(eHum, stunTime,0,0, nil, nil, "Reg")
		end
		return result
	end

	return "Missed"
end

function module.Revenge_Hitbox(char, weapon, eHum, npc, Hit, ...)
	local hitAnim = ...
	local Truehit = hitAnim
	local plrModule = require(SSModules.Objects.plr)

	if eHum and eHum.Parent ~= char then
		local eChar = eHum.Parent
		local Eplr = game.Players:GetPlayerFromCharacter(eChar)
		local Enpc = GetNPCFromCharacter(eChar)

		local BaseDmg = 20

		local stop, result =
			HelpfulModule.CheckForStatus(eChar, char, Enpc, BaseDmg, Hit.CFrame, nil)
		if stop and result ~= "HitLanded" and result ~= "HyprArmoured" and result ~= "SuperArmoured" then
			-- Parried here: mint the parrier (victim-side tag + client pool).
			if result == "Parried" or result == "Hypr-Parried" then
				CombatTagService.TagCombat(eChar, char)
				if Eplr then
					MovementEvent:FireClient(Eplr, "ParryLanded")
				end
			end
			return result
		end
		local armoured = result == "HyprArmoured" or result == "SuperArmoured"

		HelpfulModule.DamageDealer(eChar, BaseDmg)

		-- Same mint as Normal_Hitbox: victim + attacker both tag.
		CombatTagService.TagCombat(eChar, char)
		CombatTagService.TagCombat(char, eChar)
		do
			local attackerPlr = game.Players:GetPlayerFromCharacter(char)
			if attackerPlr then
				MovementEvent:FireClient(attackerPlr, "HitLanded")
			end
		end

		local revengeDefenderObj = Eplr and plrModule.GetPLRFromPlayer(Eplr)
		local revengeDefenderDodges = 0
		if revengeDefenderObj and revengeDefenderObj.Element then
			local defState = revengeDefenderObj.Element:GetState(eChar)
			revengeDefenderDodges = defState and defState.Dodges or 0
		elseif Enpc and Enpc.Element then
			local defState = Enpc.Element:GetState(eChar)
			revengeDefenderDodges = defState and defState.Dodges or 0
		end

		if revengeDefenderDodges and revengeDefenderDodges > 1 then
			local hitAnimDodge = WeaponsAnimations.TwinSpears.Dodge["Dodge" .. char:GetAttribute("Combo")]
			eHum.Animator:LoadAnimation(hitAnimDodge):Play()
			Net.AfterImage({ char = eChar, anim = hitAnimDodge }, Hit.CFrame)
		elseif not armoured then
			eHum.Animator:LoadAnimation(Truehit):Play()
		end

		SoundsModule.PlaySound(WeaponSounds[weapon].Combat.Hit, eChar.Torso)
		Net.CombatEffects({ effect = RS.Effects.Combat.Blood, cframe = Hit.CFrame, destroytime = 3 }, Hit.CFrame)
		Net.Highlight({ char = eChar, duration = 0.5, fill = Color3.fromRGB(255, 255, 255), outline = Color3.fromRGB(246, 211, 211) }, Hit.CFrame)

		if not armoured then
			module.BodyVelocity(eChar.HumanoidRootPart, char.HumanoidRootPart, 12, 0.2)
			StunHandler.Stun(eChar.Humanoid, 0.35, 0, 0, nil, nil, "Revenge")
		end
		return result
	end

	return "Missed"
end

function module.Blink_Hitbox(char, weapon, eHum, npc, Hit, ...)
	local hitAnim = ...
	local Truehit = hitAnim
	local plrModule = require(SSModules.Objects.plr)

	if eHum and eHum.Parent ~= char then
		local eChar = eHum.Parent
		local Eplr = game.Players:GetPlayerFromCharacter(eChar)
		local Enpc = GetNPCFromCharacter(eChar)

		local BaseDmg = 20 -- would replace with actual WPN scaling when we have it

		local stop, result =
			HelpfulModule.CheckForStatus(eChar, char, Enpc, BaseDmg, Hit.CFrame, nil)
		print(result, "helpful result")
		if stop and result ~= "HitLanded" and result ~= "HyprArmoured" and result ~= "SuperArmoured" then
			-- Parried here: mint the parrier (victim-side tag + client pool).
			if result == "Parried" or result == "Hypr-Parried" then
				CombatTagService.TagCombat(eChar, char)
				if Eplr then
					MovementEvent:FireClient(Eplr, "ParryLanded")
				end
			end
			return result
		end
		local armoured = result == "HyprArmoured" or result == "SuperArmoured"

		-- local PassiveCheckDmg, isCrit, damageAlreadydealt =	PassiveManger.BlinkHitPassive(char,eChar,BaseDmg)  doesnt exist yet but will be added in the future

		print(eHum)

		-- Resolve defender's element object for dodge count
		local blinkDefenderObj = Eplr and plrModule.GetPLRFromPlayer(Eplr)
		local blinkDefenderDodges = 0
		if blinkDefenderObj and blinkDefenderObj.Element then
			local defState = blinkDefenderObj.Element:GetState(eChar)
			blinkDefenderDodges = defState and defState.Dodges or 0
		elseif Enpc and Enpc.Element then
			local defState = Enpc.Element:GetState(eChar)
			blinkDefenderDodges = defState and defState.Dodges or 0
		end

		if blinkDefenderDodges and blinkDefenderDodges > 1 then
			local hitAnim = WeaponsAnimations.TwinSpears.Dodge["Dodge" .. char:GetAttribute("Combo")]
			eHum.Animator:LoadAnimation(hitAnim):Play()
			Net.AfterImage({ char = eChar, anim = hitAnim }, Hit.CFrame)
		elseif not armoured then
			eHum.Animator:LoadAnimation(Truehit):Play()
		end

		SoundsModule.PlaySound(WeaponSounds[weapon].Combat.Hit, eChar.Torso)
		Net.Highlight({ char = eChar, duration = 0.5, fill = Color3.fromRGB(255, 255, 255), outline = Color3.fromRGB(37, 33, 33) }, Hit.CFrame)
		eHum:TakeDamage(20)

		-- Same mint as Normal_Hitbox: victim + attacker both tag.
		CombatTagService.TagCombat(eChar, char)
		CombatTagService.TagCombat(char, eChar)
		do
			local attackerPlr = game.Players:GetPlayerFromCharacter(char)
			if attackerPlr then
				MovementEvent:FireClient(attackerPlr, "HitLanded")
			end
		end
	end

	return "Missed"
end

return module
