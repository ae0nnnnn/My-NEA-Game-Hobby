---
title: Astral Mode2 zigzag forward-dodge
tags: [astral, dodge, movement, vfx, moveset, zigzag, static-ladder, clone-consumption, v2]
sourceRefs:
  - /home/aeon/.opencode/plan/astral-zigzag-dodge.md
  - src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge.lua
  - src/ReplicatedStorage/Modules/Skills/Movesets/Astral/init.lua
  - src/ReplicatedStorage/Modules/Skills/Movesets/Astral/Ultils.lua
  - src/ReplicatedStorage/Modules/Combat/EffectsModule.lua
  - src/ServerStorage/Modules/Movement/MovementValidator.lua
  - src/ServerScriptService/Combat/MovementServer.server.lua
  - src/ServerStorage/Modules/Combat/PassiveManger.lua
  - src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua
lastReviewed: 2026-11-12
---

# Astral Mode2 zigzag forward-dodge

Implemented 2026-11-11; redesigned 2026-11-12 twice the same day: first to the
clone-only form (v1: two sliding clone sets), then to **static-ladder v2** per the
user's final spec — static clones, FIFO consumption, no slide, no blink — plus the
[[concepts/astral-dodge-charges|double-dodge charge bank]]. Same day follow-up:
the travel dash stretched to **0.8s** (`Ut.CONFIG.DodgeDuration`, playtest report
"we only get two clones and the offset is minimal"), placement switched to
`Model:PivotTo`, turn emits switched to `triggerEffects`. Plan:
`~/.opencode/plan/astral-zigzag-dodge.md` (Part A A0-A4 + B5/B3/B4/B6/B7 done; B1
steerer removed, B4b exit highlight dropped; Part C playtest pending Studio).

The character travels **perfectly straight** at the unchanged dodge velocity — the
velocity is never steered. All zigzag read comes from static afterimage clones
placed while the char is invisible: a RIGHT ladder of three clones raked from
`CloneOffset` down to the exact middle, then a LEFT ladder doing the same while
each new left clone **deletes the oldest live right clone**; the unconsumed
survivors fade together as the char flickers back in. Plus direction-change emits,
a start SFX, and a longer spot-dodge hold. Everything Astral-specific lives in the
moveset triple `RS.Modules.Skills/Movesets/Astral/{init.lua, Ultils.lua,
init.meta.json}`; `Movement/Data.lua` stays generic (locked rule, plan A3).

## Static-ladder choreography (v2, user spec 2026-11-12)

`Ut.CONFIG.Sets` (Ultils.lua), all times seconds after dodge launch:

| Beat | Event |
|---|---|
| 0.15 / 0.25 / 0.35 | RIGHT ladder spawns: rungs **+8 / +4 / 0** (linear CloneOffset → 0) |
| 0.10 pause | — |
| 0.45 / 0.55 / 0.65 | LEFT ladder spawns: rungs **−8 / −4 / 0**; each spawn instantly destroys the **oldest** live right clone (FIFO: L1→R1, L2→R2, L3→R3) |
| 0.80 | char flickers in; all survivors fade in place (0.2s Quad Out), then destroy + overlay release |

The whole ladder runs inside the **0.8s travel window** (user 2026-11-12:
"increase the duration of the whole dash to 0.8 seconds ... only the Astral
Dodge" — `Ut.CONFIG.DodgeDuration = 0.8`, replacing the generic 0.40/0.49
on every side: client `totalDur`/`stopDur`, server `Config.DashDur`, and
EffectsModule's flicker hold / schedule bound / fade). Spot keeps
`SpotDuration = 0.55`. At most **3 clones are visible at once** — each left
spawn kills a right one 1:1, so this is the FIFO spec working, not a bug.

- Rungs derive: `side * CloneOffset * (1 − (i−1)/(n−1))` — middle rung lands on 0
  automatically. `CloneOffset = 8` studs is THE width knob (raised 5 → 8 after the
  2026-11-12 playtest: "the offset is minimal for some reason"), playtest-TBD.
- FIFO was a user correction: an earlier pass killed the *newest* right clone —
  "its backwards you did the wrong end / R1 would be consumed first since its the
  oldest".
- `Ut.cloneSchedule(config, earliest, latest)` returns ascending `{at, side,
  offset}` spawns clamped into `[flicker-out + 0.015, DodgeDuration)` =
  `[0.14, 0.80)` — never spawn into flicker-in.
- No blink, no slide: v1's `CloneTrailDur` slide tween and the `BlinkCycles 3` /
  `BlinkStepDuration 0.07` block are DELETED (CFrame vibration was removed earlier
  the same day). A clone holds its spot until consumed or faded.
- Spot dodges return before the loop — no clones, no turn emits (B5/B6 gates).

## Implementation (EffectsModule AstralDodge branch)

- Ghosts are LIVE-sampled: each clone lands on the char's actual travel line at
  its scheduled instant, then is shifted `spawn.offset` studs along the char's
  RightVector via **`clone:PivotTo(clone:GetPivot() + lateral)`** — one
  model-level move (user 2026-11-12: "why are we offsetting the parts why dont
  we just set the model's cframe?"), replacing the old per-part CFrame loop.
  Moving ONLY the HRP would leave the anchored body parts behind; PivotTo slides
  the whole rig as a unit. The clone then holds (absolute waits from a
  coroutine `t0`, no relative drift).
- Bookkeeping inside the loop's coroutine: `ghostEntries` (every live ghost =
  `{clone, release, faded}`) + `firstHalf` (right-half queue in spawn order).
  `consumeGhost(entry)` destroys the victim instantly and releases its overlay
  refcount — the pending `GHOST_MAX_LIFE` backstop neutralizes itself (destroyed
  clone has no Parent; `released` makes the delayed release a no-op).
  `fadeGhost(entry)` is idempotent (0.2s Quad Out per part → destroy + release).
- After the loop the coroutine waits out `DodgeDuration − elapsed` and runs one
  shared `fadeGhost` pass over all survivors — fade starts exactly at
  DodgeDuration (0.80).

## Double-dodge charges

All Astral Mode2 dodges (ground/air/spot) draw from one 2-charge bank: two
back-to-back dodges free, the second dodge's `Stop()` arms the normal 0.55
cooldown, expiry refills both, dodge cancel refunds exactly one. Client gate in
Dodge.lua, server mirror in MovementValidator — full mechanics in
[[concepts/astral-dodge-charges]].

## Cues (B4; B4b dropped)

- **Direction-change emits**: `Ut.turnTimes(config, fadeAt?)` returns a dense
  `{number}` of the three beats `{0.15, 0.45, 0.80}` (right ladder starts /
  switch to the left half = first consumption / fade + char visible). `fadeAt` is
  optional — the third beat is appended only when given — but the array is never
  sparse (a nil third element would stop `ipairs` early and kill the fade beat);
  EffectsModule passes `DodgeDuration`. The branch fires
  **`module.triggerEffects(effect, char, CFrame.identity)`** per beat,
  `kind ~= "spot"` only — switched from `EmitEffect` on the user's 2026-11-12
  call ("way are we using emit effect rather triggereffects?"): triggerEffects
  honors `EmitDelay`/`EmitDuration`/Beam/Sound children, tags `OwnerCharacter`,
  and falls back to `Emit(1)` when `EmitCount` is missing (EmitEffect hands
  `Emit(nil)` straight to the engine). ONE asset serves every beat and is the
  feature's only asset VFX: **`RS.Effects.Movesets.
  Astral.Astral_Dodge`** (mirrors the `SoundService.SFX.Movesets.Astral` tree;
  earlier drafts' `AstralDodgeTurn` never existed). FindFirstChild lookup, silent
  no-op until authored (ParticleEmitter children, `EmitCount` attr).
- **Start SFX**: once at dodge start, `SoundsModule.PlaySound` on
  `SoundService.SFX.Movesets.Astral.Astral_Dash` parented to the HRP
  (positional). Path unverified until Studio; silent no-op if absent.
- **Exit outline**: DROPPED — "the highlight is lowkey not needed"; the
  flicker-in alone is the reappear tell.

## Dodge-kind threading (B5)

`MovementServer` computes `dodgeKind = "spot" | "air" | "ground"` (spot ⇔
`clientPeak == nil`, else `Validator.IsAirborne`) → `PassiveManger.OnDodgeCast
(char, dodgeKind)` → wire 4th value on `"AfterImage", char, nil, "AstralDodge",
kind` → CombatVFXHandler → `EffectsModule.AfterImage(..., kind)`. Legacy senders
pass 3 args → kind nil → unchanged. See [[concepts/on-dodge-cast-hook]].

## Spot dodge (B6)

No clones/no trail + LONGER frames: `Ut.CONFIG.SpotDuration = 0.55` (exposed
`Astral.SpotDuration`) replaces `Data.SpotDodgeDuration` (0.40) on BOTH sides —
Dodge.lua `stopDur` (client + NPC path) and MovementServer `Config.DashDur` (the
`Dodging` attribute window BlockModule keys off). Astral-Mode2 scoped; VFX window
stays 0.40 (frames = state/i-frames, not the ghost show). Spot is ground-only.

## Untouched (B7)

S/A/D and all other elements: cue code lives only in the `type == "AstralDodge"`
broadcast branch, spot windows gate on the attributes, legacy senders read kind
nil, and the charge bank never engages without `Element == "Astral"` + `Mode2` —
their cooldown gate and validator rate are byte-for-byte unchanged.

## Tuning knobs

| What | Where |
|---|---|
| Zigzag width (ladder offset) | `Movesets/Astral/Ultils.lua` `Ut.CONFIG.CloneOffset` (8 studs, TBD — rungs derive) |
| Clone set times + sides | `Ut.CONFIG.Sets` (`{side, times}`, 3 + 3) |
| Travel-dodge window (dash length) | `Ut.CONFIG.DodgeDuration` (0.8) — client `totalDur`/`stopDur`, server `Config.DashDur`, EffectsModule schedule/fade all auto-follow |
| Fade beat / window end | same `DodgeDuration` (0.80) |
| Turn emit times | derived — `Ut.turnTimes` (set starts + `DodgeDuration`) → `{0.15, 0.45, 0.80}` |
| Charge bank size | `Ut.CONFIG.DodgeCharges` (2) — see [[concepts/astral-dodge-charges]] |
| Spot hold length | `Ut.CONFIG.SpotDuration` (both sides auto-follow) |
| Ghost/flicker window | `EffectsModule.lua` AstralDodge branch (FlickerPulses/Duration) |

## Pending (playtest)

Static ladder look + width (CloneOffset 8 is a guess — was 5, "offset is
minimal"), the stretched **0.8s dash feel** (was 0.40 — does the flat-hold
velocity at peak for twice as long read right? does the anim hold its last
frame acceptably?), FIFO consumption timing (right ladder erasing as left
builds), fade at 0.80 landing with the flicker-in, double-dodge feel +
anti-cheat near walls, turn-emit asset authoring (now via triggerEffects),
confirm `Astral_Dash` SFX path, spot 0.55 feel + confirm spot stays 0.55
(travel-only stretch assumption), broadcast-RTT offset (clones land ~RTT
late — pre-existing), GlassPulse fade target (plan Part C 3-4).
