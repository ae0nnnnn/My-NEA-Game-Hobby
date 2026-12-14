-- Time element internals (skill-master restructure, astral-zigzag-dodge plan
-- A0; A2 plain-module contract preserved). Folder triple: init.meta.json +
-- init.lua + Ultils.lua. This half holds what would otherwise be local to
-- init.lua: the per-char State bag + getState/newState, the Mode2 visual
-- teardown, the WeaponSwap queue machinery, CONFIG, the anim/weapon/service
-- refs the slot stubs need, and the Mode1/Mode2 slot stubs themselves. The
-- public element contract (Name / Data / GetState / Innate / Mode1Init /
-- Mode2Init / Destory / DodgeRandomTP / RevengeCounter / R-Z-X-C-V) stays on
-- init.lua. Types are declared AND exported here so init can import them
-- through its `Ut` alias without a circular require (init requires this file,
-- never the other way round).
local Ut = {}

local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")

local SSModules = SS.Modules
local Combat_Data = require(SSModules.Combat.Data.CombatData)
local HelpfullModule = require(SSModules.Other.Helpful)
local CooldownManager = require(SSModules.Combat.CooldownManager)
local AnimationsFolder = RS.Animations
local WeaponsAnimations = AnimationsFolder.Weapons
local WeaponsModels = RS.Models.Weapons
local WeaponsWeld = RS.Welds.Weapons
-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
local VFX = require(RS.Modules.Net.VFX)
local Net = require(RS.Modules.Net.NetworkModule)
local Welds = Combat_Data.Welds
local EquipAnims = Combat_Data.EquipAnims
local IdleAnims = Combat_Data.IdleAnims
local EquipDebounce = Combat_Data.EquipDebounce

local ServerTypes = require(SSModules.ServerTypes)

export type Mode2FX = {
	active: boolean, -- flipped false by teardown; this is the loop's exit condition
	highlights: { Instance }, -- parented to ReplicatedStorage, must be destroyed
	effects: { Instance }, -- re-parented onto parts on every tick
}

-- STATIC config (was per-instance Data on the old Time.new() object):
-- shared by every Time character, never written at runtime. Mode_Module
-- reads Data.Mode1Weapon / Data.Mode2Weapon straight off this table.
export type TimeConfig = {
	Mode1Weapon: string,
	Mode2Weapon: string,
	Mode2Callout: string,
	Dialogue: { string },
	WeaponArsenal: { string },
}

-- Per-character mutable state (the old Data fields that change at runtime).
-- Keyed by the exact Model passed to Innate/Mode1Init/Mode2Init/Destory and
-- wiped in Destory -- bounded by live characters, never accumulates (the
-- failure mode the old module-level keyed tables hit).
export type TimeState = {
	Dodges: number,
	WeaponCounter: number,
	LastHitStat: string?, -- declared pre-refactor, currently unwritten
	Knowledge: number?,   -- declared pre-refactor, currently unwritten
	-- KarmaDamage: per-defender bank of additional damage from Time-attacker hits.
	-- Key = "PLR_" .. UserId for players, "NPC_" .. tostring(defenderObj) for NPCs.
	-- Value = accumulated karma damage waiting to be dealt over time.
	-- Consumed by the passive KarmaDamage loop; wiped if defender's Karma reaches 0.
	-- PassiveManger owns that bookkeeping and wipes on every loop exit.
	-- Pre-refactor this field was deliberately NOT cleared by Destory so a live
	-- loop could keep burning it -- but every Destory path replaced or removed
	-- the element object in the same breath (plr.Cleanup -> re-.new() /
	-- table.clear), so no reachable path could read the old bank either way.
	-- The state wipe in Destory is behaviorally equivalent.
	KarmaDamage: { [string]: number }?,
	Mode2FX: Mode2FX?,
}

-- self type for internal helpers: the shared module itself, with static
-- config on .Data (per-char state comes from the getState upvalue instead).
type TimeSelf = ServerTypes.ElementBase<TimeConfig>

-- ==== plain-module runtime (A2 refactor): one shared module, no .new() ====

local State: { [Model]: TimeState } = {}
-- Exported for init.lua's lifecycle: GetState reads it, Innate guard-creates
-- into it, Destory nils it. Never reassign the table -- mutate in place.
Ut.State = State

local function newState(): TimeState
	return {
		Dodges = 0,
		WeaponCounter = 1,
		KarmaDamage = {},
	}
end
Ut.newState = newState -- init's Innate seeds the bag with this

local function getState(char: Model): TimeState
	local st = State[char]
	if not st then
		st = newState()
		State[char] = st
	end
	return st
end
Ut.getState = getState -- init's Mode2Init reads/creates through this

local function GetNPCFromCharacter(char)
	local plr = game.Players:GetPlayerFromCharacter(char)
	if plr then
		return nil
	end
	local npcModule = require(SSModules.Objects.npc)
	return npcModule.GetNpcFromCharacter(char)
end

-- Destroys the Mode2 visuals and disarms their loop. Idempotent on purpose:
-- three callers share it -- Mode2Init's prologue (so a re-enter cannot orphan
-- the previous run), the loop's own exit (character gone, Destory never
-- called), and Destory itself.
--
-- Flip `active` BEFORE destroying: the loop only touches those instances
-- inside its body, and Luau is cooperative, so while this runs the loop is
-- parked in task.wait. It re-checks `active` the instant it wakes, before the
-- body can run again -- no race, and no need for task.cancel (which would
-- throw anyway on an already-finished thread).
local function teardownMode2(char: Model)
	local st = State[char]
	if not st or not st.Mode2FX then
		return
	end
	local fx = st.Mode2FX
	st.Mode2FX = nil
	fx.active = false
	for _, hl in fx.highlights do
		hl:Destroy()
	end
	for _, effect in fx.effects do
		effect:Destroy()
	end
end
Ut.teardownMode2 = teardownMode2 -- init: Mode1Init / Mode2Init / Destory

local CONFIG = {
	HilightColour = Color3.new(0.211765, 0.015686, 0.352941),
}
Ut.CONFIG = CONFIG -- init's Mode2Init paints the Highlights with this

local SWAP_QUEUE_TTL = 5 -- seconds a queued swap waits before expiring (§2.8)
local SWAP_FRAME_DELAYS = 0 -- §2.2 execution (Been Vetoed by me - Its now Instant if the Vairble is not needed anymore we are still leaving it just i case iw ant to actyally the delay)

-- §2.7 queue state: one pending swap per Identifier (double-press coalesces).
-- Keyed by Player/NPC table -- same identity shape as CooldownManager.
local Queued: { [any]: { char: Model, exp: number } } = {}
local QueueConns: { [any]: { RBXScriptConnection } } = {}
Ut.Queued = Queued -- init's Destory reverse-matches entries on char

local function waitFrames(count: number)
	for _ = 1, count do
		RunService.Heartbeat:Wait()
	end
end

local function clearQueue(Identifier: any)
	local conns = QueueConns[Identifier]
	if conns then
		for _, conn in conns do
			conn:Disconnect()
		end
		QueueConns[Identifier] = nil
	end
	Queued[Identifier] = nil
end
Ut.clearQueue = clearQueue -- init's Destory drops this char's queue

function Ut.Mode1_R(self: TimeSelf, char: Model)
	local plr = game.Players:GetPlayerFromCharacter(char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local torso = char:FindFirstChild("Torso")
	local rightArm = char:FindFirstChild("Right Arm")
	local Identifier = plr or GetNPCFromCharacter(char)
	if not Identifier or not hum or not torso or not rightArm then
		return
	end
	-- §2.4 cooldown gate at press. Stamped inside doSwap, NOT here: the queue
	-- window (up to SWAP_QUEUE_TTL) must not be double-charged.
	if not CooldownManager.CanUse(Identifier, "WeaponSwap") then
		return
	end
	-- One pending per Identifier: a second press while queued coalesces.
	if Queued[Identifier] then
		return
	end
	if EquipDebounce[Identifier] then
		return
	end

	local arsenal = self.Data.WeaponArsenal
	local st = getState(char)
	local TargetWeapon = arsenal[st.WeaponCounter]
	if not TargetWeapon then
		return
	end

	local function doSwap()
		-- §2.8 expiry checks re-run at execution time: the queue can sit for
		-- up to 5s and the char/mode/cooldown may have moved under us.
		if not char.Parent then
			return
		end
		if not char:GetAttribute("Mode1") then
			return
		end
		-- Only gate on Casting (held-skill window). Swing is deliberately
		-- NOT checked: the swap must flow through the swing -- waiting for
		-- Swing=false with continuous M1 holding gives a near-zero flush
		-- window (next buffered M1 re-sets Swing immediately) and the
		-- queued swap gets dropped. The swap never stops the swing anim
		-- (stopAnims is skipped for Time R), so landing mid-swing is safe.
		if char:GetAttribute("Casting") then
			return
		end
		if not CooldownManager.CanUse(Identifier, "WeaponSwap") then
			return
		end
		if EquipDebounce[Identifier] then
			return
		end
		EquipDebounce[Identifier] = true

		char:SetAttribute("CurrentWeapon", TargetWeapon)
		for _, weapon in ipairs(WeaponsModels:GetChildren()) do
			local existing = char:FindFirstChild(weapon.Name)
			if existing then
				existing:Destroy()
			end
		end

		-- ChangeWeapon normally stops these, but its tail is gated by
		-- CheckForAttributes and gets skipped whenever preserved combat state
		-- (Swing/Attacking/Stunned) is set -- so stop them here.
		if IdleAnims[Identifier] then
			IdleAnims[Identifier]:Stop()
		end
		if EquipAnims[Identifier] then
			EquipAnims[Identifier]:Stop()
		end

		-- preserveState (4th param): a utility swap must not unstun the player
		-- (§2.2 usable while stunned) nor reset Swing/Attacking/Mode1/Mode2 --
		-- Mode1 is what re-dispatch (Time:R) reads after the swap.
		local ok = HelpfullModule.ChangeWeapon(Identifier, char, torso, true)
		if not ok then
			EquipDebounce[Identifier] = false
			return
		end
		-- ChangeWeapon force-clears Equipped at its top unconditionally

		char:SetAttribute("Equipped", true)

		if Welds[Identifier] then
			Welds[Identifier].Part0 = rightArm
			Welds[Identifier].C0 = WeaponsWeld[TargetWeapon].HoldingWeaponWeld.C0
		end
		IdleAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[TargetWeapon].Main.Idle)
		EquipAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[TargetWeapon].Main.Equip)
		if IdleAnims[Identifier] then
			IdleAnims[Identifier]:Play()
		end


		local charHRP = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if charHRP then
			Net.Flicker({ char = char }, charHRP.CFrame)
		end
		st.WeaponCounter = (st.WeaponCounter % #arsenal) + 1
		CooldownManager.Set(Identifier, "WeaponSwap")

		EquipDebounce[Identifier] = false
	end

	-- §2.7: queue only for Casting (the held-skill window -- owned by
	-- SlashStorm start/cleanup). Swing alone takes the immediate path:
	-- the swap flows through the swing (doSwap no longer gates on Swing).
	local isCasting = char:GetAttribute("Casting")
	if not isCasting then
		doSwap()
		return
	end

	local entry = { char = char, exp = os.clock() + SWAP_QUEUE_TTL }
	Queued[Identifier] = entry

	local function tryFlush()
		if Queued[Identifier] ~= entry then
			return
		end
		if not char.Parent or os.clock() > entry.exp then
			clearQueue(Identifier)
			return
		end
		if char:GetAttribute("Casting") then
			return
		end
		-- Casting dropped: flush NOW, synchronously on the
		-- attribute change signal.
		clearQueue(Identifier)
		doSwap()
	end

	QueueConns[Identifier] = {
		char:GetAttributeChangedSignal("Casting"):Connect(tryFlush),
		char:GetAttributeChangedSignal("Mode1"):Connect(function()
			if not char:GetAttribute("Mode1") and Queued[Identifier] == entry then
				clearQueue(Identifier)
			end
		end),
		char.AncestryChanged:Connect(function(_, parent)
			if not parent and Queued[Identifier] == entry then
				clearQueue(Identifier)
			end
		end),
		-- Fallback: poll on Heartbeat in case attribute signal races.
		-- tryFlush is idempotent and checks Casting, so this is safe.
		RunService.Heartbeat:Connect(function()
			if Queued[Identifier] == entry then
				tryFlush()
			end
		end),
	}
	-- §2.8 TTL: tryFlush only runs on attribute changes, so a queue that goes
	-- quiet still needs the timer to drop it.
	task.delay(SWAP_QUEUE_TTL, function()
		if Queued[Identifier] == entry then
			clearQueue(Identifier)
		end
	end)
end

function Ut.Mode1_Z(self: TimeSelf, char: Model) end
function Ut.Mode1_X(self: TimeSelf, char: Model) end
function Ut.Mode1_C(self: TimeSelf, char: Model) end
function Ut.Mode2_R(self: TimeSelf, char: Model) end
function Ut.Mode2_Z(self: TimeSelf, char: Model) end
function Ut.Mode2_X(self: TimeSelf, char: Model) end
function Ut.Mode2_C(self: TimeSelf, char: Model) end
function Ut.Mode1_V(self: TimeSelf, char: Model) end
function Ut.Mode2_V(self: TimeSelf, char: Model) end

return Ut
