-- Time element entry point (skill-master restructure, astral-zigzag-dodge
-- plan A0; A2 plain-module contract preserved): NO .new(), NO metatable, ONE
-- shared module required by every Time character.
--   - STATIC config  -> Time.Data (shared, never written at runtime)
--   - MUTABLE state  -> State[char] (in Ultils; created in Innate / lazily by
--     getState, wiped in Destory; the old Data.Dodges / WeaponCounter /
--     KarmaDamage / Mode2FX live there now)
--   - External reads -> Time:GetState(char) (non-creating, nil-safe)
-- Callers keep colon calls: Time:R(char) / Time:Innate(char) ... with self
-- = the module itself; per-char state is looked up BY CHAR, never self.
-- Internals (state bag, queue machinery, teardownMode2, slot stubs) and the
-- exported types live in sibling Ultils.lua -- required once, below.
local Time = {}
local Ut = require(script.Ultils)
type TimeState = Ut.TimeState
type Mode2FX = Ut.Mode2FX

local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

-- STATIC config (was per-instance Data on the old Time.new() object):
-- shared by every Time character, never written at runtime. Mode_Module
-- reads Data.Mode1Weapon / Data.Mode2Weapon straight off this table.
Time.Name = "Time"
Time.Data = {
	Mode1Weapon = "Fractured_Kunai",
	Mode2Weapon = "TwinSpears",
	Mode2Callout = "...",
	Dialogue = {
		"<h>Asmondaios<h><sound:rbxassetid://98570702510642>It seems I need to drop the funny guy act huh<sound:rbxassetid://98570702510642>",
		"<h>Lunara<h><sound:rbxassetid://137940291335732> Well no, doofus<sound:rbxassetid://137940291335732>",
		"<h>Asmondaios<h><sound:rbxassetid://98570702510642><shake>Ow !</shake> my Bad, So we need to pull out all the stops then<sound:rbxassetid://98570702510642>",
		"<h>???<h><shake><colour:#FF0000>Crazy</colour:#FF0000></shake> monkey!",
	},
	WeaponArsenal = {
		"Wyvern",
		"ShootingStar", -- Judgement 
		"Fractured_Kunai",  -- Fang
		"DrakeFang",
		"Wyvern", -- Glock
	},
}

-- Public accessor for external consumers (HitService, PassiveManger,
-- Mode_Module). Deliberately NON-creating: nil before Innate / after
-- Destory, so a stale read can never resurrect a wiped entry.
function Time:GetState(char: Model): TimeState?
	return Ut.State[char]
end

function Time:Innate(char: Model)
	print("Yol")
	-- A2: create this character's state bag. Guarded -- Innate should fire
	-- once per Model, but a re-fire must not orphan a live Mode2FX run.
	if not Ut.State[char] then
		Ut.State[char] = Ut.newState()
	end
end

function Time:Mode1Init(char: Model) 
	-- Going Back to Mode 1 should also tear down mode2
	Ut.teardownMode2(char)
end


function Time:Mode2Init(char: Model)
	if not char then
		return
	end
	-- Prologue: re-entering Mode2 must tear the previous run down first,
	-- otherwise the state's Mode2FX is overwritten while the old thread keeps
	-- running with its own captured Highlights -- unreachable and permanent.
	Ut.teardownMode2(char)

	local st = Ut.getState(char)
	st.Dodges = 21
	st.KarmaDamage = {}

	local function pickpart(): BasePart -- I know this is ineffient but lets leave it for now
		local Selection = {}
		for _, item in char:GetDescendants() do
			if item:IsA("BasePart") then
				table.insert(Selection, item)
			end
		end

		local poniter = math.random(1, #Selection)
		return Selection[poniter]
	end

	local hl1 = Instance.new("Highlight", RS)
	hl1.DepthMode = Enum.HighlightDepthMode.Occluded
	hl1.OutlineTransparency = 1
	hl1.FillColor = Ut.CONFIG.HilightColour
	hl1.OutlineColor = Ut.CONFIG.HilightColour
	hl1.FillTransparency = -74

	local hl2 = hl1:Clone()
	hl2.Parent = RS

	local hl3 = hl1:Clone()
	hl3.Parent = RS

	local temp = RS.Effects.Combat:FindFirstChild("Glitch",true)
	local Effect1 = temp:Clone() ::Instance
	local effect2 = temp:Clone() ::Instance
	local effect3 = temp:Clone() ::Instance


	local fx: Mode2FX = {
		active = true,
		highlights = { hl1, hl2, hl3 },
		effects = { Effect1, effect2, effect3 },
	}
	st.Mode2FX = fx

	task.spawn(function()
		while fx.active and char.Parent do
			local part1 = pickpart()
			local part2 = pickpart()
			local part3 = pickpart()

			while part1 == part2 do
				part2 = pickpart()
			end

			while part3 == part1 or part3 == part2 do
				part3 = pickpart()
			end

			hl1.Adornee = part1
			Effect1.Parent = part1
			hl2.Adornee = part2
			effect2.Parent = part2
			hl3.Adornee = part3
			effect3.Parent = part3

			local rng = Random.new()
			local waitTime = rng:NextNumber(0.05, 0.1)
			task.wait(waitTime)
		end

		local stNow = Ut.State[char]
		if stNow and stNow.Mode2FX == fx then
			Ut.teardownMode2(char)
		end
	end)


end


function Time:RevengeCounter(char: Model, target: Model) end

function Time:R(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_R(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_R(self, char)
	end
end

function Time:Z(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_Z(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_Z(self, char)
	end
end

function Time:X(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_X(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_X(self, char)
	end
end

function Time:C(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_C(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_C(self, char)
	end
end

function Time:V(char: Model)
	if char:GetAttribute("Mode2") then
		Ut.Mode2_V(self, char)
	elseif char:GetAttribute("Mode1") then
		Ut.Mode1_V(self, char)
	end
end

-- Lifecycle teardown: stop the Mode2 loop, destroy its visuals, drop queued
-- swaps and wipe this char's state bag.
--
-- KarmaDamage dies with the bag (rationale on the TimeState field): its keys
-- are opaque strings with no reverse lookup to a defender Model, so this
-- module cannot decrement that defender's PendingKarma to match. Pre-refactor
-- code deliberately left the bank on the (outliving) object -- but every
-- Destory path replaced or removed that object in the same breath, so no loop
-- could read it either way; equivalent outcome (see TimeState.KarmaDamage).
--
-- `char` is taken for signature parity with Innate/Mode1Init/Mode2Init so the
-- caller passes it uniformly; here it is the State key being wiped.
function Time:Destory(char: Model)
	Ut.teardownMode2(char)
	-- Drop any queued WeaponSwap owned by this character (§2.8): the queue
	-- keys are Identifiers, so reverse-match on the captured char.
	for id, entry in pairs(Ut.Queued) do
		if entry.char == char then
			Ut.clearQueue(id)
		end
	end
	-- A2: wipe the whole state bag (replaces the old `Data.Dodges = 0`).
	-- Readers use GetState(char) + `or 0`, so a nil bag reads as 0 charges --
	-- the same value the old reset produced.
	Ut.State[char] = nil
end

return Time
