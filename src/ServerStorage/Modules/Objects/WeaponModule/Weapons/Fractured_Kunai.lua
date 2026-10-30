local Fractured_Kunai = {}
Fractured_Kunai.__index = Fractured_Kunai
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local Dagger = require(SS.Modules.Objects.WeaponModule.WeaponBases.Dagger)
local ServerTypes = require(SS.Modules.ServerTypes)

setmetatable(Fractured_Kunai, {__index = Dagger})

local Config = {
	MaxDurability = 150,
	Archetype = "Med", -- Fractured_Kunai uses MED damage via the Dagger base
	BlockDmg = 6.6,
	DamageType = {
		Elem = nil,
		Phys = "Slash",
	},
	SwingReset = 0.16,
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
			Blocked = RS.Animations.Weapons.Fractured_Kunai.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.Fractured_Kunai.Blocking.Blocking,
			Idle = RS.Animations.Weapons.Fractured_Kunai.Main.Idle,
			UnEquip = RS.Animations.Weapons.Fractured_Kunai.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.Fractured_Kunai.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.Fractured_Kunai.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.Fractured_Kunai.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.Fractured_Kunai.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.Fractured_Kunai.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.Fractured_Kunai.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.Fractured_Kunai.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.Fractured_Kunai.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.Fractured_Kunai.Combat.Swing1,
				["2"] = RS.Animations.Weapons.Fractured_Kunai.Combat.Swing2,
				["3"] = RS.Animations.Weapons.Fractured_Kunai.Combat.Swing3,
				["4"] = RS.Animations.Weapons.Fractured_Kunai.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.Fractured_Kunai.Hit.Hit1,
				["2"] = RS.Animations.Weapons.Fractured_Kunai.Hit.Hit2,
				["3"] = RS.Animations.Weapons.Fractured_Kunai.Hit.Hit3,
				["4"] = RS.Animations.Weapons.Fractured_Kunai.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.Fractured_Kunai.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.Fractured_Kunai.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.Fractured_Kunai.Dodging.InAir.W,
						A = RS.Animations.Weapons.Fractured_Kunai.Dodging.InAir.A,
						S = RS.Animations.Weapons.Fractured_Kunai.Dodging.InAir.S,
						D = RS.Animations.Weapons.Fractured_Kunai.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.Fractured_Kunai.Dodging.W,
						A = RS.Animations.Weapons.Fractured_Kunai.Dodging.A,
						S = RS.Animations.Weapons.Fractured_Kunai.Dodging.S,
						D = RS.Animations.Weapons.Fractured_Kunai.Dodging.D,
						None = RS.Animations.Weapons.Fractured_Kunai.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.Fractured_Kunai.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.Fractured_Kunai.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.Fractured_Kunai.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.Fractured_Kunai.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.Fractured_Kunai.Combat.Hit,
			Parry = SoundService.SFX.Weapons.Fractured_Kunai.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.Fractured_Kunai.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.Fractured_Kunai.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.Fractured_Kunai.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.Fractured_Kunai.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.Fractured_Kunai.Swing.Swing1,
				["2"] = RS.Effects.Weapons.Fractured_Kunai.Swing.Swing2,
				["3"] = RS.Effects.Weapons.Fractured_Kunai.Swing.Swing3,
				["4"] = RS.Effects.Weapons.Fractured_Kunai.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.Fractured_Kunai.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.Fractured_Kunai.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.Fractured_Kunai,
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}



Fractured_Kunai.super = Dagger
function Fractured_Kunai.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Dagger.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, Fractured_Kunai)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Dagger
	self.Durability = Entry.Durability or Config.MaxDurability
	return self
end



function Fractured_Kunai:WeaponArt() end

function Fractured_Kunai:Taunt() end

function Fractured_Kunai:OnM1Hit() end






return Fractured_Kunai
