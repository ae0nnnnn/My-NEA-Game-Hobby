local ShootingStar = {}
ShootingStar.__index = ShootingStar
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local Scythe = require(SS.Modules.Objects.WeaponModule.WeaponBases.Scythe)
local ServerTypes = require(SS.Modules.ServerTypes)

setmetatable(ShootingStar, {__index = Scythe})

local Config = {
	MaxDurability = 150,
	Archetype = "Heavy", -- ShootingStar uses HEAVY damage via the Scythe base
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
			Blocked = RS.Animations.Weapons.ShootingStar.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.ShootingStar.Blocking.Blocking,
			Idle = RS.Animations.Weapons.ShootingStar.Main.Idle,
			UnEquip = RS.Animations.Weapons.ShootingStar.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.ShootingStar.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.ShootingStar.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.ShootingStar.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.ShootingStar.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.ShootingStar.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.ShootingStar.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.ShootingStar.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.ShootingStar.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.ShootingStar.Combat.Swing1,
				["2"] = RS.Animations.Weapons.ShootingStar.Combat.Swing2,
				["3"] = RS.Animations.Weapons.ShootingStar.Combat.Swing3,
				["4"] = RS.Animations.Weapons.ShootingStar.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.ShootingStar.Hit.Hit1,
				["2"] = RS.Animations.Weapons.ShootingStar.Hit.Hit2,
				["3"] = RS.Animations.Weapons.ShootingStar.Hit.Hit3,
				["4"] = RS.Animations.Weapons.ShootingStar.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.ShootingStar.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.ShootingStar.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.ShootingStar.Dodging.InAir.W,
						A = RS.Animations.Weapons.ShootingStar.Dodging.InAir.A,
						S = RS.Animations.Weapons.ShootingStar.Dodging.InAir.S,
						D = RS.Animations.Weapons.ShootingStar.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.ShootingStar.Dodging.W,
						A = RS.Animations.Weapons.ShootingStar.Dodging.A,
						S = RS.Animations.Weapons.ShootingStar.Dodging.S,
						D = RS.Animations.Weapons.ShootingStar.Dodging.D,
						None = RS.Animations.Weapons.ShootingStar.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.ShootingStar.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.ShootingStar.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.ShootingStar.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.ShootingStar.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.ShootingStar.Combat.Hit,
			Parry = SoundService.SFX.Weapons.ShootingStar.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.ShootingStar.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.ShootingStar.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.ShootingStar.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.ShootingStar.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.ShootingStar.Swing.Swing1,
				["2"] = RS.Effects.Weapons.ShootingStar.Swing.Swing2,
				["3"] = RS.Effects.Weapons.ShootingStar.Swing.Swing3,
				["4"] = RS.Effects.Weapons.ShootingStar.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.ShootingStar.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.ShootingStar.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.ShootingStar,
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}



ShootingStar.super = Scythe
function ShootingStar.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Scythe.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, ShootingStar)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Scythe
	self.Durability = Entry.Durability or Config.MaxDurability
	return self
end



function ShootingStar:WeaponArt() end

function ShootingStar:Taunt() end

function ShootingStar:OnM1Hit() end






return ShootingStar
