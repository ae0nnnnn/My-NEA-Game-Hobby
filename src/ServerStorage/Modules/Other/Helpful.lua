local module = {}
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules
local Events = RS.Events
local StaminaEvent = Events.Stamina

local MovementData = require(RS.Modules.Movement.Data)
local ServerTypes = require(SSModules.ServerTypes)

type StatusCheckOptions = ServerTypes.StatusCheckOptions

local WeaponsModels = RS.Models.Weapons

-- Lazy to break the Helpful <-> BlockModule <-> PassiveManger require cycle
-- (BlockModule top-level requires PassiveManger, which top-level requires
-- Helpful). A top-level require here would load a half-initialized BlockModule.
local _BlockingModule: any = nil
local function BlockingModule()
	if _BlockingModule == nil then
		_BlockingModule = require(script.Parent.Parent.BlockModule)
	end
	return _BlockingModule
end

-- Lazy for the SAME reason: PassiveManger top-level-requires this module, so
-- a top-level require here would be a hard cycle (BlockModule already sits
-- in the middle of that triangle: BlockModule -> PassiveManger -> here).
local _PassiveManger: any = nil
local function Passive()
	if _PassiveManger == nil then
		_PassiveManger = require(script.Parent.Parent.Combat.PassiveManger)
	end
	return _PassiveManger
end
local Combat_Data = require(SSModules.Combat.Data.CombatData)
local SkillInfo = require(SSModules.Dictionaries.SkillInfo)
-- Top-level-safe: IntentService requires nothing at load (it pcall-requires
-- Objects.plr lazily). Feeds the defensive-passive hook the attacker intent.
local IntentService = require(SSModules.Combat.IntentService)

local Welds = Combat_Data.Welds
local EquipAnims = Combat_Data.EquipAnims
local UnEquipAnims = Combat_Data.UnEquipAnims
local IdleAnims = Combat_Data.IdleAnims
local BlockingAnims = Combat_Data.BlockingAnims
local EquipDebounce = Combat_Data.EquipDebounce
local WeaponsWeld = RS.Welds.Weapons

local k = 0.02 -- This is the rate of the drop off for DEX Crit Rate Scaling
local BaseCritRate = 0.15 -- Base Crit Rate %
local MaxCritRate = 0.45 -- Max Crit Rate % given by DEX Points


local MaxdownTime = 22  
local Reduction_Range = 2
local K_Time =  15 -- "the half life constant"

local FlowBonuses = {}
local GlobalMultMods = {} -- [char] = { astral=1.25, swing=0.45, parry=0.4, block=... } multiplicative

function module.DamageDealer(char :Model, damage)
	local hum = char:FindFirstChildOfClass("Humanoid") ::Humanoid
    if not hum or not char then return end 
	
	if hum.Health > damage then
		hum:TakeDamage(damage) -- Take the damage
	else
		hum.Health = 1
		-- This is where the knockdown logic would go
		local END = char:GetAttribute("END") or 1 
		local downtime = MaxdownTime - (Reduction_Range * (END/ (END + K_Time)))
		module.Ragdoll(char,downtime)
		char:SetAttribute("Downed", true)
		-- StatesViewer stamp (display-only, tick() base).
		char:SetAttribute("DownExpire", tick() + downtime)

		-- TODO: Create a functiuon that creates the prox prompt for downed enemies 
		task.delay(downtime, function()
			char:SetAttribute("Downed", false)
		end)
	end
end

-- preserveState (Time Mode1 R only): a mid-combat utility swap must not reset
-- the combat/mode/stun attributes it is dispatched under. Clears skipped when
-- true: Stunned (swap is usable while stunned), Swing/Attacking (recovery
-- timing stays intact), Mode1/Mode2 (re-dispatch reads them after the swap).
-- Note the internal CheckForAttributes tail below is then often skipped too
-- (it gates on attack/swing/stun) -- callers owning preserveState also own
-- anim stops, EquipDebounce and the Equipped restore.
function module.ChangeWeapon(plr, char, torso, preserveState: boolean?)
	-- Gate FIRST: when preserveState=true, skip attack/swing/stun checks (caller owns those).
	-- Always gate ragdoll, blocking, dodging, sprinting.
	if module.CheckForAttributes(char, not preserveState, not preserveState, not preserveState, true, nil, true, true, true) then
		return false
	end

	-- Gate passed: commit state changes
	char:SetAttribute("Equipped", false)
	if not preserveState then
		char:SetAttribute("Combo", 1)
		char:SetAttribute("Stunned", false)
		char:SetAttribute("Swing", false)
		char:SetAttribute("Attacking", false)
		char:SetAttribute("Mode1", false)
		char:SetAttribute("Mode2", false)
	end
	char:SetAttribute("IsBlocking", false)
	char:SetAttribute("HoldingBlock", false)
	char:SetAttribute("Parrying", false)
	char:SetAttribute("Sprinting", false)

	local currentWeapon = char:GetAttribute("CurrentWeapon")

	local Weapon = WeaponsModels[currentWeapon]:clone()

	Weapon.Parent = char

	if Weapon:FindFirstChild("SecondWeapon", true) then
		print(Weapon[currentWeapon].SecondWeapon)
		print("LetsWeld")
		Weapon[currentWeapon].SecondWeld.Part0 = char["Left Arm"]
		Weapon[currentWeapon].SecondWeld.Part1 = Weapon[currentWeapon].SecondWeapon
	end
	
	Welds[plr] = WeaponsWeld[currentWeapon].IdleWeaponWeld:Clone()

	Welds[plr].Parent = torso
	Welds[plr].Part0 = torso
	Welds[plr].Part1 = Weapon[currentWeapon]

	if EquipAnims[plr] then
		EquipAnims[plr]:Stop()
	end
	if IdleAnims[plr] then
		IdleAnims[plr]:Stop()
	end
	if UnEquipAnims[plr] then
		UnEquipAnims[plr]:Stop()
	end
	if BlockingAnims[plr] then
		BlockingAnims[plr]:Stop()
	end

	EquipDebounce[plr] = false
	return true
end
function module.CheckInFront(char, enemyChar)
	local enemyHRP = enemyChar.HumanoidRootPart
	local attackDirection = (char.HumanoidRootPart.Position - enemyHRP.Position).Unit
	local frontDirection = enemyHRP.CFrame.LookVector
	local direction = math.acos(attackDirection:Dot(frontDirection)) < math.rad(90)

	if not direction then
		print("Not infront")
		return false
	else
		print("infront")
		return true
	end
end

function module.CheckBehind(char, enemyChar)
	local enemyHRP = enemyChar.HumanoidRootPart
	local attackDirection = (char.HumanoidRootPart.Position - enemyHRP.Position).Unit
	local backDirection = -enemyHRP.CFrame.LookVector
	local direction = math.acos(attackDirection:Dot(backDirection)) < math.rad(90)

	if not direction then
		print("Not behind")
		return false
	else
		print("behind")
		return true
	end
end

function module.ResetMobility(char)
	local hum = char.Humanoid
	if not hum then return end

	-- AGL + per-action speed multiplier + live flow bonus (client-synced for
	-- players, read from the server Flow object for NPCs) + GlobalSpeedMult for passives/NPC slow.
	-- AGL is read through SpeedMods.GetAGL (StatFormulas.GetStat), so the
	-- mode2 StatMult applies to movement the same as HP/mana/stamina.
	local SpeedMods = require(RS.Modules.Movement.Ultils.Speed)
	local flowBonus = module.GetCharFlowBonus(char)
	local globalMult = SpeedMods.GetGlobalSpeedMult(char)

	-- Combat/low penalties are centralized in the SpeedMods getters: movement
	-- channels use GetMobilityFactor (-25% InCombat, -55% InCombat+IsLow), so
	-- ResetMobility applies no local penalty and no longer swaps to low sprint
	-- keys -- that would double-stack the reduction.
	local sprinting = char:GetAttribute("Sprinting")
	local sprintKey = sprinting and "SprintSpeed" or "WalkSpeed"
	local sprintAction = sprinting and "Sprint" or "Walk"

	hum.WalkSpeed = (SpeedMods.GetMovementSpeed(char, sprintKey, sprintAction) or hum.WalkSpeed) * flowBonus * globalMult
	-- Normal Roblox jump stays at the StarterPlayer DEFAULT (user call
	-- 2026-10-26): no AGL curve, no flow bonus, no globalMult on the humanoid
	-- jump. This write is also the RESTORE path after block/parry/combat set
	-- JumpHeight = 0, so it must keep assigning the default explicitly (same
	-- convention as StunHandlerV2). Custom impulses -- double jump, wall jump,
	-- wall bounce, vault -- still scale through GetJumpSpeed.
	hum.JumpHeight = MovementData.Data.JumpHeight
end

function module.GetGlobalSpeedMult(char)
	local SpeedMods = require(RS.Modules.Movement.Ultils.Speed)
	return SpeedMods.GetGlobalSpeedMult(char)
end

function module.SetGlobalSpeedMult(char, mult)
	char:SetAttribute("GlobalSpeedMult", mult)
	-- Mirror to NPC Flow object server-side for immediate heartbeat lerp (attribute replicates async)
	local ok, npcModule = pcall(function() return require(SSModules.Objects.npc) end)
	if ok and npcModule then
		local npcObj = npcModule.GetNpcFromCharacter(char)
		if npcObj and npcObj.MovementObj and npcObj.MovementObj.Flow then
			npcObj.MovementObj.Flow.GlobalSpeedMult = mult
		end
	end
end

function module.ApplyGlobalMult(char, key, mult)
	GlobalMultMods[char] = GlobalMultMods[char] or {}
	GlobalMultMods[char][key] = mult
	local eff = 1
	for _, v in pairs(GlobalMultMods[char]) do eff *= v end
	module.SetGlobalSpeedMult(char, eff)
end

function module.RemoveGlobalMult(char, key)
	local mods = GlobalMultMods[char]
	if not mods then return end
	-- TEMP DIAGNOSTIC: a buff that vanishes on its own needs its path named.
	-- The Astral mode2 buff is applied by Astral:Mode2Init but removed from
	-- several places, and any of them can fire while mode2 is still live.
	if key == "astral" then
		local trace = ""
		pcall(function()
			trace = debug.traceback()
		end)
		print(string.format(
			"[GlobalMult] removing 'astral' from %s (Mode1=%s Mode2=%s MF=%s/%s)\n%s",
			char.Name,
			tostring(char:GetAttribute("Mode1")),
			tostring(char:GetAttribute("Mode2")),
			tostring(char:GetAttribute("MF")),
			tostring(char:GetAttribute("MaxMF")),
			trace
		))
	end
	mods[key] = nil
	local eff = 1
	for _, v in pairs(mods) do eff *= v end
	module.SetGlobalSpeedMult(char, eff)
	if next(mods) == nil then GlobalMultMods[char] = nil end
end

function module.ClearGlobalMults(char)
	GlobalMultMods[char] = nil
	module.SetGlobalSpeedMult(char, 1)
end

-- Central defaults for the combat states (HyprArmour, SuperArmour, Casting,
-- TrueStun, TrueRagdoll). Only-if-nil writes: safe on re-wrap, never clobbers
-- a live window. Called from plr SetupStates + npc.new; models that skip both
-- still behave because a nil attribute reads as falsy in every gate.
function module.EnsureCombatStates(char)
	if not char then
		return
	end
	if char:GetAttribute("HyprArmour") == nil then
		char:SetAttribute("HyprArmour", false)
	end
	if char:GetAttribute("SuperArmour") == nil then
		char:SetAttribute("SuperArmour", false)
	end
	if char:GetAttribute("Casting") == nil then
		char:SetAttribute("Casting", false)
	end
	if char:GetAttribute("TrueStun") == nil then
		char:SetAttribute("TrueStun", false)
	end
	if char:GetAttribute("TrueRagdoll") == nil then
		char:SetAttribute("TrueRagdoll", false)
	end
	if char:GetAttribute("FightingMomentum") == nil then
		char:SetAttribute("FightingMomentum", false)
	end
end

function module.CheckForStatus(
    eChar,
    char,
    npc,
    blockingDamage,
    hitPos,
    opts: StatusCheckOptions?
)
    -- Tolerate legacy positional-bool callers during migration: anything that
    -- is not a table means "all defences on".
    local o: StatusCheckOptions = if typeof(opts) == "table" then opts else {}

    local CheckForBlocking = o.CheckBlocking ~= false
    local CheckForParrying = o.CheckParrying ~= false
    local checkForDodging = o.CheckDodging ~= false
    local checkForHyprParry = o.CheckHyprParry ~= false
    local checkForHyprArmour = o.CheckHyprArmour ~= false
    local checkForSuperArmour = o.CheckSuperArmour ~= false

    if eChar.Humanoid.Health <= 0 or eChar:GetAttribute("Iframes") then
        return true, "HitLanded"
    end

    local stop = false
    local Result = "HitLanded"

    if checkForHyprParry and not stop then
        if eChar:GetAttribute("HyprParry") then
            Result = BlockingModule().HyprParrying(char, eChar, hitPos, npc)
            stop = true
        end
    end

    if CheckForParrying and not stop then
        if eChar:GetAttribute("Parrying") then
            Result = BlockingModule().Parrying(char, eChar, hitPos, npc)
            stop = true
        end
    end

    if CheckForParrying and not stop then
        local DefenderIdentifier = Players:GetPlayerFromCharacter(eChar) or npc
        local APWindow = DefenderIdentifier and Combat_Data.APFrames[DefenderIdentifier]
        if APWindow and tick() < APWindow then
            Result = BlockingModule().APParrying(char, eChar, hitPos, npc)
            stop = true
        end
    end

    if CheckForBlocking and not stop then
        if eChar:GetAttribute("IsBlocking") and module.CheckInFront(char, eChar) then
            Result = BlockingModule().Blocking(char, eChar, blockingDamage, hitPos)
            stop = true
        end
    end

    if checkForDodging and not stop then
        if eChar:GetAttribute("Dodging") then
            Result = BlockingModule().Dodging(char, eChar, hitPos) or "Dodged"
            stop = true
        end
    end

    -- Defence resolved: one hook for every attacker path (M1, SlashStorm,
    -- future skills) -- skill files never call this themselves. Allowlist
    -- filtering happens inside DefensivePassive. Intent = what the attacker
    -- was doing ("SlashStorm", "Swing") so passives can branch per skill.
    -- Lazy require: see Passive() above for the cycle.
    if stop then
        Passive().DefensivePassive(char, eChar, Result, blockingDamage, IntentService.GetIntent(char, npc))
    end

    -- Armour eats stun, never damage: callers still apply DamageDealer on
    -- these results and skip the Stun call. Evaluated last so parry / block /
    -- dodge (the harder reads) win. checkForHyprArmour = false pierces both
    -- (cascade, no need to set both). Super is single-charge (consumed on
    -- absorb); Hypr persists until its window clears it.
    if checkForHyprArmour and not stop then
        if eChar:GetAttribute("HyprArmour") then
            return true, "HyprArmoured"
        end
    end

    if checkForHyprArmour and checkForSuperArmour and not stop then
        if eChar:GetAttribute("SuperArmour") then
            eChar:SetAttribute("SuperArmour", false)
            return true, "SuperArmoured"
        end
    end

    return stop, Result
end




-- NEVER reorder the 10 existing params: every caller passes positionally
-- (documented in the wiki: codebase/src/ServerStorage/Modules/Other/Helpful).
-- `casting` is append-only #11: it reads the
-- held-skill window attribute `Casting` (SlashStorm start/cleanup own it).
function module.CheckForAttributes(char, attack, swing, stun, ragdoll, equipped, blocking, Dodging, Sprinting, EXSprint, casting)
	local attacking = char:GetAttribute("Attacking")
	local swinging = char:GetAttribute("Swing")
	local stunned = char:GetAttribute("Stunned")
	local isEquipped = char:GetAttribute("Equipped")
	local isRagdoll = char:GetAttribute("IsRagdoll")
	local isBlocking = char:GetAttribute("IsBlocking")
	local isDodging = char:GetAttribute("Dodging")
	local isSprinting = char:GetAttribute("Sprinting")
	local isEXSprinting = char:GetAttribute("IsEXSprinting")
	local isCasting = char:GetAttribute("Casting")

	local stop = false

	if attacking and attack then
		stop = true
	end
	if swinging and swing then
		stop = true
	end
	if stunned and stun then
		stop = true
	end
	if isRagdoll and ragdoll then
		stop = true
	end
	if equipped and not isEquipped then
		stop = true
	end
	if blocking and isBlocking then
		stop = true
	end
	if Dodging and isDodging then
		stop = true
	end
	if Sprinting and isSprinting then
		stop = true
	end
	if EXSprint and isEXSprinting then
		stop = true
	end
	if casting and isCasting then
		stop = true
	end
	return stop
end

function module.CalculateCrit(DEX_Points)
	local roll = math.random(1, 100)

	local CritChance = BaseCritRate + (MaxCritRate - BaseCritRate) * (1 - math.exp(-k * DEX_Points))
	CritChance = CritChance * 100

	if roll <= CritChance then
		return true
	else
		return false
	end
end

function module.Ragdoll(char, ragdollTime)
	if char:GetAttribute("IsRagdoll") then
		return
	end
	-- Synchronous guard+set: same-frame double threads can't both slip past.
	char:SetAttribute("IsRagdoll", true)
	task.spawn(function()
		-- StatesViewer stamp (display-only, tick() base).
		char:SetAttribute("RagdollExpire", tick() + ragdollTime)
		task.wait(ragdollTime)
		char:SetAttribute("IsRagdoll", false)
		char:SetAttribute("Iframes", true)
		task.wait(0.6)
		char:SetAttribute("Iframes", false)
	end)
end
-- Delay-on-spend: every successful spend restarts the regen clock. Failures
-- (not enough stamina) never bump -- rejected inputs cost nothing.
local function BumpStamTimer(char)
	pcall(function()
		char:SetAttribute("StopTime_Stam", os.clock())
	end)
end

function module.ManageStamina(char, action, skillName)
    local Stamina = char:GetAttribute("Stamina")
    local Fail = false
    local plr = Players:GetPlayerFromCharacter(char)

	-- NPC ignore path: NPCs pay no Stamina costs, MF is their only resource.
	if not plr then return false end

    if action == "Dodge" then
        if Stamina >= 20 then
            Fail = false
            char:SetAttribute("Stamina", (Stamina - 20))
			BumpStamTimer(char)
			print(char:GetAttribute("Stamina"))
            return Fail
        else
            Fail = true
            print(char, "Did not have enough stamina to perform a dodge")
            return Fail
        end
    end

    if action == "Swing" then
        if Stamina >= 2 then
            Fail = false
            char:SetAttribute("Stamina", (Stamina - 2))
			BumpStamTimer(char)
            return Fail
        else
            Fail = true
            if plr then
                StaminaEvent:FireClient(plr, 10)
            end
            return Fail
        end
    end

    if action == "Skill" then
        local skillData = skillName and SkillInfo.getSkill(skillName)
        local rawCost = skillData and skillData.Costs and skillData.Costs.Stamina or 0
        -- Signed-costs guard: positive legacy values are costs, not heals.
        local cost = if rawCost < 0 then -rawCost else rawCost
        if cost ~= rawCost then
            warn(string.format("[Costs] legacy positive Stamina cost for %s, treating as %d", tostring(skillName), cost))
        end

        if Stamina >= cost then
            Fail = false
            char:SetAttribute("Stamina", (Stamina - cost))
			BumpStamTimer(char)
            return Fail
        else
            Fail = true
            if plr then
                StaminaEvent:FireClient(plr, 10)
            end
            return Fail
        end
    end

    if action == "Climb" then
        local cost = MovementData.Data.ClimbStaminaCost
        if Stamina >= cost then
            Fail = false
            char:SetAttribute("Stamina", (Stamina - cost))
			BumpStamTimer(char)
            return Fail
        else
            print(char, "Did not have enough stamina to climb")
            Fail = true
            return Fail
        end
    end

    if action == "DoubleJump" then
        local cost = MovementData.Data.DoubleJumpStaminaCost
        if Stamina >= cost then
            Fail = false
            char:SetAttribute("Stamina", (Stamina - cost))
			BumpStamTimer(char)
            return Fail
        else
            Fail = true
            if plr then
                StaminaEvent:FireClient(plr, 10)
            end
            return Fail
        end
    end

    -- Add ExSprint Tick Cost
    if action == "ExSprint" then
        if Stamina >= 5 then -- Change 5 to your preferred drain amount per tick
            Fail = false
            char:SetAttribute("Stamina", (Stamina - 5))
			BumpStamTimer(char)
            return Fail
        else
            Fail = true
            return Fail
        end
    end

    return Fail
end

local function BumpManaTimer(char)
	pcall(function()
		char:SetAttribute("StopTime_Mana", os.clock())
	end)
end

local function BumpMFTimer(char)
	pcall(function()
		char:SetAttribute("StopTime_MF", os.clock())
	end)
end
module.BumpMFTimer = BumpMFTimer

-- Overflow punish: flat extra seconds stacked onto StopTime_MF when a cast
-- overflows the MF cap (clamped, never blocks). Tune to taste.
local MF_OVERFLOW_PUNISH = 5

-- Signed costs: Costs = { Stamina = -15, Mana = -15, MF = +15 }.
-- Negative = spend, positive = fatigue gain (MF only). Atomic: validates
-- everything first, applies only on full pass, so a failed cast leaves all
-- pools untouched. Returns true on failure (could not afford / MF capped),
-- false on success -- same convention as ManageStamina.
-- Legacy guard: positive Stamina/Mana values warn and are treated as spends.
function module.ManageCosts(char, skillName)
	local skillData = skillName and SkillInfo.getSkill(skillName)
	local costs = skillData and skillData.Costs
	if not costs then
		return false
	end

	local plr = Players:GetPlayerFromCharacter(char)
	-- NPC path: Stamina/Mana pools don't exist on NPCs, but MF is their
	-- resource (npc.lua defaults) and SlashStorm (their cast) declares an
	-- MF cost. Validate + apply the MF delta only. Same convention:
	-- true = could not afford, false = charged.
	if not plr then
		local npcMF = char:GetAttribute("MF") or 0
		local npcMaxMF = char:GetAttribute("MaxMF") or 0
		local npcDMF = costs.MF or 0
		if npcDMF < 0 and npcMF < -npcDMF then
			return true
		end
		if npcDMF ~= 0 then
			if npcDMF > 0 and npcMF + npcDMF > npcMaxMF then
				char:SetAttribute("MF", npcMaxMF)
			else
				char:SetAttribute("MF", npcMF + npcDMF)
			end
			BumpMFTimer(char)
		end
		return false
	end

	local stamina = char:GetAttribute("Stamina") or 0
	local mana = char:GetAttribute("Mana") or 0
	local mf = char:GetAttribute("MF") or 0
	local maxMF = char:GetAttribute("MaxMF") or 0

	local dStam = costs.Stamina or 0
	local dMana = costs.Mana or 0
	local dMF = costs.MF or 0

	if dStam > 0 then
		warn(string.format("[Costs] legacy positive Stamina cost for %s, treating as %d", tostring(skillName), dStam))
		dStam = -dStam
	end
	if dMana > 0 then
		warn(string.format("[Costs] legacy positive Mana cost for %s, treating as %d", tostring(skillName), dMana))
		dMana = -dMana
	end

	-- Validate spends before touching anything. MF gains never block --
	-- overflow clamps to max and punishes the decay timer instead.
	if dStam < 0 and stamina < -dStam then
		if plr then StaminaEvent:FireClient(plr, 10) end
		return true
	end
	if dMana < 0 and mana < -dMana then
		if plr then StaminaEvent:FireClient(plr, 10) end
		return true
	end

	-- Apply + bump only touched pools.
	if dStam ~= 0 then
		char:SetAttribute("Stamina", stamina + dStam)
		BumpStamTimer(char)
	end
	if dMana ~= 0 then
		char:SetAttribute("Mana", mana + dMana)
		BumpManaTimer(char)
	end
	if dMF ~= 0 then
		if dMF > 0 and mf + dMF > maxMF then
			char:SetAttribute("MF", maxMF)
			BumpMFTimer(char)
			pcall(function()
				char:SetAttribute("StopTime_MF", os.clock() + MF_OVERFLOW_PUNISH)
			end)
		else
			char:SetAttribute("MF", mf + dMF)
			BumpMFTimer(char)
		end
	end

	return false
end

function module.RefundStamina(char, action)
	local plr = Players:GetPlayerFromCharacter(char)
	if not plr then return end 
	local Stamina = char:GetAttribute("Stamina")


	if action == "DodgeCancel" then
		char:SetAttribute("Stamina", (Stamina + 20))
	end

	if action == "Swing" then
		char:SetAttribute("Stamina", (Stamina + 2))
	end

	if action == "ExSprint" then
		-- Was `while Stamina >= drain` on a never-updated local: infinite loop
		-- spamming the same SetAttribute. Single write to the same end state.
		local current = char:GetAttribute("Stamina") or 0
		char:SetAttribute("Stamina", current % 5)
	end

end

function module.ManageMana(char, Skill)
	-- This is for when I start the spell and skill system fully
end

-- Flow bonus sync (client pushes via MovementEvent "FlowUpdate", stored here)
function module.SetFlowBonus(identifier, value)
	FlowBonuses[identifier] = value
end

function module.GetFlowBonus(identifier)
	return FlowBonuses[identifier]
end

-- Resolve the current flow bonus for a character.
-- Players use the client-synced value; NPCs read their (server-authoritative) Flow object.
-- Lazy-requires npc to avoid the Helpful <-> npc require cycle.
function module.GetCharFlowBonus(char)
	local plr = Players:GetPlayerFromCharacter(char)
	if plr then
		return FlowBonuses[plr] or 1
	end

	local npcModule = require(SSModules.Objects.npc)
	local npcObj = npcModule and npcModule.GetNpcFromCharacter(char)
	if npcObj and npcObj.MovementObj and npcObj.MovementObj.Flow then
		return npcObj.MovementObj.Flow.FlowBonus or 1
	end

	return 1
end

Players.PlayerRemoving:Connect(function(player)
	FlowBonuses[player] = nil
	-- Clean any character-based GlobalMultMods for this player's characters
	for char in pairs(GlobalMultMods) do
		if Players:GetPlayerFromCharacter(char) == player then
			GlobalMultMods[char] = nil
		end
	end
end)

return module
