local Bare_Fists = {}
Bare_Fists.__index = Bare_Fists
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local SSModules = SS.Modules
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local WeaponStats = require(SSModules.Dictionaries.WeaponStats)
local ServerTypes = require(SSModules.ServerTypes)

local Config = {
	MaxDurability = 100,
	Archetype = "Fist", -- Bare_Fists archetype (WeaponStats.LevelDmg["Fist"])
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
			Blocked = RS.Animations.Weapons.Bare_Fists.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.Bare_Fists.Blocking.Blocking,
			Idle = RS.Animations.Weapons.Bare_Fists.Main.Idle,
			UnEquip = RS.Animations.Weapons.Bare_Fists.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.Bare_Fists.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.Bare_Fists.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.Bare_Fists.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.Bare_Fists.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.Bare_Fists.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.Bare_Fists.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.Bare_Fists.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.Bare_Fists.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.Bare_Fists.Combat.Swing1,
				["2"] = RS.Animations.Weapons.Bare_Fists.Combat.Swing2,
				["3"] = RS.Animations.Weapons.Bare_Fists.Combat.Swing3,
				["4"] = RS.Animations.Weapons.Bare_Fists.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.Bare_Fists.Hit.Hit1,
				["2"] = RS.Animations.Weapons.Bare_Fists.Hit.Hit2,
				["3"] = RS.Animations.Weapons.Bare_Fists.Hit.Hit3,
				["4"] = RS.Animations.Weapons.Bare_Fists.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.Bare_Fists.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.Bare_Fists.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.Bare_Fists.Dodging.InAir.W,
						A = RS.Animations.Weapons.Bare_Fists.Dodging.InAir.A,
						S = RS.Animations.Weapons.Bare_Fists.Dodging.InAir.S,
						D = RS.Animations.Weapons.Bare_Fists.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.Bare_Fists.Dodging.W,
						A = RS.Animations.Weapons.Bare_Fists.Dodging.A,
						S = RS.Animations.Weapons.Bare_Fists.Dodging.S,
						D = RS.Animations.Weapons.Bare_Fists.Dodging.D,
						None = RS.Animations.Weapons.Bare_Fists.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.Bare_Fists.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.Bare_Fists.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.Bare_Fists.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.Bare_Fists.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.Bare_Fists.Combat.Hit,
			Parry = SoundService.SFX.Weapons.Bare_Fists.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.Bare_Fists.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.Bare_Fists.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.Bare_Fists.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.Bare_Fists.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.Bare_Fists.Swing.Swing1,
				["2"] = RS.Effects.Weapons.Bare_Fists.Swing.Swing2,
				["3"] = RS.Effects.Weapons.Bare_Fists.Swing.Swing3,
				["4"] = RS.Effects.Weapons.Bare_Fists.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.Bare_Fists.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.Bare_Fists.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.Bare_Fists,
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

function Bare_Fists.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local self = (setmetatable({}, Bare_Fists) :: any) :: ServerTypes.Resonator
	self.BaseDamage = ReturnBaseDmg(Entry)
	WeaponModule.ApplyConfig(self, Config)
	self.WeaponLevel = Entry.WeaponLevel or 1
    self.Durability = Entry.Durability or Config.MaxDurability
	self.Proficiency = Entry.Proficiency or nil
	self.ProficiencyLevel = Entry.ProficiencyLevel or nil
	return self
end

function Bare_Fists:ReturnDmg() :number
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

function Bare_Fists:WeaponArt() end

function Bare_Fists:Taunt() end

function Bare_Fists:OnM1Hit() end

return Bare_Fists
