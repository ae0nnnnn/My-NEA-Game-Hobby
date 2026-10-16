-- DefensiveReact.lua
-- Shared NPC defensive dice, extracted from SmallFry (faithful port).
-- Reads the ATTACKER's skill entry (CanParry / CanHyprParry / HitType) instead
-- of rolling one generic cascade for every intent. Skills that declare
-- themselves unparryable get no dice at all; "Multi" skills (held hitboxes
-- like SlashStorm) are re-rolled while the intent persists; everything else
-- gets one roll per intent. Feint interception lives in the brain (it owns
-- the counters, returns "Baited" directly); only the snapshot feeds the
-- feint-shake term here.

local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules

local IntentService = require(SSModules.Combat.IntentService)
local SkillInfo = require(SSModules.Dictionaries.SkillInfo)
local ServerTypes = require(SSModules.ServerTypes)

local DefensiveReact = {}

export type Chances = {
	Block: number,
	Dodge: number,
	-- Inverted-dice base: probability the parry attempt WHIFFS outright
	-- (tier-scaled in NPC_Info.AIParams, falls back to DEFAULT_WHIFF).
	WhiffBase: number?,
}

export type Reactor = {
	Npc: ServerTypes.NPC,
	Chances: Chances,
	-- Bait snapshot (brain owns the counters, syncs per call; feeds the
	-- feint-shake term in currentWhiff).
	FeintsSeen: number,
	LastFeintTick: number,
	-- Fatigue bookkeeping: os.clock() stamps of landed parries (pruned to
	-- FATIGUE_WINDOW on every roll; brains init to {}).
	ParryStamps: { number },
}

-- Re-roll cadence for Multi skills (storm ticks every 0.1s: ~4 ticks per
-- fresh dice, AP frames bridge between). Bounded so a stale intent can never
-- spin forever.
local REROLL_INTERVAL = 0.4
local REROLL_MAX_DURATION = 5

-- Inverted-dice knobs (rushdown engine): pressure accumulates instead of a
-- flat wall. Tier bases live in NPC_Info.AIParams.WhiffBase.
local DEFAULT_WHIFF = 0.10
local WHIFF_FATIGUE = 0.12 -- +whiff per parry landed inside the window
local FATIGUE_WINDOW = 4 -- seconds; stamps age out independently (no cliff)
local WHIFF_CAP = 0.55
local FEINT_WHIFF = 0.10 -- +whiff per seen feint (existing 5s feint decay)
local MAX_STAMPS = 8

local loopTokens: { [Model]: number } = {}

local function defenderChar(r: Reactor): Model?
	local npc = r.Npc
	if not npc then
		return nil
	end
	return npc.Character
end

local function isAlive(char: Model?): boolean
	if char == nil or char.Parent == nil then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and (hum :: Humanoid).Health > 0
end

local function isArmed(char: Model?): boolean
	return char ~= nil
		and ((char :: Model):GetAttribute("Parrying") == true or (char :: Model):GetAttribute("HyprParry") == true)
end

local function cancelWindup(r: Reactor): boolean
	local npcChar = defenderChar(r)
	if npcChar and (npcChar:GetAttribute("Attacking") or npcChar:GetAttribute("Swing")) then
		pcall(function()
			r.Npc:CancelAttack()
		end)
		if npcChar:GetAttribute("Attacking") or npcChar:GetAttribute("Swing") then
			return false
		end
	end
	return true
end

local function dropBlock(r: Reactor)
	local npcChar = defenderChar(r)
	if npcChar and npcChar:GetAttribute("IsBlocking") == true then
		pcall(function()
			r.Npc:Unblock()
		end)
	end
end

-- Executes one parry attempt; confirms the window actually armed.
-- On success stamps the parry (feeds fatigue: rushdown strings rattle him).
local function attemptParry(r: Reactor): boolean
	if not cancelWindup(r) then
		return false
	end
	dropBlock(r)
	pcall(function()
		r.Npc:Parry()
	end)
	if not isArmed(defenderChar(r)) then
		return false
	end
	local stamps = r.ParryStamps
	if stamps then
		table.insert(stamps, os.clock())
		while #stamps > MAX_STAMPS do
			table.remove(stamps, 1)
		end
	end
	return true
end

-- Current whiff probability: tier base + fatigue (recent landed parries) +
-- feint-shake (recent seen feints), capped. Prunes stale stamps every roll.
local function currentWhiff(r: Reactor): number
	local now = os.clock()
	if r.FeintsSeen > 0 and now - r.LastFeintTick > 5 then
		r.FeintsSeen = 0
	end
	local stamps = r.ParryStamps
	if stamps then
		for i = #stamps, 1, -1 do
			if now - stamps[i] > FATIGUE_WINDOW then
				table.remove(stamps, i)
			end
		end
	end
	local w = r.Chances.WhiffBase or DEFAULT_WHIFF
	w += WHIFF_FATIGUE * (stamps and #stamps or 0)
	w += FEINT_WHIFF * (r.FeintsSeen or 0)
	if w > WHIFF_CAP then
		w = WHIFF_CAP
	end
	return w
end

-- One dice pass against a single intent. Returns
-- "Parry" | "Block" | "Dodge" | "Baited" | nil.
-- Feint never reaches here: the brain intercepts it first (owns the counters
-- on obj, returns "Baited" directly). The snapshot above feeds the
-- feint-shake term in currentWhiff.
function DefensiveReact.Evaluate(_attacker: Model, intent: string, r: Reactor): string?
	local whiff = currentWhiff(r)

	-- Shared fallback: a whiffed parry still blocks/dodges (he never just
	-- stands there). Unchanged cascade, now reached via whiff not via fail.
	local function fallback(): string?
		if math.random() < r.Chances.Block then
			pcall(function()
				r.Npc:Block()
			end)
			return "Block"
		elseif math.random() < r.Chances.Dodge then
			dropBlock(r)
			pcall(function()
				r.Npc:Dodge()
			end)
			return "Dodge"
		end
		return nil
	end

	if intent == "Swing" then
		-- Inverted: parry is the default, dice only decides the whiff.
		if math.random() < whiff then
			return fallback()
		end
		return if attemptParry(r) then "Parry" else nil
	end

	if intent == "RevengeCounter" then
		-- Revenge isn't a skill entry, so no SkillInfo read. Hypr-weighted
		-- organically: successes nil both CDs (ClearParryState), so the next
		-- attempt almost always arms a HyprParry window when off marker.
		if math.random() < whiff then
			return fallback()
		end
		return if attemptParry(r) then "Parry" else nil
	end

	-- Skill intent: read the skill entry, don't just roll. Unparryable stays
	-- unparryable; everything else inverts like Swing (whiff-or-attempt, no
	-- Block/Dodge fallback — same as the old shape, which had none either).
	local skillData = SkillInfo.getSkill(intent)
	if not skillData then
		return nil
	end
	local canParry = skillData.CanParry ~= false
	local canHypr = skillData.CanHyprParry == true
	if not canParry and not canHypr then
		return nil
	end
	if math.random() < whiff then
		return nil
	end
	return if attemptParry(r) then "Parry" else nil
end

-- One roll now; Multi skills keep re-rolling while the intent persists.
-- Returns the first result ("Parry" | "Block" | "Dodge" | "Baited" | nil).
function DefensiveReact.React(attacker: Model, r: Reactor): string?
	local intent = IntentService.GetIntent(attacker, nil)
	if not intent or intent == "None" then
		return nil
	end
	local result = DefensiveReact.Evaluate(attacker, intent, r)

	local skillData = SkillInfo.getSkill(intent)
	local hitType = if skillData and typeof(skillData.HitType) == "string" then skillData.HitType else "Single"
	if hitType ~= "Multi" then
		return result
	end

	-- Multi loop: fresh dice on a human cadence while the storm persists.
	-- Invalidates any previous loop for this attacker (re-set intent) via token.
	local token = (loopTokens[attacker] or 0) + 1
	loopTokens[attacker] = token
	local startedAt = os.clock()
	-- All exits break (never return): every path flows through the token
	-- cleanup below, so dead loops can't orphan entries keyed by Model.
	task.spawn(function()
		while os.clock() - startedAt < REROLL_MAX_DURATION do
			task.wait(REROLL_INTERVAL)
			if loopTokens[attacker] ~= token then
				break
			end
			if not isAlive(attacker) or not isAlive(defenderChar(r)) then
				break
			end
			local cur = IntentService.GetIntent(attacker, nil)
			if not cur or cur ~= intent then
				break
			end
			-- Window already armed: AP frames own the follow-ups, don't churn.
			if isArmed(defenderChar(r)) then
				continue
			end
			DefensiveReact.Evaluate(attacker, cur, r)
		end
		if loopTokens[attacker] == token then
			loopTokens[attacker] = nil
		end
	end)

	return result
end

-- Kill a running Multi loop (brain death/cleanup). Loops also self-terminate.
function DefensiveReact.Cancel(attacker: Model)
	loopTokens[attacker] = (loopTokens[attacker] or 0) + 1
end

return DefensiveReact
