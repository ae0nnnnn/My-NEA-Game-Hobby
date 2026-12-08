-- Template element internals (skill-master restructure, astral-zigzag-dodge
-- plan A0). Folder triple: init.meta.json + init.lua + Ultils.lua. Copy the
-- WHOLE _Template folder to Movesets/<ElementName>/ and fill in.
--
-- This half holds what would otherwise be local to init.lua: the per-char
-- State bag + getState/newState and the Mode1/Mode2 slot stubs. The public
-- element contract (Name / Data / GetState / Innate / Mode1Init / Mode2Init /
-- Destory / RevengeCounter / R-Z-X-C-V) stays on init.lua.
--
-- Shape (same as Movesets/Astral and Movesets/Time):
--   - STATIC config  -> <Element>.Data (shared, never written at runtime)
--   - MUTABLE state  -> State[char], created in Innate, wiped in Destory
--   - External reads -> <Element>:GetState(char) (non-creating, nil-safe)
-- This scaffold stays untyped (any) to stay minimal -- when you need real
-- state/config types, copy the pattern from Movesets/Time/Ultils.lua:
-- declare `export type ...` here, import them in init.lua via
-- `type X = Ut.X`.
local Ut = {}

local State: { [Model]: any } = {}
-- Exported for init.lua's lifecycle: GetState reads it, Innate guard-creates
-- into it, Destory nils it. Never reassign the table -- mutate in place.
Ut.State = State

local function newState(): any
	return {}
end
Ut.newState = newState -- init's Innate seeds the bag with this

-- Creating read (the Mode stubs below use it once you fill them in; exported
-- so init.lua can use it too, e.g. in Mode2Init). External callers still go
-- through init's <Element>:GetState, which is deliberately NON-creating.
local function getState(char: Model): any
	local st = State[char]
	if not st then
		st = newState()
		State[char] = st
	end
	return st
end
Ut.getState = getState -- creating read for Mode2Init-style code in init.lua

function Ut.Mode1_R(self: any, char: Model)
end
function Ut.Mode1_Z(self: any, char: Model)
end
function Ut.Mode1_X(self: any, char: Model)
end
function Ut.Mode1_C(self: any, char: Model)
end
function Ut.Mode1_V(self: any, char: Model)
end
function Ut.Mode2_R(self: any, char: Model)
end
function Ut.Mode2_Z(self: any, char: Model)
end
function Ut.Mode2_X(self: any, char: Model)
end
function Ut.Mode2_C(self: any, char: Model)
end
function Ut.Mode2_V(self: any, char: Model)
end

return Ut
