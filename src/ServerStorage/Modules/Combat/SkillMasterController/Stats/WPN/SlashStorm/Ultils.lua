-- SlashStorm internals (skill-master restructure, astral-zigzag-dodge plan
-- A0). Folder triple: init.meta.json + init.lua + Ultils.lua. This half holds
-- what would otherwise be local to init.lua: service refs, constants, the
-- anim lookup, per-identifier ActiveStates and the two INTERNAL functions
-- (OnHit / SpawnHitbox). Public API stays on init.lua: start / stop -- the
-- only entries SkillMasterController.OnSkillCalled and SlashStormSpammer call.
local Ut = {}

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")

local SSModules = SS.Modules

local MuchachoHitbox = require(SSModules.Hitboxes.MuchachoHitbox)
local Helpful = require(SSModules.Other.Helpful)
local StatFormulas = require(RS.Modules.Other.StatFormulas)
local WeaponStats = require(SSModules.Dictionaries.WeaponStats)
local PassiveManger = require(SSModules.Combat.PassiveManger)
local NpcModule = require(SSModules.Objects.npc)
-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
local VFX = require(RS.Modules.Net.VFX)
local Net = require(RS.Modules.Net.NetworkModule)
local SoundsModule = require(RS.Modules.Combat.SoundsModule)
local WeaponSounds = SoundService.SFX.Weapons

Ut.SKILL_NAME = "SlashStorm"
-- Base cooldown lives in SkillInfo (SlashStorm.Cooldown); resolved via CooldownManager.
Ut.TARGET_INTERVAL = 0.1
Ut.HITBOX_SIZE = Vector3.new(5, 5, 5)
Ut.DURATION_CAP = 4
Ut.WINDUP_FALLBACK = 0.2

local SkillsAnimations = RS.Animations:FindFirstChild("Skills")
local WPNAnimations = SkillsAnimations and SkillsAnimations:FindFirstChild("WPN")
Ut.SlashStormAnim = WPNAnimations and WPNAnimations:FindFirstChild("SlashStorm")

Ut.ActiveStates = {}

function Ut.OnHit(char, npc, state, hit, humanoid)
	if not humanoid then
		return
	end
	local eChar = humanoid.Parent
	if not eChar or eChar == char or not eChar:IsDescendantOf(workspace) then
		return
	end
	if humanoid.Health <= 0 then
		return
	end

	if state.targetCooldowns[eChar] and tick() - state.targetCooldowns[eChar] < Ut.TARGET_INTERVAL then
		return
	end
	state.targetCooldowns[eChar] = tick()

	local HRP = char:FindFirstChild("HumanoidRootPart")
	if not HRP then
		return
	end

	local currentWeapon = char:GetAttribute("CurrentWeapon")
	local weaponData = WeaponStats.getStats(currentWeapon)
	local Enpc = NpcModule.GetNpcFromCharacter(eChar)

	-- Damage computed BEFORE the status check: CheckForStatus's 4th arg is
	-- the damage used for block chip, and weaponData.BlockDmg here was a
	-- typo (posture stat feeding chip maths). HitService passes the real
	-- damage -- same shape now.
	local WPN_Points = StatFormulas.GetStat(char, "WPN", npc and npc.WPN)
	local P_eff = StatFormulas.WeaponPoints(WPN_Points)
	local damage = math.ceil(weaponData.Damage + P_eff * ((weaponData.Damage / 1000) * weaponData.Scaling))

	-- Storm hits skip hypr-parry checks (multi-hit must not feed hypr);
	-- armour falls through (damage still lands, storm applies no stun anyway).
	local stop, result = Helpful.CheckForStatus(
		eChar,
		char,
		Enpc,
		damage,
		HRP.CFrame,
		{ CheckHyprParry = false }
	)
	if stop and result ~= "HyprArmoured" and result ~= "SuperArmoured" then
		return
	end

	-- Skill landing hook: PassiveManger owns crit/element maths + tagging.
	-- The `already` flag lets Time/Astral branches deal damage themselves.
	-- Combat OBJECTS resolve here, not raw Player instances (landedCore
	-- reads .Element/.Player/stat fields -- a Player would silently skip
	-- every element branch). Same lazy-require shape as HitService's
	-- Normal_Hitbox: Objects.plr is required inside this function because a
	-- top-level require here can cycle (plr -> CombatHelper -> ...).
	local plrModule = require(SSModules.Objects.plr)
	local attackerPlr = Players:GetPlayerFromCharacter(char)
	local attackerObj = attackerPlr and plrModule.GetPLRFromPlayer(attackerPlr) or npc
	local defenderPlr = Players:GetPlayerFromCharacter(eChar)
	local defenderObj = defenderPlr and plrModule.GetPLRFromPlayer(defenderPlr) or Enpc
	local finalDamage, _, alreadyDealt, hitConnected =
		PassiveManger.OnSkillLanded(attackerObj, defenderObj, damage, Ut.SKILL_NAME)
	if not alreadyDealt then
		Helpful.DamageDealer(eChar, finalDamage)
	end

	-- Hit feedback only when the hit CONNECTED. hitConnected is false only
	-- when the defender negated it (Time dodge) -- PlayDodgerAnim has
	-- already fired the dodge reaction on them, so blood + impact sound
	-- here would read as a hit that never landed. Karma deferral keeps it
	-- true (the damage is real, just deferred), so DoT'd hits still read.
	if hitConnected then
		Net.CombatEffects({
			effect = RS.Effects.Combat.Blood,
			cframe = hit.CFrame,
			destroytime = 3,
		}, hit.CFrame)
		SoundsModule.PlaySound(WeaponSounds[currentWeapon].Combat.Hit, eChar:FindFirstChild("Torso") or hit)
	end
end

function Ut.SpawnHitbox(char, npc, state)
	if not state.active or state.cleaned then
		return
	end
	if not char.Parent then
		return
	end

	local HRP = char:FindFirstChild("HumanoidRootPart")
	if not HRP then
		return
	end

	local hitbox = MuchachoHitbox.CreateHitbox()
	state.hitbox = hitbox

	hitbox.DetectionMode = "ConstantDetection"
	hitbox.CFrame = HRP
	hitbox.Size = Ut.HITBOX_SIZE
	hitbox.Visualizer = true
	hitbox.AutoDestroy = false
	hitbox.Offset = CFrame.new(0, 0, -2.3)

	local params = OverlapParams.new()
	params.FilterDescendantsInstances = { char }
	params.FilterType = Enum.RaycastFilterType.Exclude
	hitbox.OverlapParams = params

	hitbox.Touched:Connect(function(hit, humanoid)
		Ut.OnHit(char, npc, state, hit, humanoid)
	end)

	hitbox:Start()
end

return Ut
