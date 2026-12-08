---
title: FlowManager
tags: [movement, client, module, flow, momentum, speed, chain-bonus, sprint]
sourceRefs: [src/ReplicatedStorage/Modules/Movement/Ultils/Flow.lua]
lastReviewed: 2026-11-23
---

# FlowManager

**Path:** `src/ReplicatedStorage/Modules/Movement/Ultils/Flow.lua`

## Overview

FlowManager is the **client-side speed/momentum/chain bonus engine**. It runs a Heartbeat lerp loop that smoothly interpolates `CurrentSpeed` toward `TargetSpeed`, applies `FlowBonus` (chain bonus), momentum multiplier, and `GlobalSpeedMult` (server-authoritative passive buffs), and clamps to a momentum-scaled ceiling. It owns **transition custody**: mechanics that start (WallRun, Slide, Dodge, Dive, Crouch, Sprint) call `OnXStart` to claim the flow's target; mechanics that end call `OnXEnd` to hand it back. Provides `GetFlowSpeeds` — the live speed that actions read so momentum actually reaches them.

**Role:** Client movement physics brain. Single instance per player (stored in `ActiveFlows[MovementObj]` weak table). Created by `MovementObj.StartFlow`, cleaned up by `MovementObj.Destroy` / `PlayerRemoving`.

**Systems interacted with:**
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — creates flow, calls OnXStart/OnXEnd, reads `GetFlowSpeeds`/`GetFlowBonus`
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|Speed]] — live speed getters (AGL-scaled, combat-mobility-aware)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]] — constants (CrouchSpeed, etc.)
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]] — `FightingMomentum` attribute (efficiency penalty)
- `Events.Movement` — client→server `FlowUpdate` (throttled)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge]] — calls `OnDodgeStart/End`
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dive|Dive]] — calls `OnDive`
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Slide|Slide]] — calls `OnSlideStart/End`
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/WallRun|WallRun]] — calls `OnWallRunStart/End`
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Crouch|Crouch]] — calls `OnCrouchStart/End`
- Combat client handler — calls `OnCombatSuccess` on HitLanded/DodgeLanded/ParryLanded

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `RunService` | Service | `game:GetService("RunService")` | Heartbeat loop, `IsClient()` check |
| `Players` | Service | `game:GetService("Players")` | PlayerRemoving cleanup |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Modules, events |
| `ClientTypes` | Module | `RSModules.ClientTypes` | `MovementObj` type |
| `MovementData` | Module | `RSModules.Movement.Data` | Constants |
| `SpeedModule` | Module | `RSModules.Movement.Ultils.Speed` | Live speed getters |
| `Events.Movement` | RemoteEvent | `RS.Events.Movement` | `FlowUpdate` to server |

---

## Config (Tuning Constants)

| Constant | Default | Description |
|----------|---------|-------------|
| `SprintToWallRunBonus` | 1.15 | Speed multiplier when entering WallRun from sprint. |
| `WallRunToSprintCarry` | 0.95 | Velocity retention when WallRun → Sprint. |
| `SlideToJumpCarry` | 1.0 | Velocity retention when Slide → Jump. |
| `DashMomentumRetention` | 0.85 | Velocity retention when Sprint stops. |
| `LandingMomentumRetention` | 0.9 | Velocity retention on landing. |
| `SpeedLerpAlpha` | 0.18 | Base lerp alpha (unused? — grounded/airborne used instead). |
| `GroundedLerpAlpha` | 0.22 | Lerp alpha when grounded. |
| `AirborneLerpAlpha` | 0.12 | Lerp alpha when airborne. |
| `IntentMemoryDuration` | 0.35 | Sprint intent memory for auto-restore. |
| `LandingGracePeriod` | 0.2 | Grace period before sprint restore on landing. |
| `SprintRestoreDelay` | 0.05 | Delay before checking sprint restore. |
| `FlowBonusDecay` | 0.92 | Per-second decay factor for FlowBonus (glides home). |
| `MaxFlowBonus` | 1.3 | Hard cap on chain bonus multiplier. |
| `TransitionCushion` | 0.12 | (Unused?) |
| `MomentumDecayRate` | 4.5 | Momentum decay per second (idle). |
| `MaxMomentumBonus` | 0.45 | Max momentum multiplier contribution. |
| `BaseMomentum` | 100 | Base momentum pool (AGL scales MaxMomentum). |
| `BasePayback` | 1.10 | Speed ceiling lift for ALL AGL (1.10 → base cap 1.43x). |
| `MomentumCompensation` | 0.9 | Extra headroom scaling with AGL-scaled pool (0.9 → ~2.0x at AGL 99). |
| `CombatMomentum` | `{Dodge=9, Hit=5, Parry=10}` | Momentum gain on combat success (client-side mint). |
| `FightingMomentumEfficiency` | 0.5 | Momentum multiplier penalty while in PVP combat. |
| `MomentumRetainOnCrouch` | 0.25 | Momentum fraction retained on crouch start. |
| `CrouchMomentumDrainMultiplier` | 2.5 | Momentum decay multiplier while crouching. |
| `WallRunMomentumBase` | 4 | Base momentum gain/sec on wall run. |
| `WallRunMomentumRamp` | 0.6 | Momentum gain ramp per elapsed second on wall run. |
| `WallRunMomentumEntry` | 0 | Entry momentum bonus on wall run start. |
| `ChainExpiry` | 1.5 | Chain window (seconds) — ChainCount expires if no new mechanic. |
| `FlowDebug` | false | Debug print throttle (100ms). |

---

## Internal State

| Name | Type | Description |
|------|------|-------------|
| `ActiveFlows` | `table<MovementObj, FlowData>` | Weak-keyed table (`__mode="k"`). One flow per MovementObj. |
| `FlowData` | table | See below. |

### FlowData (Per MovementObj)

| Field | Type | Description |
|-------|------|-------------|
| `BaseSpeed` | number | Base walk speed (AGL-scaled, from SpeedModule). |
| `CurrentSpeed` | number | Live interpolated speed (lerped toward TargetSpeed). |
| `TargetSpeed` | number | Target speed for current state (owned by active mechanic). |
| `FlowBonus` | number | Chain bonus multiplier (1.0 base, up to MaxFlowBonus). |
| `Momentum` | number | Current momentum pool (0 to MaxMomentum). |
| `MaxMomentum` | number | Max momentum (AGL-scaled, from SpeedModule.GetMaxMomentum). |
| `MobilityFactor` | number | Combat mobility debuff factor (from SpeedModule.GetMobilityFactor). |
| `GlobalSpeedMult` | number | Server-authoritative passive multiplier (synced via attribute). |
| `ChainCount` | number | Current chain count (0-7). |
| `LastChainTime` | number | `os.clock()` of last chain increment. |
| `LastMechanic` | string | Name of last mechanic ("Sprint", "WallRun", "Slide", "Dodge", "Dive", "Crouch"). |
| `StoredVelocity` | Vector3 | Snapshotted velocity for momentum carry. |
| `EntryVelocity` | Vector3 | Velocity at transition entry. |
| `LastFlowSent` | number | Last FlowBonus sent to server (throttled). |
| `LastFlowSentTime` | number | `os.clock()` of last send. |
| `IsTransitioning` | boolean | True while a mechanic owns the flow target. |
| `WallRunElapsed` | number | Seconds since wall run start (for momentum ramp). |
| `LerpConnection` | RBXScriptConnection? | Heartbeat connection. |
| `WasSprinting` | boolean | Sprint intent memory. |
| `SprintIntentTime` | number | `os.clock()` when sprint started. |

---

## Functions

### VerifyFlowStructure(MovementObj) → FlowData (Local)

**Purpose:** Lazy-initialize flow data for a MovementObj.

**Execution Flow:**
1. If `ActiveFlows[MovementObj]` exists → return it.
2. Builds `flow` table with defaults:
   - `FlowBonus = 1.0`, `Momentum = 0`, `MaxMomentum = SpeedModule.GetMaxMomentum(char)`.
   - `MobilityFactor = SpeedModule.GetMobilityFactor(char)`.
   - `CurrentSpeed = TargetSpeed = BaseSpeed = baseSpeed`.
   - `ChainCount = 0`, `LastChainTime = 0`, `SprintIntentTime = 0`.
   - `WasSprinting = false`, `IsTransitioning = false`, `LastMechanic = "None"`.
   - `StoredVelocity = EntryVelocity = Vector3.zero`.
   - `LastFlowSent = 1.0`, `LastFlowSentTime = 0`.
   - `GlobalSpeedMult = 1`, `WallRunElapsed = 0`.
3. `ActiveFlows[MovementObj] = flow`.
4. Returns `flow`.

---

### Cleanup(MovementObj)

**Purpose:** Destroy flow, disconnect Heartbeat.

**Execution Flow:**
1. If `flow.LerpConnection` → disconnect, nil.
2. `ActiveFlows[MovementObj] = nil`, `MovementObj.Flow = nil`.

---

### StartSpeedLerp(MovementObj)

**Purpose:** Start the Heartbeat lerp loop.

**Execution Flow:**
1. `VerifyFlowStructure(MovementObj)`.
2. Disconnects existing `LerpConnection`.
3. `RunService.Heartbeat:Connect(function(dt))`:
   - **Grounded Check:** `isGrounded = hum.FloorMaterial ~= Enum.Material.Air`.
   - **Lerp Alpha:** `isGrounded ? GroundedLerpAlpha : AirborneLerpAlpha`.
   - **FlowBonus Decay:** `FlowBonus = max(1.0, FlowBonus * (FlowBonusDecay ^ dt))`.
   - **Chain Expiry:** If `ChainCount > 0` and `os.clock() - LastChainTime > ChainExpiry` → `ResetChain` (count only, bonus glides via decay).
   - **Client→Server Flow Sync:** If `RunService:IsClient()`:
     - Rounds `FlowBonus` to 0.01.
     - Throttles: sends if `abs(rounded - LastFlowSent) >= 0.01` OR `now - LastFlowSentTime >= 0.25`.
     - `MovementEvent:FireServer("FlowUpdate", roundedBonus)`.
   - **Momentum Profile:**
     - `IsCrouching` → decay × `CrouchMomentumDrainMultiplier`.
     - `ISSliding` → slide loop owns momentum (sprint must NOT refill).
     - `WallRunning` → `WallRunElapsed += dt`, `Momentum += (WallRunMomentumBase + WallRunElapsed * WallRunMomentumRamp) * dt` (capped).
     - `IsEXSprinting` → `Momentum += 10 * dt`.
     - `IsSprinting` → `Momentum += 7 * dt`.
     - Idle (no acting) → `Momentum -= MomentumDecayRate * dt`.
   - **Live MaxMomentum:** Re-derives `SpeedModule.GetMaxMomentum(char)` every frame (AGL, StatMult, IsLow, InCombat all feed it). Clamps `Momentum` to new max.
   - **Live Mobility Debuff:** If not sliding/dodging/wallrunning:
     - Re-derives `SpeedModule.GetMobilityFactor(char)`.
     - If changed → updates `TargetSpeed`/`BaseSpeed` to live getter (sprint/exsprint/walk).
   - **Lerp:** `CurrentSpeed += (TargetSpeed - CurrentSpeed) * lerpAlpha`.
   - **GetFlowSpeeds:** Computes `finalSpeed, clampedSpeed`.
   - **Debug Monitor:** If `FlowDebug` and any mechanic active → prints every 100ms.
   - **Speed Assignment:**
     - `IsCrouching` → `hum.WalkSpeed = CrouchSpeed`.
     - `IsDodgeLike` → `hum.WalkSpeed = BaseSpeed`.
     - Not transitioning → `hum.WalkSpeed = clampedSpeed`.

---

### MarkSprinting(MovementObj, isSprinting)

Sets `WasSprinting`, `SprintIntentTime = os.clock()`.

---

### ShouldRestoreSprint(MovementObj) → boolean

Returns `WasSprinting and (os.clock() - SprintIntentTime) < IntentMemoryDuration`.

---

### ClearIntent(MovementObj)

Clears `WasSprinting`, `SprintIntentTime`.

---

### StoreVelocity(MovementObj, velocityMultiplier?)

`StoredVelocity = HRP.AssemblyLinearVelocity * multiplier`, `EntryVelocity = HRP.AssemblyLinearVelocity`.

---

### GetStoredVelocity(MovementObj) → Vector3

Returns `StoredVelocity` or zero.

---

### ApplyStoredMomentum(MovementObj, additive?)

If `additive` → `HRP.AssemblyLinearVelocity += StoredVelocity`, else `= StoredVelocity`.

---

### OnSprintStart(MovementObj, sprintSpeed, isEXSprint)

1. `MarkSprinting(true)`.
2. `TargetSpeed = BaseSpeed = sprintSpeed`.
3. `LastMechanic = "ExSprint" or "Sprint"`.
4. If `HRP.AssemblyLinearVelocity.Magnitude > sprintSpeed` → `CurrentSpeed = min(vel, sprintSpeed * 1.3)`.

---

### OnSprintStop(MovementObj, walkSpeed)

1. `StoreVelocity(DashMomentumRetention)`, `EntryVelocity = vel`.
2. `TargetSpeed = BaseSpeed = walkSpeed`.

---

### OnWallRunStart(MovementObj, wallrunSpeed, wasSprinting) → finalSpeed

1. If `wasSprinting` → `MarkSprinting(true)`.
2. `LastMechanic = "WallRun"`, `IsTransitioning = true`.
3. **Chain Bonus:** If `os.clock() - LastChainTime < 1.0` → `ChainCount = min(7, ChainCount+1)`, `FlowBonus = min(MaxFlowBonus, 1.0 + ChainCount*0.05)`. Else reset to 1.
4. `LastChainTime = os.clock()`, `WallRunElapsed = 0`.
5. If `WallRunMomentumEntry > 0` → momentum bonus.
6. `speedMult = wasSprinting ? SprintToWallRunBonus : 1.0`.
7. **Structural:** Run owns speed → `SetTargetSpeed(finalSpeed)`, `BaseSpeed = CurrentSpeed = finalSpeed`.
8. Returns `finalSpeed`.

---

### OnWallRunEnd(MovementObj, onSprintRestore)

1. `IsTransitioning = false`, `WallRunElapsed = 0`.
2. `StoreVelocity(WallRunToSprintCarry)`.
3. Hands target back to live state (walk/sprint/exsprint via getters).
4. `task.delay(SprintRestoreDelay)` → if `ShouldRestoreSprint` and moving → `onSprintRestore()`.

---

### OnSlideStart(MovementObj)

1. If sprinting/exsprinting → `MarkSprinting(true)`.
2. `LastMechanic = "Slide"`, `IsTransitioning = true`.
3. `Momentum += SlideEntryMomentumGain` (capped).
4. `StoreVelocity(1.0)`.

---

### OnSlideEnd(MovementObj, onSprintRestore)

1. `IsTransitioning = false`.
2. Hands target back to live state (walk/sprint/exsprint).
3. `task.delay(SprintRestoreDelay)` → if `ShouldRestoreSprint` and moving → `onSprintRestore()`.

---

### OnCrouchStart(MovementObj, retain?)

1. `keep = retain or MomentumRetainOnCrouch (0.25)`.
2. `LastMechanic = "Crouch"`, `IsTransitioning = true`.
3. `Momentum *= keep`, `FlowBonus = 1.0`, `ChainCount = 0`.
4. `TargetSpeed = BaseSpeed = CurrentSpeed = CrouchSpeed` (from SpeedModule).

---

### OnCrouchEnd(MovementObj, walkSpeed?)

1. `IsTransitioning = false`.
2. Target = provided `walkSpeed` or live `WalkSpeed` getter.
3. `TargetSpeed = BaseSpeed = CurrentSpeed = target`, `hum.WalkSpeed = target`.

---

### OnDodgeStart(MovementObj)

1. If sprinting/exsprinting → `MarkSprinting(true)`.
2. `LastMechanic = "Dodge"`, `IsTransitioning = true`.
3. `StoreVelocity()` (1.0).

---

### OnDive(MovementObj)

**Mirrors OnDodgeStart** but tagged "Dive" (chain accounting honest, DoubleJump air-bonus window not consumed by diving).

---

### OnDodgeEnd(MovementObj, OnSprintRestore)

1. `IsTransitioning = false`.
2. `task.delay(SprintRestoreDelay)` → if `ShouldRestoreSprint` and moving → `OnSprintRestore()`.

---

### OnLanding(MovementObj, OnSprintRestore, fallVelocity)

1. If `HRP.AssemblyLinearVelocity.Magnitude > BaseSpeed`:
   - `StoredVelocity = vel * LandingMomentumRetention`.
   - `CurrentSpeed = min(vel * LandingMomentumRetention, BaseSpeed * 1.5)`.
2. `task.delay(LandingGracePeriod)` → if `ShouldRestoreSprint` and moving → `OnSprintRestore()`.

---

### OnMechanicJump(MovementObj, mechanicName)

**Chain Increment:** If `os.clock() - LastChainTime < 1.5` → `ChainCount = min(7, ChainCount+1)`, `FlowBonus = min(MaxFlowBonus, 1.0 + ChainCount*0.08)`. `LastChainTime = os.clock()`.

---

### OnDoubleJump(MovementObj)

Calls `OnMechanicJump("DoubleJump")`, `Momentum += 10`.

---

### OnCombatSuccess(MovementObj, kind)

**Client-side momentum mint (§5):** Called from client MovementEvent handler on targeted server remotes ("HitLanded"/"DodgeLanded"/"ParryLanded") — never from VFX broadcasts. `gain = CombatMomentum[kind]` → `Momentum = min(MaxMomentum, Momentum + gain)`.

---

### GetFlowBonus(MovementObj) → number

Returns `FlowBonus` or 1.0.

---

### GetFlowSpeeds(MovementObj) → (finalSpeed, clampedSpeed)

**The live speed that actions read so momentum actually reaches them.**

**Formula:**
```
fighting = char:GetAttribute("FightingMomentum") == true
efficiency = fighting ? FightingMomentumEfficiency (0.5) : 1.0
momentumCeiling = MaxMomentum / BaseMomentum (pool scale = AGLMult)
clampMult = MaxFlowBonus * (BasePayback + MomentumCompensation * (momentumCeiling - 1))
momentumMultiplier = 1.0 + (Momentum / BaseMomentum) * MaxMomentumBonus * efficiency
finalSpeed = CurrentSpeed * FlowBonus * momentumMultiplier * GlobalSpeedMult
clampedSpeed = clamp(finalSpeed, 0, TargetSpeed * clampMult * GlobalSpeedMult)
```

**Returns:** `(finalSpeed, clampedSpeed)`.

---

### GetChainCount(MovementObj) → number

Returns `ChainCount` or 0.

---

### ResetChain(MovementObj)

**Resets chain SLOT (count) only.** Bonus deliberately NOT snapped — `FlowBonusDecay` glides it home. Hard snap would drop earned speed mid-idle.

---

### SetTargetSpeed(MovementObj, speed)

Sets `flow.TargetSpeed = speed`.

---

### SetLocked(MovementObj, locked)

Sets `flow.IsTransitioning = locked`.

---

### PlayerRemoving Cleanup

Auto-cleans flow for departing player.

---

## Important Behaviour & Maintenance Notes

1. **Transition Custody (Structural):** Mechanics that start call `OnXStart` to claim `TargetSpeed`/`BaseSpeed`/`CurrentSpeed`. Mechanics that end call `OnXEnd` to hand back to live getters. **Actions read `GetFlowSpeeds` live** — momentum reaches them instead of stale entry snapshots.

2. **Chain Bonus Glides, Count Snaps:** `ChainCount` expires after `ChainExpiry` (1.5s) → `ResetChain` zeros count. `FlowBonus` decays via `FlowBonusDecay` (0.92^dt) — never hard-snapped (would drop earned speed mid-idle).

3. **Live MaxMomentum Re-derivation:** Every frame re-calls `SpeedModule.GetMaxMomentum(char)` — AGL, StatMult, IsLow, InCombat all feed it. Clamps `Momentum` to new max. Fires Flow proxy "Momentum" signal → repaints StaminaBars.

4. **Live Mobility Debuff Detection:** Every frame re-derives `GetMobilityFactor` (if not sliding/dodging/wallrunning). If changed → updates `TargetSpeed`/`BaseSpeed` to live getter. Idempotent — getters are only speed source.

5. **Combat Momentum Mint (Client-Side, §5):** `OnCombatSuccess` called from client MovementEvent handler on **targeted server remotes** ("HitLanded", "DodgeLanded", "ParryLanded") — never from VFX broadcasts (can't attribute who earned it). Gains: Dodge=9, Hit=5, Parry=10.

6. **FightingMomentum Efficiency Penalty:** While `FightingMomentum` attribute true (PVP combat), momentum multiplier ×0.5. FlowBonus chain/trick bonuses untouched.

7. **Speed Ceiling Compensation:** `clampMult = MaxFlowBonus * (BasePayback + MomentumCompensation * (poolScale - 1))`. `BasePayback=1.10` lifts ceiling for ALL AGL. `MomentumCompensation=0.9` scales extra headroom with AGL-scaled pool (pays back AGL-curve nerf through earned momentum).

8. **Crouch Momentum Drain:** `MomentumRetainOnCrouch=0.25` (keeps 25%), `CrouchMomentumDrainMultiplier=2.5` (decays 2.5x faster).

9. **WallRun Momentum Ramp:** `WallRunMomentumBase=4` + `WallRunElapsed * WallRunMomentumRamp(0.6)` per second.

10. **Sprint Intent Memory:** `IntentMemoryDuration=0.35s` — auto-restores sprint if moving within window after transition ends.

11. **Client→Server Flow Sync:** Throttled 0.25s or 0.01 FlowBonus change. Sends `FlowUpdate` to server for `ResetMobility` restore.

12. **Weak Table:** `ActiveFlows` uses `__mode="k"` — flow auto-GC when MovementObj destroyed.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|Speed]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Proxy|Proxy]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement Data]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dive|Dive]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Slide|Slide]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/WallRun|WallRun]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Crouch|Crouch]]