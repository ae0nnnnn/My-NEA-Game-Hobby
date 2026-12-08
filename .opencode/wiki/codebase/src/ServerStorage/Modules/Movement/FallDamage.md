---
title: FallDamage
tags: [movement, server, module, fall-damage, ground-bounce, immunity]
sourceRefs: [src/ServerStorage/Modules/Movement/FallDamage.lua]
lastReviewed: 2026-11-23
---

# FallDamage

**Path:** `src/ServerStorage/Modules/Movement/FallDamage.lua`

## Overview

FallDamage is the **server-side fall damage system** with GroundBounce integration. It tracks airborne state and peak height across the entire airborne window (jump + double jump + freefall), computes fall damage with END-based reduction, and **defers damage application** until the GroundBounce landing window closes — allowing a successful GroundBounce to absorb/interrupt the damage.

**Role:** Fall damage authority with GroundBounce awareness.

**Systems interacted with:**
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]] — constants (SafeFallDistance, FallDamagePerStud, GroundBounceLandingWindow, etc.)
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] — `GetStat` for END
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `DamageDealer`
- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer.server]] — `ResetPeak` on WallRunStart

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | MovementData, StatFormulas |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Helpful |
| `RunService` | Service | `game:GetService("RunService")` | Heartbeat for peak Y tracking |

---

## Internal State

| Name | Type | Description |
|------|------|-------------|
| `Tracked` | `table<Model, Record>` | Weak-keyed (`__mode="k"`). Per-character fall tracking. |

### Record (per character)

| Field | Type | Description |
|-------|------|-------------|
| `conns` | `RBXScriptConnection[]` | Active connections (StateChanged, Heartbeat, Died, AncestryChanged). |
| `airborne` | `boolean` | Currently in airborne state. |
| `peakY` | `number` | Maximum Y position reached during current airborne window. |

---

## Constants (from MovementData.Data)

| Constant | Default | Description |
|----------|---------|-------------|
| `SafeFallDistance` | 35 | No damage below this. |
| `FallDamagePerStud` | 3 | Raw damage per stud beyond safe distance. |
| `FallReductionEndMax` | 0.5 | Max reduction from END (50%). |
| `FallReductionCap` | 1.0 | Total reduction cap (100%). |
| `FallEndStatMax` | 99 | END stat for max reduction. |
| `GroundBounceLandingWindow` | 0.3 | Seconds to defer damage for GroundBounce. |
| `GroundBounceDuration` | 0.5 | GroundBounce active duration (covers window). |
| `GroundBounceDebug` | true | Debug prints. |

---

## Functions

### GetFallReduction(char) → number

**Purpose:** Compute fall damage reduction from END + talent bonus.

**Formula:**
```
endStat = StatFormulas.GetStat(char, "END")
endReduction = FallReductionEndMax * clamp(endStat / FallEndStatMax, 0, 1)
talentBonus = char:GetAttribute("FallReductionBonus") or 0
return min(FallReductionCap, endReduction + talentBonus)
```

**Returns:** `number` (0 to 1).

**Exported:** `module.GetFallReduction = GetFallReduction`.

---

### Untrack(char)

**Purpose:** Clean up tracking for a character.

**Execution Flow:**
1. Gets `record = Tracked[char]`.
2. Disconnects all `record.conns`.
3. `Tracked[char] = nil`.

---

### Bind(char) — Local

**Purpose:** Set up fall tracking for a character.

**Execution Flow:**
1. Validates Humanoid + HRP.
2. Creates `record = { conns={}, airborne=false, peakY=0 }`.
4. **StateChanged Connection (`onState`):**
   - **Airborne Entry:** `Jumping`/`Freefall`/`FallingDown` → `airborne=true`, `peakY = max(peakY, hrp.Position.Y)`.
   - **Landed:** If `airborne`:
     - `airborne = false`.
     - `fallDistance = max(0, peakY - hrp.Position.Y)`, `peakY = 0`.
     - If `fallDistance <= SafeFallDistance` → return.
     - **Compute Damage:**
       - `reduction = GetFallReduction(char)`
       - `rawDamage = (fallDistance - SafeFallDistance) * FallDamagePerStud`
       - `damage = ceil(rawDamage * (1 - reduction))`
       - If `damage <= 0` → return.
     - **Defer Damage:** `task.delay(GroundBounceLandingWindow, callback)`:
       - Checks `GroundBouncing` attribute + `FallDamageImmuneUntil` attribute.
       - **Skipped if:** `GroundBouncing==true` OR `immuneUntil > os.clock()`.
       - **Applied if:** neither → `Helpful.DamageDealer(char, damage)`.
       - Debug traces for both skip/apply.
6. **Heartbeat Connection:** While `airborne` → `peakY = max(peakY, hrp.Position.Y)` (tracks peak across double jumps).
7. **Died Connection:** `Untrack(char)`.
8. **AncestryChanged Connection:** If `not char.Parent` → `Untrack(char)`.
9. `Tracked[char] = record`.

---

### ResetPeak(char)

**Purpose:** Reset peak Y to current HRP Y (used on WallRunStart to prevent wallrun height from counting as fall).

**Execution Flow:**
1. Gets `record = Tracked[char]`, returns if nil.
2. Gets HRP, returns if nil.
3. `record.peakY = hrp.Position.Y`.

**Called By:** `MovementServer.server` on `WallRunStart`.

---

### TrackCharacter(char)

**Purpose:** Start tracking a character (idempotent).

**Execution Flow:** If not `Tracked[char]` → `Bind(char)`.

---

## Important Behaviour & Maintenance Notes

1. **Peak Y Tracks Entire Airborne Window:** Includes jump + double jump + freefall. A double jump that lifts you mid-fall still counts full height toward fall distance (not just from Freefall entry).

2. **Damage Deferral for GroundBounce:** Damage computed on land but **deferred** by `GroundBounceLandingWindow` (0.3s). During this window:
   - If `GroundBouncing` becomes true → damage skipped.
   - If `FallDamageImmuneUntil` (set by `MovementServer` on GroundBounce arm) > now → damage skipped.
   - Else → damage applied via `Helpful.DamageDealer`.

3. **GroundBounce Covers Window:** `GroundBounceDuration` (0.5s) > `GroundBounceLandingWindow` (0.3s) — bounce active covers entire deferral window.

4. **END Reduction Formula:** Linear clamp to `FallEndStatMax` (99) → max 50% reduction (`FallReductionEndMax`). Talent bonus (`FallReductionBonus` attribute) adds on top, capped at 100% (`FallReductionCap`).

5. **Double Jump Peak Tracking:** `peakY` tracked across entire airborne window via both StateChanged (on entry) and Heartbeat (every frame). Double jump mid-fall adds to peak.

6. **Weak Table:** `Tracked` uses `__mode="k"` — auto-cleanup on character destruction.

7. **Debug Traces (GroundBounceDebug):**
   - On land: prints deferred damage, fall distance, reduction %.
   - On decision: prints SKIPPED (with reason) or APPLIED, with `GroundBouncing` state and `immuneRemaining`.

8. **ResetPeak on WallRunStart:** Prevents wallrun height from inflating fall distance. Called by `MovementServer.server`.

9. **Cleanup:** Died/AncestryChanged → `Untrack` (disconnects all connections).

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer.server]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce|GroundBounce]] (client)