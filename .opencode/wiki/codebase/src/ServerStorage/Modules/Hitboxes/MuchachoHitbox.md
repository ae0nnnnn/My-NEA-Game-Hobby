---
title: MuchachoHitbox
tags: [combat, server, module, hitbox, vendor, spatial-query]
sourceRefs: [src/ServerStorage/Modules/Hitboxes/MuchachoHitbox/init.lua]
lastReviewed: 2026-11-23
---

# MuchachoHitbox

**Path:** `src/ServerStorage/Modules/Hitboxes/MuchachoHitbox/init.lua`

## Overview

MuchachoHitbox is a **third-party hitbox module** (by SushiMaster) used for all combat hitbox detection. It provides spatial queries (box/ball), multiple detection modes, velocity prediction, visualizer, and GoodSignal-based events. Used by `CombatHelper` for all M1/Revenge/Blink hitboxes.

**Role:** Hitbox vendor. Wrapper around `workspace:GetPartBoundsInBox/Radius` with debounce, filtering, and events.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `RunService` | Service | `game:GetService("RunService")` | Heartbeat loop |
| `HttpService` | Service | `game:GetService("HttpService")` | Key generation (GUID) |
| `GoodSignal` | Module | `script.GoodSignal` | Custom signal implementation |
| `DictDiff` | Module | `script.DictDiff` | TouchEnded diffing |
| `Types` | Module | `script.Types` | Luau type definitions |

---

## Hitbox Object (Created by `CreateHitbox`)

### Properties

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| `DetectionMode` | string | `"Default"` | `"Default"`, `"HitOnce"`, `"HitParts"`, `"ConstantDetection"` |
| `AutoDestroy` | boolean | `true` | If true, `Stop()` destroys hitbox. If false, must call `Destroy()`. |
| `Visualizer` | boolean | `true` | Shows hitbox as adornment (BoxHandleAdornment/SphereHandleAdornment). |
| `VisualizerColor` | Color3 | `Color3.fromRGB(255,0,0)` | Visualizer color. |
| `VisualizerTransparency` | number | `0.8` | Visualizer transparency. |
| `VelocityPrediction` | boolean | `false` | Predicts CFrame velocity if CFrame is an Instance. |
| `VelocityPredictionTime` | number | `0.1` | Seconds ahead to predict. |
| `OverlapParams` | OverlapParams | `new()` | Spatial query filter. |
| `Size` | Vector3/number | `Vector3.new(0,0,0)` | Vector3 for Block, number (radius) for Ball. |
| `Shape` | Enum.PartType | `Enum.PartType.Block` | `Block` or `Ball`. |
| `CFrame` | CFrame/Instance | `CFrame.new()` | Hitbox position; if Instance, follows it. |
| `Offset` | CFrame | `CFrame.new()` | Additional offset from CFrame. |
| `Key` | string | `HttpService:GenerateGUID(false)` | Unique ID for `FindHitbox`. |
| `HitList` | table | `{}` | Debounce table (humanoid → true) for Default mode. |
| `TouchingParts` | table | `{}` | Currently touching parts (for TouchEnded). |
| `Touched` | GoodSignal | `GoodSignal.new()` | Fires `(hit, humanoid)` or `(hit, nil)` for HitParts. |
| `TouchEnded` | GoodSignal | `GoodSignal.new()` | Fires `(part)` when part stops touching. |

---

## Functions

### CreateHitbox() → HitboxObject

**Purpose:** Creates and returns a new hitbox object with default properties.

**Returns:** HitboxObject (metatable `muchacho_hitbox`).

---

### FindHitbox(key) → HitboxObject? (Deprecated)

**Purpose:** Find existing hitbox by key.

**Note:** Marked deprecated in source. Uses `hitboxes[key]` registry.

---

### HitboxObject:Start()

**Purpose:** Starts the hitbox — begins Heartbeat loop for spatial queries.

**Execution Flow:**
1. Checks `hitboxes[self.Key]` — errors if already started.
2. Registers `hitboxes[self.Key] = self`.
3. Spawns Heartbeat loop:
   - `self:_visualize()` — updates visualizer adornment.
   - `self:_cast()` — performs spatial query, fires events.

**Returns:** `nil`.

---

### HitboxObject:Stop()

**Purpose:** Stops the hitbox, clears hit list, disconnects heartbeat.

**Execution Flow:**
1. Finds hitbox via `FindHitbox` — errors if not found.
2. `self:_clear()` — clears HitList, disconnects `_Connection`, removes from `hitboxes`, destroys visualizer `_Box`.
3. If `AutoDestroy` (default true) → calls `Destroy()` logic (disconnects signals).

**Returns:** `nil`.

---

### HitboxObject:Destroy()

**Purpose:** Fully destroys hitbox (use when `AutoDestroy = false`).

**Execution Flow:** Same as `Stop()` but without `AutoDestroy` check — always clears and disconnects signals.

---

## Private Methods

### _CastSpatialQuery() → {BasePart}?

**Purpose:** Performs spatial query based on Shape.

**Execution Flow:**
1. Gets CFrame (with velocity prediction if enabled).
2. Applies `Offset`.
3. **Block:** `workspace:GetPartBoundsInBox(hitboxCFrame, Size, OverlapParams)`.
4. **Ball:** `workspace:GetPartBoundsInRadius(hitboxCFrame.Position, Size, OverlapParams)`.
4. Returns parts or `nil`.

---

### _cast()

**Purpose:** Main hit detection loop — called every Heartbeat.

**Execution Flow:**
1. `_CastSpatialQuery()` → parts.
2. **Phase 1 — Filter & Collect:**
   - For each part: finds ancestor Model + Humanoid.
   - **Mode Logic:**
     - `Default`: passes if humanoid AND not in `HitList`.
     - `ConstantDetection`/`HitOnce`: passes if humanoid.
     - `HitParts`: passes always (no humanoid required).
   - Collects `hitsData = { {hit, humanoid}, ... }` and `currentTouchingParts`.
2. **Phase 2 — TouchEnded:** `self:_FindTouchEnded(currentTouchingParts)`.
3. **Phase 3 — Fire Events:**
   - `Default`: adds to `HitList`, fires `Touched(hit, humanoid)`.
   - `ConstantDetection`: fires `Touched(hit, humanoid)` (no debounce).
   - `HitOnce`: fires `Touched(hit, humanoid)`, `TouchEnded(hit)`, then `Destroy()`.
   - `HitParts`: fires `Touched(hit, nil)` (no humanoid).

---

### _visualize()

**Purpose:** Updates visualizer adornment (BoxHandleAdornment/SphereHandleAdornment).

**Execution Flow:**
1. Returns if `Visualizer = false`.
2. Gets predicted CFrame (with velocity prediction).
3. Creates/updates adornment (`BoxHandleAdornment` for Block, `SphereHandleAdornment` for Ball) parented to `workspace.Terrain`.
4. Sets `Size`/`CFrame`/`Color3`/`Transparency`.

---

### _PredictVelocity() → CFrame?

**Purpose:** Predicts CFrame position based on velocity if CFrame is an Instance.

**Formula:**
```
Velocity = part.AssemblyLinearVelocity
PredictedPosition = part.Position + Velocity * PredictionTime
PredictedCFrame = CFrame.new(PredictedPosition) * (part.CFrame - part.Position)
```

**Returns:** Predicted CFrame or `nil`.

---

### _clear()

**Purpose:** Cleans up hitbox state.

**Execution Flow:**
1. `HitList = {}`.
2. Disconnects `_Connection` (Heartbeat).
3. Removes from `hitboxes` registry.
4. Destroys visualizer `_Box`.

---

### _InsertTouchingParts(part)

**Purpose:** Adds part to `TouchingParts` set (for TouchEnded tracking).

---

### _FindTouchEnded(currentTouchingParts)

**Purpose:** Detects parts that stopped touching, fires `TouchEnded`.

**Execution Flow:**
1. `DictDiff.difference(self.TouchingParts, currentTouchingParts)` → parts that left.
2. For each diff: fires `TouchEnded(diff)`, removes from `TouchingParts`.

---

## Detection Modes

| Mode | Description | Debounce | Use Case |
|------|-------------|----------|----------|
| `Default` | Humanoid only, debounced via `HitList` | Yes (per humanoid) | Standard combat (M1, Revenge) |
| `HitOnce` | Humanoid only, stops on first hit | No (stops after hit) | Blink, single-hit skills |
| `HitParts` | All parts, no humanoid required | No | Environmental/VFX |
| `ConstantDetection` | Humanoid only, no debounce | No | Continuous AoE |

---

## Velocity Prediction

- **Enabled by:** `VelocityPrediction = true`
- **Time:** `VelocityPredictionTime` (default 0.1s)
- **Requirement:** `CFrame` must be a `BasePart` Instance (not a CFrame value).
- **Formula:** `PredictedPosition = Position + Velocity * PredictionTime`

---

## Visualizer

- **Shape:** `Block` → `BoxHandleAdornment`, `Ball` → `SphereHandleAdornment`.
- **Parent:** `workspace.Terrain`.
- **Properties:** `Color3`, `Transparency`, `Size`/`Radius`, `CFrame`.
- **Auto-cleanup:** Destroyed in `_clear()`.

---

## GoodSignal Events

| Event | Arguments | Description |
|-------|-----------|-------------|
| `Touched` | `(hit: BasePart, humanoid: Humanoid?)` | Fired on hit. `humanoid=nil` for HitParts. |
| `TouchEnded` | `(part: BasePart)` | Fired when part leaves hitbox. |

---

## Important Behaviour & Maintenance Notes

1. **AutoDestroy Default:** `AutoDestroy = true` — `Stop()` destroys hitbox. Set `false` for reusable hitboxes (call `Destroy()` manually).

2. **Key Registry:** `hitboxes` table tracks active hitboxes by `Key`. `Start()` errors if key already in use.

3. **Heartbeat Loop:** Single `rs.Heartbeat` connection per hitbox. Spawned via `task.spawn` in `Start()`.

4. **Default Mode Debounce:** `HitList[humanoid] = humanoid` prevents repeat hits on same humanoid per activation.

5. **HitOnce Auto-Destroy:** Calls `Destroy()` immediately after first hit.

6. **TouchEnded via DictDiff:** Compares `TouchingParts` before/after each frame to detect exits.

7. **Velocity Prediction:** Only works when `CFrame` is a `BasePart` Instance. Predicts position linearly.

8. **Visualizer on Terrain:** Adornments parented to `workspace.Terrain` for global visibility.

9. **Types Module:** `script.Types` defines `Hitbox` type for Luau type checking.

10. **Vendor Module:** Do not modify — use properties/events for customization. If changes needed, fork or request upstream.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] (creates hitboxes for M1/Revenge/Blink)
- [[codebase/src/ServerStorage/Modules/Hitboxes/MuchachoHitbox/GoodSignal|GoodSignal]]
- [[codebase/src/ServerStorage/Modules/Hitboxes/MuchachoHitbox/DictDiff|DictDiff]]
- [[codebase/src/ServerStorage/Modules/Hitboxes/MuchachoHitbox/Types|Types]]