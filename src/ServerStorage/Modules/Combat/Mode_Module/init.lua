local module = {}
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules

-- Module references
local ServerTypes = require(SS.Modules.ServerTypes)
local ElementInfo = require(SSModules.Dictionaries.ElementInfo)
local HelpfulModule = require(SSModules.Other.Helpful)
local StatFormulas = require(RS.Modules.Other.StatFormulas)
local _Textmod = require(RS.Modules.text)
local Combat_Data = require(SSModules.Combat.Data.CombatData)
local CombatHelper = require(SSModules.Combat.CombatHelper)


-- Tables
local Welds = Combat_Data.Welds
local EquipAnims = Combat_Data.EquipAnims
local IdleAnims = Combat_Data.IdleAnims
local TransformAnims = Combat_Data.TransformAnims
local EquipDebounce = Combat_Data.EquipDebounce

-- Folders
local Models = RS.Models
local WeaponsModels = Models.Weapons
local WeaponsWeld = RS.Welds.Weapons
local WeaponsAnimations = RS.Animations.Weapons
local TransformConnections = {}



local function ModelRefresher(weapon) -- debug function untill the obve function is ready
	weapon.Transparency = 0
	weapon.Reflectance = 0
end

-- Force-clears any in-progress attack state that may have been left hanging
-- because a transformation interrupted the swing before HitEnd could fire.
-- CombatModule's Stopped handler also does this, but calling it here ensures
-- the reset happens before we re-enable mobility / iframes at the end of a transform.
local function clearAttackState(char, identifier)
	char:SetAttribute("Attacking", false)
	char:SetAttribute("Swing", false)
	-- The buffered M1 must not survive the interrupt either: the queue lives
	-- in CombatHelper and is otherwise only drained by the swing's own end.
	CombatHelper.ClearSwingQueue(identifier)
end

function module.CleanupForPlayer(identifier)
	if TransformConnections[identifier] then
		pcall(function()
			TransformConnections[identifier]:Disconnect()
		end)
		TransformConnections[identifier] = nil
	end
	EquipDebounce[identifier] = nil
end

---------------------------------------------------------------------
-- MODE 1 TRANSFORMATION
---------------------------------------------------------------------
function module.Mode1(obj : ServerTypes.PLR | ServerTypes.NPC)
	local char = obj.Character
	if not char or not char:FindFirstChild("Humanoid") then
		return
	end

	local hum = char.Humanoid
	local rootPart = char:WaitForChild("HumanoidRootPart")

	local plr = game.Players:GetPlayerFromCharacter(char)
	local Identifier = plr or obj
	if not Identifier then
		return
	end
	if EquipDebounce[Identifier] then
		return
	end
	if HelpfulModule.CheckForAttributes(char, false, false, false, true, nil, false, false, false) then
		return
	end

	EquipDebounce[Identifier] = true
	char:SetAttribute("Iframes", true)
	char:SetAttribute("IsTransforming", true)

	local element = char:GetAttribute("Element")
	if element == nil or element == "..." or element == "None" then
		warn("[Mode_Module] Element attribute is invalid for character: " .. char.Name)
		return
	end
	local elemObj = obj.Element
	local elementStats = ElementInfo.getStats(element)
	local newWeapon = ((obj and (obj::ServerTypes.PLR).Data and (obj::ServerTypes.PLR).Data.VesselInfo and (obj::ServerTypes.PLR).Data.VesselInfo.WeaponMod) or (elemObj and elemObj.Data and elemObj.Data.Mode1Weapon) or elementStats.Mode1)
	TransformAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations.Transformations[element].Mode1)
	rootPart.Anchored = true
	TransformAnims[Identifier]:Play() 

	if TransformConnections[Identifier] then
		TransformConnections[Identifier]:Disconnect()
	end

	TransformConnections[Identifier] = TransformAnims[Identifier]:GetMarkerReachedSignal("Transform"):Connect(function()
		TransformConnections[Identifier]:Disconnect()

		for _, anim in ipairs(hum.Animator:GetPlayingAnimationTracks()) do
			if anim.Name == "Swing1" or anim.Name == "Swing2" or anim.Name == "Swing3" or anim.Name == "Swing4" then
				return
			end
		end

		if HelpfulModule.CheckForAttributes(char, true, true, true, true, nil, true, true, nil) then
			return
		end

		-- A transformation can interrupt a swing before HitEnd fires, leaving
		-- Attacking/Swing stuck. Clear them here before restoring normal state.
		clearAttackState(char, Identifier)

		char:SetAttribute("CurrentWeapon", newWeapon)
		

		local torso = char:FindFirstChild("Torso")
		local rightArm = char:FindFirstChild("Right Arm")

		for _, weapon in ipairs(WeaponsModels:GetChildren()) do
			local existing = char:FindFirstChild(weapon.Name)
			if existing then
				existing:Destroy()
			end
		end

		HelpfulModule.ChangeWeapon(Identifier, char, torso)
		local WeaponMOdel = char:FindFirstChild(char:GetAttribute("CurrentWeapon"),true)
		ModelRefresher(WeaponMOdel[WeaponMOdel.Name])


		
		if Welds[Identifier] then
			Welds[Identifier].Part0 = rightArm
			Welds[Identifier].C0 = WeaponsWeld[newWeapon].HoldingWeaponWeld.C0
		end

		IdleAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[newWeapon].Main.Idle)
		EquipAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[newWeapon].Main.Equip)

		rootPart.Anchored = false
		char:SetAttribute("IsTransforming", false)
		char:SetAttribute("Equipped", true)
		char:SetAttribute("Iframes", false)
		char:SetAttribute("Mode1", true)

		-- Run element Mode1Init via PLR/NPC object (guard: nil for beasts)
		if elemObj and elemObj.Mode1Init then
			pcall(function()
				elemObj:Mode1Init(char)
			end)
		end

		EquipDebounce[Identifier] = false

		if IdleAnims[Identifier] then
			IdleAnims[Identifier]:Play()
		end
	end)
end

---------------------------------------------------------------------
-- MODE 2 TRANSFORMATION
---------------------------------------------------------------------
function module.Mode2(obj : ServerTypes.PLR | ServerTypes.NPC)
	local char = obj.Character
	if not char or not char:FindFirstChild("Humanoid") then
		return
	end

	local hum = char.Humanoid
	local rootPart = char:WaitForChild("HumanoidRootPart")

	local plr = game.Players:GetPlayerFromCharacter(char)
	local Identifier = plr or obj
	if not Identifier then
		return
	end
	if EquipDebounce[Identifier] then
		return
	end
	if HelpfulModule.CheckForAttributes(char, false, false, false, true, nil, false, false, false) then
		return
	end

	EquipDebounce[Identifier] = true
	char:SetAttribute("Iframes", true)
	char:SetAttribute("IsTransforming", true)
	char:SetAttribute("Mode2", true)
	char:SetAttribute(StatFormulas.STAT_MULT_ATTRIBUTE, StatFormulas.CONFIG.TRANSFORM.StatMult)

	local element = char:GetAttribute("Element")
	if element == nil or element == "..." or element == "None" then
		warn("[Mode_Module] Element attribute is invalid for character: " .. char.Name)
		return
	end
	local elemObj = obj.Element
	local elementStats = ElementInfo.getStats(element)
	local newWeapon = (elemObj and elemObj.Data and elemObj.Data.Mode2Weapon) or elementStats.Mode2
	-- local dialogue = (elemObj and elemObj.Data and elemObj.Data.Dialogue) or elementStats.Text

	hum.Health += 100
	rootPart.Anchored = true

	TransformAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations.Transformations[element].Mode1) --> this block here would soon be replaced with a cutsceneme module call once made

	-- if plr then
		-- Textmod.feed(dialogue, plr)  freezing this for now --> this block here would soon be replaced with a cutsceneme module call once made
	--end

	TransformAnims[Identifier]:Play() --> this block here would soon be replaced with a cutsceneme module call once made

	if TransformConnections[Identifier] then
		TransformConnections[Identifier]:Disconnect()
	end

	TransformConnections[Identifier] = TransformAnims[Identifier]:GetMarkerReachedSignal("Transform"):Connect(function()
		TransformConnections[Identifier]:Disconnect()

		for _, anim in ipairs(hum.Animator:GetPlayingAnimationTracks()) do
			if anim.Name == "Swing1" or anim.Name == "Swing2" or anim.Name == "Swing3" or anim.Name == "Swing4" then
				return
			end
		end

		if HelpfulModule.CheckForAttributes(char, true, true, true, true, nil, true, true, nil) then
			return
		end

		-- Clear any stuck attack state from a swing that was interrupted by this transformation
		clearAttackState(char, Identifier)

		char:SetAttribute("CurrentWeapon", newWeapon)
		
		

		local torso = char:FindFirstChild("Torso")
		local rightArm = char:FindFirstChild("Right Arm")

		for _, weapon in ipairs(WeaponsModels:GetChildren()) do
			local existing = char:FindFirstChild(weapon.Name)
			if existing then
				existing:Destroy()
			end
		end

		HelpfulModule.ChangeWeapon(Identifier, char, torso)
		local WeaponMOdel = char:FindFirstChild(char:GetAttribute("CurrentWeapon"),true)
		ModelRefresher(WeaponMOdel[WeaponMOdel.Name])


		if Welds[Identifier] then
			Welds[Identifier].Part0 = rightArm
			Welds[Identifier].C0 = WeaponsWeld[newWeapon].HoldingWeaponWeld.C0
			if Welds[Identifier].C1 then
				Welds[Identifier].C1 = WeaponsWeld[newWeapon].HoldingWeaponWeld.C1
			end
		end

		IdleAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[newWeapon].Main.Idle)
		EquipAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[newWeapon].Main.Equip)


		rootPart.Anchored = false
		char:SetAttribute("IsTransforming", false)
		char:SetAttribute("Equipped", true)
		char:SetAttribute("Iframes", false)
		char:SetAttribute("Mode2", true)

		-- Run element Mode2Init via PLR/NPC object (guard: nil for beasts)
		if elemObj and elemObj.Mode2Init then
			pcall(function()
				elemObj:Mode2Init(char)
			end)
		end

		EquipDebounce[Identifier] = false

		if IdleAnims[Identifier] then
			IdleAnims[Identifier]:Play()
		end

		-- Only start MF drain coroutine for players, not NPCs
		if (obj::ServerTypes.PLR).Player ~= nil then
			coroutine.wrap(function()
				local mf = char:GetAttribute("MF")
				local maxMF = char:GetAttribute("MaxMF")
				print("hello starting MF gain")
				while char:GetAttribute("Mode2") do
					task.wait(1)
					mf = char:GetAttribute("MF")
					maxMF = char:GetAttribute("MaxMF")
					if mf and mf < maxMF then
						char:SetAttribute("MF", math.min(mf + StatFormulas.CONFIG.MF.BuildupRate, maxMF))
						char:SetAttribute("StopTime_MF", os.clock())
					else
						while char:GetAttribute("AstralDodgeActive") do
							task.wait(0.1)
						end
						module.Revert(char)
						return
					end
				end
			end)()
		end
	end)
end

---------------------------------------------------------------------
-- REVERT
---------------------------------------------------------------------
function module.Revert(obj : ServerTypes.PLR | ServerTypes.NPC)
	local char = obj.Character
	if not char or not char:FindFirstChild("Humanoid") then
		return
	end

	local hum = char:FindFirstChild("Humanoid")
	local torso = char:FindFirstChild("Torso")
	local rightArm = char:FindFirstChild("Right Arm")
	local plr = game.Players:GetPlayerFromCharacter(char)
	local Identifier = plr 
	if not Identifier then
		return
	end
	if EquipDebounce[Identifier] then
		return
	end
	local element = char:GetAttribute("Element")
	if element == nil or element == "..." or element == "None" then
		warn("[Mode_Module] Element attribute is invalid for character: " .. char.Name)
		return
	end
	local elemObj = obj.Element
	-- Mode2 -> Mode1 downgrade: different from Mode1 -> inactive
	-- This is the "Mode2 -> Mode1" path you asked to separate.
	if char:GetAttribute("Mode2") then
		char:SetAttribute(StatFormulas.STAT_MULT_ATTRIBUTE, 1)
		HelpfulModule.RemoveGlobalMult(char, "astral") -- undo Astral:Mode2Init (stack-aware)
		if elemObj and elemObj.Data and elemObj.Data.Dodges ~= nil then
			elemObj.Data.Dodges = 0 -- reset Time counter
		end
		char:SetAttribute("Mode2", false)
		module.Mode1(obj) -- Mode1 will set Mode1=true + call Mode1Init via elemObj
		return
	end

	if char:GetAttribute("Mode1") then
		EquipDebounce[Identifier] = true
		char:SetAttribute("Iframes", true)
		char:SetAttribute("IsTransforming", false)

		local newWeapon = "Fists"
		TransformAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations.Transformations.Revert)
	
		TransformAnims[Identifier]:Play()

		if TransformConnections[Identifier] then
			TransformConnections[Identifier]:Disconnect()
		end

		TransformConnections[Identifier] = TransformAnims[Identifier]
			:GetMarkerReachedSignal("Transform")
			:Connect(function()
				TransformConnections[Identifier]:Disconnect()

				for _, anim in ipairs(hum.Animator:GetPlayingAnimationTracks()) do
					if
						anim.Name == "Swing1"
						or anim.Name == "Swing2"
						or anim.Name == "Swing3"
						or anim.Name == "Swing4"
					then
						return
					end
				end

				if HelpfulModule.CheckForAttributes(char, true, true, true, true, nil, true, true, nil) then
					return
				end

				-- Clear any stuck attack state from a swing interrupted by this revert
				clearAttackState(char, Identifier)

				char:SetAttribute("CurrentWeapon", newWeapon)

				for _, weapon in ipairs(WeaponsModels:GetChildren()) do
					local existing = char:FindFirstChild(weapon.Name)
					if existing then
						existing:Destroy()
					end
				end

				HelpfulModule.ChangeWeapon(Identifier, char, torso)

				if Welds[Identifier] then
					Welds[Identifier].Part0 = rightArm
					Welds[Identifier].C0 = WeaponsWeld[newWeapon].HoldingWeaponWeld.C0
				end

				IdleAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[newWeapon].Main.Idle)
				EquipAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[newWeapon].Main.Equip)

				HelpfulModule.ResetMobility(char)
				char:SetAttribute("IsTransforming", false)
				char:SetAttribute("Equipped", true)
				char:SetAttribute("Iframes", false)
				char:SetAttribute("Mode1", false)
				char:SetAttribute(StatFormulas.STAT_MULT_ATTRIBUTE, 1)
				HelpfulModule.RemoveGlobalMult(char, "astral")
				-- Guard: clear element state on full revert (Mode1 -> inactive)
				if elemObj and elemObj.Data and elemObj.Data.Dodges ~= nil then
					elemObj.Data.Dodges = 0
				end
				EquipDebounce[Identifier] = false

				if IdleAnims[Identifier] then
					IdleAnims[Identifier]:Play()
				end
			end)
	else
		warn(char, "Is performing a false revert")
	end
end

return module
