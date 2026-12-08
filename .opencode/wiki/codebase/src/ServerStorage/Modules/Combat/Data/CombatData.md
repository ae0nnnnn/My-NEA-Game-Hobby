---
title: CombatData
tags: [combat, server, module, data-store, animation-tracks, state]
sourceRefs: [src/ServerStorage/Modules/Combat/Data/CombatData.lua]
lastReviewed: 2026-11-23
---

# CombatData

**Path:** `src/ServerStorage/Modules/Combat/Data/CombatData.lua`

## Overview

CombatData is a **central per-identifier state store** for combat-related runtime data. It holds tables keyed by identifier (Player or NPC object) for animation tracks, debounces, status effects, NPC pack membership, parry success flags, recovery tracks, and AP frames. Provides a single `ClearForPlayer` function to wipe all entries for an identifier on death/reset.

**Role:** Shared combat state registry. No logic — pure data tables. Used by `CombatHelper`, `BlockModule`, `Parrying`, `HitService`, `Mode_Module`, `CombatTagService`, `Skills_Manger`, and NPC systems.

---

## Dependencies

None (pure data module — no external requires).

---

## Tables (All Keyed by Identifier: Player or NPC Object)

### Animation Tracks

| Table | Purpose | Used By |
|-------|---------|---------|
| `Welds` | Active weld constraints (weapon attachment?) | — |
| `EquipAnims` | Weapon equip animation tracks | `Mode_Module`, equip logic |
| `UnEquipAnims` | Weapon unequip animation tracks | `Mode_Module`, unequip logic |
| `IdleAnims` | Idle animation tracks per weapon | — |
| `BlockingAnims` | Held block animation tracks | `BlockModule.ActivateBlocking` / `DeactivateBlocking` |
| `TransformAnims` | Mode1/Mode2 transform animation tracks | `Mode_Module` |
| `ParryAnims` | `TryParry` animation tracks | `Parrying.ParryAttempt` / `ClearParryState` |
| `DodgeAnims` | Dodge animation tracks | — |

### Debounces

| Table | Purpose | Used By |
|-------|---------|---------|
| `EquipDebounce` | Equip/unequip spam prevention | `Mode_Module`, `EquipModule` |
| `DodgeDebounce` | Dodge input spam prevention | `Helpful` / movement input |

### Status & Groups

| Table | Purpose | Used By |
|-------|---------|---------|
| `ActiveStatusEffects` | Per-identifier active status effects (buffs/debuffs) | — |
| `ActiveGroups` | NPC pack membership: `groupName -> { Members = { [npcObj]=true, ... } }` | `CombatHelper` (friendly-fire filter), `HitService` (pack tactics `NotifyHit`) |

### Parry Success Flags (Set by BlockModule, Read by Parrying)

| Table | Purpose | Used By |
|-------|---------|---------|
| `SuccessfulParry` | `identifier -> true` when regular parry lands | `Parrying.ParryAttempt` (Ended handler) |
| `SuccessfulHyprParry` | `identifier -> true` when HyprParry lands | `Parrying.ParryAttempt` (Ended handler) |

### Recovery & AP

| Table | Purpose | Used By |
|-------|---------|---------|
| `ActiveRecoveryTracks` | `identifier -> AnimationTrack` (HyprParry recovery anim) | `CombatHelper.RevengeCounter` (stops on new revenge), `BlockModule.HyprParrying` (stores) |
| `APFrames` | `identifier -> tick() expiry` (AP parry window end) | `BlockModule` (sets), `Parrying` (reads?), StatesViewer (reads) |

---

## Functions

### ClearForPlayer(identifier)

**Purpose:** Wipe all per-identifier entries across all tables in CombatData.

**Parameters:** `identifier` (Player or NPC object)

**Execution Flow:**
1. Iterates `pairs(CombatData)`.
2. For each value that is a table (and not CombatData itself): `tbl[identifier] = nil`.

**Returns:** `nil`.

**Called By:** Death/reset cleanup, `PlayerRemoving` handlers, `CombatHelper.CleanupForPlayer`, `Parrying.CleanupForPlayer`.

**Note:** Generic cleanup — adds new tables automatically covered. Does not clean `ActiveGroups` (group-level, not per-identifier).

---

## Important Behaviour & Maintenance Notes

1. **Identifier Keying:** All tables use **Player** (for players) or **NPC object table** (for NPCs) as keys. NPC objects are cyclic — ensure no memory leaks (tables cleared on death).

2. **No Logic, Pure Data:** CombatData has zero behaviour. All logic lives in consumer modules. This makes it safe to require from anywhere (no cycles).

3. **Generic ClearForPlayer:** Iterates all tables dynamically. Adding a new table automatically includes it in cleanup. **Do not add non-table values** to CombatData or they'll be skipped.

4. **ActiveGroups Exception:** `ActiveGroups` is keyed by `groupName`, not identifier. `ClearForPlayer` does not touch it. Pack cleanup handled separately.

5. **Parry Flags Flow:**
   - `BlockModule.Parrying` → sets `SuccessfulParry[identifier] = true`.
   - `BlockModule.HyprParrying` → sets `SuccessfulHyprParry[identifier] = true`.
   - `Parrying.ParryAttempt` (Ended) → reads flags, clears them on success.
   - `Parrying.ClearParryState` → clears flags on punish-cancel.

6. **APFrames:** Set by `BlockModule` (both `Parrying` and `APParrying` write `tick() + window`). Read by StatesViewer for UI. `Parrying` doesn't read it (uses its own `ParryCD`).

7. **ActiveRecoveryTracks:** Stores HyprParry recovery animation track so `CombatHelper.RevengeCounter` can stop it if new revenge triggers before previous ends.

8. **Animation Track Storage:** Tracks stored per-identifier so they can be stopped/cleaned up on death, weapon swap, or interrupt.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]