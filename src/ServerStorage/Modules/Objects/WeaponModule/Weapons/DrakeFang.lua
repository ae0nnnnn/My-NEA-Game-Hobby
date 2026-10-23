local Drakefang = {}
Drakefang.__index = Drakefang
local SS = game:GetService("ServerStorage")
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
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}


Drakefang.super = Sword
function Drakefang.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Sword.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, Drakefang)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Sword
	return self
end



function Drakefang:WeaponArt() end

function Drakefang:Taunt() end

function Drakefang:OnM1Hit() end






return Drakefang