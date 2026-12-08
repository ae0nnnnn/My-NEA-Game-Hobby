---
title: CameraShaker
tags: [client, module, camera, shake, cinematic, third-party]
sourceRefs: [src/ReplicatedStorage/Modules/CameraShaker/init.lua]
lastReviewed: 2026-11-24
---

# CameraShaker

**Path:** `src/ReplicatedStorage/Modules/CameraShaker/init.lua`

## Overview

CameraShaker is a **third-party camera shake module** (by Stephen Leitnick, ported from Unity's EZ Camera Shake). It provides a flexible camera shake system with support for one-time shakes, sustained shakes, presets, and custom shake instances. The module runs on a RenderStep callback to apply shake offsets to the camera CFrame.

**Role:** Camera shake authority. Used by `CombatHelper`, `BlockModule`, `HitService`, `VFX` packets for hit/parry/impact screen shake.

**Origin:** Port of Unity's EZ Camera Shake (Road Turtle Games). GitHub: https://github.com/Sleitnick/RbxCameraShaker

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `RunService` | Service | `game:GetService("RunService")` | RenderStep binding |
| `CameraShakeInstance` | Module | `script.CameraShakeInstance` | Shake instance class |
| `CameraShakePresets` | Module | `script.CameraShakePresets` | Built-in shake presets |

---

## CameraShaker Class

### Properties

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| `_running` | boolean | `false` | Whether shaker is active |
| `_renderName` | string | `"CameraShaker"` | RenderStep binding name |
| `_renderPriority` | number | (constructor) | RenderStep priority (e.g., `Enum.RenderPriority.Camera.Value`) |
| `_posAddShake` | Vector3 | `Vector3.zero` | Accumulated position shake |
| `_rotAddShake` | Vector3 | `Vector3.zero` | Accumulated rotation shake |
| `_camShakeInstances` | CameraShakeInstance[] | `{}` | Active shake instances |
| `_removeInstances` | number[] | `{}` | Indices to remove after update |
| `_callback` | function | (constructor) | Called with final shake CFrame each frame |

---

## Constructor

### CameraShaker.new(renderPriority, callback) → CameraShaker

**Parameters:**
- `renderPriority` (number) — RenderStep priority (e.g., `Enum.RenderPriority.Camera.Value`).
- `callback` (function) — Called each frame with final shake CFrame. Typically applies to camera: `camera.CFrame = baseCFrame * shakeCFrame`.

**Returns:** CameraShaker instance.

**Validation:** Asserts `renderPriority` is number, `callback` is function.

---

## Methods

### Start()

**Purpose:** Begin camera shake processing.

**Execution Flow:**
1. Returns if already running.
2. Sets `_running = true`.
3. Binds `RenderStep` at `_renderPriority` with name `_renderName`.
4. Each frame: calls `Update(dt)`, passes result to `_callback`.

---

### Stop()

**Purpose:** Stop camera shake processing.

**Execution Flow:**
1. Returns if not running.
2. Unbinds `RenderStep`.
3. `_running = false`.

---

### StopSustained(duration?)

**Purpose:** Fade out all sustained shakes (fadeOutDuration == 0).

**Parameters:** `duration` (number?) — Fade-out time (defaults to instance's `fadeInDuration`).

**Execution Flow:** Iterates instances, calls `StartFadeOut(duration)` on sustained ones.

---

### Update(dt) → CFrame

**Purpose:** Called every frame by RenderStep. Computes combined shake CFrame.

**Parameters:** `dt` (number) — Delta time.

**Execution Flow:**
1. Iterates `_camShakeInstances`:
   - Gets instance state via `GetState()`.
   - If `Inactive` and `DeleteOnInactive` → queues for removal.
   - If active → calls `UpdateShake(dt)`, accumulates `posAddShake` and `rotAddShake` weighted by `PositionInfluence`/`RotationInfluence`.
2. Removes queued instances (reverse iteration).
3. Returns combined CFrame: `CFrame(posAddShake) * Angles(0, rotY, 0) * Angles(rotX, 0, rotZ)`.

**Returns:** `CFrame` — Combined shake offset.

---

### Shake(shakeInstance) → shakeInstance

**Purpose:** Add a one-time shake instance.

**Parameters:** `shakeInstance` (CameraShakeInstance)

**Execution Flow:** Appends to `_camShakeInstances`, returns instance.

---

### ShakeSustain(shakeInstance) → shakeInstance

**Purpose:** Add a sustained shake (loops until faded out).

**Parameters:** `shakeInstance` (CameraShakeInstance)

**Execution Flow:** Appends to `_camShakeInstances`, calls `StartFadeIn(fadeInDuration)`.

---

### ShakeOnce(magnitude, roughness, fadeInTime, fadeOutTime, posInfluence?, rotInfluence?) → shakeInstance

**Purpose:** Create and fire a one-time shake.

**Parameters:**
- `magnitude` (number) — Shake intensity.
- `roughness` (number) — Frequency/jitter.
- `fadeInTime` (number) — Fade-in duration.
- `fadeOutTime` (number) — Fade-out duration.
- `posInfluence` (Vector3?) — Position influence (default: `0.15, 0.15, 0.15`).
- `rotInfluence` (Vector3?) — Rotation influence (default: `1, 1, 1`).

**Execution Flow:** Creates `CameraShakeInstance`, sets influences, adds to instances.

**Returns:** Created `CameraShakeInstance`.

---

### StartShake(magnitude, roughness, fadeInTime, posInfluence?, rotInfluence?) → shakeInstance

**Purpose:** Create and start a sustained shake (fade-in only, no auto fade-out).

**Parameters:**
- `magnitude` (number)
- `roughness` (number)
- `fadeInTime` (number)
- `posInfluence` (Vector3?) — Default `0.15, 0.15, 0.15`
- `rotInfluence` (Vector3?) — Default `1, 1, 1`

**Execution Flow:** Creates instance, sets influences, calls `StartFadeIn(fadeInTime)`, adds to instances.

**Returns:** Created `CameraShakeInstance`.

---

## CameraShakeInstance (Required Separately)

**Path:** `src/ReplicatedStorage/Modules/CameraShaker/CameraShakeInstance.lua`

### Key Properties

| Property | Type | Description |
|----------|------|-------------|
| `magnitude` | number | Shake intensity |
| `roughness` | number | Frequency/jitter |
| `fadeInTime` | number | Fade-in duration |
| `fadeOutTime` | number | Fade-out duration (0 = sustained) |
| `PositionInfluence` | Vector3 | Position shake multiplier |
| `RotationInfluence` | Vector3 | Rotation shake multiplier |
| `DeleteOnInactive` | boolean | Auto-remove when inactive |
| `state` | CameraShakeState | `Inactive`/`FadingIn`/`Sustained`/`FadingOut` |

### Instance Methods

| Method | Description |
|--------|-------------|
| `UpdateShake(dt)` | Returns shake Vector3 for this frame |
| `GetState()` | Returns `CameraShakeState` |
| `StartFadeIn(time?)` | Begin fade-in |
| `StartFadeOut(time?)` | Begin fade-out |
| `GetState()` | Returns `Inactive`/`FadingIn`/`Sustained`/`FadingOut` |

---

## Presets

**Path:** `src/ReplicatedStorage/Modules/CameraShaker/CameraShakePresets.lua`

Built-in shake presets (e.g., `Explosion`, `Earthquake`, `Explosion`). Used like:
```lua
camShake:Shake(CameraShaker.Presets.Explosion)
```

---

## Usage Example

```lua
local CameraShaker = require(RS.Modules.CameraShaker)

local camShake = CameraShaker.new(Enum.RenderPriority.Camera.Value, function(shakeCFrame)
    workspace.CurrentCamera.CFrame = playerCFrame * shakeCFrame
end)

camShake:Start()

-- One-time shake
camShake:ShakeOnce(3, 1, 0.2, 1.5)

-- Sustained shake
camShake:ShakeSustain(CameraShaker.Presets.Earthquake)

-- Stop sustained after 2s
task.wait(2)
camShake:StopSustained(1)

camShake:Stop()
```

---

## Important Behaviour & Maintenance Notes

1. **Third-Party Module:** Do not modify — fork or request upstream if changes needed. Original: https://github.com/Sleitnick/RbxCameraShaker

2. **RenderStep Priority:** Uses `Enum.RenderPriority.Camera.Value` — runs after camera update, before render.

3. **Profile Tags:** Uses `debug.profilebegin("CameraShakerUpdate")` for performance profiling.

3. **Callback Signature:** `callback(shakeCFrame)` — receives combined shake CFrame each frame. Apply as `camera.CFrame = baseCFrame * shakeCFrame`.

4. **Position/Rotation Influence:** Per-instance `PositionInfluence`/`RotationInfluence` (Vector3) scales shake per axis.

5. **Sustained vs One-Time:** `fadeOutDuration == 0` → sustained. `StopSustained` fades them out.

6. **Instance Cleanup:** Inactive instances with `DeleteOnInactive` auto-removed after update.

7. **Rotation Order:** Yaw (Y) → Pitch (X) → Roll (Z) in returned CFrame.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] (uses CustomShake)
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] (parry/hypr shakes)
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] (hit shakes)
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]] (CustomShake packet)