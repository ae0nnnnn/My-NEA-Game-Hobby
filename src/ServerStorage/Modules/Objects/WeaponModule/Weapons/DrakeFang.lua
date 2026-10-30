local Drakefang = {}
Drakefang.__index = Drakefang
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local Sword = require(SS.Modules.Objects.WeaponModule.WeaponBases.Sword)
local ServerTypes = require(SS.Modules.ServerTypes)

setmetatable(Drakefang, {__index = Sword})

local Config = {
	MaxDurability = 150,
	Archetype = "Med",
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
			Blocked = RS.Animations.Weapons.DrakeFang.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.DrakeFang.Blocking.Blocking,
			Idle = RS.Animations.Weapons.DrakeFang.Main.Idle,
			UnEquip = RS.Animations.Weapons.DrakeFang.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.DrakeFang.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.DrakeFang.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.DrakeFang.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.DrakeFang.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.DrakeFang.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.DrakeFang.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.DrakeFang.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.DrakeFang.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.DrakeFang.Combat.Swing1,
				["2"] = RS.Animations.Weapons.DrakeFang.Combat.Swing2,
				["3"] = RS.Animations.Weapons.DrakeFang.Combat.Swing3,
				["4"] = RS.Animations.Weapons.DrakeFang.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.DrakeFang.Hit.Hit1,
				["2"] = RS.Animations.Weapons.DrakeFang.Hit.Hit2,
				["3"] = RS.Animations.Weapons.DrakeFang.Hit.Hit3,
				["4"] = RS.Animations.Weapons.DrakeFang.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.DrakeFang.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.DrakeFang.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.DrakeFang.Dodging.InAir.W,
						A = RS.Animations.Weapons.DrakeFang.Dodging.InAir.A,
						S = RS.Animations.Weapons.DrakeFang.Dodging.InAir.S,
						D = RS.Animations.Weapons.DrakeFang.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.DrakeFang.Dodging.W,
						A = RS.Animations.Weapons.DrakeFang.Dodging.A,
						S = RS.Animations.Weapons.DrakeFang.Dodging.S,
						D = RS.Animations.Weapons.DrakeFang.Dodging.D,
						None = RS.Animations.Weapons.DrakeFang.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.DrakeFang.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.DrakeFang.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.DrakeFang.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.DrakeFang.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.DrakeFang.Combat.Hit,
			Parry = SoundService.SFX.Weapons.DrakeFang.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.DrakeFang.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.DrakeFang.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.DrakeFang.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.DrakeFang.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.DrakeFang.Swing.Swing1,
				["2"] = RS.Effects.Weapons.DrakeFang.Swing.Swing2,
				["3"] = RS.Effects.Weapons.DrakeFang.Swing.Swing3,
				["4"] = RS.Effects.Weapons.DrakeFang.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.DrakeFang.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.DrakeFang.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = RS.Models.Weapons.DrakeFang,
		Model_Broken = nil, -- not in studio
	},
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}


Drakefang.super = Sword
function Drakefang.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Sword.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, Drakefang)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Sword
	self.Durability = Entry.Durability or Config.MaxDurability
	return self
end



function Drakefang:WeaponArt() end

function Drakefang:Taunt() end

function Drakefang:OnM1Hit() end






return Drakefang