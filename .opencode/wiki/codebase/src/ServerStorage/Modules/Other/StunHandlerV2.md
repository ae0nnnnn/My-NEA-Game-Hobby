---
title: StunHandlerV2
tags: [combat, server, module, stun, cc, movement-lock]
sourceRefs: [src/ServerStorage/Modules/Other/StunHandlerV2.lua]
lastReviewed: 2026-11-23
---

# StunHandlerV2

**Path:** `src/ServerStorage/Modules/Other/StunHandlerV2.lua`

## Overview

StunHandlerV2 is a **lightweight, non-yielding stun module** (credit: ApprenticeOfMadara). It manages a per-humanoid stun state with `os.clock()`-based durations, a single global `Heartbeat` checker, and attribute replication for client UI. Supports **armour interaction** (HyprArmour/SuperArmour), **max-wins duration extension**, **custom walk/jump overrides**, **stun kind tagging**, and **PostDodgeMark consumption**. Used by `BlockModule`, `CombatHelper`, `HitService`, `Parrying`, `Mode_Module`, and `Skills_Manger`.

**Role:** Central CC authority. Single function export: `Stun(humanoid, duration, customWalkSpeed?, customJumpHeight?, pierceHypr?, pierceSuper?, kind?)`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `RunService` | Service | `game:GetService("RunService")` | Heartbeat for checker loop. |
| `StarterPlayer` | Service | `game:GetService("StarterPlayer")` | Default WalkSpeed/JumpPower/JumpHeight for pre-stun snapshot. |

---

## Internal State

| Name | Type | Description |
|------|------|-------------|
| `Stunned` | `table<Humanoid, StunData>` | Active stuns keyed by humanoid. |
| `isChecking` | `boolean` | Whether Heartbeat checker is running. |
| `checkConnection` | `RBXScriptConnection?` | Heartbeat connection for `stunChecker`. |
| `clock` | `function` | `os.clock` local reference. |

### StunData (per humanoid)

| Field | Type | Description |
|-------|------|-------------|
| `stunned` | `boolean` | Currently stunned. |
| `duration` | `number` | `os.clock()` expiry timestamp. |
| `speed` | `number` | Banked WalkSpeed (pre-stun). |
| `jumpPower` | `number` | Banked JumpPower. |
| `jumpHeight` | `number` | Banked JumpHeight. |
| `changedConn` | `RBXScriptConnection?` | `humanoid.Changed` → re-applies 0 speed/jump. |
| `diedConn` | `RBXScriptConnection?` | `AncestryChanged` → cleanup on death/removal. |

---

## Functions

### stunChecker() — Local

**Purpose:** Global Heartbeat loop — expires stuns, restores banked speeds, cleans up connections.

**Execution Flow:**
1. `currentTime = clock()`.
2. Iterates `Stunned`:
   - Skip if `not data.stunned`.
   - If `currentTime >= data.duration`:
     - `data.stunned = false`.
     - Disconnect `changedConn`.
     - If humanoid in workspace: restore `WalkSpeed`, `JumpPower`, `JumpHeight` from banked data. Set `char:SetAttribute("Stunned", false)`.
   - `stunnedHumanoids++`.
3. If `stunnedHumanoids == 0`: disconnect `checkConnection`, `isChecking = false`.

**Returns:** `nil`.

**Note:** Runs every frame while any stun active. Zero overhead when no stuns.

---

### Stun(humanoid, duration, customWalkSpeed?, customJumpHeight?, pierceHypr?, pierceSuper?, kind?)

**Purpose:** Apply or extend a stun on a humanoid.

**Parameters:**
| Param | Type | Default | Description |
|-------|------|---------|-------------|
| `humanoid` | Humanoid | required | Target humanoid. |
| `duration` | number | required | Stun duration in seconds. |
| `customWalkSpeed` | number? | `0` | WalkSpeed during stun (0 = rooted). |
| `customJumpHeight` | number? | `0` | JumpHeight during stun. |
| `pierceHypr` | boolean? | `false` | If true, ignores HyprArmour. **Implies pierceSuper**. |
| `pierceSuper` | boolean? | `false` | If true, ignores SuperArmour (consumes it). |
| `kind` | string? | `"Reg"` | Stun kind for display (`"Reg"`, `"Parried"`, `"AP"`, `"Hypr"`, `"Revenge"`, `"Spot"`, `"GB"`, etc.). |

**Execution Flow:**

1. **Dead Check:** If `humanoid.Health <= 0` → return.
2. **Armour Backstop (see Helpful.CheckForStatus):**
   - `respectHypr = not pierceHypr`
   - `respectSuper = (not pierceHypr) and (not pierceSuper)` — **pierceHypr implies pierceSuper (cascade)**.
   - If `respectHypr` and `HyprArmour` → **return** (stun eaten, no state change, PostDodgeMark survives).
   - If `respectSuper` and `SuperArmour` → `SuperArmour = false`, **return** (stun eaten, SuperArmour consumed).
3. **Init StunData:** `Stunned[humanoid] = {}` if missing.
4. **Bank Live Speeds (Pre-Overwrite):**
   - If `not data.stunned` (first stun or expired):
     - `data.speed = humanoid.WalkSpeed`
     - `data.jumpPower = humanoid.JumpPower`
     - `data.jumpHeight = humanoid.JumpHeight`
   - **Critical:** Banks **current live speeds** (which include Flow/GlobalSpeedMult) so they restore correctly on expiry.
5. **Reset to Defaults:** Sets `WalkSpeed`, `JumpPower`, `JumpHeight` to `StarterPlayer` defaults (16, 50, 7.2).
6. **Clear Action Attributes:** `Attacking=false`, `Swing=false`, `IsBlocking=false`.
7. **Consume PostDodgeMark:** `char:SetAttribute("PostDodgeMark", nil)` — **placed after armour guard**: an EATEN stun is not a stun, the mark survives.
8. **Apply Stun / Extend:**
   - **First Stun (`not data.stunned`):**
     - `data.stunned = true`
     - `data.duration = currentTime + duration`
     - `WalkSpeed = customWalkSpeed or 0`
     - `JumpPower = 0`
     - `JumpHeight = customJumpHeight or 0`
     - `char:SetAttribute("Stunned", true)`
     - `char:SetAttribute("StunKind", kind or "Reg")`
     - `char:SetAttribute("StunExpire", tick() + duration)` — **tick() for client replication**.
   - **Extend (`data.duration - currentTime < duration`):**
     - `data.duration = currentTime + duration` (max-wins)
     - Updates `StunExpire` attribute to match new remaining.
9. **Changed Connection (Re-apply Lock):**
   - If `not data.changedConn`: connects `humanoid.Changed` → forces `WalkSpeed=customWalkSpeed or 0`, `JumpPower=0`, `JumpHeight=customJumpHeight or 0`. Prevents other code from restoring movement mid-stun.
10. **Died Connection (Cleanup):**
    - If `not data.diedConn`: connects `AncestryChanged` → disconnects both connections, `Stunned[humanoid] = nil`.
11. **Start Checker:** If `not isChecking`: `isChecking = true`, `checkConnection = heartbeat:Connect(stunChecker)`.

**Returns:** `nil`.

**Side Effects:**
- Sets `Stunned` attribute on character.
- Sets `StunKind`, `StunExpire` attributes.
- Banks/restores movement speeds.
- Clears action attributes (`Attacking`, `Swing`, `IsBlocking`).
- Consumes `PostDodgeMark`.
- May start global Heartbeat checker.

---

## Armour Interaction Matrix

| Stun Call | pierceHypr | pierceSuper | HyprArmour | SuperArmour | Result |
|-----------|------------|-------------|------------|-------------|--------|
| Normal | false | false | Yes | — | **Eaten** (return, no stun) |
| Normal | false | false | No | Yes | **Eaten**, SuperArmour consumed |
| Normal | false | false | No | No | **Applied** |
| Punish (Parry/GB) | true | false/true | Yes | — | **Applied** (pierces) |
| Punish | true | false | No | Yes | **Applied**, SuperArmour consumed |

**Key Rule:** `pierceHypr = true` → `respectHypr = false` AND `respectSuper = false` (cascade). Punish stuns (parry punish, guard break, spot dodge punish, hypr parry stun) pass `pierceHypr = true` — "earned punishes pierce armour by design".

---

## Stun Kinds (kind parameter)

| Kind | Source | Duration | Pierce |
|------|--------|----------|--------|
| `"Reg"` | M1 hit, Blink, etc. | WeaponStats.StunTime | No |
| `"Parried"` | BlockModule.Parrying | 0.35s | Yes (pierceHypr) |
| `"AP"` | BlockModule.APParrying | 0.35s | Yes |
| `"Hypr"` | BlockModule.HyprParrying | 0.8s | Yes |
| `"Revenge"` | CombatHelper.RevengeCounter | 0.35s | Yes |
| `"Spot"` | BlockModule.Dodging (Spot) | 0.35s | Yes |
| `"GB"` | BlockModule.GuardBreak | 1.35s | Yes |

**Display:** `StunKind` attribute (client UI). `StunExpire` = `tick() + remaining` (replicates).

---

## Important Behaviour & Maintenance Notes

1. **Non-Yielding:** Function returns immediately. Expiry handled by global Heartbeat checker. No `task.wait`/`task.delay` per stun.

2. **Single Global Checker:** One `Heartbeat` connection while any stun active. Zero overhead when `Stunned` empty.

3. **Speed Banking Restores Flow/GlobalSpeedMult:** Banks `humanoid.WalkSpeed` **before** overwriting with defaults. Since `Helpful.ApplyGlobalMult` modifies `WalkSpeed` directly, the banked value includes all active multipliers. On expiry, restores exact pre-stun speed (including Flow bonus). **Critical for Flow system.**

4. **Max-Wins Duration Extension:** If already stunned, only extends if `newDuration > remainingTime`. `data.duration = currentTime + duration` (not additive). `StunExpire` attribute updated to match.

5. **Armour Eats Stun = No Side Effects:** If HyprArmour/SuperArmour eats the stun, function returns early — **no attribute changes, no PostDodgeMark consumption, no speed banking overwrite**. The mark survives for the next real stun/hit.

6. **PostDodgeMark Consumption:** Cleared on **applied** stun (after armour guard). "Banked dodge-punish dies on stun (pass §3)." Spot dodge mark (1s window for talent procs) consumed when attacker gets stunned.

7. **Action Attribute Clear:** `Attacking`, `Swing`, `IsBlocking` set false on stun application. Ensures stunned character can't attack/block.

8. **Changed Connection Lock:** `humanoid.Changed` fires if any property changes. Callback forces `WalkSpeed/JumpPower/JumpHeight` back to stun values. Prevents other systems (sprint, flow) from restoring movement mid-stun.

9. **AncestryChanged Cleanup:** On death/removal (`AncestryChanged`), disconnects both connections, removes from `Stunned` table. Prevents memory leaks.

10. **tick() for Client Stamps:** `StunExpire = tick() + duration` — wall-clock replicates to clients for countdown UI. Internal `data.duration` uses `os.clock()` (high-res, monotonic).

11. **StarterPlayer Defaults:** Pre-stun snapshot uses `StarterPlayer.CharacterWalkSpeed` etc. as fallback if somehow called on non-character humanoid.

12. **Kind Tagging:** `StunKind` attribute for client UI/debug. Defaults to `"Reg"`.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] (CheckForStatus armour check)