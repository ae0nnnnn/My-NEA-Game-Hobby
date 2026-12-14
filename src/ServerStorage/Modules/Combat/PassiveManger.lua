local PassiveManger = {}
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules
local RSModules = RS.Modules

local CombatTagService = require(SSModules.Combat.CombatTagService)
local HelpfulModule = require(SSModules.Other.Helpful)
local StatFormulas = require(RSModules.Other.StatFormulas)
local SkillInfo = require(SSModules.Dictionaries.SkillInfo)
local VFX = require(RSModules.Net.VFX)
local Net = require(RSModules.Net.NetworkModule)
local Combat = require(RSModules.Net.Combat)

local WeaponsAnimations = RS.Animations.Weapons

-- Dodge-react on the DODGER -- the char that got hit, never the one that
-- swung. Mirrors HitService.Normal_Hitbox's `defenderDodges` block, but
-- HitService owns the M1 path (it picks dodge-anim vs hit-react there) and
-- skills bypass HitService entirely, so skill negates call THIS instead.
--
-- TwinSpears ships Dodge1..Dodge4, so pick one at random and stop the
-- Dodge* already playing first -- the anims are a frame long, so
-- kill-and-repick stays clean even at SlashStorm's 0.1s tick rate and two
-- negates can never overlap. Gated on the defender actually holding
-- charges: no dodges = no anim (the negate itself still happened -- that
-- decision lives in landedCore, not here).
local function PlayDodgerAnim(dodgerChar: Model, dodgeCount: number)
	if dodgeCount <= 0 then
		return
	end
	local humanoid = dodgerChar:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	-- Index the folder chain -- FindFirstChild takes no dot-paths.
	local folder: Instance? = WeaponsAnimations:FindFirstChild("TwinSpears")
	folder = folder and folder:FindFirstChild("Dodge")
	if not folder then
		return
	end
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if track.Animation and track.Animation.Name:match("^Dodge%d+$") then
			track:Stop()
			track:Destroy()
		end
	end
	local anim = folder:FindFirstChild("Dodge" .. math.random(1, 4))
	if anim then
		animator:LoadAnimation(anim):Play()
		local dodgerHRP = dodgerChar:FindFirstChild("HumanoidRootPart") :: BasePart?
		if dodgerHRP then
			Net.AfterImage({ char = dodgerChar, anim = anim }, dodgerHRP.CFrame)
		end
	end
end

-- Maths Contants
local p = 2.0 -- Soft Cap Exponent for Crit Dmg
local BaseCritDmg = 1.5 -- Base Crit Dmg Multiplier
local MaxBonus = 1.7 -- Max Crit Dmg Multiplier

local CritDropoffRate = 0.02
local BaseCritRate = 0.15 -- In %
local MaxCritRate = 0.45 -- Max Crit from DEX

local function CalcCrit(DEX: number)
	local roll = math.random(1, 100)

	local CritChance = BaseCritRate + (MaxCritRate - BaseCritRate) * (1 - math.exp(-CritDropoffRate * DEX))
	CritChance = CritChance * 100

	if roll <= CritChance then
		return true
	else
		return false
	end
end

-- Multi-hit element-proc gate. SlashStorm ticks every 0.1s per target; if
-- Time dodge-bank consumption or Karma application ran per tick, one storm
-- would chew a defender's whole dodge bank and cap Karma (50) instantly.
-- Weak keys so dead combat objects GC out of the gate table.
local procGate: { [any]: { [string]: number } } = setmetatable({}, { __mode = "k" })

-- One active Karma DoT loop per defender: the loop drains the shared Karma
-- attribute as fuel, so concurrent loops would race each other for the same
-- pool (and a single storm cast could otherwise stack N loops).
local karmaLoopActive: { [any]: boolean } = setmetatable({}, { __mode = "k" })

-- Pending Karma damage (what the defender still stands to lose) lives in an
-- ATTRIBUTE, not a side table: each attacker banks its own slice in
-- Element:GetState(attackerChar).KarmaDamage[defenderKey] (Mode2 R detonates
-- that later), but
-- the health bar needs the SUM across every attacker on this defender, and
-- the attribute is that sum -- written only here, read-modify-write with no
-- yield in between, so it cannot interleave. A respawn builds a fresh Model
-- with no attribute, so a new life starts at 0 with nothing stale to clear.
local function bumpPendingKarma(defenderChar: Model, delta: number)
	local total = math.max(0, (defenderChar:GetAttribute("PendingKarma") or 0) + delta)
	defenderChar:SetAttribute("PendingKarma", total)
end

local function _allowProc(defenderObj, key: string, interval: number?): boolean
	if not interval or interval <= 0 then
		return true
	end
	local byDefender = procGate[defenderObj]
	if not byDefender then
		byDefender = {}
		procGate[defenderObj] = byDefender
	end
	local now = tick()
	local last = byDefender[key]
	if last and now - last < interval then
		return false
	end
	byDefender[key] = now
	return true
end

type LandedOpts = {
	-- M1: always true (DEX crit is the M1 identity). Skills opt in via
	-- SkillInfo.CanCrit; nil counts as false -- an entry that forgets the
	-- field must never silently crit.
	canCrit: boolean,
	-- SkillInfo.ProcInterval for Multi skills; nil = proc on every call (M1).
	procInterval: number?,
	-- Skill name for gate keying; nil for M1.
	skill: string?,
	-- SkillInfo.HitType of the incoming skill ("Multi" | "Single" | nil).
	-- nil (M1 or unregistered skill) = single: dodge charges apply.
	-- "Multi" = free negate (Time rework 2026-11-02): no charge cost, no gate.
	hitType: string?,
}

-- Shared landed-hit body for M1 and skills. ONE copy of the element/crit
-- maths on purpose -- duplicated Time/Astral logic WILL drift (same disease
-- as the ClientTypes type-sync rule). Returns (finalDamage, isCrit,
-- damageAlreadydealt, hitConnected): the CALLER applies damage only when
-- the third value is false; the fourth is false only when the defender
-- negated the hit (Time dodge) and gates M1 resource refunds in HitService.
local function landedCore(attackerObj, defenderObj, damage, STAT_POINTS, opts: LandedOpts)
	--[[
    attackerObj - the PLR/NPC object that landed the attack
    defenderObj - the PLR/NPC object that got hit
    damage - the damage that was dealt from base sclaing
    STAT_POINTS - DEX/WPN/SPT of the character that landed the attack
    --]]

	if not attackerObj or not defenderObj then
		return damage, false, false, true
	end

	local attackerChar = attackerObj.Character
	local defenderChar = defenderObj.Character
	if not attackerChar or not defenderChar then
		return damage, false, false, true
	end

	local DEX_Points = STAT_POINTS.DEX
	local AttackerElement = attackerObj.Element and attackerObj.Element.Name
	local DefenderElement = defenderObj.Element and defenderObj.Element.Name
	local Attacker_Second_ModeCheck = attackerChar:GetAttribute("Mode2")
	local Defender_Second_ModeCheck = defenderChar:GetAttribute("Mode2")
	local DamageModifiers = 10
	local TotalRes = 0.25
	local isCrit = false
	local CritDmgMult = BaseCritDmg + (MaxBonus - BaseCritDmg) * (DEX_Points / 99) ^ p
	local Attack_Dodged = false
	local damageAlreadydealt = false
	-- 4th-return bookkeeping: false only when the defender negated the hit
	-- (Time dodge branch below); damage deferral (Karma DoT) leaves it true.
	local hitConnected = true
	-- hitType determines how Time dodge interacts: "Multi" = free negate
	-- (no charge cost), nil/"Single" = consume charges per hit.
	-- proc gate no longer needed for dodge (free on Multi); retained for
	-- potential future Karma application gating.
	local hitType = opts.hitType

	local MultipliedDamage = damage * (1 + DamageModifiers / 100)
	MultipliedDamage = MultipliedDamage * (1 - TotalRes)

	-- CritTest is the debug override and always wins; otherwise crit is
	-- opt-in per source (M1: yes, skills: SkillInfo.CanCrit == true).
	if attackerChar:GetAttribute("CritTest") then
		isCrit = true
	elseif opts.canCrit then
		isCrit = CalcCrit(DEX_Points)
		print(isCrit)
	else
		isCrit = false
	end

	if isCrit then
		MultipliedDamage = MultipliedDamage * CritDmgMult
	end

	-- TIME DEFENDER: Mode2 active.
	-- Single hits (M1, single-hit skills): consume dodge charges, negate damage.
	-- Multi hits (HitType = "Multi"): FREE negate — no charge cost, no gate.
	if DefenderElement == "Time" then
		print("If there was a passive for mode 1 it would be here")
		if Defender_Second_ModeCheck then

			-- Resolve defender's element object for dodge count
			local DodgeCounter = 0
			if defenderObj.Element and defenderObj.Element.Name == "Time" then
				local defState = defenderObj.Element:GetState(defenderChar)
				DodgeCounter = defState and defState.Dodges or 0
			end

			-- Multi = free negate: dodge all ticks without spending charges.
			if hitType == "Multi" then
				MultipliedDamage = 0
				CombatTagService.TagCombat(defenderChar, attackerChar)
				HelpfulModule.DamageDealer(defenderChar, MultipliedDamage)
				Attack_Dodged = true
				damageAlreadydealt = true
				hitConnected = false
				-- Skill path only: HitService already animates M1 negates in
				-- Normal_Hitbox (dodge-anim vs hit-react), so firing here too
				-- would restart the same track and double the AfterImage.
				if opts.skill then
					PlayDodgerAnim(defenderChar, DodgeCounter)
				end
			-- Single = consume charges (old behavior).
			elseif DodgeCounter > 0 then
				MultipliedDamage = 0
				local defState = defenderObj.Element and defenderObj.Element:GetState(defenderChar)
				if defState then
					defState.Dodges = math.max(0, DodgeCounter - 1)
				end
				CombatTagService.TagCombat(defenderChar, attackerChar)
				HelpfulModule.DamageDealer(defenderChar, MultipliedDamage)
				Attack_Dodged = true
				damageAlreadydealt = true
				hitConnected = false
				if opts.skill then
					PlayDodgerAnim(defenderChar, DodgeCounter)
				end
			else
				HelpfulModule.DamageDealer(defenderChar, MultipliedDamage)
				damageAlreadydealt = true
			end
		end
	end

	-- TIME ATTACKER: Mode2 active.
	-- NEW KARMA SYSTEM (2026-11-02 rework): attacks land NORMALLY (damageAlreadydealt = false),
	-- but KarmaDamage accumulates as ADDITIONAL damage based on original hit + current Karma.
	-- KarmaDamage banks against the defender (separate per attacker) and speeds up.
	-- If Karma runs out before KarmaDamage is depleted, KarmaDamage wipes and restarts.
	-- The attacker's per-char element state stores KarmaDamage keyed by defender; Mode2 R will detonate later.
	if AttackerElement == "Time" then
		print("If there was a passive for mode 1 it would be here")
		if Attacker_Second_ModeCheck and not Attack_Dodged then
			local Karma = defenderChar:GetAttribute("Karma")
			defenderChar:SetAttribute("Karma", math.min(Karma + 5, 50))

			-- Compute KarmaDamage for this hit: base on incoming damage + Karma scaling.
			-- Rebalanced 2026-11-07 (user): 0.2 * (1 + Karma / 50) = 20-40% of the
			-- hit banked again. Was (1 + Karma / 50) = 100-200% -- far too strong.
			local karmaDmg = math.floor(MultipliedDamage * 0.2 * (1 + Karma / 50))

			-- Store per-defender on the attacker's per-char element state
			-- (A2 refactor: was attackerObj.Element.Data.KarmaDamage).
			local atkElement = attackerObj.Element
			local atkState = atkElement and atkElement:GetState(attackerChar)
			if atkState then
				if not atkState.KarmaDamage then
					atkState.KarmaDamage = {}
				end
				local defenderKey = defenderObj.Player and ("PLR_" .. defenderObj.Player.UserId) or ("NPC_" .. tostring(defenderObj))
				local existing = atkState.KarmaDamage[defenderKey] or 0
				atkState.KarmaDamage[defenderKey] = existing + karmaDmg
				bumpPendingKarma(defenderChar, karmaDmg)

				-- If defender had no active Karma loop, start one that burns KarmaDamage.
				-- Loop deals KarmaDamage as additional damage over time.
				if not karmaLoopActive[defenderObj] then
					karmaLoopActive[defenderObj] = true
					local TargetHum = defenderChar.Humanoid

					task.spawn(function()
						local ok, err = pcall(function()
							while true do
								-- Loop condition: Karma > 0 AND KarmaDamage > 0 for this attacker.
								Karma = defenderChar:GetAttribute("Karma")
								-- Live re-read each tick, as before: the state entry is
								-- wiped by the attacker's Destory, and that ends the loop.
								local liveState = atkElement and atkElement:GetState(attackerChar)
								local currentKarmaDmg = liveState and liveState.KarmaDamage and liveState.KarmaDamage[defenderKey] or 0

								if Karma <= 0 or currentKarmaDmg <= 0 or not TargetHum or TargetHum.Health <= 0 then
									break
								end

								-- Tick rate based on Karma stage (same as old).
								local tickRate = 3
								if Karma > 33 then
									tickRate = 1
								elseif Karma > 16 then
									tickRate = 2
								end

								-- Deal a chunk of KarmaDamage each tick.
								local dotDamage = math.min(3, currentKarmaDmg)
								HelpfulModule.DamageDealer(defenderChar, dotDamage)

								-- Burn Karma and KarmaDamage.
								Karma = math.max(0, Karma - (2 * tickRate))
								defenderChar:SetAttribute("Karma", Karma)
								-- currentKarmaDmg > 0 guarantees both exist (checked above)
								if liveState and liveState.KarmaDamage then
									liveState.KarmaDamage[defenderKey] = currentKarmaDmg - dotDamage
								end
								bumpPendingKarma(defenderChar, -dotDamage)

								task.wait(tickRate)
							end
						end)

						-- WIPE RULE, enforced on EVERY exit instead of only at the
						-- bottom of the loop: if Karma ran out before the bank
						-- emptied the remainder is forfeit, and the next hit starts
						-- collecting from zero. The old in-loop check missed the
						-- top-of-loop break -- Karma hitting 0 there, or the target
						-- dying -- which left a live bank that would be burned
						-- against the defender's NEXT life (Karma resets to 0 on
						-- spawn, so the leftover would still fire on the first hit).
						local exitState = atkElement and atkElement:GetState(attackerChar)
						local bank = exitState and exitState.KarmaDamage
						local remaining = bank and bank[defenderKey] or 0
						if remaining > 0 then
							bank[defenderKey] = 0
							bumpPendingKarma(defenderChar, -remaining)
						end

						karmaLoopActive[defenderObj] = nil
						if not ok then
							warn("[PassiveManger] KarmaDamage loop failed:", err)
						end
					end)
				end
			end
		end
	end

	if AttackerElement == "Astral" then
		print("If there was a passive for mode 1 it would be here")
		if Attacker_Second_ModeCheck then
			local SPT = STAT_POINTS.SPT
			local SPT_Bonus = 1
			local SPTScalingFactor = 0.01
			SPT_Bonus = 1 + (SPT * SPTScalingFactor)

			damage = damage * SPT_Bonus

			MultipliedDamage = damage * (1 + DamageModifiers / 100)
			MultipliedDamage = MultipliedDamage * (1 - TotalRes)

			if attackerChar:GetAttribute("CritTest") then
				isCrit = true
			elseif opts.canCrit then
				isCrit = CalcCrit(DEX_Points)
				print(isCrit)
			else
				isCrit = false
			end

			if isCrit then
				MultipliedDamage = MultipliedDamage * CritDmgMult
			end
		end
	end

	-- 4th value: hitConnected = false only when the defender negated the hit
	-- (Time dodge). Damage deferral (Karma DoT) keeps it true -- the attack
	-- connected, so M1 resource refunds still apply (HitService gates on it).
	return MultipliedDamage, isCrit, damageAlreadydealt, hitConnected
end

-- Light-attack landing hook (call site: HitService.Normal_Hitbox, which
-- also owns the M1-only stam/mana/MF resource returns -- those deliberately
-- do NOT live in landedCore: per-tick refunds off a held skill would be
-- infinite stamina).
function PassiveManger.M1LandedPassive(attackerObj, defenderObj, damage, STAT_POINTS) -- This refers to when a light attack lands on char
	return landedCore(attackerObj, defenderObj, damage, STAT_POINTS, { canCrit = true })
end

-- Defence-resolution hook (call site: Helpful.CheckForStatus -- the one
-- place every attacker path (M1, SlashStorm, future skills) resolves
-- defence through, so skill files never call this themselves). Chars in,
-- not objects: the call site holds chars (same reasoning as DodgeLanded
-- below).
--
-- Reactive-only by design: chip and posture were already applied inside
-- BlockModule before this runs, so there is no return value -- a passive
-- that wanted to modify chip would have to thread through Blocking's own
-- maths, a balance surface we are not opening here.
--
-- intent = the attacker's intent at resolution time ("SlashStorm",
-- "Swing", ...) so passives can branch on which skill was absorbed.
-- Element reads need the PLR/NPC objects: resolve them LAZILY (pcall) when
-- the first real passive needs them -- this module must not top-level
-- require Objects.plr/npc (npc -> HitService -> PassiveManger cycle).
local DEFENCE_RESULTS: { [string]: boolean } = {
	Parried = true,
	["Hypr-Parried"] = true,
	Blocked = true,
	GuardBroken = true,
	Dodged = true,
}

function PassiveManger.DefensivePassive(
	attackerChar: Model?,
	defenderChar: Model?,
	result: string?,
	_incomingDamage: number?,
	_intent: string?
)
	if not attackerChar or not defenderChar or not result then
		return
	end
	if not attackerChar.Parent or not defenderChar.Parent then
		return
	end
	-- Allowlist: BlockModule also yields degenerate strings ("WasHit" =
	-- posture overcap, "Missed" = nil-guard) that are NOT defence successes
	-- and must not proc passives.
	if not DEFENCE_RESULTS[result] then
		return
	end

	-- incomingDamage / intent unused for now: passives land here as they
	-- are written (resolve objects lazily, see doc block above).

	-- Passives go here. NOTE for Multi skills (HitType = "Multi", e.g.
	-- SlashStorm): this hook fires once per 0.1s tick against a held
	-- hitbox, exactly as often as chip would. Rate-limit any proc with
	-- allowProc(defenderChar, intent, interval) -- intent arrives above
	-- so the skill name is already in hand.
end

function PassiveManger.DodgeLanded(dodgerChar: Model?, attackerChar: Model?)
	-- A successful dodge mints momentum exactly like a parry/block: tagging
	-- is the only writer of FightingMomentum. Chars (not objects) because the
	-- call site holds chars; the players-only gate lives in TagCombat itself.
	if not dodgerChar or not attackerChar then
		return
	end
	if not dodgerChar.Parent or not attackerChar.Parent then
		return
	end
	CombatTagService.TagCombat(dodgerChar, attackerChar)
end

-- Punish-mark read contract (pass §3): PostDodgeSwing is "Spot" | "Manual" |
-- nil, copied at swing start from the banked PostDodgeMark (whiff wastes it)
-- and cleared in CombatHelper.cleanupSwing. Talent procs read it here.
function PassiveManger.GetPostDodgeSwing(char)
	if not char then
		return nil
	end
	local swing = char:GetAttribute("PostDodgeSwing")
	if swing == "Spot" or swing == "Manual" then
		return swing
	end
	return nil
end

-- Dodge-CAST hook (call site: MovementServer's "Dodge" action, which used to
-- inline the Astral/Mode2 afterimage check itself). Single choke point for
-- everything that should fire the MOMENT a dodge is cast -- talents that
-- overwrite the dodge mechanic (replace the ghost trail, add on-cast procs)
-- branch HERE instead of editing MovementServer. Server-side only: the
-- afterimage itself is a VFX broadcast, but anything authoritative (iframe
-- grants, stat bumps) belongs in this hook too.
-- B5 (append-only): dodgeKind is "air" | "ground" | "spot", computed by
-- MovementServer from its authoritative airborne check + the missing client
-- peak. It rides the ByteNet Net/Combat.InformClientSkill packet as
-- Info.Kind so the client consumer can tell air-W / ground-W / spot apart;
-- legacy senders never come through here and the consumer reads nil.
-- skill-event refactor step 5 (2026-11-14; ByteNet migration 2026-11-26):
-- fires Combat.InformClientSkill.sendToAll{ Caster, MovesetName="Astral",
-- SkillName="Dodge", Info={Kind} } -> ClientSkillManager ->
-- SkillMaster.DispatchMoveset -> Astral.Dodge(char, Info). The old
-- Events.VFX ("AfterImage", char, nil, "AstralDodge", kind) broadcast is
-- deleted; neutral type == nil afterimages ride Net/VFX.AfterImage
-- (Stage 1 ByteNet migration).
-- isBoost (2026-11-25): hold Q = boost dodge (full VFX), tap Q = regular
-- dodge (distance only, no clones/wash/glass). Only fire for boost.
function PassiveManger.OnDodgeCast(char: Model?, dodgeKind: string?, isBoost: boolean?)
	if not char then
		return
	end
	if not isBoost then
		return
	end
	if char:GetAttribute("Element") == "Astral" and char:GetAttribute("Mode2") then
		Combat.InformClientSkill.sendToAll({
			Caster = char,
			MovesetName = "Astral",
			SkillName = "Dodge",
			Info = {
				Kind = dodgeKind,
			}
			
		})
	end
end

function PassiveManger.BackStabPassive(_attackerObj, _defenderObj, _damage) -- This refers to when an object lands a backstab attack
end

-- Skill landing hook (call site: each skill's OnHit INSTEAD of a direct
-- Helpful.DamageDealer -- skills bypass HitService entirely, so unlike the
-- defence side there is no shared choke point to hook).
--
-- The `skill` param is the skill NAME (the open question the old stub
-- comment left): SkillInfo.getSkill resolves CanCrit / ProcInterval / HitType
-- inside, so skill files pass a string and nothing else -- no metadata plumbing.
--
-- Returns the M1LandedPassive shape so skill call sites read exactly like
-- HitService's (the 4th value, hitConnected, is M1/HitService-only -- skills
-- have no resource refunds to gate):
--   local dmg, isCrit, already = PassiveManger.OnSkillLanded(...)
--   if not already then Helpful.DamageDealer(eChar, dmg) end
function PassiveManger.OnSkillLanded(attackerObj, defenderObj, damage, skill: string)
	if not attackerObj or not defenderObj then
		return damage, false, false, true
	end
	local attackerChar = attackerObj.Character
	local defenderChar = defenderObj.Character
	if not attackerChar or not defenderChar then
		return damage, false, false, true
	end

	local skillData = SkillInfo.getSkill(skill)

	-- Stats live HERE, not at the call site: crit needs DEX and Astral needs
	-- SPT, and skill modules only ever compute WPN. `.Player` marks a player
	-- object (set in plr.new); NPC objects pass their own stat fields --
	-- the same npc-or-nil dance HitService does for GetStat's 3rd arg.
	local npcStats = if attackerObj.Player then nil else attackerObj
	local STAT_POINTS = {
		DEX = StatFormulas.GetStat(attackerChar, "DEX", npcStats and npcStats.DEX),
		WPN = StatFormulas.GetStat(attackerChar, "WPN", npcStats and npcStats.WPN),
		SPT = StatFormulas.GetStat(attackerChar, "SPT", npcStats and npcStats.SPT),
	}

	-- Tag both ways: skills previously skipped tagging on clean hits, so a
	-- landed storm never tinted FightingMomentum. NO MovementEvent "HitLanded"
	-- remote here on purpose: that remote is what mints client flow, and a
	-- 0.1s tick would farm it. (Momentum split of duties: attribute = tag's
	-- job, flow number = targeted remote's.)
	CombatTagService.TagCombat(attackerChar, defenderChar)
	CombatTagService.TagCombat(defenderChar, attackerChar)

	return landedCore(attackerObj, defenderObj, damage, STAT_POINTS, {
		-- nil CanCrit = false: an un-annotated skill must never silently crit.
		canCrit = skillData ~= nil and skillData.CanCrit == true,
		procInterval = skillData and skillData.ProcInterval,
		skill = skill,
		hitType = skillData and skillData.HitType,
	})
end

return PassiveManger
