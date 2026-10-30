local Katana = {}
Katana.__index = Katana
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local WeaponModule = require(SS.Modules.Objects.WeaponModule)
local Sword = require(SS.Modules.Objects.WeaponModule.WeaponBases.Sword)
local ServerTypes = require(SS.Modules.ServerTypes)

setmetatable(Katana, {__index = Sword})

local Config = {
	Model = RS.Models.Weapons.Katana,
}

Katana.super = Sword
function Katana.new(Entry: ServerTypes.WeaponEntry): ServerTypes.Resonator
	local base = (Sword.new(Entry) :: any) :: ServerTypes.Resonator
	local self = setmetatable(base, Katana)
	WeaponModule.ApplyConfig(self, Config)
	self.Super = Sword
	self.Durability = Entry.Durability or self.MaxDurability
	return self
end

function Katana:WeaponArt() end

function Katana:Taunt() end

function Katana:OnM1Hit() end

return Katana
