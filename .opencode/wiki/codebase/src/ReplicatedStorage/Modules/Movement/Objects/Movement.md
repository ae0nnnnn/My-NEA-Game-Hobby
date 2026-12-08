---
title: MovementObj
tags: [movement, client, module, class, state-machine, physics, flow]
sourceRefs: [src/ReplicatedStorage/Modules/Movement/Objects/Movement/init.lua]
lastReviewed: 2026-12-06
---

# MovementObj

**Path:** `src/ReplicatedStorage/Modules/Movement/Objects/Movement/init.lua`

## Overview

MovementObj is the **per-player movement state machine and physics coordinator** (client-side, built by `Animate.client.lua` for each LocalPlayer; server mirror via `MovementServer`). It owns:
- **Flag tables** (`IsActing`, `States`) wrapped in `Proxy` for attribute replication.
- **InfoTable** — per-mechanic data + `Stop` closures for teardown.
- **Flow** — speed lerp, momentum, chain bonus, global multipliers (wrapped in Proxy).
- **Walk-cycle animations** — directional blends based on velocity.
- **UI bars** — stamina/MF/tilt indicators.
- **ServerRequest** — fires `MovementEvent` for server-authoritative actions.
- **StateChecker** — pre-action gate (returns `true` = BLOCKED).
- **CancelConflictingActions** — tears down previous movers before new action.
- **CleanupOrphanPhysics** — failsafe sweep for leaked HRP movers.

**Role:** Client movement authority. Single instance per player (stored in `objTable[identifier]`). Server reads via `MovementServer.GetMovementObj`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Modules, events, animations |
| `FlowManager` | Module | `RS.Modules.Movement.Ultils.Flow` | Speed lerp, momentum, chain bonus |
| `Proxy` | Module | `RS.Modules.Movement.Ultils.Proxy` | Attribute replication wrapper |
| `Signal` | Module | `RS.Modules.Packages.Signal` | Custom signals for attribute changes |
| `MovementData` | Module | `RS.Modules.Movement.Data` | All tuning constants |
| `SpeedMods` | Module | `RS.Modules.Movement.Ultils.Speed` | Speed calculations |
| `Events.Movement` | RemoteEvent | `RS.Events.Movement` | Client ↔ Server movement actions |
| `ClientTypes` | Module | `RS.Modules.ClientTypes` | Type definitions |
| `Utils` | Module | `script.Utils` | UI bar helpers |

---

## Internal State (Per Instance)

### Core Identity
| Field | Type | Description |
|-------|------|-------------|
| `identifer` | `Player` | The player this object belongs to. |
| `char` | `Model` | Character model (waits for `CharacterAdded` if needed). |
| `IsReady` | `boolean` | Set true after construction complete. |
| `objTable` | `table<Player, MovementObj>` | Module-level registry (singleton per player). |

### Flag Tables (Proxy-Wrapped → Attribute Replication)

#### IsActing (Rig-Owning Mechanics)
| Flag | Default | Description |
|------|---------|-------------|
| `Dodging` | false | Dodge mover active. |
| `Diving` | false | Dive stance active (committed, killed by Landed/DoubleJump). |
| `GroundBouncing` | false | Ground bounce mover active. |
| `WallRunning` | false | Wall run active. |
| `Climbing` | false | Climb/ledge hold active. |
| `IsSprinting` | false | Normal sprint. |
| `IsEXSprinting` | false | Extended sprint. |

#### States (Passive/Derived)
| Flag | Default | Description |
|------|---------|-------------|
| `IsGrounded` | false | On floor. |
| `IsInAir` | false | Airborne. |
| `IsOnWall` | false | Touching climbable wall. |
| `IsCrouching` | false | Crouched. |
| `ISSliding` | false | Sliding. |
| `IsResting` | false | Resting (idle). |

### InfoTable (Per-Mechanic Data + Stop Closures)
Each entry has `Stop = function() end` (no-op default, replaced by mechanic on start). **Critical:** `Stop` must be a function — string breaks `CancelConflictingActions`'s `type(entry.Stop)=="function"` check.

| Key | Fields | Description |
|-----|--------|-------------|
| `Wallrun` | `Side`, `Normal`, `Stop`, `_JumpConn`, `_JumpLV` | Wall run state. |
| `DoubleJump` | `Used`, `LastTime`, `FreeJumps` (talent pool) | Double jump tracking. |
| `Dodge` | `Dir`, `Type`, `Speed`, `Stop`, `_CurveConn` | Dodge mover state. |
| `Dive` | `Dir`, `Speed`, `Stop`, `_CurveConn` | Dive stance state. |
| `GroundBounce` | `Stop`, `_LV`, `_Track` | Ground bounce mover. |
| `Climb` | `FreeClimbs`, `Used`, `LastTime`, `Stop` | Climb state. |
| `Sprint` | `Stop`, `SprintAnim` | Sprint animation. |
| `EXSprint` | `Stop` | ExSprint. |
| `WallHold` | `Type`, `Stop` | Ledge hold. |
| `Crouch` | `Stop` | Crouch. |
| `Slide` | `Stop` | Slide. |
| `Resting` | `Stop` | Resting. |

### WalkCycleAnims
| Field | Type | Description |
|-------|------|-------------|
| `WalkForward/Right/Left/Back` | `AnimationTrack` | Directional walk anims (weapon-aware, IsLow/InCombat variants). |

### UI
| Field | Type | Description |
|-------|------|-------------|
| `top/bottom/top_tilt/bottom_tilt` | `GuiObject` | Stamina/MF/tilt bars. |

### Flow (Proxy-Wrapped)
See `FlowManager` for fields: `BaseSpeed`, `CurrentSpeed`, `TargetSpeed`, `Momentum`, `MaxMomentum`, `FlowBonus`, `GlobalSpeedMult`, `ChainCount`, etc. Synced with character attribute `GlobalSpeedMult`.

---

## Functions

### BaseWalkSpeed(MovementObj) — Local

Returns `SpeedMods.GetMovementSpeed(char, "WalkSpeed", "Walk")` or `MovementData.Data.WalkSpeed` fallback.

---

### Ui_init(MovementObj) — Local

Initializes UI bar references from `PlayerGui.MovementUI`. Sets hidden positions/rotations.

---

### StartFlow(MovementObj) — Local

1. Builds `rawFlow` table with base speed, momentum, chain, global mult, etc.
2. Wraps in `proxy.WrapTable(MovementObj, rawFlow, "Flow")` → `MovementObj.Flow`.
3. Calls `FlowManager.StartSpeedLerp(MovementObj)`.
4. Connects `char:GetAttributeChangedSignal("GlobalSpeedMult")` → syncs `Flow.GlobalSpeedMult`.

---

### Movement.new(identifer) → MovementObj

**Constructor:** Creates or replaces per-player instance.

**Execution Flow:**
1. If existing `objTable[identifer]`: calls `ClearWalkAnims()`, `Destroy()`.
2. Builds base table with `identifer`, `char`, `IsReady=false`, `IsActing`, `States`, `InfoTable`, `WalkCycleAnims`, `UI`, `Flow={}`.
3. `setmetatable(self, Movement)`.
4. Stores in `objTable[identifer]`.
5. Initializes `_attributeSignals`, `_attributePaths`.
6. Wraps `IsActing`, `States`, `InfoTable` with `proxy.WrapTable`.
7. Calls `StartFlow(self)`.
8. If player: `Ui_init(self)`.
9. `IsReady = true`, returns self.

**Returns:** `MovementObj`.

---

### GetAttributeChangedSignal(attributeName) → Signal

**Per-instance attribute change signal cache.** Returns a shared `Signal` for `attributeName`, creating it on first request and storing it in `self._attributeSignals`.

**Edge Case:** if `_attributeSignals` is nil (object bypassed `Movement.new`), it warns, lazily re-initializes `_attributeSignals`/`_attributePaths`, and continues. Signals are destroyed in `Destroy()`.

---

### GetMovementObj(Identifer) → MovementObj?

**Static:** Returns `objTable[Identifer]` or `nil` + warn.

---

### BarTween(infoTable) / BarTweenStop(infoTable)

**UI Helpers:** Starts/stops wallrun/dodge/dive camera/bar effects via `Utils`.

---

### UpdateWalkTracks()

**Rebuilds walk-cycle animations** based on:
- `Equipped` + `CurrentWeapon` + weapon anim folder existence.
- `IsLow` + `InCombat` → selects `IsLow` vs `Normal` walk cycles.
- Falls back to base `AnimationsFolder` if unarmed.
- Loads `WalkForward/Right/Left/Back`, plays at 0.1s fade.

---

### WalkCycle()

**Per-frame walk animation blending** (called from `Animate.client.lua`):
1. Gets `HRP`, `Humanoid`, `WalkCycleAnims`.
2. `DirectionOfMovement = HRP.CFrame:VectorToObjectSpace(HRP.AssemblyLinearVelocity)`.
3. Computes `Forward`, `Backwards`, `Right`, `Left`, `SpeedUnit` weights from velocity components / `WalkSpeed`.
4. Adjusts weights/speeds on 4 tracks based on movement direction.
5. Handles backward movement sign flip.

---

### ClearWalkAnims()

Stops/destroys all 4 walk tracks, nils table entries.

---

### ServerRequest(action, ...)

**Fires `MovementEvent:FireServer(action, ...)`** for server-authoritative actions.

**Supported Actions:**
- `CrouchStart/End`, `SlideStart/End`
- `SprintStart/End`, `ExSprintStart/End`
- `Dodge`, `Dive`, `DodgeCancel`
- `WallRunStart/End`, `WallRunJump`
- `DoubleJump`
- `GroundBounce` (critical: was missing, added 2026-11-05)
- `Climb`

**Note:** Every mechanic that starts a mover MUST have a branch here, or server won't mirror `IsActing`/`FallDamageImmuneUntil`.

---

### IsDodgeLike() → boolean

Returns `IsActing.Dodging or IsActing.Diving`. Used by gates that block on any dodge-like state.

---

### StateChecker(action, Ignore) → boolean

**Pre-action gate. Returns `true` = BLOCKED, `false` = allowed.**

| Action | Block Conditions |
|--------|------------------|
| `Dodge` | Climbing, WallRunning, Resting, (DodgeLike if not Ignore) |
| `Dive` | Climbing, WallRunning, Resting, not IsInAir, (DodgeLike if not Ignore) |
| `SprintStart/ExSprintStart` | Climbing, WallRunning, IsCrouching |
| `WallRunStart` | Ragdoll/Stunned, DodgeLike, WallRunning, Climbing, IsOnWall, IsCrouching, not IsInAir |
| `WallRunJump` | Ragdoll/Stunned, not WallRunning |
| `DoubleJump` | not IsInAir, WallRunning, Climbing |
| `GroundBounce` | GroundBouncing, Climbing/WallRunning, DodgeLike, not IsGrounded |
| `Climb` | WallRunning, Climbing |
| `CrouchStart` | Climbing, DodgeLike, WallRunning, IsCrouching |
| `Resting` | IsResting |

**Returns:** `false` if allowed.

**Note:** `Ignore` bypasses `IsDodgeLike` check (used for dodge cancel → dodge chain).

---

### CleanupOrphanPhysics()

**Failsafe sweep** for leaked HRP movers from raced transitions.

**Execution Flow:**
1. Gets `HRP`.
2. **Named orphans:** `DodgeAtt`, `DashForce`, `DashRotation`, `WallRunAttachment`, `RootAttachment` (only if hosting LinearVelocity).
3. **Generic sweep:** Destroys all `LinearVelocity`, `BodyVelocity`, `VectorForce`, `AlignOrientation` on HRP.
4. **Anchored reset:** If `HRP.Anchored` and not `IsOnWall` → unanchors, `AutoRotate=true`.

**Called By:** `CancelConflictingActions` (after typed stops), `Destroy`.

---

### CancelConflictingActions(requestedAction)

**Tears down previous movers** before starting `requestedAction`. Unlike `StateChecker` (blocks), this **destroys** the previous mover so new one never stacks.

**Execution Flow:**
1. `tryStop(key)` helper: calls `InfoTable[key].Stop()` if function, resets to no-op.
2. **Flag-driven map** (covers every action that creates a mover):
   - `Dodging` (unless `DodgeCancel`) → `tryStop("Dodge")`, flag=false.
   - `Diving` → `tryStop("Dive")`, flag=false (committed stance).
   - `GroundBouncing` → `tryStop("GroundBounce")`, flag=false.
   - `WallRunning` (unless `WallRunStart/Jump`) → `tryStop("Wallrun")`, flag=false.
   - `Climbing` (unless `Climb`) → `tryStop("Climb")`, flag=false.
   - `ISSliding` → `tryStop("Slide")`, flag=false.
   - `IsCrouching` (unless `CrouchStart/End`) → `tryStop("Crouch")`, flag=false.
   - `IsResting` → `tryStop("Resting")`, flag=false.
   - `IsOnWall` + (`Dodge`/`DoubleJump`/`Climb`) → releases `HRP.Anchored`, `AutoRotate=true`.
3. If `didCancel` → `CleanupOrphanPhysics()`.
4. Else if `WallRunStart/Jump` → return (re-trigger ignored).
5. Else light sweep if HRP has movers.

**Special Cases:**
- `DodgeCancel` doesn't cancel `Dodging` (allows chain).
- `WallRunStart/Jump` don't cancel `WallRunning` (re-trigger ignored).
- `Climb` doesn't cancel `Climbing` (re-trigger allowed).
- `CrouchStart/End` don't cancel `IsCrouching`.

---

### Destroy()

**Full cleanup on player leave/respawn:**
1. `FlowManager.Cleanup(self)`.
2. `ClearWalkAnims()`.
3. Destroys all `_attributeSignals`.
4. Calls `Stop()` on all `InfoTable` entries, resets to no-op.
5. `objTable[identifer] = nil`.
6. Nils all references.

---

## Important Behaviour & Maintenance Notes

1. **Proxy Attribute Replication:** `IsActing`, `States`, `InfoTable` wrapped via `Proxy` → writes replicate as character attributes. Server reads `char:GetAttribute("IsActing.Dodging")` etc.

2. **Stop Closures Must Be Functions:** `CancelConflictingActions` checks `type(entry.Stop)=="function"`. String breaks teardown → ghost mover. **Wallrun comment:** "A real no-op, not '': the cancel path checks type(entry.Stop)=="function"."

3. **Add Rig-Owning Mechanic Checklist:**
   - Add `IsActing` flag + `InfoTable` stub with real no-op `Stop`.
   - Add `ClientTypes` contract.
   - Add `StateChecker` branch.
   - Add `CancelConflictingActions` entry.
   - Add `ServerRequest` branch.
   - Forget teardown → ghost mover.

4. **GroundBounce ServerRequest:** Added 2026-11-05 — was missing, server never mirrored `IsActing.GroundBouncing` or armed `FallDamageImmuneUntil`.

5. **Dive = Committed Stance:** Landed/DoubleJump kill it. Anything needing rig (dodge, slide, wallrun) cancels it.

6. **WallRun Re-Trigger:** `WallRunStart/Jump` while already wallrunning → ignored (not swept). Opt A design.

7. **Flow.GlobalSpeedMult Sync:** Character attribute `GlobalSpeedMult` changes → `Flow.GlobalSpeedMult` updated via `GetAttributeChangedSignal`. Server-authoritative for passives.

8. **Walk Cycles Weapon-Aware:** Equipped + weapon + not crouching → weapon walk cycles. `IsLow` + `InCombat` → `IsLow` variant. Falls back to base anims.

9. **objTable Singleton:** One `MovementObj` per player. `new()` destroys previous.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement Data]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|Speed]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Proxy|Proxy]]
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]]
- [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client.lua]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] (GroundBounce gates)