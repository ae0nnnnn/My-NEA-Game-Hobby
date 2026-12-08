local RS = game:GetService("ReplicatedStorage")
local TS = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local SoundsModule = require(RS.Modules.Combat.SoundsModule)
local EffectsModule = require(RS.Modules.Combat.EffectsModule)
local ClientTypes = require(RS.Modules.ClientTypes)
local Astral = {}
local Ut = require(script.Ultils)

-- B6: Astral Mode2 spot dodges hold LONGER than the generic window.
-- Dodge.lua's stopDur (client) and MovementServer's Dodge handler (the
-- server i-frame window) both read this field, so the two sides stay
-- locked together; the number itself lives in Ut.CONFIG, never in
-- Movement/Data.lua.
Astral.SpotDuration = Ut.CONFIG.SpotDuration

-- Astral Mode2 TRAVEL-dodge window (user 2026-11-12: "increase the
-- duration of the whole dash to 0.8 seconds ... only the Astral Dodge";
-- first cut 0.8, compressed per playtest iteration 0.8 -> 0.6 -> 0.4 --
-- the value lives in Ut.CONFIG, this export is the read surface).
-- Ground + air only; spot keeps SpotDuration. Read by Dodge.lua (totalDur
-- + stopDur on the client/NPC path) and MovementServer's Dodge handler
-- (Config.DashDur = i-frame window, DodgeExpire and the travel budget),
-- and Astral.Dodge below uses the same Ut.CONFIG field for the wash
-- reveal, the clone schedule bound, the shared fade and the spot flicker
-- hold.
-- The number lives in Ut.CONFIG, never in Movement/Data.lua.
Astral.DodgeDuration = Ut.CONFIG.DodgeDuration

-- Double-dodge charge bank size (user 2026-11-12): every Astral Mode2
-- dodge (ground/air/spot, ONE shared bank) draws from this -- two back-to-
-- back dodges, cooldown only after the second, cancel refunds one.
-- Dodge.lua's entry gate/Stop/DodgeCancel and MovementValidator's server
-- mirror both read this field (client via GetMoveset, server via a direct
-- require of this module); the number itself lives in Ut.CONFIG, never in
-- Movement/Data.lua.
Astral.DodgeCharges = Ut.CONFIG.DodgeCharges

-- Astral Mode2 dash DISTANCE multiplier (user 2026-11-12: "we are buffing
-- the distance moved by the Astral Dash by a bit to give them more space
-- since it looks like the front and back where squished in"). Read by
-- Dodge.CalculateDodgeSpeed only -- deliberately: the client's reported
-- dodge peak and MovementServer's legitPeak anti-cheat budget are BOTH
-- derived from that function, so both sides pick the buff up with no
-- server edit of their own. No server twin, no Movement/Data.lua field
-- (plan A3 lock).
Astral.DodgeDistanceMult = Ut.CONFIG.DodgeDistanceMult

-- =====================================================================
-- Astral.Dodge -- the FULL Astral Mode2 dodge VFX choreography.
-- skill-event refactor step 2 (2026-11-14): moved wholesale out of
-- EffectsModule.AfterImage's dodge branch; step 6 wired it to the skill
-- wire -- ByteNet Net/Combat.InformClientSkill since 2026-11-26 (was
-- Events.Skill; PassiveManger -> ClientSkillManager -> DispatchMoveset),
-- so this is now the ONLY path for the choreography.
-- CONTRACT: char = dodging character; Params.Kind = "air" | "ground" |
--   "spot" (nil behaves like travel). Pure client VFX -- movement / i-frames /
--   charge bank stay in Dodge.lua + MovementServer (no server twin).
-- COMPOSES: EffectsModule's neutral primitives (SpawnViewportGhost /
--   FadeViewportGhost, GlassPulse, Flicker, triggerEffects) + Ut's
--   schedule and config; the pink wash is Astral-private and tweens
--   locally (see the amended LOCKED RULES above).
-- =====================================================================
function Astral.Dodge(char: Model, Parrams:ClientTypes.SkillInfo)
	local kind = Parrams.Kind
	char.Archivable = true

	-- B4 start SFX: played at dodge start (user-confirmed "on
	-- start" 2026-11-11) AND at the RIGHT/LEFT clone-list starts
	-- (user 2026-11-14: "make the sfx play on left and right start"),
	-- by every client that gets this broadcast, positional on the
	-- dodger so it lands at the source. Silent no-op until
	-- SoundService.SFX.Movesets.Astral.Astral_Dash ships (asset
	-- pending). No SoundsModule PlaybackSpeed work needed (plan B4).
	local function playStartSfx()
		local sfx = SoundService:FindFirstChild("SFX")
		sfx = sfx and sfx:FindFirstChild("Movesets")
		sfx = sfx and sfx:FindFirstChild("Astral")
		sfx = sfx and sfx:FindFirstChild("Astral_Dash")
		if sfx then
			local sfxHRP = char:FindFirstChild("HumanoidRootPart")
			if sfxHRP then
				SoundsModule.PlaySound(sfx, sfxHRP)
			end
		end
	end
	playStartSfx()

	local function GetDodgeTrack(targetChar)
		local letter = targetChar:GetAttribute("CurrentMoveKey") or "W"
		if letter == "None" then letter = "W" end
		return RS.Animations.Weapons.ShootingStar.Dodging[letter] or RS.Animations.Weapons.ShootingStar.Dodging.W
	end

	local sourceTrack = GetDodgeTrack(char)

	-- Ghost tint now lives in the viewport's LightColor (#E87FD7,
	-- set in EnsureGhostOverlay) -- user 2026-11-11: stop painting
	-- part.Color, let the light wash the clones instead. The old
	-- near-black violet palette + GhostTintStrength 0.7 lerp are
	-- gone; parts spawn at their real albedo. (Highlight still
	-- can't render inside a ViewportFrame -- engine limitation --
	-- so the light IS the tint mechanism.)
	local GhostBaseTransparency = 0 -- full-opacity parts (0.6 tested 2026-11-09, user: doesn't work)

	-- Travel window: the Astral Mode2 ground/air dodge runs
	-- Ut.CONFIG.DodgeDuration (0.8 -> 0.6 -> 0.4 per playtest
	-- compression, user 2026-11-12), so the wash reveal, the
	-- clone-schedule bound and the shared end-fade all follow the
	-- moveset instead of a hardcoded 0.40. Spot keeps SpotDuration
	-- for its window (B6) -- only its Flicker hold below still
	-- derives from this field; the legacy type-nil afterimage
	-- keeps its own local window.
	local DodgeDuration = Ut.CONFIG.DodgeDuration

	-- Dodge.lua:89 vision: vanish -> ghosts trail the dash ->
	-- reappear. The PULSING flicker is spot-only as of 2026-11-12
	-- ("leave the flicker only on spot dodge"), but travel still
	-- goes INVISIBLE ("did you remove the invisblity? ... re add
	-- it") -- as ONE smooth fade (pulses = 1, no blink): out 0.125,
	-- hold, fade back in at DodgeDuration -> 0.525. Spot keeps the
	-- 3-pulse run (user 2026-11-09: 3 pulses / 0.15s -> 0.125s per
	-- half, in at 0.40 -> 0.525). The first ghost spawns at 0.15,
	-- just after the body is fully gone.
	local FlickerPulses = 3
	local FlickerDuration = 0.15 -- each half (the WeaponSwap flicker keeps 4 / 0.25)
	-- Out-phase = (2n-1) half-phases of (duration/n)/2 = duration*(1 - 1/2n)
	local FlickerOutDur = FlickerDuration * (1 - 1 / (2 * FlickerPulses))

	-- STAGGERED v3 clone schedule (user 2026-11-12 reference-video
	-- re-read): spawn time, side, signed rung offset AND the list
	-- coordinates (set / index / count) come from the Astral
	-- moveset's THREE clone lists -- RIGHT 3 (offset -> middle),
	-- LEFT 3 (mirrored), FORWARD 2 (on the centerline) -- laid out
	-- at a 0.025 cadence so the weave reads as glimpses rather
	-- than a usable path. The char travels straight underneath
	-- (its velocity is never steered). The ghost primitives
	-- (clone/overlay, static hold, tween-out, shared fade) stay
	-- here; the schedule is moveset-owned (Movesets/Astral
	-- Ultils), client-side, no new remote. Position is sampled
	-- from the LIVE character at spawn, then shifted by
	-- `spawn.offset` -- every client derives the same placement.
	-- RESPREAD 2026-11-15: earliest=0.04 (was 0.14), latest=0.35
	-- (was DodgeDuration=0.40). Clone window now opens right after
	-- the snap vanish.
	local CloneSpawns = Ut.cloneSchedule(Ut.CONFIG, 0.04, 0.35)

	-- B4 direction-change beats: one per beat of the clone weave
	-- (RIGHT list starts / LEFT list starts / FORWARD list starts
	-- / the char turns visible) -- turnTimes derives them, so the
	-- third list added a fourth beat. TWO VFX per beat now (user
	-- 2026-11-12): the glass ball ALWAYS (procedural -- fires even
	-- if the asset tree is absent), and ONE asset emit when present
	-- -- RS.Effects.Movesets.Astral.Astral_Dodge (mirrors the SFX
	-- tree SoundService.SFX.Movesets.Astral), the feature's only
	-- asset-driven VFX. Spot dodges don't weave -> no beats (and
	-- no clones -- B5).
	-- REPOSITION 2026-11-15: beats fire at each set's FIRST clone
	-- rung position (not the char). RIGHT/LEFT beats: glass + asset
	-- + SFX; FORWARD beat: glass only (no SFX); REAPPEAR beat:
	-- glass + asset (user: "keep end VFX"). Glass duration 0.2s
	-- (user: "0.2s" for "dissipation bubbles last too long").
	if kind ~= "spot" then
		local turnEffect = RS:FindFirstChild("Effects")
		turnEffect = turnEffect and turnEffect:FindFirstChild("Movesets")
		turnEffect = turnEffect and turnEffect:FindFirstChild("Astral")
		turnEffect = turnEffect and turnEffect:FindFirstChild("Astral_Dodge")
		for beatIndex, at in ipairs(Ut.turnTimes(Ut.CONFIG, DodgeDuration)) do
			task.delay(at, function()
				if not char or not char.Parent then return end
				-- SFX on RIGHT (beat 1) and LEFT (beat 2) starts.
				-- FORWARD (beat 3) and REAPPEAR (beat 4) stay silent.
				if beatIndex == 1 or beatIndex == 2 then
					playStartSfx()
				end
				-- Each beat's rung offset: set 1 (RIGHT) = +CloneOffset,
				-- set 2 (LEFT) = -CloneOffset, set 3 (FORWARD) = 0.
				-- Reappear beat (4) has no set offset -> char position.
				local rungOffset = 0
				if beatIndex <= #Ut.CONFIG.Sets then
					rungOffset = Ut.CONFIG.Sets[beatIndex].side * Ut.CONFIG.CloneOffset
				end
				-- Glass ball: duration 0.2s (user 2026-11-15: "all the
				-- dissipation bubbles last too long" -- was 0.35s).
				-- Placed at the rung start position for beats 1-3.
				local turnHRP = char:FindFirstChild("HumanoidRootPart")
				if turnHRP then
					EffectsModule.GlassPulse(turnHRP.CFrame * CFrame.new(rungOffset, 0, 0), {
						startSize = 8,
						endSize = 16,
						duration = 0.2,
						startTransparency = 1.8,
					})
				end
				if turnEffect then
					-- triggerEffects third arg is local-space offset from HRP.
					-- CFrame.new(rungOffset, 0, 0) places the asset at the
					-- rung start. Reappear beat (4) gets CFrame.identity.
					local assetOffset = if beatIndex <= #Ut.CONFIG.Sets
						then CFrame.new(rungOffset, 0, 0)
						else CFrame.identity
					EffectsModule.triggerEffects(turnEffect, char, assetOffset)
				end
			end)
		end
	end

	-- B4b exit outline DROPPED (user 2026-11-12: "the highlight is
	-- lowkey not needed") -- no outline Highlight on the real char
	-- at the reappear. The user later re-asked for a FILL highlight
	-- ("i am lowkey feeling the highlight again") -- that is the
	-- pink wash below, travel-only.

	-- Flicker vs wash (user 2026-11-12 spec, revised twice:
	-- "leave the flicker only on spot dodge ... neg fill trnaspecy
	-- of -4 ... as we appear tween this back to 1" -> "wait until
	-- the char is invisble before the highlight ... drop it to -3"
	-- + re-add the invisibility ("it was only flicker i wanted
	-- out") -> "the exit tween ... should play when the char is
	-- visbile, its only the start we dont want to see ... slow it
	-- down becuasie its too fast"):
	-- spot keeps the 3-pulse Flicker; travel fades out smoothly
	-- (pulses = 1), and ONLY once fully invisible (0.125) spawns
	-- the wash -- the entrance FADES IN from transparency 1 (the
	-- silhouette never pops), holds -3 as the pink cover, then --
	-- once the body fade-in has finished and the char is fully
	-- visible (DodgeDuration + fade-in = 0.525) -- tweens back to
	-- 1 over 0.4s Sine InOut. Inline, NOT EffectsModule.Highlight: its
	-- buggedver path snaps -4 -> 0 at 45%, wrong timing for a
	-- full-window hold.
	-- Any new dodge invalidates a previous dodge's PENDING wash
	-- creation (travel fade-out -> wash spawns 0.125s later; a
	-- spot dodge landing in between must not get covered).
	-- REWORK 2026-11-15: travel vanish/reappear are SNAPS (SnapVanish),
	-- Flicker goes back to being just flicker (spot only). Wash created
	-- SYNCHRONOUSLY after the snap ("just create after we are invisible").
	-- Wash exit: 0.08s Quad Out (user 2026-11-15: "even shorter than
	-- we have now"). Clone window earliest=0.04 (was 0.14). End fade
	-- at 0.37 (FORWARD already fading when body snaps back at 0.40).
	local washEpoch = os.clock()
	char:SetAttribute("AstralWashEpoch", washEpoch)
	if kind == "spot" then
		-- Spot renders no wash: kill any still holding from a
		-- previous travel dodge (back-to-back 2-charge dodges).
		for _, old in ipairs(char:GetChildren()) do
			if old.Name == "AstralDodgeWash" then old:Destroy() end
		end
		EffectsModule.Flicker(char, FlickerPulses, FlickerDuration, math.max(0, DodgeDuration - FlickerOutDur))
	else
		-- Travel: INSTANT vanish via SnapVanish (hold = DodgeDuration),
		-- then fade-in over 0.125s inside SnapVanish. Body is invisible
		-- at ~t=0, fully visible again at ~0.40. Wash is created RIGHT
		-- NOW (synchronously) so there is no window where the char is
		-- invisible with NO pink cover -- the snap and the wash are
		-- atomic from the render's perspective.
		EffectsModule.SnapVanish(char, DodgeDuration)

		-- Supersede any wash from a previous travel dodge.
		for _, old in ipairs(char:GetChildren()) do
			if old.Name == "AstralDodgeWash" then old:Destroy() end
		end
		-- If a newer dodge already took over (epoch changed), bail.
		if char:GetAttribute("AstralWashEpoch") ~= washEpoch then
			return
		end
		local wash = Instance.new("Highlight")
		wash.Name = "AstralDodgeWash"
		wash.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		wash.FillColor = Color3.fromRGB(232, 127, 215)
		wash.OutlineColor = Color3.fromRGB(232, 127, 215)
		wash.OutlineTransparency = 1
		wash.FillTransparency = 1
		wash.Parent = char
		-- Entrance: 0.1s Quad Out from 1 -> -3 (unchanged, user didn't
		-- flag it). The char is already invisible at this point.
		TS:Create(
			wash,
			TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ FillTransparency = -3 }
		):Play()
		-- Exit: plays at the absolute reappear moment (DodgeDuration).
		-- 0.08s Quad Out (user 2026-11-15: "even shorter than we have
		-- now" -- was 0.12s). The char snaps visible at 0.40, the pink
		-- lifts cleanly over 80ms.
		task.delay(DodgeDuration, function()
			if not wash.Parent then return end
			if char:GetAttribute("AstralWashEpoch") ~= washEpoch then return end
			local washOut = TS:Create(
				wash,
				TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ FillTransparency = 1 }
			)
			washOut.Completed:Connect(function()
				if wash.Parent then wash:Destroy() end
			end)
			washOut:Play()
		end)
		Debris:AddItem(wash, DodgeDuration + 1)
	end

	coroutine.wrap(function()
		-- B5 threading + B6 spot rule: a spot dodge renders NO
		-- clones / no ghost trail at all (it is stationary -- a
		-- trail would read as travel that never happened); its
		-- vanish/reappear is the Flicker above (not a trail). air
		-- and ground both render the clone weave (three lists, 8
		-- ghosts: placement follows the moveset's schedule).
		if kind == "spot" then
			return
		end
		-- STAGGERED-CONSUMPTION v3 bookkeeping (supersedes the
		-- static-ladder FIFO): every live ghost is an entry
		-- { clone, release, faded }; `perSet` groups entries by
		-- list index in spawn order so the LAST spawn of a list
		-- can tween out the OLDER members of that list, and
		-- `prevSetFinal` holds the previous list's final clone so
		-- the next list's FIRST spawn can tween IT out.
		local ghostEntries = {}
		local perSet = {}
		local prevSetFinal: any = nil
		local lastSetIndex = #Ut.CONFIG.Sets

		-- One tween-out, two callers (stagger rule + shared end fade)
		-- now share the NEUTRAL primitive EffectsModule.FadeViewportGhost:
		-- CloneOutDur for the stagger rule, the 0.2s default at
		-- DodgeDuration for the end fade. Idempotent there, so the
		-- GHOST_MAX_LIFE backstop no-ops for an already-dissolved
		-- ghost.

		local t0 = os.clock()

		-- One shared end-tick for the whole weave (2026-11-15): every
		-- ghost the STAGGER RULE did not take (the final FORWARD pair,
		-- plus any rung a clamped schedule skipped) holds until the
		-- dodge's travel end, then fades in place alongside the char's
		-- flicker-in. Pinned to the ABSOLUTE DodgeDuration deadline --
		-- not "after the last spawn's wait" -- so a hitchy spawn can
		-- never push the fade past the flicker-in and eat the FORWARD
		-- pair. `weaveClosed` makes the tick one-shot and stops a
		-- spawn that somehow lands late from spawning a ghost nobody
		-- will fade (it would linger visibly through the reappear).
		local weaveClosed = false
		local function closeWeave()
			if weaveClosed then
				return
			end
			weaveClosed = true
			for _, entry in ipairs(ghostEntries) do
				EffectsModule.FadeViewportGhost(entry)
			end
		end

		-- SCHEDULING REWRITE (2026-11-15, user playtest: weave
		-- inconsistent -- only two of the three RIGHT clones and one
		-- straggler before reappear, reproduced in a published session
		-- so NOT a Studio frame-drop artifact): one task.delay per
		-- spawn off the shared t0 base instead of a serial task.wait
		-- loop. The schedule's times are absolute, but the serial loop
		-- paid Model:Clone + LoadAnimation between its waits, so any
		-- hitch compressed the remaining gaps (cadence collapse ->
		-- the tail of the weave bunching up) and one unguarded
		-- `char.HumanoidRootPart` index threw -> coroutine died with
		-- every queued spawn behind it, silently. Each spawn now fires
		-- at its own deadline, error-isolated from its siblings, and
		-- re-reads the root through FindFirstChild. cloneSchedule
		-- returns strictly ascending deadlines, so callback order =
		-- schedule order and the stagger bookkeeping below behaves
		-- exactly as it did serially.
		for _, spawn in ipairs(CloneSpawns) do
			local spawnAt = spawn.at
			task.delay(math.max(0, spawnAt - (os.clock() - t0)), function()
				if weaveClosed then
					return
				end
				if not char or not char.Parent then
					return
				end
				local root = char:FindFirstChild("HumanoidRootPart")
				if not root then
					return
				end

				-- Static clones (user spec 2026-11-12): NO slide (v1's
				-- CloneTrailDur tween is gone) and NO blink. The clone
				-- lands on the char's live travel line at this scheduled
				-- instant, shifts `spawn.offset` studs sideways (signed
				-- rung: + right / - left of the char's RightVector; the
				-- FORWARD list has offset 0, so it sits dead on the
				-- centerline) and HOLDS there until the stagger rule
				-- tweens it out or the shared fade at DodgeDuration.
				-- One model-level move, not a per-part loop (user
				-- 2026-11-12: "why are we offsetting the parts why dont
				-- we just set the model's cframe?"): the rig is fully
				-- anchored, so translating every part by hand was the
				-- long way round -- PivotTo slides the whole clone as a
				-- unit. Moving ONLY the HRP would leave the anchored
				-- body parts behind (they do not follow an unparented
				-- root).
				local lateral = root.CFrame.RightVector * spawn.offset

				-- STAGGER RULE (user 2026-11-12 reference-video re-read,
				-- verbatim): (1) "right as the last clone in the list is
				-- placed we tween out the oldest two" -- the LAST spawn
				-- of a list tweens out every OLDER entry of that list
				-- (2 for a 3-list); (2) "when the new list starts tween
				-- out the final clone" -- the FIRST spawn of a new list
				-- tweens out the previous list's final clone; (3) the
				-- FINAL list is never consumed, so its 2 clones stand
				-- until the shared end fade ("2 going foward untill we
				-- are visble"). All three dissolve via
				-- EffectsModule.FadeViewportGhost -> CloneOutDur, not the
				-- instant destroy the FIFO used.
				local entry = EffectsModule.SpawnViewportGhost(char, {
					baseTransparency = GhostBaseTransparency,
					offset = lateral,
					pose = sourceTrack,
					poseTime = 0.12,
				})
				ghostEntries[#ghostEntries + 1] = entry
				local setList = perSet[spawn.set]
				if not setList then
					setList = {}
					perSet[spawn.set] = setList
				end
				setList[#setList + 1] = entry

				if spawn.index == 1 and prevSetFinal then
					EffectsModule.FadeViewportGhost(prevSetFinal, Ut.CONFIG.CloneOutDur)
				end
				if spawn.index == spawn.count and spawn.set ~= lastSetIndex then
					for older = 1, #setList - 1 do
						EffectsModule.FadeViewportGhost(setList[older], Ut.CONFIG.CloneOutDur)
					end
				end
				prevSetFinal = entry

				-- Frozen pose (sourceTrack -> Play(0) / AdjustSpeed(0) /
				-- TimePosition 0.12) is no longer inlined here: it moved
				-- into the neutral primitive as `pose` / `poseTime`.

				-- (color-cycle tween removed with the Highlight: it animated
				-- a fill that never rendered in the viewport; the wash is
				-- the viewport's LightColor now)
			end)
		end

		-- Schedule the shared end tick at 0.37 (FORWARD pair stands 0.02s
		-- after spawning at 0.35, then is mid-fade when the body snaps
		-- back at 0.40 -- user: "already fading when we are back").
		-- All spawn deadlines sit at least CloneOutDur before 0.37
		-- (cloneSchedule drops anything at/after latest=0.35), so every
		-- spawn callback is queued ahead of this one and the tick sees
		-- the full ghostEntries list.
		task.delay(math.max(0, 0.37 - (os.clock() - t0)), closeWeave)
	end)()
end

return Astral
