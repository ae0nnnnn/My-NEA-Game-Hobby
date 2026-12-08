---
title: GroundBounce (M1 landing bounce)
tags: [movement, groundbounce, input-buffer, animations, fall-damage, anti-cheat]
sourceRefs:
  - src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce.lua
  - src/ReplicatedStorage/Modules/Movement/Data.lua
  - src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client.lua
  - src/StarterPlayer/StarterCharacterScripts/Animate.client.lua
  - src/ServerScriptService/Combat/MovementServer.server.lua
  - src/ServerStorage/Modules/Movement/MovementValidator.lua
  - src/ServerStorage/Modules/Movement/FallDamage.lua
  - src/ServerStorage/Modules/Combat/CombatHelper.lua
  - src/ReplicatedStorage/Modules/Movement/Objects/Movement/init.lua
lastReviewed: 2026-11-05
---

# GroundBounce (M1 landing bounce)

Converts a landing's fall speed into a forward+up burst. Free (no stamina — removed 2026-11-01).

## Entry contract and input flow

- **Windows** (Data.lua `--// Ground Bounce`): `GroundBounceLandingWindow = 0.3` (post-landing),
  `GroundBounceInputWindow = 0.2` (pre-landing M1 buffer), `GroundBounceFallThreshold = 60`
  (raised from 40 on 2026-11-04 — a standard jump lands at ~50, so jump-spam no longer qualifies).
- **Two input paths**: (1) direct M1 inside the landing window (Keybinds resolver),
  (2) **air-press buffer** — airborne M1 stamps `States.LastM1PressTime` and plays the
  `TryGroundBounce` wind-up; Animate's Landed handler consumes the stamp via `task.defer`
  if `timeSincePress <= GroundBounceInputWindow`, dropping expired stamps.
- **The anim never converts** — conversion runs off the stamp math alone, so a missing
  asset only warns. Both paths re-check every gate inside `GroundBounce.Start`, which
  telegraphs each miss (`[GroundBounce] blocked: ...` under `GroundBounceDebug`).
- **Whiff cooldown** (`GroundBounceMissCooldown = 0.2`, 2026-11-04): every failed gate in
  `Start` stamps `States.GroundBounceCooldownUntil` via its local `block()`; a block *by*
  the cooldown calls `debugBlock` directly and never refreshes the stamp, so mashing cannot
  perpetuate the lockout. Server mirrors it: a rejected GroundBounce stamps
  `state.lastBounceMissAt` in `Validate`, and the validator's GroundBounce branch gates
  back through it (`cooldown after miss`). Anti-mash, not anti-chain — successful bounces
  never stamp.
- **Fall speed** comes from airborne Heartbeat samplers (client mirror in Animate, server
  canonical in MovementValidator) — never a live read on the Landed frame (post-resolve ≈ 0).

## Animations (live only in the .rbxl)

Per weapon under `ReplicatedStorage.Animations.Weapons.<W>.Movement`:
`TryGroundBounce` (air wind-up, played by `GroundBounce.PlayAttempt`, safety-stopped at
InputWindow+0.05, `StopAttempt` hands over to the slam) and `GroundBounceLanded`
(renamed from `GroundBounce` 2026-11-03). Placeholder source for TryGroundBounce was the
weapon's existing `Blocking/TryParry`. `WeaponBases/<Type>` templates were renamed too —
see quirk on anim conventions. Both tracks are pcall-guarded: an unguarded `LoadAnimation`
once threw BEFORE the LinearVelocity was created, killing the whole boost.

## Boost math

`boost = camFlat*(BaseSpeed + fall*ForwardFactor) + up*(BaseLift + fall*UpFactor)`, then
× momentumMult, then SpeedCap clamped after momentum. The base floor means a qualifying
fall always moves; fall speed stacks on top as the harder-fall reward.
`momentumMult = 1 + clamp(Flow.Momentum/MaxMomentum,0,1) * GroundBounceMomentumFactor`
(0.55 → up to 1.55x at full flow). **Calibration history:** base 25/30 added 11-04
("goes nowhere"), raised to 40/45 on 11-05 (threshold bounce ≥ half of WallRunJump's
~150 launch — WallJumpForward 125 / WallJumpUp 82.5, see Wallrun.lua `WallJump` branch,
launch angle ~33°). **Forward rebalance (2026-11-14):** BaseSpeed 40→60 and
ForwardFactor 0.50→0.70 flattened the launch from ~51° to ~40° (threshold bounce now
forward 102 / up 84 / magnitude ~132) — the complaint was "a rocket, not a forward
bounce". Vertical untouched (BaseLift 45 / UpFactor 0.65), so the restitution curve
below is unchanged. SpeedCap 160 (raised from 120 on 11-05) now saturates around
fall ~90 — raise it if fall should keep mattering beyond that.
**No damping by design** — chaining landings must never be taxed (recorded decision,
quirk ed63fb33); Flow's own decay is the only brake. Camera falls back to HRP
horizontal velocity when look-vector is flattened.

## Effective restitution (oblique impact, 2026-11-14)

Exit velocity IS the boost — World LinearVelocity with MaxForce = inf forces the HRP
to the boost vector for Duration, discarding all incoming velocity — so against the
floor normal (+Y), with F = LastFallSpeed at contact:

`e(F) = v_exit,up / F = (BaseLift + F·UpFactor) × momentumMult × capFactor / F`
`= (0.65 + 45/F) × m × c`

Not a constant but a designed curve (e > 1 = the ability injects energy; the fixed
BaseLift makes small falls hyper-elastic and big falls increasingly inelastic):

| F | e (no flow, pre-cap) |
|---|---|
| 60 (threshold) | 1.40 |
| 100 | 1.10 |
| 134 | 0.99 |
| 328 | 0.79 |
| → ∞ | → 0.65 (UpFactor asymptote) |

Multiply by momentumMult (e.g. 1.25x at 75/165 flow) and by capFactor (160/|boost|
when clamped). Tangential: no friction model — incoming horizontal is discarded and
the exit horizontal is camera-directed, so only the normal component defines e.
The 11-14 forward rebalance did not touch e (vertical components unchanged).

## Server half (why fall damage used to land anyway)

1. `Movement:ServerRequest("GroundBounce")` must have a branch in `Movement/init.lua` —
   a flat if-chain; missing branch = silent no-op = server never hears the action.
2. `MovementValidator.Validate` re-gates off its OWN sampler (window + fall speed).
   **Rejections were silent by design**: non-spoof reasons (`blocked`/`rate`/
   `untracked`) never kick, and MovementServer printed nothing for them — so the
   generic top-gates (Stunned/Ragdoll/Blocking/**Attacking**), which run BEFORE
   the GroundBounce branch, could kill the bounce with zero output while the
   branch's own debug warn never executed. Root cause of the 2026-11-03
   "SERVER ACK MISSING" failure: the air M1's own Swing kept `Attacking=true` on
   the landing frame. Fixed twice over: the `Attacking` gate now skips
   `action == "GroundBounce"`, and MovementServer traces every rejected
   GroundBounce (`server validator rejected <name>: <reason> -- not armed`)
   under GroundBounceDebug.
   **Landing race (2026-11-09)**: the remote can beat the server's own Landed
   `StateChanged` — FallDamage and the validator listen to the same event, and the
   dispatch lands the same millisecond but *after* the frame's network phase, so a
   legal bounce read the previous landing's stamp (repro: `landed 11.91s ago` on a
   legal 328-stud fall, FallDamage's `landed` line at the exact same ms). Now, if
   the state mirror still says airborne, `CheckAction` returns the distinct reason
   `pending_landing` (grounded + stale stays `blocked` = a real whiff), Validate
   skips the MissCooldown stamp for it, and MovementServer's named
   `HandleMovementEvent` re-validates twice at 0.05s spacing. Acceptance still
   requires a real fresh stamp, so a mid-air spoof just stays rejected on every
   retry. Side fix: the Landed→Running handler no longer clobbers `lastFallSpeed`
   with 0 inside an open window (the sampler resets and HRP velocity reads ~0 a
   frame after touchdown, which failed the threshold check for legal bounces).
3. `MovementServer` branch: `ClearSwingQueue(plr)` → hard-disable gate only
   (**attack/swing deliberately do NOT block** — the hold-to-swing loop keeps them true
   through the landing) → arms `IsActing.GroundBouncing`, attribute `GroundBouncing`
   (0.5s) and `FallDamageImmuneUntil` (+0.8s) — all traced.
4. `FallDamage.lua` defers damage by LandingWindow, then skips if `GroundBouncing` or
   `os.clock() < FallDamageImmuneUntil`, printing a `SKIPPED/APPLIED` decision.

**End-to-end debug chain** (all under `Data.GroundBounceDebug = true`, flip off for release):
`blocked/no-bounce/fired` (client) → `server armed` or `server blocked ... -- not armed` →
`SERVER ACK MISSING` (client checks the replicated attribute 250ms after firing) →
`[FallDamage] deferred` + `[FallDamage] decision` (server).

## Swing-queue invariant

- A bounce owns the rig for its Duration: MovementServer clears the queue on start;
  CombatHelper refuses to queue during `GroundBouncing` and refuses to drain one;
  Keybinds suppresses hold-to-swing resends while `IsActing.GroundBouncing` (holding
  through the bounce resumes swings after it).
- **No airborne swings** (2026-11-03): an airborne M1 feeds ONLY the bounce
  stamp/wind-up. The client resolver and the hold-to-swing loop send `Swing` only
  when grounded (Keybinds `AirBorneStates` = Jumping/Freefall/FallingDown), and
  `CombatHelper.Attack` drops airborne *player* swings before any queue logic —
  NPC AI (`npc.lua`, `npc` param) is unaffected. So an air press can never start
  or buffer the swing that used to poison its own bounce validation.
- **Landing-window buffer kill** (2026-11-05): while a player is inside
  `GroundBounceLandingWindow` after a fall ≥ `GroundBounceFallThreshold`
  (`MovementValidator.WasRecentlyLanded`), `CombatHelper` refuses BOTH the
  SwingQueue refill and the `cleanupSwing` drain — closes the gap before
  `GroundBouncing` is set, where a landing-frame mash could queue mid-swing and
  drain straight through the window. Debug prints `buffer refused during landing
  window` / `queued swing dropped: landing window`.
- **Grounded check hardened** (2026-11-05): the server airborne gate now also
  treats `hum.FloorMaterial == Enum.Material.Air` as airborne, closing the
  ledge-frame race where humanoid state still reads Landed/Running for a frame
  after the feet leave the ground.

## Related

[[concepts/combat-passive-hooks]] (parry/trys share the Try*/Landed naming), quirks on
the ServerRequest branch gotcha, the attack/swing gate relaxation, and anim-before-mover
guarding.
