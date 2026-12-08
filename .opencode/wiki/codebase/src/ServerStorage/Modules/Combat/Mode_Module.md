---
title: Mode_Module
tags: [combat, server, module, transformation, mode1, mode2, revert, element]
sourceRefs: [src/ServerStorage/Modules/Combat/Mode_Module/init.lua]
lastReviewed: 2026-11-23
---

# Mode_Module

**Path:** `src/ServerStorage/Modules/Combat/Mode_Module/init.lua`

## Overview

Mode_Module is the **authoritative transformation system** for Mode1/Mode2/Revert. It handles the full transformation pipeline: animation, weapon swap, stat multiplier (×2.5 for Mode2), Iframes, mobility, element init callbacks, and Mode2 MF drain with auto-revert. Supports both PLR (players) and NPC objects.

**Role:** Transformation authority. Called by `WeaponsServer` (TransformEvent) and NPC phase progression (`Phase2At`).

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] / [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — transformation target
- [[codebase/src/ServerStorage/Modules/Dictionaries/ElementInfo|ElementInfo]] — Mode1/Mode2 weapons, callouts
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — gates, weapon swap, mobility, global mults
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] — StatMult (×2.5), MF buildup, level formulas
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]] — anim tracks, equip debounce
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — ClearSwingQueue
- [[codebase/src/ReplicatedStorage/Modules/text|text]] — (frozen) dialogue feed

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Models, animations, welds |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `ServerTypes` | Module | `SS.Modules.ServerTypes` | PLR/NPC types |
| `ElementInfo` | Module | `SSModules.Dictionaries.ElementInfo` | Mode1/Mode2 weapons |
| `HelpfulModule` | Module | `SSModules.Other.Helpful` | Gates, weapon swap, mobility |
| `StatFormulas` | Module | `RS.Modules.Other.StatFormulas` | StatMult, MF buildup |
| `_Textmod` | Module | `RS.Modules.text` | (Frozen) dialogue feed |
| `Combat_Data` | Module | `SSModules.Combat.Data.CombatData` | Anim tracks, debounce |
| `CombatHelper` | Module | `SSModules.Combat.CombatHelper` | ClearSwingQueue |
| `Models/Weapons` | Folder | `RS.Models.Weapons` | Weapon models |
| `WeaponsWeld` | Folder | `RS.Welds.Weapons` | Weapon weld C0/C1 |
| `WeaponsAnimations` | Folder | `RS.Animations.Weapons` | Idle/Equip anims |
| `ElementAnims` | Folder | `RS.Animations.Element` | Mode1/Mode2/Revert anims |

---

## Internal State

| Table | Key | Description |
|-------|-----|-------------|
| `Welds` | Identifier → Motor6D | Weapon welds (from Combat_Data) |
| `EquipAnims` | Identifier → AnimationTrack | Equip animation |
| `IdleAnims` | Identifier → AnimationTrack | Idle animation |
| `TransformAnims` | Identifier → AnimationTrack | Mode1/Mode2/Revert anim |
| `EquipDebounce` | Identifier → boolean | Prevents concurrent transforms |
| `TransformConnections` | Identifier → RBXScriptConnection | Marker connections |

---

## Functions

### clearAttackState(char, identifier) — Local

**Purpose:** Force-clear stuck attack state from interrupted swing.

**Execution Flow:**
1. `Attacking = false`, `Swing = false`.
2. `CombatHelper.ClearSwingQueue(identifier)` — kills buffered M1.

---

### CleanupForPlayer(identifier)

**Purpose:** Clean up transform connections/debounce on death/leave.

**Execution Flow:**
1. Disconnects `TransformConnections[identifier]`.
2. Clears `EquipDebounce[identifier]`.

---

### Mode1(obj)

**Purpose:** Transform to Mode1 (element weapon + visual).

**Parameters:** `obj` (PLR | NPC)

**Execution Flow:**

1. **Validation:** Character, Humanoid, Element (not nil/"..."/"None").
2. **Debounce:** Returns if `EquipDebounce[Identifier]`.
3. **Gate:** `HelpfulModule.CheckForAttributes(char, false, false, false, true, nil, false, false, false)` — only hard disables (Stun, Ragdoll, Death, Blocking?).
4. **Setup:** `EquipDebounce=true`, `Iframes=true`, `IsTransforming=true`.
5. **Weapon Resolution:**
   - Priority: PLR VesselInfo.WeaponMod → ElementObj.Data.Mode1Weapon → ElementInfo.Mode1.
6. **Animation:** Loads `ElementAnims[element].Mode1`, anchors root, plays.
7. **Marker "Transform" Connection:**
   - Disconnects self.
   - **Swing Guard:** Returns if any Swing1-4 playing (prevents mid-swing transform).
   - **Gate:** Full `CheckForAttributes` (stun, attack, swing, block, dodge, cast, ragdoll, death).
   - **Clear Attack State:** `clearAttackState`.
   - **Weapon Swap:**
     - `CurrentWeapon = newWeapon`
     - Destroys all weapon models on character.
     - `HelpfulModule.ChangeWeapon(Identifier, char, torso)` — equips new weapon model.
     - Updates weld C0 to `WeaponsWeld[newWeapon].HoldingWeaponWeld.C0`.
     - Loads Idle/Equip anims from `WeaponsAnimations[newWeapon].Main`.
   - **Finalize:** Unanchors root, `IsTransforming=false`, `Equipped=true`, `Iframes=false`, `Mode1=true`.
   - **Element Init:** `elemObj:Mode1Init(char)` if exists.
   - `EquipDebounce = false`.
   - Plays Idle anim.

**Returns:** `nil`.

---

### Mode2(obj)

**Purpose:** Transform to Mode2 (ultimate form, StatMult ×2.5, MF drain, auto-revert).

**Parameters:** `obj` (PLR | NPC)

**Execution Flow:**

1. **Validation:** Same as Mode1 + debounce + gate (only hard disables).
2. **Setup:** `EquipDebounce=true`, `Iframes=true`, `IsTransforming=true`, **`StatMult = 2.5`**.
3. **Weapon Resolution:** `elemObj.Data.Mode2Weapon` → `ElementInfo.Mode2`.
4. **Player Heal:** +100 Health (PLR only — NPCs must not heal; breaks Phase2At threshold math).
5. **Animation:** Loads `ElementAnims[element].Mode2`, anchors root, plays.
6. **Marker "Transform" Connection:**
   - Disconnects self.
   - **Swing Guard:** Returns if Swing1-4 playing.
   - **Gate:** Full `CheckForAttributes`.
   - **Clear Attack State:** `clearAttackState`.
   - **Weapon Swap:** Same as Mode1 (CurrentWeapon, destroy old, ChangeWeapon, weld C0/C1, Idle/Equip anims).
   - **Finalize:** `IsTransforming=false`, `Equipped=true`, `Iframes=false`, `Mode2=true`.
   - **Element Init:** `elemObj:Mode2Init(char)` if exists.
   - `EquipDebounce = false`.
   - Plays Idle anim.
   - **Player MF Drain Coroutine (PLR only):**
     - Loop while `Mode2` true:
       - `task.wait(1)`
       - If `MF < MaxMF` → `MF += BuildupRate` (1/s), `StopTime_MF = os.clock()`.
       - Else if `AstralDodgeActive` → wait 0.1s.
       - Else → `Revert(obj)`, return.
     - Auto-reverts when MF maxed (unless Astral dodge active).

**Returns:** `nil`.

**Key Differences from Mode1:**
- `StatMult = 2.5` (StatFormulas.CONFIG.TRANSFORM.StatMult)
- Player heal +100
- MF drain coroutine with auto-revert
- NPCs: no heal, no MF drain

---

### Revert(obj)

**Purpose:** Revert transformation (Mode2→Mode1 or Mode1→Inactive).

**Parameters:** `obj` (PLR | NPC)

**Execution Flow:**

1. **Validation:** Character, Humanoid, Element, not debounced.
2. **Path A: Mode2 → Mode1 Downgrade**
   - `StatMult = 1`, `HelpfulModule.RemoveGlobalMult(char, "astral")`.
   - If `elemObj` has `Dodges` → reset to 0 (Time counter).
   - `Mode2 = false`.
   - Calls `module.Mode1(obj)` (which sets `Mode1=true` + calls `Mode1Init`).
   - Returns.
3. **Path B: Mode1 → Inactive**
   - Debounce, `Iframes=true`, `IsTransforming=false` (not true!).
   - `newWeapon = "Bare_Fists"`.
   - Loads `ElementAnims.Revert`, plays.
   - **Marker "Transform" Connection:**
     - Swing guard (Swing1-4).
     - Full gate.
     - `clearAttackState`.
     - Weapon swap to Bare_Fists (destroy all, ChangeWeapon, weld C0).
     - Loads Idle/Equip anims for Bare_Fists.
     - `HelpfulModule.ResetMobility(char)`.
     - `IsTransforming=false`, `Equipped=true`, `Iframes=false`, `Mode1=false`, `StatMult=1`.
     - `HelpfulModule.RemoveGlobalMult(char, "astral")`.
     - Element state reset: `Dodges = 0` if exists.
     - `EquipDebounce = false`.
     - Plays Idle anim.
4. **Path C: Neither** → warns "false revert".

---

## Important Behaviour & Maintenance Notes

1. **Three-State Ladder:** `Inactive` ↔ `Mode1` ↔ `Mode2`. `Revert` from Mode2 calls `Mode1` (not full revert). `Revert` from Mode1 goes to Inactive.

2. **StatMult ×2.5:** Only in Mode2. Applied via `StatFormulas.STAT_MULT_ATTRIBUTE` ("StatMult"). Affects all stats via `StatFormulas.GetStat`.

3. **MF Drain Auto-Revert (Players Only):**
   - Gains MF at `BuildupRate` (1/s) until `MaxMF`.
   - When full → auto `Revert` (unless `AstralDodgeActive`).
   - NPCs: no MF drain, no auto-revert.

4. **Swing Guard:** All transformations check for active Swing1-4 anims at marker — prevents mid-swing transform.

5. **Attack State Clear:** `clearAttackState` called at marker before weapon swap — clears `Attacking`, `Swing`, buffered M1 queue.

6. **Weapon Swap Pattern:** Destroys ALL weapon models on character, then `HelpfulModule.ChangeWeapon` equips new one. Updates weld C0/C1.

7. **Debounce:** `EquipDebounce[Identifier]` prevents concurrent transforms. Cleared at end of marker connection.

8. **Iframes:** Granted at start (`Iframes=true`), cleared at end (`Iframes=false`). Covers entire transform animation.

9. **Element Init Callbacks:** `Mode1Init`/`Mode2Init` on element object (if exists). Runs after weapon swap.

10. **Mode2 Heal:** +100 HP for players only. NPCs excluded (would break Phase2At threshold math).

11. **Astral GlobalMult Cleanup:** `HelpfulModule.RemoveGlobalMult(char, "astral")` on Revert — undo Astral:Mode2Init stack-aware mult.

12. **Time Element Dodges Reset:** On Revert, if element has `Dodges` (Time) → resets to 0.

13. **Frozen Dialogue:** `_Textmod.feed(dialogue, plr)` commented out — awaiting cutscene module.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/ElementInfo|ElementInfo]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer.server]] (TransformEvent handler)