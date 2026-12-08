local Fists = {}
Fists.__index = Fists
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local SSModules = SS.Modules
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local WeaponStats = require(SSModules.Dictionaries.WeaponStats)
local ServerTypes = require(SSModules.ServerTypes)

local Config = {
	MaxDurability = math.huge, -- Fists Cant Break unless the child obj (Guantets) overwrites with the durablity
	Archetype = "Fist", -- Fists archetype (WeaponStats.LevelDmg["Fist"])
	BlockDmg = 6.6,
	DamageType = {
		Elem = nil,
		Phys = "Slash",
	},
	SwingReset = 0.14,
	SwingFade = 0.15,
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
			Blocked = RS.Animations.Weapons.WeaponBases.Fists.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.WeaponBases.Fists.Blocking.Blocking,
			Idle = RS.Animations.Weapons.WeaponBases.Fists.Main.Idle,
			UnEquip = RS.Animations.Weapons.WeaponBases.Fists.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.WeaponBases.Fists.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.WeaponBases.Fists.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.WeaponBases.Fists.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.WeaponBases.Fists.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.WeaponBases.Fists.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.WeaponBases.Fists.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.WeaponBases.Fists.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.WeaponBases.Fists.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.WeaponBases.Fists.Combat.Swing1,
				["2"] = RS.Animations.Weapons.WeaponBases.Fists.Combat.Swing2,
				["3"] = RS.Animations.Weapons.WeaponBases.Fists.Combat.Swing3,
				["4"] = RS.Animations.Weapons.WeaponBases.Fists.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.WeaponBases.Fists.Hit.Hit1,
				["2"] = RS.Animations.Weapons.WeaponBases.Fists.Hit.Hit2,
				["3"] = RS.Animations.Weapons.WeaponBases.Fists.Hit.Hit3,
				["4"] = RS.Animations.Weapons.WeaponBases.Fists.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Fists.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.WeaponBases.Fists.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.WeaponBases.Fists.Dodging.InAir.W,
						A = RS.Animations.Weapons.WeaponBases.Fists.Dodging.InAir.A,
						S = RS.Animations.Weapons.WeaponBases.Fists.Dodging.InAir.S,
						D = RS.Animations.Weapons.WeaponBases.Fists.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.WeaponBases.Fists.Dodging.W,
						A = RS.Animations.Weapons.WeaponBases.Fists.Dodging.A,
						S = RS.Animations.Weapons.WeaponBases.Fists.Dodging.S,
						D = RS.Animations.Weapons.WeaponBases.Fists.Dodging.D,
						None = RS.Animations.Weapons.WeaponBases.Fists.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.WeaponBases.Fists.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.WeaponBases.Fists.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.WeaponBases.Fists.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.WeaponBases.Fists.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.WeaponBases.Fists.Combat.Hit,
			Parry = SoundService.SFX.Weapons.WeaponBases.Fists.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.WeaponBases.Fists.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.WeaponBases.Fists.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.WeaponBases.Fists.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.WeaponBases.Fists.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.WeaponBases.Fists.Swing.Swing1,
				["2"] = RS.Effects.Weapons.WeaponBases.Fists.Swing.Swing2,
				["3"] = RS.Effects.Weapons.WeaponBases.Fists.Swing.Swing3,
				["4"] = RS.Effects.Weapons.WeaponBases.Fists.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.WeaponBase.Fists.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.WeaponBase.Fists.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.Fists,
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(4, 5, 6),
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

function Fists.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local self = (setmetatable({}, Fists) :: any) :: ServerTypes.Resonator
	self.BaseDamage = ReturnBaseDmg(Entry)
	WeaponModule.ApplyConfig(self, Config)
	self.WeaponLevel = Entry.WeaponLevel or 1
    self.Durability = Entry.Durability or Config.MaxDurability
	self.Proficiency = Entry.Proficiency or nil
	self.ProficiencyLevel = Entry.ProficiencyLevel or nil
	return self
end

function Fists:ReturnDmg() :number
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

function Fists:WeaponArt() end

function Fists:Taunt() end

function Fists:OnM1Hit() end

return Fists
