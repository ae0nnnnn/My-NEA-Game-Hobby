-- Astral element entry point (skill-master restructure, astral-zigzag-dodge
-- plan A0; A2 plain-module contract preserved): NO .new(), NO metatable, ONE
-- shared module required by every Astral character.
--   - STATIC config  -> Astral.Data (shared, never written at runtime)
--   - MUTABLE state  -> State[char] (in Ultils; created in Innate, wiped in
--     Destory; the old per-object Data.Tail_Weld lives there now)
--   - External reads -> Astral:GetState(char) (non-creating, nil-safe)
-- Callers keep colon calls: Astral:R(char) / Astral:Innate(char) ... with
-- self = the module itself; per-char state is looked up BY CHAR, never self.
-- Internals (state bag, tail-dagger swap, Mode1/Mode2 slot stubs) and the
-- exported types live in sibling Ultils.lua -- required once, below.
local Astral = {}
local Ut = require(script.Ultils)
type AstralState = Ut.AstralState

local ServerStorage = game:GetService("ServerStorage")
local Helpful = require(ServerStorage.Modules.Other.Helpful)

Astral.Name = "Astral"
Astral.Data = {
	Mode1Weapon = "Fractured_Kunai",
	Mode2Weapon = "ShootingStar",
	Dialogue = { "Hello" },
	Type = "Elemental",
}

-- Public accessor for external readers (HitService / PassiveManger /
-- Mode_Module read Time's Dodges through the same API). Deliberately
-- NON-creating: nil before Innate and after Destory, so a stale read can
-- never resurrect a wiped entry.
function Astral:GetState(char: Model): AstralState?
	return Ut.State[char]
end

-- Lifecycle init: create this character's state bag. Guarded -- Innate
-- should fire exactly once per Model, but a re-fire must not orphan an
-- already-applied Tail_Weld.
function Astral:Innate(char: Model)
	if not Ut.State[char] then
		Ut.State[char] = {}
	end
end

function Astral:Mode1Init(char: Model)
	Ut.ClearTailDagger(char)
end

function Astral:Mode2Init(char: Model)
	print("YO")
	Helpful.ApplyGlobalMult(char, "astral", 1.25)
	Ut.ApplyTailDagger(char)
end

-- Lifecycle teardown: undo Mode2Init's two side effects on this char and
-- drop its state bag. Mode_Module's Revert already removes "astral" on
-- Mode2->Mode1 and on the full revert, but it never runs when the character
-- simply goes away mid-Mode2 (death, leaving) -- that gap is what this
-- fills. Safe to overlap: both halves are idempotent. ClearTailDagger nils
-- the weld it just destroyed and re-parents nothing twice, and
-- RemoveGlobalMult ends in `mods[key] = nil`, which is a no-op when the key
-- is already gone.
function Astral:Destory(char: Model)
	if not char then
		return
	end
	Ut.ClearTailDagger(char)
	Helpful.RemoveGlobalMult(char, "astral")
	Ut.State[char] = nil
end

function Astral:RevengeCounter(char: Model, target: Model) end

function Astral:R(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_R(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_R(self, char)
	end
end

function Astral:Z(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_Z(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_Z(self, char)
	end
end

function Astral:X(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_X(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_X(self, char)
	end
end

function Astral:C(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_C(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_C(self, char)
	end
end

function Astral:V(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_V(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_V(self, char)
	end
end

return Astral
