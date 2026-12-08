---
title: GroundBounce
tags: [movement, mechanics, client, combat]
sourceRefs: [src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce.lua]
lastReviewed: 2026-12-06
---

## Overview

GroundBounce is the client-side "M1 landing bounce" mechanic. When a player lands from a qualifying fall (enough downward entry speed, weapon equipped, inside the post-landing window), an M1 press converts the fall into a forward+up burst: a `LinearVelocity` in world space is applied to the HumanoidRootPart for `GroundBounceDuration` (0.5s), pushing along the flattened camera direction with a fixed base floor plus a fall-speed-scaled bonus, then multiplied by the Flow momentum bar and clamped to an absolute speed cap.

The module owns the whole client half of the mechanic:

- Entry-gate evaluation (landing window, grounded, weapon, fall threshold, whiff cooldown) — see [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]].
- Two input paths: a direct M1 inside the landing window, and a pre-landing M1 buffer consumed one frame after touchdown (see [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Important Behaviour & Maintenance Notes|Important Behaviour & Maintenance Notes]] for the current wiring status of each).
- Per-weapon cosmetics: a `TryGroundBounce` airborne wind-up and a `GroundBounceLanded` slam, both strictly pcall-guarded so a missing animation asset can never gate the boost.
- The remote request `ServerRequest("GroundBounce")` that asks the server to arm the `GroundBouncing` attribute and fall-damage immunity — the client boost is predicted, but absorbing fall damage depends on the server half actually running.

The module itself connects to no events and owns no timers beyond `task.delay`/`Debris` cleanups scheduled inside its functions; its lifecycle is driven entirely by its callers ([[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]] today, plus the M1 resolver path described in the notes).

There is deliberately no damping, decay, or repeat penalty on chained bounces — Flow's own momentum decay is the only brake. This is an explicit design decision, not an omission.

## Dependencies

### Required modules

| Module | Link | Use |
|---|---|---|
| ClientTypes | [[codebase/src/ReplicatedStorage/Modules/ClientTypes\|ClientTypes]] | Type annotations only (`ClientTypes.MovementObj`); no runtime code |
| Flow | [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow\|Flow]] | `FlowManager.OnMechanicJump(MovementObj, "GroundBounce")` — credits the bounce into the momentum system |
| Movement/Data | [[codebase/src/ReplicatedStorage/Modules/Movement/Data\|Movement/Data]] | Every `GroundBounce*` tuning key (see [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Internal State & Constants\|Internal State & Constants]]) |

### Services

- `Debris` — backstop destruction of the `LinearVelocity` (`Duration + 0.1`).
- `ReplicatedStorage` — root for `RS.Modules`, `RS.Animations.Weapons`, and the `Events.Movement` remote reached indirectly through `MovementObj:ServerRequest`.

### Assets

- `ReplicatedStorage.Animations.Weapons.<CurrentWeapon>.Movement.TryGroundBounce` — airborne wind-up `Animation` (optional; absence only skips the cosmetic).
- `ReplicatedStorage.Animations.Weapons.<CurrentWeapon>.Movement.GroundBounceLanded` — slam `Animation` (optional; renamed from `.GroundBounce` when the wind-up was added).

### Character attributes

- `CurrentWeapon` (read) — gates both wind-up and bounce; absent means no bounce.
- `GroundBouncing` (read, server-set) — armed by the `MovementServer` branch; the debug ack check in Start reads it 0.25s after firing to confirm the server half ran.
- `FallDamageImmuneUntil` (server-side counterpart) — armed together with `GroundBouncing`; consumed by [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]], not read by this module.

### MovementObj data keys (all typed in [[codebase/src/ReplicatedStorage/Modules/ClientTypes|ClientTypes]])

- `States.JustLandedAt` — `os.clock()` of the last Landed frame; the window anchor stamped by Animate's Landed handler.
- `States.LastFallSpeed` — pre-touchdown fall speed sampled by Animate's airborne sampler; the threshold input.
- `States.GroundBounceCooldownUntil` — client whiff-cooldown stamp written by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]]'s `block` closure.
- `States.IsGrounded` — hard gate.
- `IsActing.GroundBouncing` — active-bounce flag (an `IsActing` entry, not a `States` entry).
- `InfoTable.GroundBounce` — per-mechanic stub `{ Stop = no-op, _LV = nil, _Track = nil }` created in [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement/init]]; Start stores the live mover in `_LV`.
- `Flow.Momentum` / `Flow.MaxMomentum` — momentum multiplier input.

### MovementObj methods called

- `MovementObj:CancelConflictingActions("GroundBounce")` — pcall-wrapped; tears down other rig-owning actions before the bounce takes over (see [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement/init]] `CancelConflictingActions`).
- `MovementObj:ServerRequest("GroundBounce")` — fires the `Events.Movement` remote: [[codebase/src/ReplicatedStorage/Events/Remotes#Movement|Movement]]. Requires the `action == "GroundBounce"` branch in `Movement:ServerRequest` or it is a silent no-op.

### Callers and server counterparts

- [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]] — the only live call site: stamps `JustLandedAt`/`LastFallSpeed`, consumes the buffered M1 press, re-checks the gates, calls `Start` via `task.defer`, and calls `InWindow`.
- [[codebase/src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client|Keybinds.client]] — the documented direct-M1 path (gate → `Start`, airborne press → stamp + `PlayAttempt`). See the wiring note in [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Important Behaviour & Maintenance Notes|Important Behaviour & Maintenance Notes]] before relying on it.
- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] — receives `"GroundBounce"`, re-validates, clears the swing queue, arms `GroundBouncing` + `FallDamageImmuneUntil`.
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] — server-side re-validation of window and fall speed off its own sampler; mirrors the whiff cooldown via `state.lastBounceMissAt`.
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — SwingQueue refill/drain gates while bouncing or inside a qualifying landing window.
- [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]] — defers damage by `GroundBounceLandingWindow`, then skips it if `GroundBouncing` or `FallDamageImmuneUntil` is active.

## Function Reference

### GetCamera

**Purpose:** Resolve the camera to read the boost direction from, tolerating a swapped `CurrentCamera` reference (respawn, cutscene).

**Parameters:** None.

**Execution Flow:**
1. Return `workspace.CurrentCamera` if set.
2. Otherwise fall back to `workspace:FindFirstChildWhichIsA("Camera")`.

**Logic & Calculations:** None.

**Returns:** `Camera?` — nil only if no Camera exists anywhere under Workspace.

**Dependencies:** `workspace` service.

**Side Effects:** None (read-only lookup).

**Edge Cases:** Called fresh on every [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] so a stale camera reference can never be cached.

**Interactions:** Called only by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]].

---

### InWindow

**Purpose:** Decide whether the post-landing bounce window is still open — the single shared entry predicate for both input paths.

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `MovementObj` | `ClientTypes.MovementObj` | May be nil; treated as "not in window" |

**Execution Flow:**
1. Return `false` if `MovementObj` or `MovementObj.States` is nil.
2. Read `States.JustLandedAt`; return `false` if it has never been stamped.
3. Return `os.clock() - stampedAt <= MovementData.Data.GroundBounceLandingWindow`.

**Logic & Calculations:** Window = `GroundBounceLandingWindow` = **0.3s** measured from the `JustLandedAt` stamp. The comparison is `<=`, so the boundary frame itself qualifies. A nil stamp means the player has not landed since the object was created — always false.

**Returns:** `boolean` — true while inside the 0.3s landing window.

**Dependencies:** [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]] (`GroundBounceLandingWindow`); `MovementObj.States.JustLandedAt` (stamped by [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]]).

**Side Effects:** None.

**Edge Cases:**
- A `JustLandedAt` from an old landing simply expires; the window never re-opens without a new stamp.
- `States.LastFallSpeed` is NOT checked here — callers must combine this with the weapon and threshold gates themselves (and [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] re-checks everything anyway).

**Interactions:** Called by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]], by [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]]'s buffered-Start consumer, and (per its own gate block) by the Keybinds M1 resolver.

---

### debugBlock

**Purpose:** Telegraph a blocked bounce attempt with its reason, so a dead bounce reads as a diagnosed miss instead of "nothing happened".

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `reason` | `string` | Human-readable gate failure |

**Execution Flow:** If `MovementData.Data.GroundBounceDebug` is truthy, `warn("[GroundBounce] blocked: <reason>")`; otherwise do nothing.

**Logic & Calculations:** Pure debug gate — no gameplay effect.

**Returns:** Nothing.

**Dependencies:** [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]] (`GroundBounceDebug`, currently `true`).

**Side Effects:** Console warning when the debug flag is on.

**Edge Cases:** Exists because the buffered path (Animate's `task.defer`) bypasses any caller-side telegraph — Start's early-returns would otherwise be silent.

**Interactions:** Called by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] (cooldown branch) and by the `block` closure defined inside it.

---

### debugNote

**Purpose:** Non-fatal notice for cosmetic problems (missing/failed animation) where the boost still fires.

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `reason` | `string` | Human-readable notice |

**Execution Flow:** Same shape as [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#debugBlock|debugBlock]] but without the `blocked:` prefix: `warn("[GroundBounce] <reason>")` when `GroundBounceDebug` is on.

**Logic & Calculations:** Pure debug gate.

**Returns:** Nothing.

**Dependencies:** [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]] (`GroundBounceDebug`).

**Side Effects:** Console warning when the debug flag is on.

**Edge Cases:** A missing anim is a note, never a block — cosmetics must never gate gameplay.

**Interactions:** Called by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#PlayAttempt|PlayAttempt]] and [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]].

---

### PlayAttempt

**Purpose:** Play the per-weapon `TryGroundBounce` wind-up on an airborne M1 press — a parry-style "I'm bouncing" tell that fills the pre-landing input window. Cosmetic only: conversion always runs off stamp math, never off "is the anim playing".

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `MovementObj` | `ClientTypes.MovementObj` | Owner of the cached track; may be nil |

**Execution Flow:**
1. Return silently if `MovementObj` or `MovementObj.char` is nil.
2. Read `char:GetAttribute("CurrentWeapon")`; return silently if absent (no weapon = no bounce = no wind-up).
3. Find the `Humanoid`; return silently if missing.
4. Look up the cached track in the module-local `AttemptAnims[MovementObj]`.
5. On a cache miss, resolve `WeaponAnimations[CurrentWeapon].Movement.TryGroundBounce`:
   - asset missing → `debugNote` ("wind-up skipped; bounce unaffected") and return;
   - `Hum.Animator:LoadAnimation` under `pcall` → on failure `debugNote` and return;
   - success → cache the track in `AttemptAnims[MovementObj]`.
6. Restart from frame 1: `track:Stop(0)` then `track:Play(0.05)` (both inside one `pcall`), so every fresh press re-shows the wind-up.
7. Schedule a safety stop: `task.delay(GroundBounceInputWindow + 0.05)` (= **0.25s**); if the cached entry still is this track and it is still playing, `track:Stop(0.1)` inside `pcall`.

**Logic & Calculations:**
- Wind-up length is nominally `GroundBounceInputWindow` = **0.2s** (the asset should match it); the safety stop fires at 0.25s with a 0.1s fade so a stale wind-up can never outlive the window that gave it meaning.
- Fade-in 0.05s on play; fade-out 0.1s on the safety stop, 0.05s when killed by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#StopAttempt|StopAttempt]].

**Returns:** Nothing.

**Dependencies:** `char` attribute `CurrentWeapon`; `ReplicatedStorage.Animations.Weapons.<Weapon>.Movement.TryGroundBounce`; [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]] (`GroundBounceInputWindow`, `GroundBounceDebug`).

**Side Effects:** Loads (once per MovementObj) and plays an `AnimationTrack`; schedules a delayed stop; module-local cache `AttemptAnims` grows by one entry per MovementObj.

**Edge Cases:**
- Every early return is silent for a nil obj/weapon/humanoid — only asset problems produce a note.
- The safety-stop closure captures `track`; the guard `AttemptAnims[MovementObj] == track` means a track that was replaced in the cache is not stopped by an old timer. However, repeated presses reuse the SAME cached track object, so an earlier press's timer can stop a later press's restarted wind-up early (both presses share one track; the timer only checks identity and `IsPlaying`).

**Interactions:** Intended to be called by the Keybinds M1 resolver on an airborne press; consumed/stopped by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] via [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#StopAttempt|StopAttempt]]. No other module references it (see wiring note).

---

### StopAttempt

**Purpose:** Transition helper — kill the wind-up the moment the real bounce takes the rig, so `TryGroundBounce` -> `GroundBounceLanded` reads as one move.

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `MovementObj` | `ClientTypes.MovementObj` | Owner of the cached wind-up track |

**Execution Flow:** Look up `AttemptAnims[MovementObj]`; if present, `track:Stop(0.05)` inside `pcall`. The cache entry itself is left in place (it stays valid for the next press).

**Logic & Calculations:** 0.05s fade-out.

**Returns:** Nothing.

**Dependencies:** Module-local `AttemptAnims` cache.

**Side Effects:** Stops (but does not uncache) the wind-up track.

**Edge Cases:** No track cached → no-op, no error. `pcall` means an invalid track can never abort [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]].

**Interactions:** Called by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] immediately before loading the landed anim.

---

### block

**Purpose:** Local closure defined inside [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] — the single writer of the client whiff cooldown. Every genuine gate failure routes through it.

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `reason` | `string` | Gate failure reason, forwarded to [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#debugBlock|debugBlock]] |

**Execution Flow:**
1. `debugBlock(reason)` — telegraph (only when `GroundBounceDebug`).
2. Stamp `MovementObj.States.GroundBounceCooldownUntil = os.clock() + MovementData.Data.GroundBounceMissCooldown` (**+0.2s**).

**Logic & Calculations:** The cooldown stamp runs unconditionally, even with the debug flag off — it is gameplay, not diagnostics. The stamp is `now + 0.2`, checked against `os.clock()` on every subsequent attempt.

**Returns:** Nothing (it always runs right before an early `return` in Start).

**Dependencies:** [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]] (`GroundBounceMissCooldown`); `MovementObj.States.GroundBounceCooldownUntil`.

**Side Effects:** Writes `States.GroundBounceCooldownUntil`; may print a warning.

**Edge Cases:** The cooldown gate at the top of Start calls `debugBlock` directly instead of `block`, so a cooldown block never refreshes its own lockout — mashing long enough still lets the lock expire 0.2s after the last REAL miss. Successful bounces never stamp either.

**Interactions:** Invoked by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]] gates 4-11 (see its Execution Flow); mirrored server-side by `state.lastBounceMissAt` in [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]].

---

### Start

**Purpose:** Evaluate every entry gate, and on success take over the rig: cancel conflicting actions, request the server half, flag the bounce, play the slam, and apply the world-space `LinearVelocity` burst.

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `MovementObj` | `ClientTypes.MovementObj` | May be nil; returns silently |

**Execution Flow:**

*Gates (in exact source order):*
1. nil `MovementObj` or nil `MovementObj.char` → silent return (no cooldown stamped — this is a programming error, not a whiff).
2. Whiff-cooldown gate: `os.clock() < (States.GroundBounceCooldownUntil or 0)` → `debugBlock("cooldown after miss (Xs left)")` only — **no stamp** — and return.
3. Define the local [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#block|block]] closure.
4. `IsActing.GroundBouncing` already true → `block("already acting")`.
5. `States.IsGrounded` false → `block("not grounded")`.
6. [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#InWindow|InWindow]] false → `block("outside landing window")`.
7. no `CurrentWeapon` attribute → `block("no weapon equipped")`.
8. `States.LastFallSpeed < GroundBounceFallThreshold` (60) → `block("fall N < threshold 60")`.
9. `pcall(MovementObj:CancelConflictingActions("GroundBounce"))` — note: this runs BEFORE the remaining gates, so a bounce that later fails at gate 10/11 has already cancelled the conflicting action.
10. no Humanoid or no HumanoidRootPart → `block("no Humanoid/HRP")`.
11. `InfoTable.GroundBounce` missing → `block("no InfoTable entry")`.

*Activation:*
12. `FlowManager.OnMechanicJump(MovementObj, "GroundBounce")` — momentum credit.
13. `MovementObj:ServerRequest("GroundBounce")` — fires `Events.Movement` (`[[codebase/src/ReplicatedStorage/Events/Remotes#Movement|Movement]]`) via the branch in `Movement:ServerRequest`.
14. `MovementObj.IsActing.GroundBouncing = true`.
15. `StopAttempt` (kill wind-up), then load + play `GroundBounceLanded` under `pcall`, caching the track in `BounceAnims[MovementObj]`; any asset/load problem only produces a `debugNote` — the boost proceeds regardless.
16. Camera vector (see Logic below).
17. Compute, scale, and clamp the boost vector (see Logic below).
18. Resolve `HRP.RootAttachment` (create a new `Attachment` if absent).
19. Create the `LinearVelocity`: `Attachment0 = RootAttachment`, `MaxForce = math.huge`, `VectorVelocity = boost`, `RelativeTo = Enum.ActuatorRelativeTo.World`, parented to the HRP; store it as `info._LV`.
20. `task.delay(GroundBounceDuration)` → if `info._LV` is still this exact mover, call [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Stop|Stop]] (the identity check stops an old timer from killing a newer bounce's mover).
21. `Debris:AddItem(lv, GroundBounceDuration + 0.1)` — backstop cleanup 0.1s after the mover's natural end.
22. If `GroundBounceDebug`: print the fire confirmation (fall, momentum, multiplier), then `task.delay(0.25)` and warn `SERVER ACK MISSING` if the character is still alive but `char:GetAttribute("GroundBouncing") ~= true` — the single check that answers "did the server half actually run?".

**Logic & Calculations:**

*Camera direction (fresh each call):*
1. `camLook = cam.CFrame.LookVector`, flattened to `(x, 0, z)`.
2. If flattened magnitude `> 0.1`, normalize to unit.
3. Else fall back to `HRP.CFrame.LookVector` flattened; if that is also `<= 0.1` in magnitude, `camFlat = Vector3.zero` (purely vertical boost). (Note: the old header comment describes this fallback as "the HRP's horizontal velocity" — the code actually uses the HRP's **look vector**.)

*Boost formula:*

```
boost = camFlat * (GroundBounceBaseSpeed + fallSpeed * GroundBounceForwardFactor)
      + up       * (GroundBounceBaseLift   + fallSpeed * GroundBounceUpFactor)
```

With current Data values (`BaseSpeed=60`, `BaseLift=45`, `ForwardFactor=0.70`, `UpFactor=0.65`): a threshold landing (fall = 60) yields forward **102**, up **84**, magnitude **~132** — above the 160 cap? No: 132 < 160, so it passes uncapped at zero momentum.

*Momentum scaling:*

```
momentumMult = 1 + clamp(flow.Momentum / flow.MaxMomentum, 0, 1) * GroundBounceMomentumFactor
```

Zero flow → exactly 1.0; full flow → **1.55x** (factor 0.55). If `Flow` is nil or `MaxMomentum <= 0`, the multiplier stays 1.0. There is deliberately no damping or repeat penalty for chained landings.

*Cap:* if `boost.Magnitude > GroundBounceSpeedCap` (160) after momentum scaling, `boost = boost.Unit * 160`. At zero momentum the burst saturates the cap around **fall ~90** (at fall 90: forward 123, up 103.5, mag ~160.8); at full flow even the threshold bounce (132 * 1.55 ≈ 205) is clamped to 160. The cap is an absolute clamp applied last.

**Returns:** Nothing. Early returns at every gate leave the rig untouched except for the cooldown stamp from [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#block|block]].

**Dependencies:** All of [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Internal State & Constants|Internal State & Constants]] — [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]], [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|Flow]], `MovementObj:CancelConflictingActions`, `MovementObj:ServerRequest` (→ [[codebase/src/ReplicatedStorage/Events/Remotes#Movement|Movement]]), `ReplicatedStorage.Animations.Weapons.<Weapon>.Movement.GroundBounceLanded`, `Debris`.

**Side Effects:**
- Writes `IsActing.GroundBouncing = true`, `States.GroundBounceCooldownUntil` (on whiffs), `InfoTable.GroundBounce._LV`.
- Cancels conflicting rig-owning actions (gates pass or not — gate 9 runs before gates 10/11).
- Fires the `Movement` remote (server then arms `GroundBouncing` / `FallDamageImmuneUntil`).
- Creates a `LinearVelocity` (and possibly an `Attachment`) on the HRP; schedules its timed stop and Debris cleanup.
- Plays the slam animation; stops the wind-up.
- Debug prints/warnings when `GroundBounceDebug` is on (it is currently `true`).

**Edge Cases:**
- Every whiff through [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#block|block]] costs a 0.2s lockout; the lockout gate itself never extends it.
- A nil MovementObj/char returns silently and stamps nothing.
- No camera at all → `camFlat` stays zero → the burst is purely vertical.
- `task.delay`'s `info._LV == lv` identity check makes a stale timer harmless; the Debris timer is the last-resort destroy if `Stop` never runs.
- The 0.25s server-ack check only runs under `GroundBounceDebug`; a missing ack means fall damage will land at `+GroundBounceLandingWindow` even though the client boosted.

**Interactions:**
- Called by [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]]'s Landed handler (buffered path, via `task.defer`) and — when wired — by the Keybinds M1 resolver (direct path).
- Its `ServerRequest` reaches [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]], which re-validates through [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]], clears the swing queue in [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]], and arms the attributes that [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]] checks.
- Conflicting-action teardown goes through `Movement:CancelConflictingActions`, whose `tryStop("GroundBounce")` path reads `InfoTable.GroundBounce.Stop` (see maintenance note).

---

### Stop

**Purpose:** Tear down an active bounce: destroy the mover, stop the slam anim, neutralize double-cancels, clear the acting flag.

**Parameters:**

| Name | Type | Meaning |
|---|---|---|
| `MovementObj` | `ClientTypes.MovementObj` | May be nil; returns silently |

**Execution Flow:**
1. Return if `MovementObj` or `MovementObj.InfoTable` is nil.
2. Read `info = InfoTable.GroundBounce`; return if nil.
3. Take `lv = info._LV`, immediately set `info._LV = nil`, then `pcall(lv:Destroy)`.
4. Take the slam track from `BounceAnims[MovementObj]`, nil the cache entry, `pcall(track:Stop)`.
5. Set `info.Stop = function() end` — a no-op, so a second cancel matches the `tryStop` contract in `Movement:CancelConflictingActions` and is harmless.
6. Set `MovementObj.IsActing.GroundBouncing = false` — **last**, deliberately.

**Logic & Calculations:** No tunables. The ordering (mover first, anim second, flag last) is the load-bearing logic: an unguarded `:Stop()` on a never-loaded track used to throw here, before the flag cleared, stranding the bounce as permanently active — hence every step is pcall-guarded and the flag is written only after the guarded steps.

**Returns:** Nothing.

**Dependencies:** `InfoTable.GroundBounce`, module-local `BounceAnims`.

**Side Effects:** Destroys the `LinearVelocity`; stops the slam animation; writes `info._LV = nil`, `info.Stop = no-op`, `IsActing.GroundBouncing = false`.

**Edge Cases:**
- Double-stop is harmless: second call finds `info._LV` nil, no cached track, and re-assigns the no-op.
- If `InfoTable` itself is nil (object torn down), the function returns without clearing the flag — safe only because the flag dies with the object.
- Stop does NOT touch `States.GroundBounceCooldownUntil` or `States.LastFallSpeed` (owned by Start / Animate respectively).

**Interactions:**
- Scheduled by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]]'s `task.delay(GroundBounceDuration)` and by the Debris backstop path indirectly (Debris only destroys the part, never runs Stop).
- `Movement:CancelConflictingActions` force-clears `IsActing.GroundBouncing` and calls `tryStop("GroundBounce")` — which invokes `InfoTable.GroundBounce.Stop` (see maintenance note: that field is never assigned the real Stop by this module).

## Internal State & Constants

### Module-local tables (file scope)

| Name | Shape | Meaning / lifetime |
|---|---|---|
| `BounceAnims` | `{[MovementObj] = AnimationTrack}` | Cached slam track; entry removed by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Stop\|Stop]] |
| `AttemptAnims` | `{[MovementObj] = AnimationTrack}` | Cached wind-up track; never removed — entries persist for dead MovementObjs until process end (small, bounded by respawns) |

### Config keys — all in `Movement/Data.lua` under `--// Ground Bounce`

| Key | Value | Meaning |
|---|---|---|
| `GroundBounceLandingWindow` | 0.3 (s) | Post-landing window; also the server-side defer in [[codebase/src/ServerStorage/Modules/Movement/FallDamage\|FallDamage]] |
| `GroundBounceInputWindow` | 0.2 (s) | Pre-landing M1 buffer AND the `TryGroundBounce` wind-up length (safety stop at 0.25s) |
| `GroundBounceFallThreshold` | 60 | Minimum `LastFallSpeed` to bounce (raised from 40 on 2026-11-04 to out-jump jump-spam's ~50 landing speed) |
| `GroundBounceBaseSpeed` | 60 | Base forward floor of the burst (25 added 2026-11-04, raised 40 -> 60 on 2026-11-14 to flatten the launch angle ~51 deg -> ~40 deg) |
| `GroundBounceBaseLift` | 45 | Base vertical floor of the burst |
| `GroundBounceUpFactor` | 0.65 | Fall-scaled vertical factor |
| `GroundBounceForwardFactor` | 0.70 | Fall-scaled forward factor (0.50 -> 0.70 on 2026-11-14) |
| `GroundBounceSpeedCap` | 160 | Absolute burst magnitude cap, applied AFTER momentum (raised from 120 on 2026-11-05; saturation now ~fall 90 at zero flow) |
| `GroundBounceMomentumFactor` | 0.55 | Full-flow bonus: multiplier reaches 1.55x |
| `GroundBounceDuration` | 0.5 (s) | Mover lifetime AND `IsActing.GroundBouncing` lifetime (client and server timers both use it) |
| `GroundBounceMissCooldown` | 0.2 (s) | Whiff lockout, stamped client-side by `block` and server-side by `MovementValidator` |
| `GroundBounceDebug` | `true` (currently) | Gates all `[GroundBounce]` prints/warns; **must be OFF before release** |

### Per-MovementObj state written by this module

- `States.GroundBounceCooldownUntil: number?` — `os.clock()` deadline of the whiff lockout.
- `IsActing.GroundBouncing: boolean` — active mover flag (a sibling of Dodge/Dive/Wallrun flags, not a `States` entry).
- `InfoTable.GroundBounce._LV: LinearVelocity?` — the live mover; nil when idle.
- `InfoTable.GroundBounce.Stop` — set to a no-op by [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Stop|Stop]]; the init stub already starts as a no-op (see maintenance note).

### State read but owned elsewhere

- `States.JustLandedAt`, `States.LastFallSpeed` — stamped by [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]].
- `States.IsGrounded`, `States.IsInAir` — Animate/movement state machine.
- `States.LastM1PressTime` — stamped by the M1 resolver, consumed by Animate (see wiring note).
- `Flow.Momentum` / `Flow.MaxMomentum` — [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|Flow]].

## Events & Lifecycle

The module registers **no event connections, no Bindables, and no long-lived loops**. Everything is call-driven:

1. **Attempt (buffered path):** an airborne M1 press (when wired) stamps `States.LastM1PressTime` and calls [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#PlayAttempt|PlayAttempt]] → wind-up plays for up to `InputWindow + 0.05`s (safety-stop timer inside PlayAttempt).
2. **Landing:** [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]]'s Landed handler stamps `JustLandedAt` + `LastFallSpeed`, consumes the press stamp, and `task.defer`s a re-check of `InWindow` + weapon + threshold before calling [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|Start]].
3. **Conversion:** Start cancels conflicting actions, requests the server, sets the flag, plays the slam, applies the mover, and schedules:
   - `task.delay(0.5s)` → [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Stop|Stop]] (identity-guarded),
   - `Debris:AddItem(lv, 0.6s)` backstop,
   - (debug) `task.delay(0.25s)` server-ack check.
4. **Teardown:** Stop destroys the mover, stops the anim, neutralizes `info.Stop`, clears the flag. The server mirrors the same 0.5s lifetime on `GroundBouncing` and a `LandingWindow + Duration` (0.8s) `FallDamageImmuneUntil`.
5. **Abort paths:** any whiffed gate (via `block`), a conflicting action through `Movement:CancelConflictingActions`, or a fresh `Start` while already acting.

## Important Behaviour & Maintenance Notes

1. **Entry contract — all gates are re-checked inside `Start`.** Window (0.3s from `JustLandedAt`) + grounded + weapon equipped + `LastFallSpeed >= 60` + no active 0.2s whiff cooldown + not already bouncing. Callers replicate the cheap subset for good UX, but Start is the authority; a new input path only needs to call Start (its gates will reject anything invalid — but see note 3 about the cooldown cost of a rejected call).

2. **Whiff cooldown mirrors client and server, with two matching rules.** Client: every `block` in Start stamps `States.GroundBounceCooldownUntil = now + 0.2`, and the cooldown gate itself never refreshes the stamp. Server: [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] stamps `state.lastBounceMissAt` on a rejected `"GroundBounce"` with the same never-refresh rule — EXCEPT reason `pending_landing` (the landing-race deferral), which must not stamp or it would poison MovementServer's deferred re-validation. Successful bounces never stamp either side.

3. **The two input paths and their current wiring status (verified on disk 2026-12-06).** Path 1 (direct M1 in Keybinds inside the window) and the buffer stamping (`States.LastM1PressTime` + `PlayAttempt` on an airborne press) are described throughout this module's header and by Animate's comments. As of this review, `Keybinds.client.lua` contains **zero** `GroundBounce` references, nothing anywhere stamps `LastM1PressTime`, and `PlayAttempt`/`StopAttempt` have no callers — the only live call site of `Start`/`InWindow` is Animate's Landed consumer, whose buffer can never fire without its stamp. The module file itself is untracked in git and Animate's wiring is uncommitted, so the feature appears mid-refactor: **verify the M1 wiring before relying on either path.**

4. **Buffer/stamp hygiene (when the stamping side is present).** `LastM1PressTime` is cleared on: successful conversion (Keybinds), consumption (Animate), expiry (a press too early for THIS landing is dropped, never carried to a later landing), and M1 release. Animate defers the conversion with `task.defer` so state flags settle first, and re-runs the window/weapon/threshold checks inside the deferred closure.

5. **`ServerRequest("GroundBounce")` MUST keep its branch in `Movement:ServerRequest`** (`Movement/init.lua`, `action == "GroundBounce"` -> `MovementEvent:FireServer`). The function is a flat `if` chain: a missing branch is a silent no-op, the client boosts anyway, and the server half (`GroundBouncing` + `FallDamageImmuneUntil`) never runs — so fall damage lands despite the bounce. The debug `SERVER ACK MISSING` warn (250ms) exists precisely to surface this.

6. **Cosmetics never gate gameplay.** The slam anim loads BEFORE the mover is created, so historically an unguarded `LoadAnimation` on a missing asset threw and killed the entire boost. Every anim load/play/stop is pcall-guarded and a failure only produces a `debugNote`. Symmetrically, `Stop` guards everything and clears the acting flag LAST — an unguarded `:Stop()` would throw before the flag cleared, stranding the bounce as permanently active.

7. **`InfoTable.GroundBounce.Stop` is never wired to the real Stop.** Every other mechanic assigns `InfoTable.<X>.Stop = Stop` at activation (Dive, Dodge, Wallrun, Crouch, Resting...); GroundBounce only resets it to a no-op inside `Stop`. Consequently `Movement:CancelConflictingActions`'s `tryStop("GroundBounce")` invokes the init stub (a no-op): a conflicting action force-clears `IsActing.GroundBouncing` but does NOT destroy the mover or stop the slam early — teardown then happens at the normal 0.5s timer. If early teardown on cancel is intended, `Start` must assign `info.Stop = GroundBounce.Stop` (or equivalent) like its siblings.

8. **SpeedCap is applied after momentum; there is no repeat penalty by design.** Full-flow bounces saturate 160 even at threshold; zero-flow saturates around fall ~90. Do not add damping/falloff/per-cast reduction — Flow's own `MomentumDecay` is the only intended brake (explicit requirement).

9. **Camera fallback is the HRP's look vector, not velocity.** When the flattened camera LookVector is <= 0.1 in magnitude (player facing down), the code falls back to the flattened HRP `CFrame.LookVector`; if that is also degenerate the forward component is simply zero (vertical-only burst). The header comment saying "horizontal velocity" is stale.

10. **Animation asset naming:** the slam is `Movement.GroundBounceLanded` (renamed from `.GroundBounce` when `TryGroundBounce` was added). Adding a weapon requires both assets under `ReplicatedStorage.Animations.Weapons.<Weapon>.Movement`; missing assets degrade to a debug note only.

11. **Gate ordering quirk:** `CancelConflictingActions` runs before the Humanoid/HRP and InfoTable checks — a bounce that whiffs at those last two gates has already cancelled the player's conflicting action, and still pays the 0.2s cooldown.

12. **Debug flag is currently `true`.** `GroundBounceDebug` prints gate reasons, fire confirmations, the server-ack warning, plus the server-side arm/block lines and FallDamage's deferred/decision pair. Flip it off before release.

13. **No stamina cost.** Stamina charging for this action was removed 2026-11-01; there is deliberately no `ManageStamina`/`CheckStamina` branch for it.

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Start|GroundBounce.Start]] / [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#Stop|Stop]] / [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce#InWindow|InWindow]]
- [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]] — landing detector, stamps, buffered-Start consumer
- [[codebase/src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client|Keybinds.client]] — M1 resolver (direct path + wind-up, pending re-wiring)
- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] — server branch: validation, flag/attribute arming, timed clear
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] — server re-validation, whiff-cooldown mirror, `WasRecentlyLanded`/`GetLastFallSpeed`
- [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]] — deferred damage and skip decision
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — SwingQueue refill/drain gates during bounce and landing window
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement/init]] — InfoTable stub, `ServerRequest` branch, `CancelConflictingActions`, `StateChecker`
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement/Data]] — all `GroundBounce*` tuning keys
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|Flow]] — `OnMechanicJump` momentum feed
- [[codebase/src/ReplicatedStorage/Events/Remotes#Movement|Movement]] — the remote behind `ServerRequest`
