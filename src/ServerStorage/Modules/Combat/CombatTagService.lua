-- CombatTagService.lua
-- Single global choke for combat tags (players only).
--
-- Single-timer takeover model:
--   * Basic NPC hit  -> PVE,    45s
--   * Player hit     -> Player,  55s (takes over PVE)
--   * Boss/MiniBoss  -> PVE,    600s (10 mins, upgrades PVE only)
-- Once in Player combat, NPC hits only refresh the Player timer (55s) --
-- they never flip it back to PVE nor extend it to 600s.
-- PVE vs PVE is upgrade-only: a bigger timeout replaces a smaller remaining
-- one (boss 600s overrides base 45s), never shortens it.
--
-- NPC victims are never tagged (players-only gate). FightingMomentum simply
-- follows InCombat so Flow/Speed need no changes. Leaving + healthpack code
-- should query GetCombatType / IsInPlayerCombat / GetRemaining / GetTagOwners.

local CombatTagService = {}

local Players = game:GetService("Players")
local SS = game:GetService("ServerStorage")

CombatTagService.Config = {
	BasicNPCTimeout = 45,
	PlayerTimeout = 55,
	BossTimeout = 600, -- 10 mins; Boss + MiniBoss difficulties
}

-- Difficulties that count as "boss" for the 10-min PVE timer.
local BOSS_DIFFICULTIES = {
	Boss = true,
	MiniBoss = true,
}

-- Chars with a live expiry loop (avoids duplicate loops per re-tag).
local ActiveLoops = {}

-- Tag ownership: victimUserId -> set of attackerUserIds with a live claim.
-- A set (not single owner): sorry-all deletes only the forgiver's entry,
-- the victim walks only when nobody else still claims them. Module-side
-- table, NOT an attribute: attributes cannot hold tables. Keyed by player
-- UserId (not char) so respawns never leak entries.
local TagOwners: { [number]: { [number]: boolean } } = {}

local function IsPlayerChar(char: Model): boolean
	if not char then
		return false
	end
	return Players:GetPlayerFromCharacter(char) ~= nil
end

-- Lazy npc lookup (no top-level require: npc -> Helpful -> BlockModule
-- would cycle back through this service's callers at load time).
local function GetNPCDifficulty(attackerChar: Model): string?
	local ok, npcModule = pcall(require, SS.Modules.Objects.npc)
	if not ok or not npcModule or not npcModule.GetNpcFromCharacter then
		return nil
	end
	local ok2, npcObj = pcall(npcModule.GetNpcFromCharacter, attackerChar)
	if not ok2 or not npcObj then
		return nil
	end
	return npcObj.Difficulty
end

-- Lazy party lookup (same cycle-safe pattern: PartyService must never
-- require this module back at load time).
local function AreAllied(victimChar: Model, attackerChar: Model): boolean
	local ok, partyService = pcall(require, SS.Modules.Party.PartyService)
	if not ok or not partyService or not partyService.AreAllied then
		return false
	end
	local ok2, allied = pcall(partyService.AreAllied, attackerChar, victimChar)
	return ok2 and allied == true
end

local function GetPlayerUserId(char: Model?): number?
	if not char then
		return nil
	end
	local player = Players:GetPlayerFromCharacter(char)
	return player and player.UserId or nil
end

local function AddOwner(victimId: number, attackerId: number?)
	if not attackerId then
		return
	end
	local set = TagOwners[victimId]
	if not set then
		set = {}
		TagOwners[victimId] = set
	end
	set[attackerId] = true
end

local function ClearOwners(victimId: number)
	TagOwners[victimId] = nil
end

local function IsSetEmpty(victimId: number): boolean
	return next(TagOwners[victimId] or {}) == nil
end

-- Returns combat type + timeout for an attacker, or nil when untaggable
-- (no attacker model: environmental damage is intentionally not tagged).
local function ResolveAttacker(attackerChar: Model?): (string?, number)
	if not attackerChar or not attackerChar.Parent then
		return nil, 0
	end
	if Players:GetPlayerFromCharacter(attackerChar) then
		return "Player", CombatTagService.Config.PlayerTimeout
	end
	local difficulty = GetNPCDifficulty(attackerChar)
	if difficulty and BOSS_DIFFICULTIES[difficulty] then
		return "PVE", CombatTagService.Config.BossTimeout
	end
	-- Unknown non-player attacker (e.g. dummy rigs with no NPC object)
	-- still counts as basic PVE so testing tags work.
	return "PVE", CombatTagService.Config.BasicNPCTimeout
end

local function EnsureDefaults(char: Model)
	if char:GetAttribute("InCombat") == nil then
		char:SetAttribute("InCombat", false)
	end
	if char:GetAttribute("LastCombatTime") == nil then
		char:SetAttribute("LastCombatTime", 0)
	end
	if char:GetAttribute("CombatExpire") == nil then
		char:SetAttribute("CombatExpire", 0)
	end
	if char:GetAttribute("FightingMomentum") == nil then
		char:SetAttribute("FightingMomentum", false)
	end
end

local function ClearCombat(char: Model)
	if not char or not char.Parent then
		return
	end
	local victimId = GetPlayerUserId(char)
	if victimId then
		ClearOwners(victimId)
	end
	char:SetAttribute("InCombat", false)
	char:SetAttribute("CombatType", nil)
	char:SetAttribute("FightingMomentum", false)
end

-- Starts (or reuses) the 1s expiry loop for a player char. Players-only:
-- NPC chars return immediately with no flags and no loop.
function CombatTagService.Track(char: Model)
	if not char then
		return
	end
	if not IsPlayerChar(char) then
		return
	end
	EnsureDefaults(char)
	if ActiveLoops[char] then
		return
	end
	ActiveLoops[char] = true

	task.spawn(function()
		while char.Parent do
			task.wait(1)
			if not char.Parent then
				break
			end
			if char:GetAttribute("InCombat") == true then
				local expire = char:GetAttribute("CombatExpire") or 0
				if tick() >= expire then
					ClearCombat(char)
				end
			end
		end
		ActiveLoops[char] = nil
	end)
end

-- The ONLY writer of combat tags. victimChar must be a player char;
-- attackerChar determines type + timeout (see ResolveAttacker).
function CombatTagService.TagCombat(victimChar: Model, attackerChar: Model?)
	if not victimChar or not victimChar.Parent then
		return
	end
	-- Players-only gate: NPCs never enter combat, flags untouched.
	if not IsPlayerChar(victimChar) then
		return
	end
	-- Party allies never tag each other (damage still flows untouched).
	if attackerChar and attackerChar.Parent and IsPlayerChar(attackerChar) then
		if AreAllied(victimChar, attackerChar) then
			return
		end
	end
	local atkType, timeout = ResolveAttacker(attackerChar)
	if not atkType then
		return
	end

	EnsureDefaults(victimChar)
	-- tick() basis: stamps replicate to clients, and os.clock() is per-machine CPU time.
	local now = tick()
	local inCombat = victimChar:GetAttribute("InCombat") == true
	local curType = victimChar:GetAttribute("CombatType")
	-- Player attackers hold a claim on the window (sorry-all releases one
	-- claim at a time). NPC hits never touch the set.
	local attackerId = if atkType == "Player" then GetPlayerUserId(attackerChar) else nil
	local victimId = GetPlayerUserId(victimChar) :: number

	if not inCombat or curType == nil then
		ClearOwners(victimId)
		AddOwner(victimId, attackerId)
		victimChar:SetAttribute("InCombat", true)
		victimChar:SetAttribute("CombatType", atkType)
		victimChar:SetAttribute("LastCombatTime", now)
		victimChar:SetAttribute("CombatExpire", now + timeout)
		victimChar:SetAttribute("FightingMomentum", true)
	elseif curType == "Player" then
		-- Player combat owns the timer now: any further hit (player or NPC)
		-- only refreshes the Player window. Player hits add their claim;
		-- NPC refreshes change nothing about ownership.
		AddOwner(victimId, attackerId)
		victimChar:SetAttribute("LastCombatTime", now)
		victimChar:SetAttribute("CombatExpire", now + CombatTagService.Config.PlayerTimeout)
		victimChar:SetAttribute("FightingMomentum", true)
	elseif atkType == "Player" then
		-- Takeover: PVE -> Player, Player window applies. The new attacker
		-- joins the claim set (old PVE window had no owners to inherit).
		ClearOwners(victimId)
		AddOwner(victimId, attackerId)
		victimChar:SetAttribute("CombatType", "Player")
		victimChar:SetAttribute("LastCombatTime", now)
		victimChar:SetAttribute("CombatExpire", now + CombatTagService.Config.PlayerTimeout)
		victimChar:SetAttribute("FightingMomentum", true)
	else
		-- PVE vs PVE: upgrade-only, never shorten.
		local expire = victimChar:GetAttribute("CombatExpire") or 0
		if timeout > (expire - now) then
			victimChar:SetAttribute("LastCombatTime", now)
			victimChar:SetAttribute("CombatExpire", now + timeout)
			victimChar:SetAttribute("FightingMomentum", true)
		end
	end

	CombatTagService.Track(victimChar)
end

-- Query API for leaving / healthpack logic (the only readers of CombatType).
function CombatTagService.GetCombatType(char: Model): string?
	if not char then
		return nil
	end
	if char:GetAttribute("InCombat") ~= true then
		return nil
	end
	local t = char:GetAttribute("CombatType")
	if t == "Player" or t == "PVE" then
		return t
	end
	return nil
end

function CombatTagService.IsInPlayerCombat(char: Model): boolean
	return CombatTagService.GetCombatType(char) == "Player"
end

function CombatTagService.IsInCombat(char: Model): boolean
	return char ~= nil and char:GetAttribute("InCombat") == true
end

function CombatTagService.GetRemaining(char: Model): number
	if not char or char:GetAttribute("InCombat") ~= true then
		return 0
	end
	local expire = char:GetAttribute("CombatExpire") or 0
	return math.max(0, expire - tick())
end

-- UserIds of the player attackers with a live claim on this victim's
-- window, or empty (PVE tag / not in combat). NPC hits never hold claims.
function CombatTagService.GetTagOwners(char: Model): { number }
	local out: { number } = {}
	local victimId = GetPlayerUserId(char)
	if not victimId or char:GetAttribute("InCombat") ~= true then
		return out
	end
	for attackerId in pairs(TagOwners[victimId] or {}) do
		table.insert(out, attackerId)
	end
	return out
end

-- Sorry-all: releases ONLY the forgiver's claim on every victim. A victim
-- walks only when nobody else still claims them -- cooperating players can
-- no longer wipe each other's windows to dodge the timer. PVE tags hold no
-- claims and are never touched. Returns how many victims walked, for chat.
function CombatTagService.ForgiveAll(forgiver: Player): number
	local id = forgiver and forgiver.UserId or nil
	if not id then
		return 0
	end
	local released = 0
	for _, player in ipairs(Players:GetPlayers()) do
		local victimId = player.UserId
		local set = TagOwners[victimId]
		if set and set[id] then
			set[id] = nil
			local char = player.Character
			if char and char.Parent
				and char:GetAttribute("InCombat") == true
				and char:GetAttribute("CombatType") == "Player"
				and IsSetEmpty(victimId) then
				ClearCombat(char)
				released += 1
			end
			if IsSetEmpty(victimId) then
				TagOwners[victimId] = nil
			end
		end
	end
	return released
end

-- Disconnect cleanup: a departed victim's entry dies with them (respawns
-- re-tag fresh); a departed attacker's claims release so victims aren't
-- stuck behind someone who can never forgive. A victim left with zero
-- claims walks immediately, same as ForgiveAll.
Players.PlayerRemoving:Connect(function(player: Player)
	local id = player.UserId
	TagOwners[id] = nil
	for victimId, set in pairs(TagOwners) do
		if set[id] then
			set[id] = nil
			if IsSetEmpty(victimId) then
				TagOwners[victimId] = nil
				local victim = Players:GetPlayerByUserId(victimId)
				local char = victim and victim.Character or nil
				if char and char.Parent
					and char:GetAttribute("InCombat") == true
					and char:GetAttribute("CombatType") == "Player" then
					ClearCombat(char)
				end
			end
		end
	end
end)

return CombatTagService
