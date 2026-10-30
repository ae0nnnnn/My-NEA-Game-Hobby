local Astral = {}
Astral.__index = Astral

local SS = game:GetService("ServerStorage")
local ServerStorage = game:GetService("ServerStorage")
local RS = game:GetService("ReplicatedStorage")
local ServerTypes = require(SS.Modules.ServerTypes)
local Helpful = require(ServerStorage.Modules.Other.Helpful)


type ElementBase = ServerTypes.ElementBase
type ElementBaseNoData = {
	Name: string,
	R: (self: ElementBase, char: Model) -> (),
	Z: (self: ElementBase, char: Model) -> (),
	X: (self: ElementBase, char: Model) -> (),
	C: (self: ElementBase, char: Model) -> (),
	V: (self: ElementBase, char: Model) -> (),
	Innate: ((self: ElementBase, char: Model) -> ())?,
	Mode1Init: ((self: ElementBase, char: Model) -> ())?,
	Mode2Init: ((self: ElementBase, char: Model) -> ())?,
	RevengeCounter: ((self: ElementBase, char: Model, target: Model) -> ())?,
}



type AstralData = {
	Mode1Weapon: string,
	Mode2Weapon: string,
	Dialogue: { string },
	Type: string,
	Tail_Weld: Motor6D?, -- ShootingStar's Tail_Dagger (Mode2 only), nil in Mode1
}

export type AstralObject = ElementBaseNoData & { Data: AstralData }

function Astral.new(): AstralObject
	print("Astra")
	local self = (
		setmetatable({
			Name = "Astral" :: "Astral",
			Data = {
				Mode1Weapon = "Fractured_Kunai",
				Mode2Weapon = "ShootingStar",
				Dialogue = { "Hello" },
				Type = "Elemental",
				Tail_Weld = nil,
			},
		}, Astral) :: any
	) :: AstralObject
	return self
end


local function Mode1_R(self: AstralObject, char: Model)
	print(char, "Casted R Mode 1")
end
local function Mode1_Z(self: AstralObject, char: Model)
	print(char, "Casted Z Mode 1")
end
local function Mode1_X(self: AstralObject, char: Model)
	print(char, "Casted X Mode 1")
end
local function Mode1_C(self: AstralObject, char: Model)
	print(char, "Casted C Mode 1")
end
local function Mode2_R(self: AstralObject, char: Model)
	print(char, "Casted R Mode 2")
end
local function Mode2_Z(self: AstralObject, char: Model)
	print(char, "Casted Z Mode 2")
end
local function Mode2_X(self: AstralObject, char: Model)
	print(char, "Casted X Mode 2")
end
local function Mode2_C(self: AstralObject, char: Model)
	print(char, "Casted C Mode 2")
end
local function Mode1_V(self: AstralObject, char: Model)
	print(char, "Casted V Mode 1")
end
local function Mode2_V(self: AstralObject, char: Model)
	print(char, "Casted V Mode 2")
end


local function ApplyTailDagger(self: AstralObject, char: Model)
	if self.Data.Tail_Weld then
		return -- already applied (guard against double Mode2Init)
	end

	local torso = char:FindFirstChild("Torso")
	if not torso then return end

	local raceFolder = char:FindFirstChild("RaceAccessories")
	local tail = raceFolder and raceFolder:FindFirstChild("Vamp_Tail", true)
	if not tail or not tail:IsA("BasePart") then
		return -- base tail not present / not welded -> nothing to swap
	end

	tail.Transparency = 1

	local template = RS.Models.Weapons:FindFirstChild("Tail_Dagger")
	if not template then
		tail.Transparency = 0
		return
	end

	local dagger = template:Clone()
	dagger.Name = "Tail_Dagger"
	dagger.Parent = char

	local attachPart = dagger:FindFirstChildWhichIsA("BasePart", true)
	if not attachPart then
		dagger:Destroy()
		tail.Transparency = 0
		return
	end

	local weldTemplate = RS.Welds.Weapons:FindFirstChild("Tail_Dagger") and RS.Welds.Weapons.Tail_Dagger:FindFirstChild("Tail_Dagger")
	local weld
	if weldTemplate and weldTemplate:IsA("Motor6D") then
		weld = weldTemplate:Clone()
	else
		weld = Instance.new("Motor6D")
	end
	weld.Name = "Tail_Dagger" -- must match the joint name keyframed in the ShootingStar anims
	weld.Part0 = torso
	weld.Part1 = attachPart
	weld.Parent = dagger

	self.Data.Tail_Weld = weld
end

local function ClearTailDagger(self: AstralObject, char: Model)
	local weld = self.Data.Tail_Weld
	if weld then
		weld:Destroy()
		self.Data.Tail_Weld = nil
	end

	local dagger = char:FindFirstChild("Tail_Dagger")
	if dagger then
		dagger:Destroy()
	end

	local raceFolder = char:FindFirstChild("RaceAccessories")
	local tail = raceFolder and raceFolder:FindFirstChild("Vamp_Tail", true)
	if tail and tail:IsA("BasePart") then
		tail.Transparency = 0
	end
end

function Astral:Mode1Init(char: Model)
	ClearTailDagger(self, char)
end

function Astral:Mode2Init(char: Model)
	print("YO")
	Helpful.ApplyGlobalMult(char, "astral", 1.25)
	ApplyTailDagger(self, char)
end

function Astral:RevengeCounter(char: Model, target: Model) end

function Astral:R(char: Model)
	if char:GetAttribute("Mode2") then
		Mode2_R(self, char)
	elseif char:GetAttribute("Mode1") then
		Mode1_R(self, char)
	end
end

function Astral:Z(char: Model)
	if char:GetAttribute("Mode2") then
		Mode2_Z(self, char)
	elseif char:GetAttribute("Mode1") then
		Mode1_Z(self, char)
	end
end

function Astral:X(char: Model)
	if char:GetAttribute("Mode2") then
		Mode2_X(self, char)
	elseif char:GetAttribute("Mode1") then
		Mode1_X(self, char)
	end
end

function Astral:C(char: Model)
	if char:GetAttribute("Mode2") then
		Mode2_C(self, char)
	elseif char:GetAttribute("Mode1") then
		Mode1_C(self, char)
	end
end

function Astral:V(char: Model)
	if char:GetAttribute("Mode2") then
		Mode2_V(self, char)
	elseif char:GetAttribute("Mode1") then
		Mode1_V(self, char)
	end
end

return Astral