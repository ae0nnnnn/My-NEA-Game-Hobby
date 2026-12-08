-- Astral client moveset internals (astral-zigzag-dodge plan A3 + clone-only
-- redesign, STAGGERED-CONSUMPTION v3 2026-11-12). Folder triple: init.meta.json +
-- init.lua + Ultils.lua. This half holds what would otherwise be local to
-- init.lua: the Astral-only dodge configuration table.
--
-- LOCKED RULE (plan A3): nothing in here may become a field on
-- Movement/Data.lua's shared DataSet. Every zigzag/clone/cue/charge number
-- that is Astral-specific lives in Ut.CONFIG, consumed by Astral.Dodge
-- (init.lua) and Dodge.lua's charge gate -- Data.lua stays generic
-- for every other element. (Reading Data.lua's timing numbers to DOCUMENT a
-- constraint below is not contamination.)
--
-- LOCKED RULE (Multi-Part Skills plan): NO raw TweenService / Debris in this
-- file -- compose shared primitives from EffectsModule (EmitEffect,
-- GlassPulse, Flicker, Highlight, AfterImage, ...), the "Helpful.lua of VFX".
--
-- CLONE-ONLY REDESIGN v3 (user spec 2026-11-12, supersedes plan B1, the
-- first clone-only pass AND static-ladder v2's FIFO):
--   - The character's velocity is NEVER steered: it goes straight forward
--     at the unchanged dodge peak for the whole window. The old segment
--     steerer (makeSteerer) is gone with it.
--   - The zigzag is read entirely from STATIC afterimage clones laid out
--     as three LISTS: RIGHT 3 (laddered CloneOffset -> middle), LEFT 3
--     (same, mirrored), then FORWARD 2 dead on the centerline -- user
--     2026-11-12 reference-video re-read: "right 3 / left 3 / then 2
--     going foward untill we are visble".
--   - Consumption is the STAGGERED TWEEN-OUT (supersedes the old FIFO):
--       (1) the LAST clone of a list tween-outs every OLDER clone of that
--           list -- for a 3-list that is exactly "as the last clone in the
--           list is placed we tween out the oldest two";
--       (2) the FIRST clone of the NEXT list tween-outs the PREVIOUS
--           list's final clone -- "when the new list starts tween out the
--           final clone";
--       (3) the FINAL list is never consumed -- its 2 clones hold until
--           the shared end fade.
--   - Cadence 0.025 (was 0.04): "speed this up quite alot as we are not
--     actually meant to be able to use all the clones (we are only meant
--     to be able to catch glimses)". CloneOutDur is the fast dissolve
--     length so the lists actually CLEAR instead of stacking.
--   - No blink (v1 had one): a clone persists in place until the stagger
--     rule tweens it out or the end fade takes it (EffectsModule owns
--     both).
--   - "Increase the distance from the middle": CloneOffset is the width
--     knob (world studs, farthest rung of each half's ladder).
--   - No exit highlight on reappear (plan B4b dropped).
--
-- DOUBLE-DODGE CHARGES (user spec 2026-11-12): Astral Mode2 dodges (all
-- kinds, one shared bank) draw from Ut.CONFIG.DodgeCharges -- two back-to-
-- back dodges free, the SECOND dodge's Stop starts the normal cooldown,
-- cooldown expiry refills the bank, dodge cancel refunds exactly one charge.
-- Dodge.lua (client/NPC gate) and MovementValidator (server mirror) both
-- read Astral.DodgeCharges through this table.
local Ut = {}

export type CloneSpawn = {
	at: number, -- seconds after dodge launch (absolute schedule time)
	side: number, -- +1 = RIGHT rung, -1 = LEFT rung, 0 = centered (the FORWARD list)
	offset: number, -- signed studs off the movement centerline (+ right, - left, 0 fwd)
	set: number, -- 1-based index of the clone LIST this spawn belongs to
	index: number, -- 1-based position of this spawn WITHIN its list
	count: number, -- how many spawns the list holds (3 / 3 / 2)
}

export type CloneSet = {
	side: number, -- +1 = right of the movement centerline, -1 = left, 0 = ON it
	times: { number }, -- spawn times for this set (ascending)
}

export type Config = {
	CloneOffset: number,
	CloneOutDur: number,
	Sets: { CloneSet },
	DodgeDuration: number,
	DodgeDistanceMult: number,
	SpotDuration: number,
	DodgeCharges: number,
}

-- Zigzag choreography (STAGGERED-CONSUMPTION v3 -- user 2026-11-12
-- re-read, supersedes static-ladder v2; window compressed 0.8 -> 0.6 ->
-- 0.4. RESPREAD 2026-11-15: travel vanish is now INSTANT (SnapVanish),
-- so the clone window opens at ~0.04 and closes at 0.35 (reappear at
-- 0.40). CADENCE TIGHTENED 2026-11-25: 0.025 -> 0.02 -> 0.015
-- (user: "speed up the clones again" -- glimpses only at 1x).
-- Internal gaps = 0.035 (~2 frames) at end of each list; set transitions
-- ~0.05; FORWARD pair ends at 0.335 with 0.065 to reappear at 0.40.
-- LEFT ladder stops short at -2 studs (floor rung 0.25).
--   RIGHT 3:   0.045 / 0.060 / 0.095 (gap 0.035 after R2)
--   LEFT 3:    0.155 / 0.170 / 0.205 (gap 0.035 after L2; rung floor)
--   FORWARD 2: 0.285 / 0.300 (pause 0.065 to reappear at 0.40)
-- Consumption (unchanged): R3 kills R1+R2; L1 kills R3; L3 kills L1+L2;
-- F1 kills L3; FORWARD never consumed -> end fade at 0.37.
-- Beats: one per list start (RIGHT/LEFT/FORWARD = 3) + reappear beat = 4.
Ut.CONFIG = {
	-- Farthest rung of each half's ladder: lateral distance from the
	-- movement centerline, in world studs. THE width knob ("the offset is
	-- minimal" -- raised 5 -> 8 on the 2026-11-12 playtest). Middle rung
	-- lands on 0 automatically; the FORWARD list ignores it entirely
	-- (side 0 -> offset 0).
	CloneOffset = 8,

	-- Staggered tween-out length (seconds) when the consumption rule
	-- dissolves a clone -- short on purpose: the cadence is 0.015, so a
	-- 0.2s dissolve would stack 13+ clones instead of the "glimpses"
	-- the user asked for. NOT the end fade (that stays 0.2s in
	-- EffectsModule). CUT 2026-11-25: 0.08 -> 0.04 -> 0.03 -> 0.02
	-- (user: "speed up the clones again" -- sharper glimpses, less
	-- stacking at the 0.015 cadence).
	CloneOutDur = 0.02,

	Sets = {
		{ side = 1,   times = { 0.045, 0.060, 0.095 } }, -- RIGHT 3 (gap after R2)
		{ side = -1,  times = { 0.155, 0.170, 0.205 } }, -- LEFT 3 (gap after L2; rung floor)
		{ side = 0,   times = { 0.285, 0.300 } },        -- FORWARD 2, on the centerline
	}, -- 0.015 cadence within lists; gaps/transitions per spec

	-- Astral Mode2 TRAVEL-dodge window (ground + air; user 2026-11-12:
	-- "increase the duration of the whole dash to 0.8 seconds ... only the
	-- Astral Dodge/Dash" -- first cut 0.8, then compressed per playtest:
	-- "start compressing the time slowly untill we get a good fit ...
	-- try 0.6 now", then "ok lets try 0.4 again"). THE knob: REPLACES
	-- the generic Data numbers (ground 0.40, air 0.49) on both sides --
	-- Dodge.lua totalDur + stopDur and MovementServer Config.DashDur
	-- (i-frame window, DodgeExpire, travel budget) -- and bounds
	-- EffectsModule's wash reveal, clone schedule and shared fade (the
	-- spot Flicker hold derives from this field too). Spot keeps
	-- SpotDuration below. NOTE: at 0.4 the Astral window EQUALS the
	-- generic ground window and is SHORTER than generic air (0.49) --
	-- accepted per user. When this changes, respread Sets to fit the new
	-- window (last spawn ~0.05 before the fade) -- a spawn at/after the
	-- window end is dropped by cloneSchedule and breaks the list pairing
	-- (a dropped first-of-list means nothing consumes the list before it).
	DodgeDuration = 0.4,

	-- Astral Mode2 dash DISTANCE buff (user 2026-11-12: "we are buffing
	-- the distance moved by the Astral Dash by a bit to give them more
	-- space since it looks like the front and back where squished in").
	-- Multiplies the dodge base speed INSIDE Dodge.CalculateDodgeSpeed, so
	-- the client's reported peak and MovementServer's legitPeak budget --
	-- both built from that same function -- move together and the
	-- anti-cheat needs no edit. The old 2x Astral mult was removed
	-- 2026-11-09; this is only a small distance nudge, not a speed play.
	-- NOTE the interaction with the 0.025 cadence: total clone spread is
	-- peak x (n-1) x cadence, and the cadence cut takes ~12% off that --
	-- 1.15 only holds the trail roughly level with the old schedule. If
	-- the front/back still read squished, THIS is the knob to raise.
	-- BUMP 2026-11-25: 1.15 -> 1.25 (user: "1.25 (25% total)").
	DodgeDistanceMult = 1.25,

	-- B6 spot dodge: Astral Mode2 spot dodges hold LONGER than the
	-- generic Data.SpotDodgeDuration (0.40) -- this value REPLACES it on
	-- both sides (Dodge.lua stopDur on the client, MovementServer
	-- Config.DashDur = the server i-frame window BlockModule.Dodging
	-- keys off), so client state and server iframes stay locked together.
	-- Exact value playtest-TBD; spot is ground-only (air forces W).
	SpotDuration = 0.55,

	-- Double-dodge bank size (user 2026-11-12): every Astral Mode2 dodge
	-- (ground/air/spot, ONE shared bank) draws from this. 2 banked -> dodge
	-- #1 free -> dodge #2 free -> #2's Stop starts Data.DodgeCooldown (0.55)
	-- -> expiry refills both; DodgeCancel refunds exactly 1. Read by
	-- Dodge.lua (client/NPC gate) and MovementValidator (server mirror)
	-- via Astral.DodgeCharges. Never in Movement/Data.lua (plan A3 lock).
	DodgeCharges = 2,

	-- Cue wiring points (plan B4, redesign 2026-11-12) -- consumers in
	-- Astral.Dodge (init.lua):
	--   direction-change VFX: Ut.turnTimes -> triggerEffects at each zigzag
	--     beat (one per LIST start: right / left / forward, plus the
	--     fade + char reappears = 4 beats now); ONE asset serves every
	--     beat and is the feature's only asset VFX (user 2026-11-12):
	--     RS.Effects.Movesets.Astral.Astral_Dodge
	--   start SFX once at dodge start: SoundService.SFX.Movesets.Astral.
	--     Astral_Dash (SoundsModule.PlaySound; asset pending)
	--   exit outline Highlight: DROPPED (user 2026-11-12 -- "the highlight
	--     is lowkey not needed"); the flicker-in alone is the reappear tell.
	-- Spot dodge (plan B6): no clones, no turn emits -- handled by the
	-- caller passing a spot kind; this config stays W/forward-only.
} :: Config

-- STAGGERED v3 (was B3 static-ladder): absolute spawn time + side + signed
-- rung offset + LIST coordinates (set / index / count) for every ghost,
-- derived from the clone lists. Each time is clamped up to `earliest` (the
-- invisible window's opening = flicker-out end + a beat) and dropped at/
-- after `latest` (the ghost window's end -- never spawn into flicker-in).
-- Returned ascending; duplicates from clamping are skipped.
--
-- The consuming side (Astral.Dodge, init.lua) uses
-- set/index/count to run the stagger rule: the LAST spawn of a list tweens
-- out the older members of THAT list, the FIRST spawn of the next list
-- tweens out the previous list's final clone, and the final list is never
-- consumed. Placement is unchanged -- each clone lands on the char's live
-- travel line at its scheduled instant, is shifted `offset` sideways
-- (static -- no slide, no blink) and holds there.
function Ut.cloneSchedule(config: Config, earliest: number, latest: number): { CloneSpawn }
	local spawns = {}
	for setIndex, set in ipairs(config.Sets) do
		local n = #set.times
		-- LEFT ladder (setIndex 2) stops short of center at -2 studs:
		-- rung floor = 2 / CloneOffset = 0.25. Other sets (RIGHT, FORWARD)
		-- reach 0 naturally. This is the "LEFT only, -2 studs" spec.
		local minRung = (setIndex == 2 and config.CloneOffset > 0) and (2 / config.CloneOffset) or 0
		for i, raw in ipairs(set.times) do
			-- Rung ladder: full CloneOffset at the first rung of the half,
			-- linear down to 0 (the exact middle) at the last. n == 1 keeps
			-- the full offset (a lone clone would sit at the edge). The
			-- FORWARD list has side 0, so its rungs collapse to 0 anyway.
			-- LEFT set applies a floor so the last rung never reaches 0.
			local rung = if n > 1 then 1 - (i - 1) / (n - 1) else 1
			rung = math.max(rung, minRung)
			local at = math.max(raw, earliest)
			local prev = spawns[#spawns]
			if at < latest and at > (prev and prev.at or -math.huge) then
				spawns[#spawns + 1] = {
					at = at,
					side = set.side,
					offset = set.side * config.CloneOffset * rung,
					set = setIndex,
					index = i,
					count = n,
				}
			end
		end
	end
	return spawns
end

-- STAGGERED v3 (was B4): absolute times of the zigzag's beats, where the
-- direction-change VFX emit fires -- ONE beat per clone LIST (right starts
-- / left starts / forward starts) plus the fade + the moment the char
-- becomes visible again (= fadeAt, DodgeDuration 0.40 in EffectsModule).
-- Spot dodges have no beats (the caller gates on kind). `fadeAt` is optional
-- (callers that don't pass it get the list-start beats only) but the
-- returned array is always dense `{ number }` -- a nil element would stop
-- ipairs early and kill the fade beat, and would hand task.delay a
-- `number?`.
function Ut.turnTimes(config: Config, fadeAt: number?): { number }
	local beats = {}
	for _, set in ipairs(config.Sets) do
		local at = set.times[1]
		if at then
			beats[#beats + 1] = at
		end
	end
	if fadeAt then
		beats[#beats + 1] = fadeAt
	end
	return beats
end

return Ut
