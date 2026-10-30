local TwinSpears = {}
TwinSpears.__index = TwinSpears
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local Spear = require(SS.Modules.Objects.WeaponModule.WeaponBases.Spear)
local ServerTypes = require(SS.Modules.ServerTypes)

setmetatable(TwinSpears, {__index = Spear})

local Config = {
	MaxDurability = 150,
	Archetype = "Med", -- TwinSpears uses MED damage via the Spear base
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
			Blocked = RS.Animations.Weapons.TwinSpears.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.TwinSpears.Blocking.Blocking,
			Idle = RS.Animations.Weapons.TwinSpears.Main.Idle,
			UnEquip = RS.Animations.Weapons.TwinSpears.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.TwinSpears.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.TwinSpears.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.TwinSpears.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.TwinSpears.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.TwinSpears.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.TwinSpears.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.TwinSpears.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.TwinSpears.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.TwinSpears.Combat.Swing1,
				["2"] = RS.Animations.Weapons.TwinSpears.Combat.Swing2,
				["3"] = RS.Animations.Weapons.TwinSpears.Combat.Swing3,
				["4"] = RS.Animations.Weapons.TwinSpears.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.TwinSpears.Hit.Hit1,
				["2"] = RS.Animations.Weapons.TwinSpears.Hit.Hit2,
				["3"] = RS.Animations.Weapons.TwinSpears.Hit.Hit3,
				["4"] = RS.Animations.Weapons.TwinSpears.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.TwinSpears.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.TwinSpears.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.TwinSpears.Dodging.InAir.W,
						A = RS.Animations.Weapons.TwinSpears.Dodging.InAir.A,
						S = RS.Animations.Weapons.TwinSpears.Dodging.InAir.S,
						D = RS.Animations.Weapons.TwinSpears.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.TwinSpears.Dodging.W,
						A = RS.Animations.Weapons.TwinSpears.Dodging.A,
						S = RS.Animations.Weapons.TwinSpears.Dodging.S,
						D = RS.Animations.Weapons.TwinSpears.Dodging.D,
						None = RS.Animations.Weapons.TwinSpears.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.TwinSpears.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.TwinSpears.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.TwinSpears.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.TwinSpears.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.TwinSpears.Combat.Hit,
			Parry = SoundService.SFX.Weapons.TwinSpears.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.TwinSpears.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.TwinSpears.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.TwinSpears.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.TwinSpears.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.TwinSpears.Swing.Swing1,
				["2"] = RS.Effects.Weapons.TwinSpears.Swing.Swing2,
				["3"] = RS.Effects.Weapons.TwinSpears.Swing.Swing3,
				["4"] = RS.Effects.Weapons.TwinSpears.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.TwinSpears.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.TwinSpears.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.TwinSpears,
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(6, 5, 9),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}



TwinSpears.super = Spear
function TwinSpears.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Spear.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, TwinSpears)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Spear
	self.Durability = Entry.Durability or Config.MaxDurability
	return self
end



function TwinSpears:WeaponArt() end

function TwinSpears:Taunt() end

function TwinSpears:OnM1Hit() end






return TwinSpears
