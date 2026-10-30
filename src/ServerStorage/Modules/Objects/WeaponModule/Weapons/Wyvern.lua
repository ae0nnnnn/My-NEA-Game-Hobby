local Wyvern = {}
Wyvern.__index = Wyvern
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local Sword = require(SS.Modules.Objects.WeaponModule.WeaponBases.Sword)
local ServerTypes = require(SS.Modules.ServerTypes)

setmetatable(Wyvern, {__index = Sword})

local Config = {
	MaxDurability = 150,
	Archetype = "Med", -- Wyvern uses MED damage via the Sword base
	BlockDmg = 12,
	DamageType = {
		Elem = nil,
		Phys = "Slash",
	},
	SwingReset = 0.23,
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
			Blocked = RS.Animations.Weapons.Wyvern.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.Wyvern.Blocking.Blocking,
			Idle = RS.Animations.Weapons.Wyvern.Main.Idle,
			UnEquip = RS.Animations.Weapons.Wyvern.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.Wyvern.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.Wyvern.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.Wyvern.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.Wyvern.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.Wyvern.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.Wyvern.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.Wyvern.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.Wyvern.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.Wyvern.Combat.Swing1,
				["2"] = RS.Animations.Weapons.Wyvern.Combat.Swing2,
				["3"] = RS.Animations.Weapons.Wyvern.Combat.Swing3,
				["4"] = RS.Animations.Weapons.Wyvern.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.Wyvern.Hit.Hit1,
				["2"] = RS.Animations.Weapons.Wyvern.Hit.Hit2,
				["3"] = RS.Animations.Weapons.Wyvern.Hit.Hit3,
				["4"] = RS.Animations.Weapons.Wyvern.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.Wyvern.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.Wyvern.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.Wyvern.Dodging.InAir.W,
						A = RS.Animations.Weapons.Wyvern.Dodging.InAir.A,
						S = RS.Animations.Weapons.Wyvern.Dodging.InAir.S,
						D = RS.Animations.Weapons.Wyvern.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.Wyvern.Dodging.W,
						A = RS.Animations.Weapons.Wyvern.Dodging.A,
						S = RS.Animations.Weapons.Wyvern.Dodging.S,
						D = RS.Animations.Weapons.Wyvern.Dodging.D,
						None = RS.Animations.Weapons.Wyvern.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.Wyvern.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.Wyvern.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.Wyvern.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.Wyvern.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.Wyvern.Combat.Hit,
			Parry = SoundService.SFX.Weapons.Wyvern.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.Wyvern.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.Wyvern.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.Wyvern.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.Wyvern.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.Wyvern.Swing.Swing1,
				["2"] = RS.Effects.Weapons.Wyvern.Swing.Swing2,
				["3"] = RS.Effects.Weapons.Wyvern.Swing.Swing3,
				["4"] = RS.Effects.Weapons.Wyvern.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.Wyvern.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.Wyvern.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.Wyvern,
		Model_Broken = nil, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
	},
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}



Wyvern.super = Sword
function Wyvern.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Sword.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, Wyvern)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Sword
	self.Durability = Entry.Durability or Config.MaxDurability
	return self
end



function Wyvern:WeaponArt() end

function Wyvern:Taunt() end

function Wyvern:OnM1Hit() end






return Wyvern
