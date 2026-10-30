local Spear = {}
Spear.__index = Spear
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local SSModules = SS.Modules
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local WeaponStats = require(SSModules.Dictionaries.WeaponStats)
local ServerTypes = require(SSModules.ServerTypes)

local Config = {
	MaxDurability = 100,
	Archetype = "Med", -- Spear archetype (WeaponStats.LevelDmg["Med"])
	BlockDmg = 12,
	DamageType = {
		Elem = nil,
		Phys = "Slash",
	},
	SwingReset = 0.2,
	SwingFade = 0.2,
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
			Blocked = RS.Animations.Weapons.WeaponBases.Spear.Blocking.Blocked, -- stolen from TwinSpears (no Spear anim set exists)
			Blocking = RS.Animations.Weapons.WeaponBases.Spear.Blocking.Blocking,
			Idle = RS.Animations.Weapons.WeaponBases.Spear.Main.Idle,
			UnEquip = RS.Animations.Weapons.WeaponBases.Spear.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.WeaponBases.Spear.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.WeaponBases.Spear.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.WeaponBases.Spear.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.WeaponBases.Spear.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.WeaponBases.Spear.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.WeaponBases.Spear.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.WeaponBases.Spear.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.WeaponBases.Spear.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.WeaponBases.Spear.Combat.Swing1,
				["2"] = RS.Animations.Weapons.WeaponBases.Spear.Combat.Swing2,
				["3"] = RS.Animations.Weapons.WeaponBases.Spear.Combat.Swing3,
				["4"] = RS.Animations.Weapons.WeaponBases.Spear.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.WeaponBases.Spear.Hit.Hit1,
				["2"] = RS.Animations.Weapons.WeaponBases.Spear.Hit.Hit2,
				["3"] = RS.Animations.Weapons.WeaponBases.Spear.Hit.Hit3,
				["4"] = RS.Animations.Weapons.WeaponBases.Spear.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Spear.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.WeaponBases.Spear.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.WeaponBases.Spear.Dodging.InAir.W,
						A = RS.Animations.Weapons.WeaponBases.Spear.Dodging.InAir.A,
						S = RS.Animations.Weapons.WeaponBases.Spear.Dodging.InAir.S,
						D = RS.Animations.Weapons.WeaponBases.Spear.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.WeaponBases.Spear.Dodging.W,
						A = RS.Animations.Weapons.WeaponBases.Spear.Dodging.A,
						S = RS.Animations.Weapons.WeaponBases.Spear.Dodging.S,
						D = RS.Animations.Weapons.WeaponBases.Spear.Dodging.D,
						None = RS.Animations.Weapons.WeaponBases.Spear.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.WeaponBases.Spear.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.WeaponBases.Spear.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.WeaponBases.Spear.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.WeaponBases.Spear.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.WeaponBases.Spear.Combat.Hit,
			Parry = SoundService.SFX.Weapons.WeaponBases.Spear.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.WeaponBases.Spear.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.WeaponBases.Spear.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.WeaponBases.Spear.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.WeaponBases.Spear.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.WeaponBases.Spear.Swing.Swing1,
				["2"] = RS.Effects.Weapons.WeaponBases.Spear.Swing.Swing2,
				["3"] = RS.Effects.Weapons.WeaponBases.Spear.Swing.Swing3,
				["4"] = RS.Effects.Weapons.WeaponBases.Spear.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.WeaponBase.Spears.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.WeaponBase.Spears.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = nil,
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(6, 5, 9),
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

function Spear.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local self = (setmetatable({}, Spear) :: any) :: ServerTypes.Resonator
	self.BaseDamage = ReturnBaseDmg(Entry)
	WeaponModule.ApplyConfig(self, Config)
	self.WeaponLevel = Entry.WeaponLevel or 1
    self.Durability = Entry.Durability or Config.MaxDurability
	self.Proficiency = Entry.Proficiency or nil
	self.ProficiencyLevel = Entry.ProficiencyLevel or nil
	return self
end

function Spear:ReturnDmg() :number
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

function Spear:WeaponArt() end

function Spear:Taunt() end

function Spear:OnM1Hit() end

return Spear
