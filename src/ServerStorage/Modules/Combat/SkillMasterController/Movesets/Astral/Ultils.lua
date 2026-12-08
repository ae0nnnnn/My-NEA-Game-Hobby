-- Astral element internals (skill-master restructure, astral-zigzag-dodge
-- plan A0; A2 plain-module contract preserved). Folder triple: init.meta.json
-- + init.lua + Ultils.lua. This half holds what would otherwise be local to
-- init.lua: the per-char State bag + getState, the tail-dagger swap helpers
-- and the Mode1/Mode2 slot stubs. The public element contract (Name / Data /
-- GetState / Innate / Mode1Init / Mode2Init / Destory / R-Z-X-C-V) stays on
-- init.lua. Types are declared AND exported here so init can import them
-- through its `Ut` alias without a circular require (init requires this file,
-- never the other way round).
local Ut = {}

local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")

local ServerTypes = require(SS.Modules.ServerTypes)

-- Static config shape (was the per-instance Data on the old Astral.new()).
export type AstralConfig = {
	Mode1Weapon: string,
	Mode2Weapon: string,
	Dialogue: { string },
	Type: string,
}

-- Per-character mutable state (was Data.Tail_Weld). Keyed by the exact
-- Model handed to Innate/Mode1Init/Mode2Init/Destory; wiped in Destory so
-- it cannot accumulate dead entries.
export type AstralState = {
	Tail_Weld: Motor6D?, -- ShootingStar's Tail_Dagger (Mode2 only), nil in Mode1
}

type AstralSelf = ServerTypes.ElementBase<AstralConfig>

local State: { [Model]: AstralState } = {}
-- Exported for init.lua's lifecycle: GetState reads it, Innate guard-creates
-- into it, Destory nils it. Never reassign the table -- mutate in place.
Ut.State = State

-- Creating read, Ultils-internal only (the tail helpers). External callers
-- go through init's Astral:GetState, which is deliberately NON-creating.
local function getState(char: Model): AstralState
	local st = State[char]
	if not st then
		st = {}
		State[char] = st
	end
	return st
end

function Ut.Mode1_R(self: AstralSelf, char: Model)
	print(char, "Casted R Mode 1")
end
function Ut.Mode1_Z(self: AstralSelf, char: Model)
	print(char, "Casted Z Mode 1")
end
function Ut.Mode1_X(self: AstralSelf, char: Model)
	print(char, "Casted X Mode 1")
end
function Ut.Mode1_C(self: AstralSelf, char: Model)
	print(char, "Casted C Mode 1")
end
function Ut.Mode2_R(self: AstralSelf, char: Model)
	print(char, "Casted R Mode 2")
end
function Ut.Mode2_Z(self: AstralSelf, char: Model)
	print(char, "Casted Z Mode 2")
end
function Ut.Mode2_X(self: AstralSelf, char: Model)
	print(char, "Casted X Mode 2")
end
function Ut.Mode2_C(self: AstralSelf, char: Model)
	print(char, "Casted C Mode 2")
end
function Ut.Mode1_V(self: AstralSelf, char: Model)
	print(char, "Casted V Mode 1")
end
function Ut.Mode2_V(self: AstralSelf, char: Model)
	print(char, "Casted V Mode 2")
end


function Ut.ApplyTailDagger(char: Model)
	local st = getState(char)
	if st.Tail_Weld then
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

	st.Tail_Weld = weld
end

function Ut.ClearTailDagger(char: Model)
	local st = getState(char)
	local weld = st.Tail_Weld
	if weld then
		weld:Destroy()
		st.Tail_Weld = nil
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

return Ut
