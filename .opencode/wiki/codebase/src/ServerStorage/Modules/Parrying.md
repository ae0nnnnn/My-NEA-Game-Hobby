---
title: Parrying
tags: [combat, server, module, parry, hyprparry, defense]
sourceRefs: [src/ServerStorage/Modules/Parrying.lua]
lastReviewed: 2026-11-23
---

# Parrying

**Path:** `src/ServerStorage/Modules/Parrying.lua`

## Overview

Parrying module handles the **parry attempt** state machine: player/NPC presses parry → enters `TryParry` animation → 6-frame HyprParry window → 12-frame regular Parry window → success/failure resolution via markers. Manages cooldowns, slow effects, stun, and intent. Success/failure flags are set externally by `BlockModule` (`SuccessfulParry`, `SuccessfulHyprParry` in `Combat_Data`).

**Role:** Parry attempt controller. Called by client input (via RemoteEvent → server handler) and NPC AI. Success determined by `BlockModule` when hit lands during window.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]] — `ParryAnims`, `SuccessfulParry`, `SuccessfulHyprParry` tables.
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `CheckForAttributes`, `ApplyGlobalMult`, `RemoveGlobalMult`, `ResetMobility`.
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — `ActivateBlocking` (on whiff if holding block), success flags.
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]] — intent state ("Parry" → "None").
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]] — `HighlightBlink` for HyprParry visual.
- `Events.Movement` — `ForceAction` "StopSprint" for players.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Players` | Service | `game:GetService("Players")` | Player lookup |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Animations, VFX |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `StarterPlayer` | Service | `game:GetService("StarterPlayer")` | Unused? |
| `Events.Movement` | RemoteEvent | `RS.Events.Movement` | Player sprint stop |
| `VFX` | Module | `RS.Modules.Net.VFX` | ByteNet HighlightBlink |
| `HelpfullModule` | Module | `SSModule.Other.Helpful` | Gates, slow, mobility |
| `BlockModule` | Module | `SSModule.BlockModule` | `ActivateBlocking` on whiff |
| `Combat_Data` | Module | `SSModule.Combat.Data.CombatData` | Anim tables, success flags |
| `IntentService` | Module | `SSModule.Combat.IntentService` | Intent state |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `ParryAnims` | `table<Identifier, AnimationTrack>` | From `Combat_Data.ParryAnims` — active `TryParry` track per identifier. |
| `Success` | `table<Identifier, boolean>` | From `Combat_Data.SuccessfulParry` — set by `BlockModule.Parrying` on success. |
| `HyprSucess` | `table<Identifier, boolean>` | From `Combat_Data.SuccessfulHyprParry` — set by `BlockModule.HyprParrying` on success. |
| `ParryCD.Reg` | `table<Identifier, number>` | Regular parry cooldown `tick()` timestamp. |
| `ParryCD.Hypr` | `table<Identifier, number>` | HyprParry cooldown `tick()` timestamp. |
| `regLock` | `number` | NPC 0.5s, Player 1.2s — whiff lockout after regular parry ends. |
| `hyprLock` | `number` | NPC 0.8s, Player 1.325s — whiff lockout after HyprParry window ends. |

---

## Functions

### CleanupForPlayer(identifier)

**Purpose:** Clear parry cooldowns for a player/NPC (on death/reset).

**Parameters:** `identifier` (Player or NPC table)

**Execution Flow:** `ParryCD.Hypr[identifier] = nil`, `ParryCD.Reg[identifier] = nil`.

**Returns:** `nil`.

---

### ParryAttempt(char, npc)

**Purpose:** Initiate a parry attempt. Plays `TryParry` animation, sets up Hypr/Regular windows via markers, applies slow/stun, sets intent.

**Parameters:**
- `char` (Model) — Parrier's character.
- `npc` (any) — NPC object or `nil`.

**Execution Flow:**

1. **Identifier:** `Identifer = player from char or npc`.
2. **Cooldown Gate:** If `ParryCD.Reg[Identifer]` exists and `tick() - CD < regLock` → return (whiff lockout).
   - `regLock`: NPC 0.5s, Player 1.2s.
3. **State Gate:** If `Parrying` or `HyprParry` attribute already true → return.
4. **Attribute Gate:** `HelpfullModule.CheckForAttributes(char, true, true, false, true, true, true, true)` — checks Stun, Attacking, (Swing=false), Block, Dodge, Cast, Ragdoll, Death. Swing=false allows parry during swing (for feint-parry?).
5. **Enter Parry State:**
   - `Parrying = true`, `Stunned = true` (parrier is stunned during attempt — prevents movement).
   - `ParryExpire = tick() + 12/60` (12 frames @60fps = 0.2s — StatesViewer stamp).
6. **Player vs NPC Slow:**
   - **Player:** `MovementEvent:FireClient(plr, "ForceAction", "StopSprint")`, `JumpHeight = 0`. (No WalkSpeed slow — removed).
   - **NPC:** `HelpfullModule.ApplyGlobalMult(char, "parry", 1/2.5)` (0.4x speed via GlobalSpeedMult, stacked so Astral flow bonus not clobbered), `JumpHeight = 0`.
7. **Intent:** `IntentService.SetIntent(char, npc, "Parry")`.
8. **Animation:** Loads/plays `WeaponAnimsFolder[currentWeapon].Blocking.TryParry` → stores in `ParryAnims[Identifer]`.
9. **HyprParry Window (6 frames = 0.1s):**
   - Condition: `not ParryCD.Hypr[Identifer] or tick() - ParryCD.Hypr[Identifer] > hyprLock` (hyprLock: NPC 0.8s, Player 1.325s).
   - If pass: `HyprParry = true`, `HyprExpire = tick() + 6/60`.
   - `VFX.HighlightBlink.sendToAll({ target = WeaponModel, fill = gold, duration = 0.1, blinkSpeed = 0.1 })` — weapon glows gold.
10. **Marker Connections:**
    - **`HyprParryOver` marker:** `HyprParry = false`, `ParryCD.Hypr[Identifer] = tick()` (starts hypr cooldown).
    - **`ParryOver` marker:** `Parrying = false`, `ParryCD.Reg[Identifer] = tick()` (starts regular cooldown).
11. **Ended Connection (Whiff/Success Backstop):**
    - `IntentService.SetIntent(char, npc, "None")`.
    - **If `HyprSucess[Identifer]` (HyprParry succeeded):**
      - NPC: `RemoveGlobalMult(char, "parry")`.
      - `ResetMobility(char)`.
      - Clear `Parrying`, `HyprParry`, `Stunned`.
      - `ParryCD.Reg = nil`, `ParryCD.Hypr = nil`, `HyprSucess = nil`.
      - Returns early.
    - **Else if `Success[Identifer]` (Regular Parry succeeded):**
      - NPC: `RemoveGlobalMult(char, "parry")`.
      - `ResetMobility(char)`.
      - Clear `Parrying`, `Stunned`.
      - `ParryCD.Reg = nil`, `Success = nil`.
      - Returns early.
    - **Else (Whiff — no success flag set):**
      - NPC: `RemoveGlobalMult(char, "parry")`.
      - `ResetMobility(char)`.
      - Clear `Stunned`, `HyprParry`, `Parrying`.
      - **If `HoldingBlock` attribute:** `BlockModule.ActivateBlocking(char)` — transitions to held block.

**Returns:** `nil`.

**Side Effects:**
- Sets attributes: `Parrying`, `HyprParry`, `Stunned`, `ParryExpire`, `HyprExpire`.
- Applies/removes GlobalSpeedMult ("parry" key).
- Plays `TryParry` animation.
- Fires VFX (HyprParry gold blink).
- Sets intent "Parry" → "None".
- On whiff with `HoldingBlock`: activates held block.

**Timing (60fps nominal):**
| Window | Frames | Seconds | Attribute | Cooldown |
|--------|--------|---------|-----------|----------|
| HyprParry | 6 | 0.1s | `HyprParry` | `hyprLock` (P:1.325s, NPC:0.8s) |
| Regular Parry | 12 | 0.2s | `Parrying` | `regLock` (P:1.2s, NPC:0.5s) |

---

### ClearParryState(char, npc)

**Purpose:** Explicit cleanup for punish-cancel (M1/skill accepted) or forced exit. **Does NOT rely on `Ended`** — `Ended` fires on natural finish; `Stopped` fires on manual `Stop()`. Safe to call twice.

**Parameters:**
- `char` (Model)
- `npc` (any)

**Execution Flow:**
1. `identifier = player or npc`.
2. If `ParryAnims[identifier]` exists: `pcall(Stop())`, set to `nil`.
3. Clear attributes: `Parrying=false`, `HyprParry=false`, `Stunned=false`.
4. Clear cooldowns: `ParryCD.Reg[identifier]=nil`, `ParryCD.Hypr[identifier]=nil`.
4. NPC: `HelpfullModule.RemoveGlobalMult(char, "parry")`.
5. `HelpfullModule.ResetMobility(char)`.
6. If `HoldingBlock`: `BlockModule.ActivateBlocking(char)`.

**Returns:** `nil`.

**Called By:**
- `CombatHelper.Attack` (punish-cancel at swing start).
- `CombatHelper.CancelAttack` (feint).
- `Skills_Manger.server` (skill punish-cancel, except Time Mode1 R).
- `BlockModule` (implicitly via success paths).

**Design Note:** "Preserves chain-parry behavior (both CDs reset to nil, matching Ended)."

---

## Events & Lifecycle

1. **ParryAttempt** called → `TryParry` anim plays.
2. **HyprParryOver marker** (6f) → `HyprParry=false`, Hypr CD starts.
3. **ParryOver marker** (12f) → `Parrying=false`, Reg CD starts.
4. **Hit lands during window** → `BlockModule` sets `SuccessfulParry` or `SuccessfulHyprParry`.
5. **Anim Ends** (`Ended`) → checks success flags:
   - Hypr success → full cleanup, CDs nil.
   - Reg success → cleanup, Reg CD nil.
   - Whiff → cleanup, CDs set, maybe activate block.
6. **Punish-Cancel** (M1/skill) → `ClearParryState` called immediately → stops anim, clears state, CDs nil.

---

## Important Behaviour & Maintenance Notes

1. **Two-Tier Window:** HyprParry (6f) inside Regular Parry (12f). Hypr is stricter, heavier reward (BlockModule.HyprParrying knocks attacker back). Regular is wider, standard parry.

2. **NPC vs Player Cooldowns:** NPC whiff lockouts shorter (Reg 0.5s vs 1.2s, Hypr 0.8s vs 1.325s) — "one whiff must not donate a whole multi-hit window". Players get full lockout.

3. **Stunned During Attempt:** Parrier gets `Stunned=true` for entire `TryParry` duration. Prevents movement/actions. Cleared on Ended or ClearParryState.

4. **GlobalSpeedMult Key "parry":** NPCs get 0.4x speed (1/2.5) stacked. Players get no speed mult (removed) — only sprint stop + jump lock.

5. **Success Flags External:** `SuccessfulParry` and `SuccessfulHyprParry` in `Combat_Data` are set by `BlockModule.Parrying`/`HyprParrying` when hit lands. Parrying module only reads them at `Ended`.

6. **Marker-Driven Windows:** `HyprParryOver` and `ParryOver` animation markers control attribute/cooldown timing. Animation must have these markers.

7. **Ended vs Stopped:** `Ended` = natural finish. `Stopped` = manual `Stop()`. `ClearParryState` uses `Stop()` + explicit cleanup. `Ended` stays as whiff backstop. Safe to call twice.

8. **Chain Parry Preservation:** On success, both CDs reset to `nil` (not set to `tick()`). Allows immediate re-parry. On whiff, CDs set to `tick()` → lockout.

9. **HoldingBlock Transition:** Whiff with `HoldingBlock` true → `BlockModule.ActivateBlocking`. Enables parry-into-block flow.

10. **StatesViewer Stamps:** `ParryExpire` (12f), `HyprExpire` (6f) — display only, cleared by marker-driven logic.

11. **VFX HighlightBlink:** Gold weapon blink on HyprParry activation (0.1s duration, 0.1s blink speed).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]