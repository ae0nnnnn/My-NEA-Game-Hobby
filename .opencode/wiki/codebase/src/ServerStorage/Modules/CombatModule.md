---
title: CombatModule
tags: [combat, server, module, combo, animation]
sourceRefs: [src/ServerStorage/Modules/CombatModule/init.lua]
lastReviewed: 2026-11-23
---

# CombatModule

**Path:** `src/ServerStorage/Modules/CombatModule/init.lua`

## Overview

CombatModule is a lightweight utility module for core combat mechanics: combo counting, animation stopping, and swing animation resolution. It maintains per-character swing timestamps to manage the 4-hit M1 combo chain with a 2-second window.

**Role:** Shared combat utilities. Used by `CombatHelper`, `HitService`, `BlockModule`, `Skills_Manger`, and `Mode_Module`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Animations folder |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `lastSwing` | `table<Model, number>` | `tick()` timestamp of last swing per character. Keyed by character model. |
| `MaxCombo` | `number` | Maximum combo count (4). |
| `WeaponsAnimationsFolder` | `Instance` | `RS.Animations.Weapons` — per-weapon animation trees. |

---

## Functions

### stopAnims(hum)

**Purpose:** Stop all non-idle animation tracks on a humanoid.

**Parameters:**
- `hum` (Humanoid)

**Execution Flow:**
1. Iterates `hum.Animator:GetPlayingAnimationTracks()`.
2. For each track: if `Name ~= "Idle"` and `Name ~= "Animation"` → `v:Stop()`.

**Returns:** `nil`.

**Side Effects:** Stops all combat/movement anims, preserves Idle and generic "Animation" tracks.

**Used By:** `CombatHelper.Attack`, `CombatHelper.CancelAttack`, `HitService.Normal_Hitbox` (on victim), `BlockModule` (Parry, AP, GuardBreak, Dodging), `Skills_Manger`, `Mode_Module`.

**Note:** Broad stop — callers must ensure they don't stop anims they need to keep (e.g., `CombatHelper` calls this at swing start, then immediately plays new swing anim).

---

### ChangeCombo(char)

**Purpose:** Advance or reset the M1 combo counter based on time since last swing.

**Parameters:**
- `char` (Model) — Character with `Combo` attribute.

**Execution Flow:**
1. Reads `char:GetAttribute("Combo")` (current combo, 1-4).
2. Checks `lastSwing[char]`:
   - If exists and `tick() - lastSwing[char] <= 2` (2-second combo window):
     - If `combo >= MaxCombo (4)` → sets `Combo = 1` (loop).
     - Else → sets `Combo = combo + 1`.
   - Else (first swing or window expired) → sets `Combo = 1`.
3. Updates `lastSwing[char] = tick()`.

**Returns:** `nil`.

**Side Effects:** Updates `char:GetAttribute("Combo")` and `lastSwing[char]`.

**Combo Logic:**
- 2-second window to chain.
- 4-hit max, then loops to 1.
- Window reset on any gap >2s.

**Used By:** `CombatHelper.Attack` (at swing start).

---

### getSwingAnims(char, weaponName)

**Purpose:** Resolve the correct swing animation for current combo + weapon.

**Parameters:**
- `char` (Model) — Character (reads `Combo` attribute).
- `weaponName` (string) — Weapon key (e.g., "Katana", "TwinSpears").

**Execution Flow:**
1. `combo = char:GetAttribute("Combo")`.
2. Returns `WeaponsAnimationsFolder[weaponName].Combat["Swing" .. combo]`.

**Returns:** `Animation` — The swing animation for current combo.

**Assumptions:** Weapon animation folder has `Combat.Swing1` through `Swing4`.

**Used By:** `CombatHelper.Attack` (to load/play swing anim).

---

## Events & Lifecycle

- **Combo Window:** 2 seconds between swings. Tracked via `lastSwing` table (character-keyed, `tick()`).
- **Animation Stop:** Called at swing start, feint, parry, guardbreak, dodge punish, skill cast — any "interrupt" moment.

---

## Important Behaviour & Maintenance Notes

1. **Character-Keyed Table:** `lastSwing` uses character Model as key. If character is destroyed/replaced, old entry persists until overwritten (minor leak). Consider `Weak` table or cleanup on character removal.

2. **Idle/Animation Preservation:** `stopAnims` explicitly preserves tracks named "Idle" and "Animation". "Animation" is a generic fallback name — verify no combat anims use this name.

3. **MaxCombo = 4:** Hardcoded. Matches `CombatHelper.MaxCombo`. Keep in sync if changed.

4. **No Combo Attribute Initialization:** Assumes `Combo` attribute exists (default 1). `CombatHelper` doesn't initialize it — ensure character setup does.

5. **Swing Animation Naming Convention:** Expects `WeaponAnimationsFolder[weapon].Combat.Swing1` through `Swing4`. Weapon setup must follow this.

6. **Tick vs os.clock:** Uses `tick()` (wall-clock) for combo window. `os.clock()` used elsewhere for high-res timing. Not an issue here (2s window is coarse).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]