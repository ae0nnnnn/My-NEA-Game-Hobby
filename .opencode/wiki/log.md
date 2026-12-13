# Wiki log

## [2026-11-09] ingest | Render-on-top full-color ghosts (ViewportFrame research)
Created `sources/viewport-frame-always-on-top.md` from official Roblox
ViewportFrame docs + devforum method survey (2022/2025) + in-repo audit of
`EffectsModule.AfterImage`, `CombatVFXHandler` and `DialogueHandler`'s
SpeakerFrame rig. Seeded `index.md`.

## [2026-11-09] ingest | Flicker sequence + ScreenGui fix + dead AstralDodge branch
`module.Flicker` gained `holdInvisible` (out -> hold -> in under one token,
`owned()` = token AND originals-table identity) and the AstralDodge branch
drives it around the ghost spawn — the Dodge.lua:89 vision (flicker out ->
invis -> clones -> flicker in -> visible) is now implemented. Fixed a
runtime error: ScreenGui has NO BackgroundTransparency (transparency lives
on the ViewportFrame child). Removed the dead `AstralDodge` MovementEvent
branch + orphaned `baseSpeed` from Animate.client.lua and the orphaned
`Element` local from Dodge.lua. Updated `concepts/astral-ghost-overlay.md`.

## [2026-11-09] ingest | Astral ghost overlay (Option B) + OnDodgeCast hook
Created `concepts/astral-ghost-overlay.md` (fullscreen camera-synced
ViewportFrame, refcounted overlay, full-color ghosts — texture stripping and
PointLight dropped, 0.6 wash instead of -1 overbright) and
`concepts/on-dodge-cast-hook.md` (PassiveManger.OnDodgeCast replaced
MovementServer's inline Astral block as the talent overwrite point). Noted
the user's removal of Astral Mode2's 2x dodge-speed mult in
`Dodge.CalculateDodgeSpeed`. Updated `index.md`.

## [2026-11-09] update | Astral ghost trio + shorter flickers
Retuned the AstralDodge VFX branch per user: afterimage trail reduced from
10 clones spread across the dash to a TRIO clustered at the midpoint
(`CloneCount=3`, `CloneSpacing=0.06`, `FirstCloneDelay=0.14` -> spawns at
0.14/0.20/0.26 of the 0.40s dodge), and both flicker transitions shortened
from 4 pulses / 0.25s to 3 pulses / 0.15s (out ends 0.125, hold 0.275,
flicker-in 0.40 -> 0.525). Fixed the spawn loop's now-dangling
`CloneInterval` reference (`FirstCloneDelay` on i==1, else `CloneSpacing`).
selene: 0 errors. Updated `concepts/astral-ghost-overlay.md`.

## [2026-11-09] update | Ghost tint baked into part.Color + full-bright viewport + plain fade
Answered "would highlight work on the clones?": NO — Highlight does not
render inside a ViewportFrame (engine limit, devforum-confirmed 2022-2026,
feature request still "pending release"), which is why the clones only looked
like a slightly darker copy of the model (no wash at all). Three changes in
the AstralDodge branch (`EffectsModule.lua`): (1) Highlight creation,
color-cycle tween, and blink/fade tweens removed — the astral wash is baked
at spawn as `part.Color:Lerp(startColor.Fill, GhostTintStrength)` (0.35),
and inherited Highlights are destroyed in the strip loop; (2) viewport
lighting changed from `Lighting.Ambient`/`OutdoorAmbient` copy to full-bright
(`Ambient = 1,1,1`, `LightColor = RGB(40,40,40)`) so ghosts match the source
model's brightness; (3) scatter "explosion" (random fly-out CFrame + Size
growth) removed — parts now just tween `Transparency -> 1` in place over 0.2s,
then destroy + releaseGhost (counter-based, empty-part guard). Also dropped
the now-unused `Lighting` service local. selene: 0 errors. Updated
`concepts/astral-ghost-overlay.md`.

## [2026-11-09] fix | Dark palette, 0.6 base transparency, Tween.Completed:Wait
Runtime error from the first playtest: `EffectsModule:599: Wait is not a
valid member of Tween` — the blink loop called `tween:Wait()` directly;
Tween has no `Wait()` member (only `Completed`, an RBXScriptSignal that
does). Fixed to `blinkOut.Completed:Wait()` / `blinkIn.Completed:Wait()`.
Also per user: the pinkish ghost tint (old bright palette, incl.
200,50,255 / 170,0,255) replaced with a flat array of 5 deep violet/
indigo Color3s (dropped the Fill/Outline pair structure — Outline is dead
now that Highlight is gone), and `GhostBaseTransparency` 0 -> 0.6 so ghosts
are translucent (blink-in restores to 0.6). selene: 0 errors. Updated
`concepts/astral-ghost-overlay.md`.

## [2026-11-09] fix | GhostBaseTransparency back to 0
User playtested the 0.6 translucent ghosts and rejected them ("0.6 doesnt
work"); `GhostBaseTransparency` reverted to 0 — full-opacity parts with
the dark violet 0.35 tint as the only color alteration. Blink-in restores
to 0 again.

## [2026-11-09] update | Darker purple ghost tint
User asked for a darker purple tint after playtest: palette deepened to
near-black violets (e.g. 45,0,100 / 30,0,75) and GhostTintStrength
0.35 -> 0.55 in the AstralDodge branch. selene: 0 errors.

## [2026-11-09] update | Darker purple tint, second pass
User: "Darker" after the 0.55 pass. Palette dropped again to near-black
violet (18,0,48 .. 52,0,95 range) and GhostTintStrength 0.55 -> 0.7
(near-total pull to palette; part texture detail mostly surrendered).
selene: 0 errors. User also reported "something feels off / missing" with
the overall dodge VFX (works, minus Studio lag spikes) — options gathered,
pending decision.

## [2026-11-09] ingest | groundbounce landing race -- pending_landing deferred re-validation
Legal bounce rejected with "outside server window (landed 11.91s ago)": the GroundBounce remote beat the server's own Landed StateChanged -- both FallDamage and MovementValidator listen to that event and FallDamage logged the landing at the SAME millisecond the validator read a stale stamp (network phase runs before physics/humanoid dispatch in a frame). Fix: CheckAction returns distinct reason "pending_landing" when the state mirror still says airborne (grounded+stale stays "blocked"); Validate skips the MissCooldown stamp for it; MovementServer's handler extracted to named HandleMovementEvent(plr, action, retriesLeft, ...) and re-validates twice at 0.05s (acceptance still needs a real stamp, so mid-air spoofs stay rejected). Side fix: Landed->Running handler no longer clobbers lastFallSpeed with 0 inside an open window (zeroed legal falls a frame after touchdown). selene 0 errors.

## [2026-11-10] plan | Astral zigzag dodge + ClientSkill refactor banked
Plan written to `/home/aeon/.opencode/plan/astral-zigzag-dodge.md` (user-requested). Two
phases: (A) refactor first — new client-side ClientSkill master control, elements
converted from `.new()` metatable objects to plain modules (per-character state must be
relocated; do not regress to Time.lua's old module-level keyed-table pattern), and a
dedicated AstralDodge function so Astral config never touches the shared movement
`Data.lua`; (B) zigzag spec — W-only 4-segment weave (FL → middle → FR → straight to end,
final segment must end forward for the `Stop()` velocity handoff), per-segment clone
trails with CloneCount 3→4, direction-change SFX = pitched `SFX.Movement.Dodge` whoosh
(0.85/1.0/1.15, user-chosen), direction-change VFX = user-authored asset (wiring point
only), spot dodge = no clones + longer dodge frames, S/A/D untouched, must stay smooth.
Dodge-kind (air/ground/spot) must be threaded through the `"AstralDodge"` broadcast
(MovementServer knows `isAir`; `clientPeak == nil` ⇔ spot). Implementation deferred until
refactor lands. Zigzag displacement ≤ path length so the server anti-cheat budget never
trips.

## [2026-11-11] update | Zigzag plan spec revised (clones, cues, exit highlight)
Plan `/home/aeon/.opencode/plan/astral-zigzag-dodge.md` revised per user: (B3) clones are
NOT a trail per direction change and NOT per-segment groups — while the dodger is
invisible, the existing ghost trio (CloneCount stays 3, the 3→4 bump dropped) spawns
along the zigzag path so placement reads the direction of motion; (B4) direction changes
get VFX only (user-authored asset, EmitEffect wiring point), and the SFX is
`SoundService.SFX.Movesets.Astral.Astral_Dash` played once at DODGE START (user-confirmed
"on start") — the pitched-Dodge-whoosh-per-direction idea is dropped, no SoundsModule
PlaybackSpeed work; (B4b, new) on exit the real character gets a Highlight with
FillTransparency=1 (outline only, no fill) and OutlineTransparency tweened 0→1 (Quad Out)
then destroyed. Studio edit peer was down — Astral_Dash asset path unverified, confirm on
first Studio session. Rojo still on 34872.

## [2026-11-11] update | Ghost tint moved from part.Color to viewport LightColor
User picked a lighter purple and the light-color approach over painting parts:
`EnsureGhostOverlay` LightColor 40,40,40 -> #E87FD7 (232,127,215), white Ambient kept.
Removed in the AstralDodge branch of `EffectsModule.AfterImage`: the 5-entry near-black
violet palette, `GhostTintStrength = 0.7`, and the per-part `part.Color:Lerp` — clones now
spawn at real albedo and the viewport light is the wash. `GhostBaseTransparency = 0`
unchanged; blink/fade logic untouched. Scope confirmed: only AstralDodge clones render in
this viewport (generic AfterImage -> workspace.VFX under world Lighting), so no other
afterimage is affected. selene: 0 errors (3 pre-existing shadow warnings).

## [2026-11-11] ingest | Client skill master P0 (skill VFX dispatcher + GlassPulse)
First slice of the ClientSkill/client-skill-master refactor (per user: server starts the
skill, then fires a remote to all clients with the needed params, "basically how VFX is
currently handled"; each skill's VFX lives in its own module; EffectsModule becomes "the
Helpful.lua of VFX"). Built: (1) `RS.Modules.Combat.Skills` dispatcher
(`Skills/init.lua`) — scans STAT folders WPN/DEX/STR/AGL/SPT for `<Skill>Client.lua`
(mirror of server SkillMasterController tree, `Client` suffix stripped for lookup), lazy
pcall-required, `Dispatch(skillName, phase, char, part, ...) -> boolean`, missing module
or phase = warn/return false so unmigrated skills keep the generic path; (2) server wire
format on `SkillMasterController.FireSkillPhase(skillName, phase, char, part, ...)`
firing `Events.VFX:FireAllClients("Skill", ...)`; (3) `CombatVFXHandler` routes the new
`"Skill"` action (uses `select(3, ...)` to avoid vararg duplication); (4)
`_TemplateClient.lua` outside STAT folders as unscanned API stub (Windup/Fire/End, no raw
TweenService/Debris rule); (5) `EffectsModule.GlassPulse(cframe, opts)` — the glass
distortion ball from the Hypr Parry plan (Glass sphere, startSize/endSize/stretch
Uniform|Horizontal/duration, quad-out size-up + transparency->1, Highlight child
DepthMode AlwaysOnTop outline (plan's "transparency at 1" was impossible — a Highlight
at 1 draws nothing, so outline starts 0 and tweens to 1), VFX_Models group, Debris
safety net). No first skill client module yet — dispatcher proven by selene only; real
routing proof needs a skill with a client module. selene: 0 errors.

## [2026-11-11] fix | GlassPulse Highlight back to invisible (both transparencies = 1)
User corrected the GlassPulse Highlight intent: it is NOT for drawing an outline through
walls — its job is to force Roblox's engine to always render the ball regardless of
occlusion, and it should be kept invisible in place (FillTransparency = 1,
OutlineTransparency = 1, never tweened). Outline-start-0 tween reverted; the tween that
briefly got removed with it (ball size/transparency -> Completed:Destroy) restored.
selene: 0 errors.

## [2026-11-11] update | GlassPulse startTransparency 0.85 -> 1.5 (engine quirk abuse)
User: transparency "needs to be at 1.5 for the lensing effect" — deliberate out-of-range
value, engine quirk they found via playtesting: 1.1 -> 1.5 increases glass-ball lensing at
editor quality level 17 (the project's setting). Default set to 1.5 with a do-not-fix
comment. Open: the fade tween still targets 1 (animates 1.5 -> 1, may reduce lensing as
the ball expands) — revisit target if it reads wrong. selene: 0 errors.

## [2026-11-11] update | Plan revised: skill-master tree architecture clarified + A2 done
`/home/aeon/.opencode/plan/astral-zigzag-dodge.md` rewritten: Part A now records the
user's clarified architecture (copied client/server skill-master trees; Stats/ + Movesets/
siblings under the controller; per-skill folder = init.meta.json + init.lua + Ultils.lua
[spelling deliberate — house precedent Movement/Ultils]; client movesets are plain modules
with functions like Astral.AstralDodge(MovementObj); server exposes phase functions like
Time.Mode1_R; RS.Modules.Combat.Skills dispatcher superseded by ClientSkillMasterController
— wire format + phase contract survive). A2 marked DONE with the full plain-module
conversion record (State[char] + GetState contract, call-site migration, type-sync).
New open items: client tree exact path, server moveset dispatch routing.

## [2026-11-11] ingest | A0/A1 skill-master tree restructure landed (server + client)
Shared tree built per plan A0/A1. Server: `SkillMasterController/Stats/WPN/SlashStorm/`
and `Movesets/{Astral,Time,_Template}/` folder triples (init.meta.json + init.lua +
Ultils.lua), split from `WPN/SlashStorm.lua` and `Modules/Element/*.lua`; `Element/` and
legacy empty AGL/DEX/SPT/STR/WPN dirs deleted. Split rule: init = public contract
(Name/Data/GetState/lifecycle/R-Z-X-C-V; skill start/stop), Ultils = local machinery
(State exported as `Ut.State`, slot stubs as `Ut.Mode1_R`…, types `export type`d and
imported in init as `type X = Ut.X` — require-alias, no circular require). Controller
scan now reads `script.Stats/<STAT>` (skips `_`); Movesets not scanned server-side.
Requires re-pointed: plr.lua/npc.lua `ElementModules` alias (5 sites), SlashStormSpammer
→ `.Stats.WPN.SlashStorm`. Client: `ReplicatedStorage/Modules/Skills/` with
`ClientSkillMasterController.lua` (Stats 2-layer + Movesets 1-layer scans, lazy
pcall-require, Dispatch wire unchanged, new GetMoveset for A3) + `_TemplateClient.lua`;
CombatVFXHandler:28 re-pointed; old `Modules/Combat/Skills/` deleted. Verified: selene
0 errors, name-preservation sweep over all four splits, rojo sourcemap matches target
structure, stale-ref greps clean. Quirks: wire-format quirk 673841a8 updated (new
dispatcher path), restructure paths recorded (e695f03e). Plan A0/A1 ticked with
done-records; A3 next.

## [2026-11-11] ingest | A3 client Astral moveset entry + A4 exit checks — Part A complete
Created `ReplicatedStorage/Modules/Skills/Movesets/Astral/{init.meta.json, init.lua,
Ultils.lua}` (sourcemap: ModuleScript + Ultils child). `Astral.AstralDodge(MovementObj:
ClientTypes.MovementObj)` in init.lua — documented INERT entry (segment steering B1,
clones B3, cues B4/B4b, spot B6 layer in later); `Ut.CONFIG` in Ultils.lua holds the
Astral-only Segments shape ({yaw, blend}, final segment yaw 0 for the Stop() handoff),
clone timing placeholders (CloneCount 3 / CloneSpacing 0.06), and B4/B4b cue notes —
locked rules restated: no Data.lua contamination, no raw TweenService/Debris.
A4 exit checks verified: type-sync sweep (Movement 12/12, plr 5/5, npc 15/15,
ElementBase 11/11 methods typed) and CheckForAttributes append-only (11 params, casting
last, client+server identical, 29 call sites consistent). Plan status: Part A COMPLETE
(A0–A4), Part B gate now clear (B5 threading -> B1 segments -> B3/B4/B4b/B6 -> B7).

## [2026-11-11] ingest | B1 Astral zigzag segment steering (steerer + Dodge.lua gate)
`Movesets/Astral/Ultils.lua` rewritten: `Ut.CONFIG.Segments` = 4 x `{yaw, dur,
blend}` (FL +35deg / middle 0 / FR -35deg / final 0; sum 0.33s <= air window 0.34s
<= ground 0.40s; blend clamped <= dur at build; positive yaw = LEFT — A3's original
sign comment corrected) plus `Ut.makeSteerer(config) -> steer(t, ctx)` returning a
closure that resolves t to a segment (past schedule holds last yaw = 0 for the
Stop() handoff), rotates `launchDir` about world Y, rewrites
`lv.VectorVelocity = heading * peak` in place and swings `algin.CFrame =
CFrame.lookAlong(Vector3.zero, heading)`, returning the heading. Types
`Segment/Config/SteerCtx/Steer` exported; `Astral.AstralDodge` now returns
`Ut.makeSteerer(Ut.CONFIG)` (was inert). Dodge.lua: gate right after the flat-hold
set (`not isServer and shouldAlign and Element == "Astral" and Mode2` ->
`ClientSkillMasterController.GetMoveset("Astral")` -> pcall'd AstralDodge), steer
invoked from the EXISTING wall-probe Heartbeat, `HitWallHeadOn` now probes the
returned heading (real travel line). No second mover/connection, no InfoTable or
Data.lua fields, no type entries (local closure). Verified: Element attribute set
server-side (plr.lua:208, replicates); client already gates on Mode2 in Keybinds;
`CFrame.lookAlong` is (position, lookVector) — Vector3.zero-first is the
orientation-only idiom (quirk 8865067b). Quirks: 922e0d57 updated (angles no longer
need Data.lua), 2b39f660 updated (flat-hold now has the Astral W-steer exception).
selene 0 errors. Next: B3 (clone trio along the weave path).

## [2026-11-11] ingest | B3 weave-clone scheduling (cloneSchedule + absolute waits)
`Movesets/Astral/Ultils.lua`: new `Ut.cloneSchedule(config, earliest, latest)` — one
clone per segment after the launch/FL swing (seg 1 hold ends inside the flicker-out;
seg 2's path point still carries the FL displacement since heading 0 holds position),
each time = mid-hold clamped up to earliest (flicker-out + 0.015 beat) and dropped at
latest (DodgeDuration 0.40), ascending/deduped, count = #Segments-1 → trio {0.155,
0.24, 0.31}; shared `buildStarts` helper now backs cloneSchedule + makeSteerer
(blend <= dur enforced once); CloneCount/CloneSpacing/FirstCloneDelay removed from
Ut.CONFIG (dead). EffectsModule "AstralDodge" branch: midpoint-cluster locals deleted,
requires moveset Ultils lazily inside the branch, spawn loop iterates CloneTimes with
absolute waits from coroutine t0 (no relative-wait drift); position stays LIVE-sampled
so placement tracks the weave on every client (char physically weaves via B1); ghost
primitives, spot gate, no-new-remote all preserved. Design note: schedule function
lives in the moveset triple but is consumed by EffectsModule's broadcast branch —
AstralDodge runs only on the dodger's client (Dodge.lua gate), so orchestrating clones
there would strand spectators. Pre-existing (untouched): broadcast-RTT offset makes
clones land ~RTT late vs the dodger's local weave. selene 0 errors/0 warnings
(Astral), 0 errors (EffectsModule). Next: B4 (direction-change emit + Astral_Dash
SFX).

## [2026-11-11] ingest | B4/B4b Astral dodge cues (turn emits, start SFX, exit outline)
Both cues live in EffectsModule's "AstralDodge" branch, all silent-no-op until the
user authors two pending assets. Direction-change emits: `Ut.turnTimes(config)` in
Movesets/Astral/Ultils.lua (interior boundaries via shared buildStarts → {0.09, 0.17,
0.26}); branch schedules `EmitEffect(turnEffect, live HRP.CFrame, 1.5)` per boundary,
gated kind ~= "spot"; expected asset `RS.Effects.AstralDodgeTurn` (ParticleEmitter
children, EmitCount attribute) found via FindFirstChild — RS.Effects is place-side
(ignoreUnknownInstances), not in src. Start SFX: `SoundService.SFX.Movesets.Astral.
Astral_Dash` once at branch start via `SoundsModule.PlaySound(sound, HRP)` (clone/
parent/Play/Debris-5s; positional on dodger); FindFirstChild chain, asset pending; no
PlaybackSpeed work. Head additions: SoundService service + SoundsModule require.
B4b exit outline: task.delay(DodgeDuration) → Highlight on the real char
(FillTransparency 1 outline-only, OutlineTransparency 0 → 1, Quad Out 0.2s, Debris
0.5 backstop) at the flicker-in moment; runs for all kinds incl. spot; deliberately
NOT module.Highlight (that primitive flashes fill 0 and uses Sine InOut — contradicts
the fill-never/outline-only/Quad-Out contract); raw TS/Debris legal here (rule scopes
skill/moveset modules; this is EffectsModule). DepthMode default Occluded, white
outline — playtest-TBD. selene 0 errors (3 pre-existing warnings). Remaining: B6-half
(spot dodge frames longer), B7, Part C 3–5.

## [2026-11-11] ingest | B6 spot frames + B7 verification + Part C sync — Part B COMPLETE
B6 remaining half (longer spot frames), scoped Astral-Mode2 deliberately:
`Ut.CONFIG.SpotDuration = 0.55` (generic 0.40 untouched for other elements) exposed as
`Astral.SpotDuration`, read on BOTH sides to keep client state and server i-frames
locked — Dodge.lua stopDur (spot + Astral + Mode2 gate, GetMoveset pattern; runs for
NPCs too) and MovementServer Config.DashDur (clientPeak == nil + same attribute gate,
pcall'd direct require) which drives the Dodging attribute window / DodgeExpire /
BlockModule.Dodging i-frame accounting. Conflict audit: successful spot read still
releases early in BlockModule, travel budget unaffected (spot never trips), spot is
ground-only, re-dodge gates end together at 0.55; VFX window intentionally stays 0.40
(frames = state/i-frames). One self-introduced selene shadow renamed (spotWindowOk).
B7 verified by inspection (record in plan): S/A/D fail shouldAlign; all cue code lives
in the AstralDodge-only branch; spot windows gate on attributes; legacy wire senders
read kind nil. Part C: C1/C2 updated with Part B coverage (every round 0 errors;
no new structure, all new requires grep-verified). LINT FINDING: concepts/
element-lifecycle.md sourceRefs point at the deleted pre-A0 `ServerStorage/Modules/
Element/` paths — flagged in index, body needs a post-restructure pass; index also
backfilled with the five pages it was missing (combat-passive-hooks, element-lifecycle,
npc-phase-system, substats-plan-gap-review, entities/groundbounce). New page:
concepts/astral-zigzag-dodge.md (full B1–B7 synthesis + tuning-knob table). Quirks
673841a8 (wire/GetMoveset) and 922e0d57 (angles → Ultils, not Data.lua) confirmed
current; 2b39f660 updated earlier today (flat-hold steer exception). Remaining Part C:
items 3-4 = Studio playtest (edit peer down; assets + timings TBD there), item 5 done
here. Plan status: Part A + Part B COMPLETE.

## [2026-11-12] ingest | astral-zigzag-dodge: clone-only redesign (B1 removed, B4b dropped)

User redesign pass: wider lateral zigzag, no exit highlight, char velocity straight/
unchanged — clones carry the whole read (right-set offset from the movement centerline
trails to the middle, ~0.01s pause, left-set same, char reappears; textual spec
authoritative over the reference video). Built: Ultils.lua rewritten (Segments/
steerer types + makeSteerer + Astral.AstralDodge deleted; new CloneOffset=5,
CloneTrailDur=0.08, Sets RIGHT{0.15,0.19}/LEFT{0.28,0.32}; cloneSchedule -> {at,
side}; turnTimes -> beats {0.15,0.28,0.40}); Dodge.lua steer gate + steer() call
removed (wall probe back on launchDir); EffectsModule B4b highlight block deleted,
clone loop consumes {at, side}, shifts ghost side*CloneOffset along RightVector and
tweens to middle (Quad Out 0.08); ClientSkillMasterController comments re-pointed at
SpotDuration. VFX path corrected everywhere: RS.Effects.Movesets.Astral.Astral_Dodge
(the old `AstralDodgeTurn` never existed). Plan: Redesign section + superseded notes
on B1/B3/B4/B4b + fixed Part C checklist/open items; wiki concepts page rewritten
(lastReviewed 2026-11-12); selene 0 errors (4 pre-existing warnings). Quirks:
922e0d57 / 0db8f823 / 2b39f660 updated, new redesign+effects-tree quirk added.
Remaining: Studio playtest (clone width feel, straight feel, assets, spot 0.55,
anti-cheat) — edit peer down.

## [2026-11-12] edit | clone vibration removed + event-timeline reference

User: "lets get rid of the clone vibration" — EffectsModule AstralDodge clone blink
block no longer jitters part CFrames (random offset loop + baseCFrames rest capture +
vibrating flag all deleted); ghosts blink in place from their trail-rest position.
selene 0 errors (3 pre-existing warnings). Wiki concepts/astral-ghost-overlay spawn
paragraph rewritten (stale fixed-trio schedule → two clone sets, vibration removal,
lastReviewed 2026-11-12). Delivered the master t-event timeline table (dodge start →
flicker-out → clone sets → emits → flicker-in → Stop/handoff → cleanup) in chat.

## [2026-11-12] ingest | static-ladder v2 + double-dodge charge bank

User spec v2 (supersedes the sliding-sets redesign same day): static clones — "the
clones dont need to slide or move at all" — FIFO consumption ("its backwards you did
the wrong end / R1 would be consumed first since its the oldest"), unconsumed clones
fade at t=0.40, and "give Astral two back to back dodges without a cooldown (So second
dodge triggers the cooldown and dodge cancel would only refresh one dodge)". Code:
Ultils.lua CONFIG = Sets RIGHT {0.15,0.19,0.23} / LEFT {0.24,0.28,0.32} with linear
rung offsets (CloneOffset 5 -> 0), CloneTrailDur deleted, turnTimes returns a dense
{number} (optional fadeAt appended only when given — nil would break ipairs/task.delay;
EffectsModule passes DodgeDuration). EffectsModule AstralDodge loop rewritten: static
spawn.offset placement, slide tween + BlinkCycles/BlinkStepDuration/blink block
deleted, ghostEntries/firstHalf with consumeGhost (instant destroy + release;
GHOST_MAX_LIFE backstop neutralized by Parent check + released flag) and idempotent
fadeGhost, one shared fade pass at t0+0.40. Dodge.lua: charge gate/spend at commit
(prior round), StopGens ownership token — stale Stop tears down only its own
anim/lv/algin (pcall'd) + refreshes the stamp, budgetWindow gen-guarded, DodgeCancel
refunds exactly 1 clamped and skips the stamp zeroing for Astral only.
MovementValidator: AstralDodgeCharges (pcall-require Movesets.Astral), RATES.Dodge
replaced for astral by state.dodgeCharges (refill when the last accepted dodge ages
past 0.55; empty bank = "rate"), spend on accept via _astralDodgeCharge, accepted
DodgeCancel refunds +1, CheckAction dodge-while-dodging returns "rate" for Astral
(frame/RTT race must never kick), "spoof" kept for everyone else. selene: 0 errors /
4 pre-existing warnings across all four touched files. Wiki: concepts/astral-zigzag-
dodge.md rewritten to v2, NEW concepts/astral-dodge-charges.md, astral-ghost-overlay
lifecycle paragraph corrected, index entries updated; plan gained the Redesign v2
section. Remaining: Studio playtest (ladder look, FIFO timing, fade beat,
double-dodge feel + anti-cheat near walls, assets, spot 0.55).

## [2026-11-12] ingest | 0.8s travel window + PivotTo + triggerEffects (playtest round 1)

Playtest report: "we only get two clones and the offset is minimal for some
reason / increase the duration of the whole dash to 0.8 seconds (only the
Astral Dodge/Dash whatever) / why are we offsetting the parts why dont we just
set the model's cframe? / why are we using emit effect rather triggereffects?"
Diagnosis: no code bug -- FIFO caps simultaneous clones at 3 by spec (the
schedule shows 1->2->3 during the build), and the middle rungs (2.5/0) collapse
toward the centerline, so 5 studs read as "minimal". Fixes: CloneOffset 5->8;
new Ut.CONFIG.DodgeDuration = 0.8 stretched across EVERY side -- Dodge.lua
totalDur (mover + budgetWindow) and stopDur, MovementServer Config.DashDur
(i-frame window, DodgeExpire, travel budget; gated clientPeak ~= nil so spot
keeps SpotDuration 0.55), EffectsModule local (flicker hold 0.675, schedule
bound, fade) -- exposed Astral.DodgeDuration in init.lua; Sets respread to
RIGHT {0.15,0.25,0.35} / LEFT {0.45,0.55,0.65} (0.10 cadence, 0.10 pause, last
spawn 0.65 holds 0.15 into the fade), turn beats derive to {0.15,0.45,0.80}.
Placement: per-part CFrame loop -> clone:PivotTo(clone:GetPivot() + lateral)
(model-level move; HRP-only would strand the anchored body parts). Turn emits:
EmitEffect -> module.triggerEffects(effect, char, CFrame.identity) (honors
EmitDelay/EmitDuration/Beam/Sound, tags OwnerCharacter, falls back to Emit(1)
when EmitCount missing -- EmitEffect would call Emit(nil)). selene: 0 errors /
5 warnings (1 new pre-existing `i` unused in MovementServer's anim loop, the
other 4 known). Wiki: zigzag page schedule/knobs/cues/pending updated,
ghost-overlay lifecycle rescaled, index line updated. Remaining: plan-file
sync, Studio re-test (0.8 feel, ladder width 8, FIFO pacing, spot stays 0.55).

## [2026-11-14] ingest | groundbounce forward rebalance + restitution curve documented
"Rocket, not a forward bounce": launch angle was ~51 deg (asymptote atan(0.65/0.50)) vs WallRunJump's ~33 deg. BaseSpeed 40->60 and ForwardFactor 0.50->0.70 flatten it to ~40 deg (threshold: forward 102 / up 84 / mag ~132); vertical untouched so the restitution curve is unchanged. Documented effective restitution: exit velocity is the boost exactly (World LinearVelocity MaxForce=inf replaces incoming velocity), e(F) = (0.65 + 45/F) x momentumMult x capFactor -- 1.40 at threshold, 0.99 at F=134, asymptote 0.65; no tangential/friction model (incoming horizontal discarded, exit horizontal camera-directed). SpeedCap 160 saturation moved from fall ~122 to ~90. selene 0 errors.

## [2026-11-14] ingest | Type Soul client-side skill architecture (MCP research)
Reverse-engineered skill structure from the Studio-open dump
`Type Soul (Subscribe to FrenchBread).rbxlx` via the roblox-studio MCP.
Confirmed the client-only caveat from service counts: ServerScriptService 0
descendants, ServerStorage 0 scripts, vs ReplicatedStorage 3886 scripts /
StarterPlayer 73. Findings filed in `sources/typesoul-skill-architecture.md`:
three disjoint skill name spaces (SkillReqs display names, MoveVFX PascalCase,
keybind letters); `ClientSkills` as a GetDescendants registry returning
`{[name] = closure}` with the `(character, phaseString, ...)` contract;
`PlayerManager` as the single dispatcher with Channel A (`Replicate`
`{name,key}` table dispatch + `Client` prefix fallback) and Channel B
(`ClientEffects`/`QuickClientEffects` positional `pathData{Module,Skill}` with
range<=0 meaning no gating and a raycast visibility test); client input sends
only the keybind letter through `ServerCombatHandler`, so identity/cooldown/
damage are server-authoritative, gated by server-written per-key character
attributes. Type exports are unrecoverable (`Docs/*` all `return nil`).
## [2026-11-14] ingest | Skill-event routing (Events.Skill + DispatchMoveset)
Skill-event refactor complete (8 steps, both playtest gates green): Astral
Dodge branch deleted from EffectsModule.AfterImage, choreography lives in
Astral.Dodge, new Events.Skill wire -> ClientSkillManager ->
DispatchMoveset; CombatVFXHandler neutral-only; wash stays Astral-private
with raw TS/Debris (user scoping ruling).
## [2026-11-14] fix | GlassPulse snap fix + Astral dodge VFX polish batch
GlassPulse.Completed now destroys the render-forcing Highlight first and
the ball one task.defer later (forced render kept the sun-glare visible
at Transparency=1 -> same-frame destroy read as the ball snapping out of
existence, user 2026-11-14). Astral turn-beat ball: endSize 16 -> 40
(backstop: end of tween off a normally-zoomed view), startTransparency
1.5 -> 1.75 (deeper lensing). Astral wash: DepthMode AlwaysOnTop (Occluded
stopped rendering under the distort balls), exit tween 0.4 -> 0.25s. Start
SFX extracted to playStartSfx(), fires at dodge start + RIGHT/LEFT turn
beats (beats 3-4 silent). Selene 0 errors on both files.
## [2026-11-15] ingest | Networking Bridge plan + ByteNet options
Staleness audit of Vault "Networking Bridge - Design Option" against the
codebase (line drift, event inventory now includes Skill/SkillCast and
lost Dodge, motivating HighlightBlink bug already fixed, draft validation
bugs: alphabetical-vs-positional schema, Instance typeof, side-gated
connect). Library landscape: ByteNet (last release Mar 2024, strict
structs, buffer ser), BridgeNet2 (author recommends ByteNet), Zap (Rust
codegen), Red/Knit archived. Key framing: library covers transport layer
only; range/rate/honeypot/anticheat/kick-code policy stays hand-built.
Options A (hand bridge) / B (ByteNet + policy) / C (ordered schemas,
swappable transport) filed.
## [2026-11-15] ingest | Networking decision: Option B (ByteNet + policy)
Design doc rewritten around ByteNet (status DECIDED): ByteNet vendored
into Modules/Packages as transport (struct packets kill the silent
arg-drop class at the wire); policy layer (range filter, rate limits,
raw-RemoteEvent honeypots, Anticheat violation table, deceptive kick
codes) stays hand-built; staged migration VFX -> Skill/SkillCast ->
Movement -> rest, with a spike step first (malformed-buffer behavior,
dataTypes API, init order). Decision logged in Vault Decision Logs.

## [2026-11-15] ingest | ByteNet 0.4.6 API pin (static spike)

New page: `concepts/bytenet-046-api-pin.md`. Read shipped 0.4.6 source
(`init.luau`, `process/{server,client,read,bufferWriter}.luau`,
`packets/packet.luau`, `namespaces/*`, `replicated/*`, `dataTypes/*`)
and pinned: flat exports (no `dataTypes.*()` call style, no Color3),
payload-first `sendTo(data, player)`, init-order hazard
(`FindFirstChild` on client -> `WaitForChild` guard), malformed buffers
error-log only (no crash; pcall for spam hygiene), wrong-type throws
(string fields coerce numbers), NaN passes, `inst` references arrive
as-is. Spike files written: `Modules/Net/Spike.lua`,
`ServerScriptService/Spike/ByteNetSpike.server.lua`,
`StarterPlayer/StarterPlayerScripts/ByteNetSpike.client.lua` (selene
clean). Vault design doc API samples corrected + spike checklist marked.
Runtime items await F5 gate.

## [2026-11-15] ingest | ByteNet runtime spike gate results

F5 playtest answered every runtime item in the Option B spike checklist
(hello round trip, NaN both directions, wrong-type throws both sides,
garbage-ID/truncated → error logs only, non-buffer silently dropped,
60-ping burst + 10 unreliable all delivered). One bug found: spike server
called `sendTo(player, data)` but 0.4.6 is payload-first
`sendTo(data, player)` — swapped args used the data table as the Player
key → `bufferWriter:148 attempt to index nil with 'size'`; fixed in
`ByteNetSpike.server.lua`. Recorded in
`concepts/bytenet-046-api-pin.md` (new gotcha 2 + runtime section) and
the design doc checklist/history. Glass endSize reverted 40 → 16
separately (user researching new snap fix).

## [2026-11-15] update | ByteNet gate CONFIRMED — PlayerAdded ordering race found
Confirm F5 (16:23) green: directed `sendTo` delivered (`"directed hello"`
tick=5717.39 at the client) with a `task.defer` retry. New gotcha: our
own `PlayerAdded` handler fired BEFORE ByteNet's internal handler created
the player's channel (47.912 vs 47.913, same module state) despite
ByteNet being required first — first send failed `bufferWriter:148 nil
'size'`, deferred retry `ok=true`. Production rule: never `sendTo`
synchronously inside your own `PlayerAdded`, `task.defer` it. Recorded in
design doc (status line, checklist item 8, history) +
`concepts/bytenet-046-api-pin.md` (gotcha 8 + runtime section).

## [2026-11-15] cleanup | Spike files deleted — gate closed
Post-strip confirm F5 (16:51) green with pristine vendored `server.luau`
(no `[BYTENET]` diagnostics in the log; race reproduced exactly as
documented — directed `sendTo ok=false` → `task.defer retry ok=true`,
both hellos delivered; malformed/burst/unreliable all as pinned).
Deleted `Net/Spike.lua`, `ServerScriptService/Spike/` (dir removed),
`StarterPlayerScripts/ByteNetSpike.client.lua`. Design doc status +
checklist header and wiki spike section flipped to deleted. Gate closed;
Stage 1 (`Events.VFX` migration) next.

## [2026-11-15] ingest | Stage 1 inventory + Net/VFX.lua (14 packets)
Full `Events.VFX` enumeration written to the design doc (§ Stage 1
inventory): 14 actions, 12 sender files (StatsManger holds a dead local),
3 listeners; per-packet field types pinned. Key typings: Windup
weaponTarget is a STRING (anim marker), Skill part is number? with the
vararg dropped (FireSkillPhase has ZERO callers today), AfterImage 3rd
arg (type) always nil → dropped, DestroyVFX field order reversed vs
SwingEffect. Latent bug surfaced: plr:LevelUp fires the string "LevelUp"
into EmitEffect (:Clone() throws client-side every level-up — no LevelUp
asset exists in src; call gets commented out at migration). Color3
discovery: dataTypes/color3.luau is a complete dataTypeInterface
unexported by init.luau — Net/VFX.lua requires+instantiates it directly
(native Color3 fields, 3 bytes, zero conversion at the 18 color send
sites); supersedes the vec3-fallback guidance (wiki + doc + quirk
updated). Created `ReplicatedStorage/Modules/Net/VFX.lua` — 14 packets,
client init-order guard lives INSIDE the module (WaitForChild
BytenetStorage/VFX) so call sites require unguarded. selene 0 errors.
Next: migrate the 12 sender files + 3 listeners (parity gate: identical
visuals, zero Events.VFX traffic).

## [2026-11-15] migrate | Stage 1 code complete — all senders + listeners
All 12 sender files migrated to `Net/VFX` named-field packets:
StatusEffectsModule, Parrying, PassiveManger, Time/Ultils, SlashStorm
Ultils, SkillMasterController/init (FireSkillPhase vararg dropped),
StatsManger (dead VFXEvent local removed), plr.lua (broken LevelUp call
commented out with re-enable recipe), MovementServer (11 sites),
BlockModule (17 sites incl. 7 CustomShake FireClient→sendTo), HitService
(11 sites incl. 2 multi-line Highlight), CombatHelper (6 sites; orphaned
`Events` local removed). `hitPos` typing RESOLVED before BlockModule:
every `CheckForStatus` caller passes a CFrame (`Hit.CFrame` /
`HRP.CFrame`) → the `cframe` packet field is safe (was the open
BlockModule blocker). 3 listeners rewritten: CombatVFXHandler (12
`.listen` calls replace the if-chain), VFXclient (CustomShake),
ClientSkillManager (Skill → Dispatch(d.skillName, d.phase, d.char,
d.part); Events.Skill listener untouched — Stage 2). Stale wire docs
fixed in ClientSkillMasterController + _TemplateClient. Gate status:
selene 0 errors on all 18 touched files (repo-wide 66 errors are
pre-existing in untouched PlayerModule/Wallrun/etc.); grep shows ZERO
live Events.VFX traffic (remaining matches are migration comments).
REMAINING: user F5 parity gate (identical visuals), then delete the
`Events.VFX` remote (cleanup step 6).

## [2026-11-15] fix | Net/VFX color3 require path (`.src` member missing)
First Stage 1 F5 attempt failed at boot: `src is not a valid member of
ModuleScript "...bytenet"` (VFX:28). Cause: the package's
`default.project.json` maps its root to `$path: src`, so in the
DataModel `_Index["ffrostflame_bytenet@0.4.6"].bytenet` IS the `src`
folder (`src/init.luau` → ModuleScript named `bytenet`, subfolders its
children) — no `.src` member exists; the filesystem path had leaked into
the require. Fixed: `.bytenet.dataTypes.color3` (no `.src`). Wiki pin
gained a "DataModel path ≠ filesystem path" gotcha; quirk 51cdc0ce
updated. Resend for F5.

## [2026-11-26] ingest | AT A GLANCE stripped; skill-wire wiki refresh
Stripped the top description blocks from ClientSkillMasterController.lua
(AT A GLANCE), ClientSkillManager.client.lua and Movesets/Astral/init.lua
(wiki pages now canonical; selene clean). Created codebase pages
Net/Combat.md (167), ClientSkillManager.client.md (130) and
CombatVFXHandler.client.md (329). Refreshed ClientSkillMasterController.md
(new Dispatch/DispatchMoveset `(char, name, skillName, Extras)` signatures,
two-wire section), PassiveManger.md (isBoost gate + InformClientSkill
payload, Skill_Event/Events.Skill dependency rows removed), Astral.md
(`Astral.Dodge(char, Params)` contract, nested playStartSfx/GetDodgeTrack/
closeWeave docs), concepts/skill-event-routing.md (full ByteNet rewrite),
concepts/on-dodge-cast-hook.md (3-param contract) and
MovementServer.server.md (call-site signature). index.md: Net/Combat +
new StarterPlayerScripts section; Astral "(to be documented)" replaced.

## [2026-12-04] ingest | aeons_toolbox docs + Blender packaging gotcha
Familiarised with the Blender extension `aeons_toolbox` v1.3.2; repo moved to
`Documents/Work/Blender/aeons_toolbox`. Created entities/aeons-toolbox.md
(architecture, six tools, the register/unregister/draw_panel contract, three
sync traps, preferences, keymaps), concepts/aeons-toolbox-versioning.md
(scheme decoded from the user's own description; only 5 of 9 release zips
survive, so 1.1.0/1.2.0/1.3.0/1.3.1 history is inferred rather than observed)
and concepts/blender-extension-packaging.md (Blender has NO `.blenderignore` —
exclusion is `[build] paths_exclude_pattern` in `blender_manifest.toml`, and
declaring `[build]` REPLACES the default excludes instead of merging).
Repo Phase 1 committed (`a4869ca`): README, CHANGELOG, build.sh with four
consistency gates, all negative-tested. Wiki location confirmed: the NEA wiki
stays in place because it is the open Obsidian vault and sits inside the NEA
git repo.

## [2026-12-04] fix | aeons_toolbox 1.3.3 — Bone.select crash + keybind visibility
`aeon.unparent_toggle` crashed on first use: `selected_controls()` read
`b.select` off `bpy.types.Bone`, which has no `select` attribute in Blender 5.x
(only `hide` / `hide_select`). Selection lives on `PoseBone.select`, so it now
iterates `arm.pose.bones` and reaches `hide` via `p.bone`. Verified no other
`data.bones` access was affected — `active`, `parent`, `parent_recursive`,
`matrix_local` and membership all still exist. Also surfaced the 1.3.2 hotkeys
(Alt+Shift+A pie, Alt+Shift+U unparent) in the root panel: they ship disabled
by default and were documented only in Add-on Preferences, hence undiscoverable.
Bumped 1.3.2 → 1.3.3 (manifest + common.py), completed `releases/` with both
zips, installed. 5-case regression test against a live armature passes.

## [2026-12-04] fix | aeons_toolbox 1.3.4 — onion-skin ghosts no longer saved into the .blend
Ghost clones are real datablocks (objects, meshes, `AeonGhostMat.*` materials,
an `Aeon Ghosts` collection), so an ordinary Ctrl+S wrote them out frozen at
whatever frame was showing; `clear_ghosts()` only ever ran from `unregister()`,
which never fires on close. `tools/ghosts.py` now registers three `@persistent`
handlers: `save_pre` clears before the write, `save_post` rebuilds synchronously
so the save reads as a no-op, `load_post` clears then rebuilds — which both
cleans files polluted before this fix and restores ghosts for files saved with
the toggles on. Synchronous rather than routed through the existing debounce
timer: that timer collapses frame scrubbing, whereas a save is a single event
the user is watching. `@persistent` is load-bearing — a plain handler is wiped
by the first `open_mainfile`, so the fix would appear to work then silently
stop. Also fixed `clear_ghosts()` leaking `AeonGhostMat.*` materials (gated on
`users == 0`). Verified with a two-phase test: 7 assertions in a live session,
plus a raw-file inspection in a fresh `--factory-startup` instance with a
control proving the test is not vacuous. Versioning rule restated in
README/CHANGELOG: user-visible capability bumps the minor, and when in doubt
bump the minor. Committed `acd0987`, archived to `releases/`, installed.

## [2026-12-04] fix | aeons_toolbox 1.3.5 — action-safe unparent
Swapping actions mid-unparent-window left the bone detached forever. The window
is stored as `Aeon Attach` influence keys inside `arm.animation_data.action`,
while `prepare()`'s cleared bone parent and the constraint itself are structural
and survive every swap; when the fcurve disappears the constraint **keeps its
last evaluated value instead of reverting**, so a bone freed in one take stays
free in the next with no keyframe that could ever reattach it. Measured before
the fix: `influence=0.0 state=FREE` on an action that had never unparented
anything. `tools/unparent.py::sync_action_state()` now restores
`influence = 1.0` for any prepared bone the current action does not key, while
actions that do key it are left alone — each action keeps independent windows.
Trigger is `depsgraph_update_post` guarded by action identity, because Blender
5.3 exposes no `animation_action_*` handler and `msgbus` on `animation_data`
does not fire when `.action` changes within it (0 fires across 3 swaps);
`depsgraph_update_post` fires exactly once per swap and 0 times across 5
`frame_set`s. Cache is written before the influence to avoid recursion, both
handlers are `@persistent`, and `load_post` clears the cache since pointers do
not survive file loads. Verified: 13/13 in-session assertions plus a real
save/reopen test confirming handlers persist and sync still works afterwards.
Committed `939c0e7`, archived to `releases/`, installed.

## [2026-12-05] ingest | aeons_toolbox 1.4.0 — Create Rig + hierarchy-driven Tail Bake

Feature release, committed `de76031`, archived as `releases/aeons_toolbox-1.4.0.zip`
(297 KB — first release to ship a data file). New tool `create_rig` appends `Rig1`
from a stripped `templates/rig1.blend` (11 objects, 37 bones, 0 actions, 232 KB)
built by `make_template.py`, which refuses to write unless bone/constraint/driver
counts survive the strip. It exists because `weld.validate()` needs a Layer 1
controller bone (`Arm.R` etc.) that `R6IK.blend` simply does not have. Tail Bake's
comma-separated bone list was replaced by a root-bone selector with
`chain_from_root()` walking the hierarchy — the old code never read `.parent`, so
alphabetical typing would have reversed the ripple. `ripple_values()` was deleted:
Ripple now calls `wag_motions()` with axis X / amp 0.15 / phase delay 25. The
important discovery is that this spring **resonates near period 44** (measured
gain 4.2× at period 40, 1.44 at 80), so the first attempt's `r_period = 40` made
the ripple louder, not tighter — caught by a regression test measuring ripple
2.350 against wag 2.016, fixed to 1.209 vs 2.016. `build.sh` gained a fourth
gate on the template.

## [2026-12-05] fix | aeons_toolbox 1.4.1 — ripple tip lashing + posed rig template

Bug fix release, commit `7e929f4`, archived as `releases/aeons_toolbox-1.4.1.zip`
(10 zips now in `releases/`). Two defects, both introduced in 1.4.0.

**Ripple tip lashing.** Reported as *"the tail tip shouldnt be displaced that much
... it should only go to the apex of each ripple rather than shooting off"*.
Amplitude, period, phase delay and the spring are already uniform down the chain,
so `tip_scale` was the only lever on tip behaviour. At `r_tip_scale = 2.8` the
last bone swung 69.3° peak-to-peak against the root's 24.7°. Set to **1.0**, the
tip now measures 0.432 rad against the root's 0.431 — uniform amplitude, tip
exactly on the apex. Wag keeps 2.8. Probe table recorded in
[[entities/aeons-toolbox]]; note the positional metrics move the *opposite* way
(radius 0.649 → 0.908), so the two readings disagree and the fix targets the
lashing.

**Posed rig template — the more serious one.** `templates/rig1.blend` shipped in
1.4.0 with `matrix_basis` non-identity on **6 of 37 bones** (`Arm.L` 2.67 rad /
153°, `Body` 2.37 rad, `Head.001`, `Arm.R`, `FKLeg.L`, `FKLeg.R`) because
`SoftIKRIg.blend` had been saved mid-animation. Every `Create Rig` from 1.4.0
therefore spawned a twisted rig — on the template whose entire purpose is to be
the neutral baseline `validate()` checks against. The old gate could not catch
it: `build.sh` only asked whether the file existed and was ≥50 KB.

Cost three probes to diagnose, for one reason: **`rotation_euler` is inert on
`QUATERNION`-mode bones** (`Body` is one), so the first probe read 0.873 rad
"still present" while the pose was in fact perfect. `matrix_basis` is the
rotation-mode-independent measurement and showed 0.000000. Recorded as a quirk.

Fixed at two levels — `make_template.py` now neutralises the pose itself
(`Matrix.Identity(4)` + `view_layer.update()`, refusing to write if the 13 live
drivers hold it non-neutral), and `build.sh` check #5 opens the blend in a
separate Blender spawn and greps `POSE_NEUTRAL`, placed after the `python3`
heredoc but before the `--check` early-exit. Both verified in both directions:
neutral exits 0, the posed 1.4.0 file exits 1. `*.blend[1-9]` added to
`.gitignore`.

Wiki updated: [[entities/aeons-toolbox]] (v1.4.1, 2452 lines, two new
subsections), [[concepts/aeons-toolbox-versioning]] (ten zips, 1.4.1 row),
`index.md`.

## [2026-12-05] ingest | aeons_toolbox 1.5.0 — Ripple becomes a travelling pulse

Ripple stopped being a wag on another axis. Since 1.4.0 it had called
`wag_motions()` with only different constants; the user's report — "it current
still looks like a wag ... the ripples wpuld the the displacment ... also we
need it to be faster" — made that unification itself the defect. The fix
answers all three complaints at once:

- **Motion model:** `ripple_motions()` feeds each bone a Hann bump covering
  45% of the period (`RIPPLE_WIDTH`) and *exactly 0* outside it, delayed
  `phase_delay` frames per bone — the bump walks root→tip and every bone sits
  straight between passes. Measured ≥63% quiet frames per bone against wag's
  ≤7%; the ripples are the displacement, nothing else moves.
- **Faster, by leaving the resonance trap instead of dodging it.** The
  wag-tuned follower (stiffness 0.02 / drag 0.99, ζ ≈ 0.04) multiplies input
  ~4.2× near period 44, which is why Ripple had been stuck at period 80. New
  pair 0.25 / 0.5 (ζ ≈ 0.69, exact form ζ = −ln(drag)/(2√k)) has gain ≈1.0
  for periods 20–120 and settles in ~1 frame — `r_period` 80 → 30 (one run
  cycle; divides the 60-frame walk bake) with `r_phase_delay` 25 → 5 (a
  7-bone chain traverses in exactly 30 frames, so one ripple is on the tail
  at a time). `r_amplitude` 0.15 → 0.4 gives back the lost resonant gain:
  every bone still peaks at 0.43 rad (24.7°) p2p, `r_tip_scale` stays 1.0.
- **Internals:** the integrator is extracted as `_spring_follow()`, shared by
  `wag_motions()` (output unchanged) and `ripple_motions()`; `_validate` now
  seam-checks *both* modes' periods against the frame count.

Tests 12/12 (new rest/travel/amplitude assertions), create_rig 4/4, build
checks + rest-pose gate green, installed, eleventh zip in `releases/`.

Wiki updated: [[entities/aeons-toolbox]] (Tail Bake rewritten — "Ripple is a
pulse train, not a sway"; resonance trap section marked Wag-only with Ripple's
escape recorded), [[concepts/aeons-toolbox-versioning]] (1.5.0 row, eleven
zips), `index.md`.

## [2026-12-06] ingest | Codebase wiki pass: index repair + 5 new pages

Full `.opencode/wiki/codebase/` sweep against the 167-script tree.

**index.md repaired:** 5 broken link paths fixed (BlockModule, CombatModule,
CombatData, ServerTypes — also relocated into the ServerStorage "Objects &
Other" list — Mode_Module); added missing StatFormulas entry; replaced 5
"(to be documented)" placeholders with real summaries (ThreatTable,
StateMachine, CameraShaker, Cast, AnimationPreloader.server, Data_Innit.server,
InventoryUI). Only remaining placeholder: `Modules/text` (now in progress).

**New pages:** `codebase/src/ReplicatedStorage/Modules/Cast.md` (Cast.Ray
options incl. Radius blockcast / Velocity sweep / Visualize; return is a plain
table copy, not a real RaycastResult), `.../Pre-Loading/AnimationPreloader.server.md`
(dual allAnims/combatAnims pools, PreloadAsync + LoadAnimation warmup, NPC
ChildAdded hook), `.../Pre-Loading/Data_Innit.server.md` (ProfileStore
Test/Live, StartSessionAsync+Reconcile, OnSessionEnd kick, early-joiner sweep),
`.../Movement/MovementValidator.md` (13 functions; ShouldKick is warn-only,
unknown actions fall through CheckAction unvalidated), `.../Mechnanics/GroundBounce.md`
(9 functions; surfaces that Keybinds never stamps LastM1PressTime on-disk, so
PlayAttempt/StopAttempt are currently unwired). Fixed dangling self-link in
Data_Innit.server.md. Deleted 0-byte artifact `Movement/Objects/Movement/init.md`
— the real page is `Movement/Objects/Movement.md` (updated: GetAttributeChangedSignal).

## [2026-12-06] cleanup | AT A GLANCE fully stripped (9 -> 0)

Removed the AT A GLANCE block from every script that now has a wiki page:
ClientTypes, ClientHelpfull, WeaponStats, Helpful, MovementServer,
Movement/Objects/Movement, MovementValidator, GroundBounce (Keybinds' block was
already gone from the working tree). `grep -rl "AT A GLANCE" src` now returns 0.
Clutter pass on touched files dropped no-signal dividers (`-- Tables`,
`-- Constants`, `-- Ui Stuff`, `--[Module Functions]--`, `-- Weapon entries`,
`-- STAMINA VALIDATION`) and one stale "see the AT-A-GLANCE header" pointer
(redirected to the wiki path); all why/trap/positional-arg comments kept.
Gate: `selene` on every stripped file — 0 errors, 0 parse errors (7 pre-existing
unused_variable warnings, unrelated).

## [2026-12-13] ingest | aeons_toolbox 1.6.0 — Ripple stops hanging the tail

User reported the 1.5.0 bake was "still wrong": "as you can see there is too
much, if you can use the mcp to look at frame 80 of the active action in Rig1
to understand waht i mean" / "also you are over thinking it", then released the
standing constraint with "no up and down motion --> ignore that".

Diagnosed live in Blender 5.3.1 over MCP against
`Blender/Weapons/ShootingStar/SoftIKRIg_ShottingStar.blend`, action
`TailRunTest` (0–80 @60fps, 204 fcurves). Chain is 6 bones
(`Hook.001, Hook, Hook.002..005`), rest tip z 2.048, tail straight. The six
X-rotations summed to **~31° on every frame tested** (f0/f1/f40/f79/f80) — the
chain never straightened, the pulse only moved *where* the bend sat. At f80 the
bend sat at the root, so the whole tail swung as one lever: tip z fell to
**−0.15**, the 2-unit drop in the screenshot. frame0 == frame80 by design (the
user pastes f80 onto f0 after every bake).

Cause: `ripple_motions` had been written as a **one-sided** Hann bump because
"no up and down motion" was read as *the signal must never go negative*. A
one-sided window has positive mean, so the spring parked every bone at a
constant +DC. Fix: replace the window with `sin(pi*x)` across it — odd in the
signed window offset, so each pass nets to 0. Amplitude left at `r_amplitude =
0.4`: the extremity was the DC offset, never the amplitude (p2p 0.430 vs the
accepted 1.4.1's 0.432).

Measured (FK validated against the live rig to 0.01):

| model | tip z | net bend | p2p |
|---|---|---|---|
| 1.5.0 bump 0.40 | −0.143..+1.905 mean +0.963 | **+30.7..+31.2°** | 0.431 |
| **1.6.0 packet 0.40** | +1.775..+3.000 mean **+2.072** | **−0.6..+0.6°** | 0.430 |
| 1.4.1 sine 0.15 | +1.363..+2.737 mean +2.050 | −5.7..+5.7° | 0.432 |

Second bug found while in there: `_bake()` reads its base pose at
`frame_set(0)` from the live pose bones with no action cleared, so the user's
copy-f80-onto-f0 loop step meant **every re-bake stacked on the previous one**
(1.5.0 would have come back at ~62°). 1.6.0 collects the existing
`rotation_euler` fcurves on the chosen axis first and forces `base = 0.0` for
bones that already have one; a never-keyed chain still reads the live pose.

Third finding, recorded as a KEEP comment: cancellation depends on
`(n-1) * phase_delay < period`. At exactly the period the tip bone wraps onto
the root's phase and two bones fire together — net bend ±0.6° on 6 bones but
**±12.5° on 7**. Even spacing wants `phase_delay = period / n`.

Shipped 1.6.0 (minor: user-visible motion change): `tail_bake.py`
(zero-mean packet, three KEEP comments, base fix), `blender_manifest.toml`,
`tools/common.py`, README (six-feature list, Tail Bake row), CHANGELOG.
Rebuilt the test suite from scratch at `/tmp/opencode/test_tail_bake.py` — the
old one was lost with `/tmp` and the repo has no tests dir — **18 PASS**, now
building its own throwaway armature because `templates/rig1.blend` carries no
tail (it is the humanoid Rig1). `./build.sh --release` green →
`dist/aeons_toolbox-1.6.0.zip`, archived as the 12th zip; installed
(`STATUS Reinstalled "aeons_toolbox"`).

Pages: [[entities/aeons-toolbox.md]] (section renamed to "Ripple is a
travelling packet", +3 comparison table, +2 new trap sections),
[[concepts/aeons-toolbox-versioning.md]] (1.6.0 row, twelve zips),
[[index.md]].
