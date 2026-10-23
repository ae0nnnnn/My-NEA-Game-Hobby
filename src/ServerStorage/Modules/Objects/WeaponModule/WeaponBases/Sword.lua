local Sword = {}
Sword.__index = Sword
local SS = game:GetService("ServerStorage")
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
	HitboxSize = Vector3.new(6, 6, 6),
	HitboxOffset = CFrame.new(0, 0, -2.3),
}



local function ReturnBaseDmg(obj: ServerTypes.WeaponEntry): number?
	local dmg = nil
    local lvl = obj.WeaponLevel
	local broken = (obj.Durability == 0)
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

function Sword.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local self = (setmetatable({}, Sword) :: any) :: ServerTypes.Resonator
	self.BaseDamage = ReturnBaseDmg(Entry)
	WeaponModule.ApplyConfig(self, Config)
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

function Sword:WeaponArt() end

function Sword:Taunt() end

function Sword:OnM1Hit() end

return Sword
