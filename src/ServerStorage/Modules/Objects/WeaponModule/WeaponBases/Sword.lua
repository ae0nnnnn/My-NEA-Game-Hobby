local Sword = {}
Sword.__index = Sword

local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local SSModules = SS.Modules
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local WeaponStats = require(SSModules.Dictionaries.WeaponStats)
local ServerTypes = require(SSModules.ServerTypes)

local Config = {
	MaxDurability = 100,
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
			Blocked = RS.Animations.Weapons.WeaponBases.Sword.Blocking.Blocked,
			Blocking = RS.Animations.Weapons.WeaponBases.Sword.Blocking.Blocking,
			Idle = RS.Animations.Weapons.WeaponBases.Sword.Main.Idle,
			UnEquip = RS.Animations.Weapons.WeaponBases.Sword.Main.UnEquip, --- Not all of them have UnEquips (The Vessels)
			Equip = RS.Animations.Weapons.WeaponBases.Sword.Main.Equip,
			UpperCut = nil, -- not in studio
			TryParry = RS.Animations.Weapons.WeaponBases.Sword.Blocking.TryParry,
			HyprParryLanded = RS.Animations.Weapons.WeaponBases.Sword.Blocking.HyprParryLanded,
			Hypr_Recover = RS.Animations.Weapons.WeaponBases.Sword.Blocking.Hypr_Recover,
			HyprParryStagger = nil, -- not in studio
			ParryLanded = RS.Animations.Weapons.WeaponBases.Sword.Blocking.ParryLanded,
			RevengeCounter = RS.Animations.Weapons.WeaponBases.Sword.Combat.RevengeCounter,
			GuardBreak = RS.Animations.Weapons.WeaponBases.Sword.Blocking.GuardBreak,
			GotParried = RS.Animations.Weapons.WeaponBases.Sword.Blocking.GotParried,
			Swing = {
				["1"] = RS.Animations.Weapons.WeaponBases.Sword.Combat.Swing1,
				["2"] = RS.Animations.Weapons.WeaponBases.Sword.Combat.Swing2,
				["3"] = RS.Animations.Weapons.WeaponBases.Sword.Combat.Swing3,
				["4"] = RS.Animations.Weapons.WeaponBases.Sword.Combat.Swing4,
			},
			Hit = {
				["1"] = RS.Animations.Weapons.WeaponBases.Sword.Hit.Hit1,
				["2"] = RS.Animations.Weapons.WeaponBases.Sword.Hit.Hit2,
				["3"] = RS.Animations.Weapons.WeaponBases.Sword.Hit.Hit3,
				["4"] = RS.Animations.Weapons.WeaponBases.Sword.Hit.Hit4,
			},
			Movement = {
				WalkCycles = {
					IsLow = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.IsLow.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.IsLow.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.IsLow.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.IsLow.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.IsLow.Sprint,
					},
					Normal = {
						WalkForward = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.Normal.WalkForward,
						WalkBack = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.Normal.WalkBack,
						WalkLeft = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.Normal.WalkLeft,
						WalkRight = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.Normal.WalkRight,
						Sprint = RS.Animations.Weapons.WeaponBases.Sword.Movement.WalkCycles.Normal.Sprint,
					},
				},
				Dodging = {
					DodgeCancel = RS.Animations.Weapons.WeaponBases.Sword.Dodging.DodgeCancel,
					InAir = {
						W = RS.Animations.Weapons.WeaponBases.Sword.Dodging.InAir.W,
						A = RS.Animations.Weapons.WeaponBases.Sword.Dodging.InAir.A,
						S = RS.Animations.Weapons.WeaponBases.Sword.Dodging.InAir.S,
						D = RS.Animations.Weapons.WeaponBases.Sword.Dodging.InAir.D,
					},
					Grounded = {
						W = RS.Animations.Weapons.WeaponBases.Sword.Dodging.W,
						A = RS.Animations.Weapons.WeaponBases.Sword.Dodging.A,
						S = RS.Animations.Weapons.WeaponBases.Sword.Dodging.S,
						D = RS.Animations.Weapons.WeaponBases.Sword.Dodging.D,
						None = RS.Animations.Weapons.WeaponBases.Sword.Dodging.None,
					},
				},
			},
		},
		SFX = {
			Equip = SoundService.SFX.Weapons.WeaponBases.Sword.Main.Equip,
			UnEquip = SoundService.SFX.Weapons.WeaponBases.Sword.Main.UnEquip,
			Swing = SoundService.SFX.Weapons.WeaponBases.Sword.Combat.Swing,
			HyprParrySFX = SoundService.SFX.Weapons.WeaponBases.Sword.Blocking.HyprParrySFX,
			Hit = SoundService.SFX.Weapons.WeaponBases.Sword.Combat.Hit,
			Parry = SoundService.SFX.Weapons.WeaponBases.Sword.Blocking.Parry,
			GuardBreak = SoundService.SFX.Weapons.WeaponBases.Sword.Blocking.GuardBreak,
			BlockingStart = SoundService.SFX.Weapons.WeaponBases.Sword.Blocking.BlockingStart,
			BlockingStop = SoundService.SFX.Weapons.WeaponBases.Sword.Blocking.BlockingStop,
			Blocked = SoundService.SFX.Weapons.WeaponBases.Sword.Blocking.Blocked,
			Blink = nil, -- not in studio
		},
		VFX = {
			Swing = {
				["1"] = RS.Effects.Weapons.WeaponBases.Sword.Swing.Swing1,
				["2"] = RS.Effects.Weapons.WeaponBases.Sword.Swing.Swing2,
				["3"] = RS.Effects.Weapons.WeaponBases.Sword.Swing.Swing3,
				["4"] = RS.Effects.Weapons.WeaponBases.Sword.Swing.Swing4,
			},
		},
		Welds = {
			HoldingWeaponWeld = RS.Welds.Weapons.WeaponBase.Sword.HoldingWeaponWeld,
			IdleWeaponWeld = RS.Welds.Weapons.WeaponBase.Sword.IdleWeaponWeld,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},
		Model = nil,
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

function Sword.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local self = (setmetatable({}, Sword) :: any) :: ServerTypes.Resonator
	self.BaseDamage = ReturnBaseDmg(Entry)
	WeaponModule.ApplyConfig(self, Config)
	self.WeaponLevel = Entry.WeaponLevel or 1
    self.Durability = Entry.Durability or Config.MaxDurability
	self.Proficiency = Entry.Proficiency or nil
	self.ProficiencyLevel = Entry.ProficiencyLevel or nil
	return self
end

function Sword:ReturnDmg() :number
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

function Sword:DamageDurablity(action:string)
	if not action then return end 
	local DurablityDmg = WeaponStats.DurablityDamage[action]
	if not DurablityDmg or not self.Durability then return end 
	if self.Durability - DurablityDmg <= 0 then 
		self.Durability = 0
		self:BreakWeapon()
	end
end

function Sword:BreakWeapon()
	
end


function Sword:WeaponArt() end

function Sword:Taunt() end

function Sword:OnM1Hit() end

return Sword
