-- Template element entry point (skill-master restructure, astral-zigzag-dodge
-- plan A0). Copy this FOLDER (init.meta.json + init.lua + Ultils.lua) to
-- Movesets/<ElementName>/; there is NO .new() and NO metatable.
--   - STATIC config  -> Template.Data (shared, never written at runtime)
--   - MUTABLE state  -> State[char] (in Ultils; created in Innate, wiped in
--     Destory)
--   - External reads -> Template:GetState(char) (non-creating, nil-safe)
-- Callers use colon calls (Template:R(char) ...) -- self is the module
-- itself; per-char state is always looked up BY CHAR, never via self.
-- Internals and the exported types live in sibling Ultils.lua.
local Template = {}
local Ut = require(script.Ultils)

-- Static config: the fields Mode_Module reads (Data.Mode1Weapon /
-- Data.Mode2Weapon / Data.Dialogue) live here, shared by every character.
Template.Name = "Template"
Template.Data = {}

-- Public accessor for external consumers (HitService, PassiveManger,
-- Mode_Module). Deliberately NON-creating: nil before Innate / after
-- Destory -- callers guard with `st and st.Field or default`.
function Template:GetState(char: Model): any?
	return Ut.State[char]
end

function Template:Innate(char: Model)
	if not Ut.State[char] then
		Ut.State[char] = Ut.newState()
	end
end

function Template:Mode1Init(char: Model)
end

function Template:Mode2Init(char: Model)
end

-- Lifecycle teardown: undo whatever Innate/Mode1Init/Mode2Init set up on
-- this char, then DROP the state bag (State[char] = nil). Fires when the
-- element is unequipped or the character goes away -- paths Mode_Module's
-- Revert does NOT cover (it only handles Mode2->Mode1 and Mode1->inactive).
-- Write it idempotent: it can run after a revert that has already cleaned
-- up, and it must tolerate a char that is already destroyed.
function Template:Destory(char: Model)
	Ut.State[char] = nil
end

function Template:RevengeCounter(char: Model, target: Model)
end

function Template:R(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_R(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_R(self, char)
	end
end

function Template:Z(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_Z(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_Z(self, char)
	end
end

function Template:X(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_X(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_X(self, char)
	end
end

function Template:C(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_C(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_C(self, char)
	end
end

function Template:V(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_V(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_V(self, char)
	end
end

export type TemplateObject = typeof(Template)

return Template
