---
title: ClientTypes
tags: [movement, shared, types, contract, movement-object, element-base]
sourceRefs: [src/ReplicatedStorage/Modules/ClientTypes.lua]
lastReviewed: 2026-11-24
---

# ClientTypes

**Path:** `src/ReplicatedStorage/Modules/ClientTypes.lua`

## Overview

ClientTypes is the **shared type contract** for the MovementObj (client-side movement state machine) and ElementBase (element module interface). Pure type exports — zero runtime code. Used by client (MovementObj, mechanics) and server (via ServerTypes re-export) for type safety.

**Role:** Type contract authority. "If it types a movement object or element, it goes through ClientTypes."

---

## Types

### MovementObjData

The state fields of the MovementObj.

| Section | Fields | Description |
|---------|--------|-------------|
| Core | `identifer`, `char`, `IsReady` | Player/Model identity + ready flag |
| IsActing | `Dodging`, `Diving`, `GroundBouncing`, `WallRunning`, `Climbing`, `IsSprinting`, `IsEXSprinting` | Rig-owning movers that block other movement |
| States | `IsGrounded`, `IsInAir`, `IsOnWall`, `IsCrouching`, `ISSliding`, `IsResting`, `JustLandedAt`, `LastFallSpeed`, `WasDiving`, `LastM1PressTime`, `GroundBounceCooldownUntil` | Passive conditions + landing-window stubs |
| Internal | `_attributeSignals`, `_attributePaths` | Proxy signal mapping |
| InfoTable | Per-mechanic tables with `Stop` closures + private fields | See below |
| WalkCycleAnims | `WalkForward/Right/Left/Back` | Directional walk anim tracks |
| UI | `top/bottom/top_tilt/bottom_tilt` | MovementUI bar frames |
| Flow | `BaseSpeed`, `CurrentSpeed`, `TargetSpeed`, `Momentum`, `MaxMomentum`, `FlowBonus`, `GlobalSpeedMult`, `MobilityFactor`, `ChainCount`, `LastChainTime`, `IsTransitioning`, `WallRunElapsed`, `LerpConnection`, ... | Flow state (mirrored in FlowManager) |

#### InfoTable Structure

Each mechanic has a table with `Stop` closure + private fields:

| Mechanic | Key Fields |
|----------|------------|
| Wallrun | `Side`, `Normal`, `Stop`, `_JumpConn`, `_JumpLV` |
| DoubleJump | `FreeJumps`, `Used`, `LastTime` |
| Dodge | `Dir`, `Type`, `Speed`, `Stop`, `_CurveConn` |
| Dive | `Dir`, `Speed`, `Stop`, `_CurveConn` |
| GroundBounce | `Stop`, `_LV`, `_Track` |
| Climb | `FreeClimbs`, `Used`, `LastTime`, `Stop` |
| Sprint | `Stop`, `SprintAnim` |
| EXSprint | `Stop` |
| WallHold | `Type`, `Stop` |
| Crouch | `Stop` |
| Slide | `Stop` |
| Resting | `Stop` |

---

### MovementObjMethods

The method interface of the MovementObj.

| Method | Signature | Purpose |
|--------|-----------|---------|
| `BarTween` | `(self, infoTable) -> ()` | Start UI bar tween (wallrun/dodge/dive) |
| `BarTweenStop` | `(self, infoTable) -> ()` | Stop UI bar tween |
| `UpdateWalkTracks` | `(self) -> ()` | Rebuild walk cycle anims |
| `WalkCycle` | `(self) -> ()` | Per-frame walk anim blending |
| `ClearWalkAnims` | `(self) -> ()` | Destroy walk anim tracks |
| `ServerRequest` | `(self, action, ...) -> ()` | Fire MovementEvent to server |
| `StateChecker` | `(self, action, Ignore) -> boolean` | Pre-action gate (true = blocked) |
| `CancelConflictingActions` | `(self, requestedAction) -> ()` | Tear down previous movers |
| `IsDodgeLike` | `(self) -> boolean` | True if dodging OR diving |
| `CleanupOrphanPhysics` | `(self) -> ()` | Sweep leaked HRP movers |
| `Destroy` | `(self) -> ()` | Full cleanup on leave/respawn |
| `GetAttributeChangedSignal` | `(self, attributeName) -> Signal` | Proxy attribute change signal |

---

### MovementObj

```lua
export type MovementObj = MovementObjData & MovementObjMethods
```

---

### ElementBase

The element module interface (shared by client/server).

| Field | Type | Description |
|-------|------|-------------|
| `Name` | `string` | Element name (e.g., "Time", "Astral") |
| `Data` | `{ [string]: any }` | Element-specific data |
| `R` | `(self, char) -> ()` | R skill |
| `Z` | `(self, char) -> ()` | Z skill |
| `X` | `(self, char) -> ()` | X skill |
| `C` | `(self, char) -> ()` | C skill |
| `V` | `(self, char) -> ()` | V skill |
| `Innate` | `(self, char) -> ()?` | On spawn/equip |
| `Mode1Init` | `(self, char) -> ()?` | On Mode1 transform |
| `Mode2Init` | `(self, char) -> ()?` | On Mode2 transform |
| `RevengeCounter` | `(self, char, target) -> ()?` | Revenge logic |
| `GetState` | `(self, char) -> { [string]: any }?` | Per-char state accessor |

---

## Important Behaviour & Maintenance Notes

1. **TYPE SYNC Rule:** When a method is added to MovementObj, the corresponding `export type MovementObjMethods` MUST be updated in the same edit. This is enforced by the project's TYPE SYNC rule.

2. **Field Placement Discipline:**
   - Rig-owning mover → `IsActing`
   - Passive condition → `States`
   - Per-mechanic state + `Stop` → `InfoTable`
   - Must also add to `MovementObj.new()` constructor in `Movement/init.lua`

3. **Template Location:** Deliberately in `ReplicatedStorage` so both client and server (via `ServerTypes` re-export) share the exact same types.

4. **Zero Runtime Code:** Pure type exports — `return {}` at end.

5. **Proxy Attributes:** `_attributeSignals` + `_attributePaths` drive the attribute replication proxy in `MovementObj`.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ServerStorage/Modules/ServerTypes|ServerTypes]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Proxy|Proxy]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]