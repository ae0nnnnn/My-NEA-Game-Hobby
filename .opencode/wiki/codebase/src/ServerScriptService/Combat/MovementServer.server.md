---
title: MovementServer.server
tags: [movement, server, script, validation, stamina, flow, dodge, dive, wallrun, groundbounce]
sourceRefs: [src/ServerScriptService/Combat/MovementServer.server.lua]
lastReviewed: 2026-11-23
---

# MovementServer.server

**Path:** `src/ServerScriptService/Combat/MovementServer.server.lua`

## Overview

MovementServer.server is the **single authoritative server handler for all client-fired MovementEvent actions**. It runs AFTER `MovementValidator.Validate` approves the action, then executes the server half of each client-predicted mover: sets attributes/flags, charges stamina, feeds flow, mirrors mover flags, and clears timed stances. One flat `if action ==` chain.

**Role:** Server movement authority. Validation gate first (spoofs logged; KICK in validator decides escalation). `pending_landing` rejections schedule deferred re-validation (2 retries at 0.05s spacing).

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] — validation gate, jump/climb tracking, airborne check
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — stamina management, attributes, flow bonus
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — server mirror of client state (IsActing, States)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]] — flow/momentum transitions
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — ClearSwingQueue
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — OnDodgeCast hook
- [[codebase/src/ServerStorage/Modules/StatusEffectsModule|StatusEffectsModule]] — Burn removal
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|DodgeModule]] — CalculateDodgeSpeed
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|SpeedMods]] — GetJumpSpeed
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]] — ByteNet packets (Trail, Highlight, Ex_Sprint)
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]] — movement SFX
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]] — constants (durations, speeds, windows)
- [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]] — ResetPeak

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Debris` | Service | `game:GetService("Debris")` | BodyVelocity cleanup |
| `Players` | Service | `game:GetService("Players")` | Player tracking |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Modules, events, animations |
| `SoundService` | Service | `game:GetService("SoundService")` | Movement SFX |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `Helpful` | Module | `SS.Modules.Other.Helpful` | Stamina, attributes, flow bonus |
| `Movement` | Module | `RSModules.Movement.Objects.Movement` | MovementObj |
| `SoundsModule` | Module | `RSModules.Combat.SoundsModule` | SFX |
| `Flowmanager` | Module | `RSModules.Movement.Ultils.Flow` | Flow transitions |
| `MovementData` | Module | `RSModules.Movement.Data` | Constants |
| `StatusEffects` | Module | `SS.Modules.StatusEffectsModule` | Burn removal |
| `Validator` | Module | `SS.Modules.Movement.MovementValidator` | Validation gate |
| `DodgeModule` | Module | `RSModules.Movement.Mechnanics.Dodge` | CalculateDodgeSpeed |
| `SpeedMods` | Module | `RSModules.Movement.Ultils.Speed` | GetJumpSpeed |
| `CombatHelper` | Module | `SS.Modules.Combat.CombatHelper` | ClearSwingQueue |
| `PassiveManger` | Module | `SS.Modules.Combat.PassiveManger` | OnDodgeCast |
| `Events.Movement` | RemoteEvent | `RS.Events.Movement` | Client → Server movement input |
| `VFX` | Module | `RS.Modules.Net.VFX` | ByteNet packets (boot guarantee) |
| `WeaponAnims` | Folder | `RS.Animations.Weapons` | Sprint anim with "Emit" marker |

---

## Internal State

| Table | Key | Purpose |
|-------|-----|---------|
| `ActiveDodges` | Player | Active dodge data (token, start time/pos) |
| `ActiveDives` | Player | Active dive data (token, start time/pos) |
| `ClimbTimers` | Player | Climb attribute refresh timers |
| `ActiveSlideTrails` | Player | Slide trail active flag |
| `ActiveExSprintTracks` | Model | `{ track, markerConn, playedConn }` — ExSprint anim marker binding |

---

## Functions

### CleanupExSprintTrack(char) — Local

Cleans up ExSprint anim marker connections for a character.

---

### BindExSprintEmit(char, track) — Local

Binds to Sprint anim's "Emit" marker → fires `VFX.Ex_Sprint` while `IsEXSprinting`. Tracks in `ActiveExSprintTracks`.

---

### CheckAndBindExSprintAnim(char) — Local

Finds replicated Sprint anim track (Normal walk cycles) and binds marker. Idempotent across 0.5s stamina ticks.

---

### CleanupForPlayer(plr) — Local

Clears all per-player movement state tables.

---

### HandleMovementEvent(plr, action, retriesLeft, ...) — Local (Named for Retry)

**Main handler.** Called by `MovementEvent.OnServerEvent` with `retriesLeft = 2`.

**Execution Flow:**
1. Gets `char`, returns if nil.
2. **Validation Gate:** `Validator.Validate(plr, action, ...)` → if not ok:
   - GroundBounce debug trace for non-spoof rejections.
   - **Landing Race Recovery:** If `reason == "pending_landing"` and `retriesLeft > 0` → `task.delay(0.05, HandleMovementEvent, plr, action, retriesLeft-1, ...)` (max 2 retries).
   - If `Validator.ShouldKick(reason)` → warn anti-cheat.
   - Returns.
3. Gets `Humanoid`, `CurrentWeapon`, `HRP`, `Torso`, `MovementObj`.
4. **Action Branches** (flat `if action ==` chain).

---

## Action Branches

### SprintStart
- `char:SetAttribute("Sprinting", true)`
- `MovementObj.IsActing.IsSprinting = true`

### SprintEnd
- `Sprinting = false`, `IsEXSprinting = false`
- `CleanupExSprintTrack(char)`
- `MovementObj.IsActing.IsSprinting = false`, `IsEXSprinting = false`

### WallRunStart
- `CombatHelper.ClearSwingQueue(plr)` — buffered M1 cannot fire after mover
- `MovementObj.IsActing.WallRunning = true`
- `Validator.ResetJumps(plr)`
- `FallDamage.ResetPeak(char)` — wallrun fall protection

### WallRunEnd
- `MovementObj.IsActing.WallRunning = false`

### LedgeHold
- Anchors HRP, disables AutoRotate
- Positions at ledge Y + offset
- Plays `LedgeGrab` anim

### ReleaseLedge
- Stops `LedgeGrab` anim
- If `Vault` arg: plays Vault anim, launches via BodyVelocity (VaultBoost + VaultUp), plays LeapSound, Highlight VFX
- Else: unanchors, AutoRotate=true

### CrouchStart / CrouchEnd
- Guards: returns if already crouching / not crouching
- Plays Crouch/GetUp sounds
- `MovementObj.States.IsCrouching = true/false`
- `Flowmanager.OnCrouchStart/End(MovementObj)`

### SlideStart / SlideEnd
- Guards via MovementObj
- `MovementObj.States.ISSliding = true/false`
- `Flowmanager.OnSlideStart/End(MovementObj)`
- `VFX.Trail/TrailStop`

### Dodge
- `CombatHelper.ClearSwingQueue(plr)`
- **Config:** `DashDur = DodgeCruiseEnd + DodgeDecayTime` (ground), `Buffer_distance = 10`
- **Retained Speed Check:** Anti-cheat caps retained momentum
- **Stamina Validation:** `Helpful.ManageStamina(char, "Dodge")` → anti-cheat warn on fail
- **Authoritative Air State:** `Validator.IsAirborne(plr)` → server decides ground/air/spot
  - Air: `DashDur = DodgeCruiseEnd + (AirDodgeDuration - DodgeAccelTime - 0.07)`, AirDodge sound
  - Ground: Dodge sound
- **Astral Mode2 Spot Override:** If spot (`clientPeak == nil`) + Astral Mode2 → `DashDur = Astral.SpotDuration`
- **Astral Mode2 Travel Override:** If travel (`clientPeak ~= nil`) + Astral Mode2 → `DashDur = Astral.DodgeDuration`
- **Dodge Kind:** `spot` (nil peak) > `air` > `ground`
- **PassiveManger.OnDodgeCast(char, dodgeKind, isBoost)** — Astral Mode2 boost-dodge VFX hook (tap Q emits no packet; hold Q fires Net/Combat.InformClientSkill)
- **Base Speed:** `DodgeModule.CalculateDodgeSpeed(MovementObj, isAir)` (shared formula with client)
- **Double Jump → Air Dodge Bonus:** If air + recent DoubleJump (< AirDodgeBonusWindow) → `baseSpeed *= AirDodgeBonusMultiplier`, clears `LastTime`
- **Flow Transition:** `Flowmanager.OnDodgeStart(MovementObj)`
- **Flags:** `MovementObj.IsActing.Dodging = true`, `char:SetAttribute("Dodging", true)`
- **DodgeExpire:** `tick() + Config.DashDur` (StatesViewer)
- **Travel Budget:** `legitPeak = baseSpeed + retainedSpeed*DodgeMomentumRetention + Buffer_distance`

### DodgeCancel
- Guards: `CheckForAttributes` (anti-cheat on state stacking)
- Returns if no live dodge
- `Helpful.RefundStamina(char, "Dodge")`
- `MovementObj.IsActing.Dodging = false`, `Dodging = false`
- `Flowmanager.OnDodgeEnd(MovementObj)`
- **Manual Punish Mark:** 1.0s, version-guarded (`PostDodgeVer`, `PostDodgeMark = "Manual"`, `PostDodgeExpire`)
- VFX: Highlight + Trail

### Dive
- `CombatHelper.ClearSwingQueue(plr)`
- Guards: not dodging, `CheckForAttributes`
- **Authoritative Air State:** `Validator.IsAirborne(plr)` (or upward velocity > 5)
- Flags: `Dodging = true`, `Diving = true` (separate for StatesViewer)
- `StatusEffects.RemoveStatusEffect(char, nil, "Burn")`
- `Flowmanager.OnDive(MovementObj)`, `MovementObj.IsActing.Diving = true`
- **ActiveDives[plr] = { Token, StartTime, StartPos }** — token-guarded landing watch
- **Landing Watch (task.spawn, 15s cap):** Polls `Validator.IsAirborne` every 0.1s. On ground + not upward velocity → clears flags, `MovementObj.IsActing.Diving = false`, `Flowmanager.OnDodgeEnd`. Token-guarded so dive→DJ→new-dive chain doesn't clear newer stance.

### WallRunJump / WallBounce
- `CombatHelper.ClearSwingQueue(plr)` (WallBounce)
- `Flowmanager.OnMechanicJump(MovementObj, "WallRunJump"/"WallBounce")`
- VFX: Highlight + Trail

### DoubleJump
- **Stamina Validation:** Free pool (`FreeJumps` from `MovementObj.InfoTable.DoubleJump` or `Data.DoubleJumps`). In combat OR past pool → `Helpful.ManageStamina(char, "DoubleJump")` (anti-cheat).
- `Flowmanager.OnMechanicJump(MovementObj, "DoubleJump")`
- **Kills Dive:** `ActiveDives[plr] = nil`, clears `Dodging`/`Diving` flags
- VFX: Trail 0.35s
- **Bonus Window:** `MovementObj.InfoTable.DoubleJump.LastTime = os.clock()` (for air dodge bonus)

### GroundBounce
- `CombatHelper.ClearSwingQueue(plr)`
- **Gates:**
  - Not `Dodging`
  - Hard disables only: `CheckForAttributes(char, false, false, true, true, false, true, false, false)` — Stunned, Ragdoll, Blocking (NOT Attacking/Swing — hold-to-swing loop fires on landing frame)
- No stamina charge (removed 2026-11-01)
- **Arms GroundBounce:**
  - `MovementObj.IsActing.GroundBouncing = true`
  - `GroundBouncing = true`
  - `FallDamageImmuneUntil = os.clock() + GroundBounceLandingWindow + GroundBounceDuration`
  - Debug trace
- `Flowmanager.OnMechanicJump(MovementObj, "GroundBounce")`
- **Auto-clear:** `task.delay(GroundBounceDuration)` → clears flags

### Climb
- **Stamina Validation:** Free pool (`FreeClimbs` from `MovementObj.InfoTable.Climb` or `Data.MaxClimbsPerSet`). In combat OR past pool → `Helpful.ManageStamina(char, "Climb")` (anti-cheat).
- `IsClimbing = true` (drives `CombatServer.ServerEnemyCheck`)
- `ClimbExpire = tick() + 2` (StatesViewer, refreshed per push)
- `ClimbTimers[plr] = task.delay(2)` → clears `IsClimbing`

### ExSprintStart / ExSprintEnd
- **Start:** `Helpful.ManageStamina(char, "ExSprint")` → if out of stamina, cancels flags, cleans up track. Else sets `IsEXSprinting`/`Sprinting`, `MovementObj` flags, `CheckAndBindExSprintAnim` (idempotent).
- **End:** `CleanupExSprintTrack`, clears `IsEXSprinting` flag.

### FlowUpdate
- `Helpful.SetFlowBonus(plr, bonus)` — client→server flow sync

---

## Player Lifecycle

### OnPlayerAdded / CharacterAdded
- `Validator.Track(plr)`
- On `CharacterAdded`: `CleanupExSprintTrack`, `Validator.Untrack/Track`

### PlayerRemoving
- `Validator.Untrack(plr)`
- `CleanupForPlayer(plr)`

---

## Important Behaviour & Maintenance Notes

1. **Validation Gate First:** Every action passes through `Validator.Validate` before executing. Spoofs logged; KICK decided by validator.

2. **Landing Race Recovery:** `pending_landing` → deferred re-validation (0.05s, 2 retries max). Client bounce remote can beat server's Landed StateChanged. Once stamp lands, retry arms bounce. Genuine mid-air spoof stays rejected.

3. **Buffered M1 Clear:** `CombatHelper.ClearSwingQueue(plr)` called on ALL movement-takeover actions (WallRun, Dodge, Dive, WallBounce, GroundBounce). Prevents buffered M1 from firing after mover.

4. **Authoritative Air State:** `Validator.IsAirborne(plr)` is THE source of truth for ground/air/spot. Client can never talk server into longer air budget.

5. **Astral Mode2 Overrides:** Spot and travel dodge durations read from Astral moveset (`SpotDuration`, `DodgeDuration`) — same fields client uses. Keeps server/client windows locked.

6. **Dodge Kind Precedence:** `spot` (nil peak) > `air` > `ground`. Spot has no mover, most specific case.

7. **Dive Token-Guarded Landing Watch:** 15s cap, polls every 0.1s. Token ensures dive→DJ→new-dive chain doesn't clear newer stance.

8. **ExSprint Anim Marker Binding:** Sprint anim (Normal walk cycles) has "Emit" marker → `VFX.Ex_Sprint`. `CheckAndBindExSprintAnim` idempotent across 0.5s stamina ticks.

9. **DoubleJump Kills Dive:** Server-side cleanup prevents stale `Dodging`/`Diving` flags.

10. **GroundBounce Gates:** Attacking/Swing NO LONGER block (2026-11-02) — hold-to-swing loop fires on landing frame. Only hard disables (Stun/Ragdoll/Block) block. `ClearSwingQueue` kills queued resends.

11. **GroundBounce Fall Damage Immunity:** `FallDamageImmuneUntil = os.clock() + LandingWindow + BounceDuration`. Armed ONLY after all gates pass.

12. **Climb Attribute Refresh:** `IsClimbing` drives `CombatServer.ServerEnemyCheck`. 2s timer refreshed per accepted push.

13. **Stamina Anti-Cheat:** Every stamina action calls `Helpful.ManageStamina` → warns `[ANTI-CHEAT] Stamina Spoofing` on fail (returns truthy on failure).

14. **Cooldowns from MovementData.Data:** No literals in branches — all durations from central config.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|DodgeModule]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|SpeedMods]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]]
- [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]]