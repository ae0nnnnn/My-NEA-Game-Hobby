local Scythe = {}
Scythe.__index = Scythe
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local SSModules = SS.Modules
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local WeaponStats = require(SSModules.Dictionaries.WeaponStats)
local ServerTypes = require(SSModules.ServerTypes)

local Config = {
	MaxDurability = 100,
	Archetype = "Heavy", -- Scythe archetype (WeaponStats.LevelDmg["Heavy"])
	BlockDmg = 25,
	DamageType = {
		Elem = nil,
		Phys = "Slash",
	},
	SwingReset = 0.28,
	SwingFade = 0.25,
	BonusSubStats = {
		PhysPEN = 0,
		MagicPEN = 0,
		PhysArmour = 0,
		MagicArmour = 0,
		MaxStamina = 0,
		MaxMana = 0,
		MaxMF = 0,
		CritRate = 0,
		CritDmg = 0,
		LuckBonus = 0,
		SpeedBonus = 0,
	},
	Assets = {
		Animations = {
			Blink = nil, -- not in studio
			Blocked = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.Blocked, -- stolen from ShootingStar (no Scythe anim set exists)
			Blocking = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.Blocking,
			Idle = RS.Animations.Weapons.WeaponBases.Scythe.Main.Idle,
			UnEquip = RS.Animations.Weapons.WeaponBases.Scythe.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.WeaponBases.Scythe.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.WeaponBases.Scythe.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.WeaponBases.Scythe.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.WeaponBases.Scythe.Combat.Swing1,
				["2"] = RS.Animations.Weapons.WeaponBases.Scythe.Combat.Swing2,
				["3"] = RS.Animations.Weapons.WeaponBases.Scythe.Combat.Swing3,
				["4"] = RS.Animations.Weapons.WeaponBases.Scythe.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.WeaponBases.Scythe.Hit.Hit1,
				["2"] = RS.Animations.Weapons.WeaponBases.Scythe.Hit.Hit2,
				["3"] = RS.Animations.Weapons.WeaponBases.Scythe.Hit.Hit3,
				["4"] = RS.Animations.Weapons.WeaponBases.Scythe.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Scythe.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.InAir.W,
						A = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.InAir.A,
						S = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.InAir.S,
						D = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.W,
						A = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.A,
						S = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.S,
						D = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.D,
						None = RS.Animations.Weapons.WeaponBases.Scythe.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.WeaponBases.Scythe.Main.Equip, -- stolen from ShootingStar (no Scythe SFX exists)
			UnEquip = SoundService.SFX.Weapons.WeaponBases.Scythe.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.WeaponBases.Scythe.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.WeaponBases.Scythe.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.WeaponBases.Scythe.Combat.Hit,
			Parry = SoundService.SFX.Weapons.WeaponBases.Scythe.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.WeaponBases.Scythe.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.WeaponBases.Scythe.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.WeaponBases.Scythe.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.WeaponBases.Scythe.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.Scythe.Swing.Swing1, -- Scythe's own VFX
				["2"] = RS.Effects.Weapons.Scythe.Swing.Swing2,
				["3"] = RS.Effects.Weapons.Scythe.Swing.Swing3,
				["4"] = RS.Effects.Weapons.Scythe.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.WeaponBase.Scythe.HoldingWeaponWeld, -- stolen from ShootingStar (no Scythe welds exist)
			IdleWeaponWeld = RS.Welds.Weapons.WeaponBase.Scythe.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = nil, -- bases (aside from Fists) have no model
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}



local function ReturnBaseDmg(obj: ServerTypes.WeaponEntry): number?
	local dmg = nil
    local lvl = obj.WeaponLevel
	if not lvl or lvl > 11 or lvl <= 0 then
		return dmg
	end
	dmg = WeaponStats.LevelDmg[Config.Archetype][lvl]
	return dmg
end

function Scythe.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local self = (setmetatable({}, Scythe) :: any) :: ServerTypes.Resonator
	self.BaseDamage = ReturnBaseDmg(Entry)
	WeaponModule.ApplyConfig(self, Config)
	self.WeaponLevel = Entry.WeaponLevel or 1
    self.Durability = Entry.Durability or Config.MaxDurability
	self.Proficiency = Entry.Proficiency or nil
	self.ProficiencyLevel = Entry.ProficiencyLevel or nil
	return self
end

function Scythe:ReturnDmg() :number
    local dmg = nil
    local lvl = self.WeaponLevel
	local broken = (self.Durability == 0)
	if not lvl or lvl > 11 or lvl <= 0 then
		return dmg
	end
	dmg = WeaponStats.LevelDmg[Config.Archetype][lvl]
	if broken then
		dmg = dmg / 2
		return dmg
	end
	return dmg
end

function Scythe:WeaponArt() end

function Scythe:Taunt() end

function Scythe:OnM1Hit() end

return Scythe
