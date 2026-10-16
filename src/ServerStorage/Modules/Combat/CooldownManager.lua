--!strict
-- Central server-authoritative cooldown store.
-- Timestamp compare only: no loops, no task.delay booleans.
-- Keyed by identifier (Player or NPC table) -> skillName -> entry.
-- Base durations live in SkillInfo (SkillInfo.getSkill(name).Cooldown);
-- skills with no data entry (e.g. Blink) pass an explicit overrideDuration.
-- Costs (Stamina/Mana/MF) stay in Helpful.ManageCosts -- this module is time only.

local Players = game:GetService("Players")
local SS = game:GetService("ServerStorage")

local SSModules = SS.Modules
local SkillInfo = require(SSModules.Dictionaries.SkillInfo)

export type ModifierMode = "Multiply" | "Add" | "Subtract"
export type CooldownModifier = number | { Mode: ModifierMode, Value: number }
export type CooldownEntry = {
	Total: number,
	Started: number,
}
-- Player for players, table for NPC objects (npc table is cyclic, never replicated).
export type CooldownId = Player | { [string]: any }
export type CooldownSnapshot = {
	Remaining: number,
	Total: number,
}

type Store = { [any]: { [string]: CooldownEntry } }

local CooldownManager = {}

local Store: Store = {}
-- Weak keys: NPC identifiers are object tables; a destroyed NPC that never
-- reached ClearForPlayer must not pin its entry (and object) forever.
-- Player keys are cleared on leave anyway; weak is consistent.
setmetatable(Store, { __mode = "k" })

-- Explicit durations for cooldowns with no SkillInfo entry.
-- Prefer adding Cooldown to SkillInfo; this is the escape hatch.
local Fallbacks: { [string]: number } = {
	Blink = 0.5,
}

-- Live-entry read with expiry prune: expired entries delete on touch, and
-- emptied inners drop, so the store only ever shrinks between Sets.
local function getLiveEntry(identifier: any, skillName: string): CooldownEntry?
	if identifier == nil or type(skillName) ~= "string" then
		return nil
	end
	local inner = Store[identifier]
	if not inner then
		return nil
	end
	local entry = inner[skillName]
	if not entry then
		return nil
	end
	if (os.clock() - entry.Started) >= entry.Total then
		inner[skillName] = nil
		if next(inner) == nil then
			Store[identifier] = nil
		end
		return nil
	end
	return entry
end

local function resolveDuration(base: number, modifier: CooldownModifier?): number
	if modifier == nil then
		return math.max(0, base)
	end
	if typeof(modifier) == "number" then
		return math.max(0, base * (modifier :: number))
	end
	local m = modifier :: { Mode: ModifierMode, Value: number }
	local mode: ModifierMode = m.Mode
	local value: number = m.Value
	if mode == "Multiply" then
		return math.max(0, base * value)
	elseif mode == "Add" then
		return math.max(0, base + value)
	elseif mode == "Subtract" then
		return math.max(0, base - value)
	end
	warn(("[CooldownManager] unknown modifier mode %s"):format(tostring(mode)))
	return math.max(0, base)
end

-- Single source for base values: SkillInfo > Fallbacks > fail-closed 1s.
function CooldownManager.GetBaseCooldown(skillName: string): number
	if type(skillName) ~= "string" then
		return 0
	end
	local base: number? = nil
	local ok, data = pcall(SkillInfo.getSkill, skillName)
	if ok and type(data) == "table" then
		local raw = (data :: any).Cooldown
		if typeof(raw) == "number" then
			base = raw
		end
	end
	if base == nil then
		base = Fallbacks[skillName]
	end
	if base == nil then
		-- Fail closed: an unknown skill waits 1s instead of spamming free.
		-- Prefer adding a real Cooldown to SkillInfo (or Fallbacks).
		warn(("[CooldownManager] no duration for skill %s; failing closed (1s)"):format(skillName))
		return 1
	end
	return math.max(0, base :: number)
end

function CooldownManager.CanUse(identifier: any, skillName: string): boolean
	if identifier == nil or type(skillName) ~= "string" then
		return false
	end
	local inner = Store[identifier]
	if not inner then
		return true
	end
	local entry = getLiveEntry(identifier, skillName)
	if not entry then
		return true
	end
	return (os.clock() - entry.Started) >= entry.Total
end

function CooldownManager.GetRemaining(identifier: any, skillName: string): number
	if identifier == nil or type(skillName) ~= "string" then
		return 0
	end
	local inner = Store[identifier]
	if not inner then
		return 0
	end
	local entry = getLiveEntry(identifier, skillName)
	if not entry then
		return 0
	end
	local remaining = entry.Total - (os.clock() - entry.Started)
	if remaining <= 0 then
		return 0
	end
	return remaining
end

function CooldownManager.GetTotal(identifier: any, skillName: string): number?
	if identifier == nil or type(skillName) ~= "string" then
		return nil
	end
	local inner = Store[identifier]
	if not inner then
		return nil
	end
	local entry = getLiveEntry(identifier, skillName)
	if not entry then
		return nil
	end
	return entry.Total
end

-- Starts (or restarts) a cooldown. Returns the resolved total.
-- overrideDuration skips the SkillInfo lookup (for Blink-style extras).
-- modifier applies Multiply (number shorthand) / Add / Subtract on top.
function CooldownManager.Set(
	identifier: any,
	skillName: string,
	overrideDuration: number?,
	modifier: CooldownModifier?
): number
	if identifier == nil or type(skillName) ~= "string" then
		warn("[CooldownManager] Set called with invalid identifier/skillName")
		return 0
	end
	local base: number
	if overrideDuration ~= nil then
		base = math.max(0, overrideDuration :: number)
	else
		base = CooldownManager.GetBaseCooldown(skillName)
	end
	local total = resolveDuration(base, modifier)
	local inner = Store[identifier]
	if not inner then
		inner = {}
		Store[identifier] = inner
	end
	inner[skillName] = { Total = total, Started = os.clock() }
	return total
end

CooldownManager.Start = CooldownManager.Set

-- Read-only snapshot for future GUI replication (Bridge sends it, never IntValues).
function CooldownManager.Snapshot(identifier: any, skillName: string): CooldownSnapshot
	local entry = getLiveEntry(identifier, skillName)
	if not entry then
		return { Remaining = 0, Total = 0 }
	end
	local remaining = entry.Total - (os.clock() - entry.Started)
	if remaining <= 0 then
		return { Remaining = 0, Total = entry.Total }
	end
	return { Remaining = remaining, Total = entry.Total }
end

function CooldownManager.Clear(identifier: any, skillName: string)
	if identifier == nil or type(skillName) ~= "string" then
		return
	end
	local inner = Store[identifier]
	if not inner then
		return
	end
	inner[skillName] = nil
	if next(inner) == nil then
		Store[identifier] = nil
	end
end

function CooldownManager.ClearForPlayer(identifier: any)
	if identifier == nil then
		return
	end
	Store[identifier] = nil
end

Players.PlayerRemoving:Connect(function(plr: Player)
	CooldownManager.ClearForPlayer(plr)
end)

return CooldownManager
