---
title: WeaponStats
tags: [combat, shared, module, dictionary, weapons, stats, archetypes]
sourceRefs: [src/ServerStorage/Modules/Dictionaries/WeaponStats.lua]
lastReviewed: 2026-11-23
---

# WeaponStats

**Path:** `src/ServerStorage/Modules/Dictionaries/WeaponStats.lua`

## Overview

WeaponStats is the **central weapon statistics dictionary**. It defines weapon families (Archetypes) with shared "feel" parameters, and individual weapon entries that inherit from archetypes while overriding damage/scaling/hitbox specifics. The module resolves entries at load time into flat `WeaponData` tables consumed by combat systems.

**Role:** Single source of truth for weapon numbers. Contract: `WeaponStats.getStats(name)` returns ONE flat table — combat systems never touch archetypes directly.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — `SwingReset` (post-anim M1 re-arm gate), `SwingFade` (anim play fade)
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] — `Damage`, `Scaling`, `Knockback`, `StunTime`
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — `BlockDmg`, `BlockingWalkSpeed`
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]] — `SlashStorm` uses `Damage`, `Scaling`, `BlockDmg`
- [[codebase/src/ServerStorage/Modules/Objects/WeaponModule/WeaponBases|WeaponBases]] — `LevelDmg[Config.Archetype][lvl]` (their `Config.Archetype` = Weight string)
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]] — weapon-specific SFX paths
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]] — weapon-specific VFX

---

## Data Structures

### ArchetypeData (Archetype = Weapon Family)

| Field | Type | Description |
|-------|------|-------------|
| `Weight` | string | `"Fist" \| "Light" \| "Med" \| "Heavy"` — picks `LevelDmg` row only |
| `SwingRatio` | number | Computes `SwingReset = SwingAnimBase * SwingRatio` |
| `SwingRatioMin/Max` | number | Tuning bands for hand-tuning |
| `BlockDmg` | number | Posture damage on block/parry |
| `Knockback` | number | Base knockback on hit |
| `SwingFade` | number | Animation play fade time |
| `StunTime` | number | Stun duration on hit |
| `BlockingWalkSpeed` | number | Walk speed while blocking |

**Archetype Bands (SwingRatio = recovery / animBase):**
| Archetype | Weight | SwingRatio | Min | Max | BlockDmg | Knockback | SwingFade | StunTime | BlockWalk |
|-----------|--------|------------|-----|-----|----------|-----------|-----------|----------|-----------|
| Fists | Fist | 0.30 | 0.26 | 0.34 | 6.6 | 4 | 0.15 | 0.25 | 6 |
| Dagger | Light | 0.32 | 0.28 | 0.36 | 6.6 | 5 | 0.15 | 0.25 | 6 |
| Sword | Med | 0.27 | 0.24 | 0.32 | 12 | 5 | 0.20 | 0.30 | 6 |
| Spear | Med | 0.31 | 0.27 | 0.35 | 12 | 5 | 0.20 | 0.30 | 6 |
| Scythe | Heavy | 0.25 | 0.22 | 0.30 | 25 | 6 | 0.25 | 0.40 | 6 |

**SwingReset Math:** `SwingReset = SwingAnimBase * SwingRatio`
- Ratio **falls as weight rises** (anim length carries feel, recovery compresses).
- Fist 0.26-0.34, Light 0.28-0.36, Med 0.24-0.34, Heavy 0.22-0.30.
- Absolute SwingReset bands: Light 0.13-0.19, Med 0.14-0.21, Heavy 0.17-0.24.
- Floor: keep `SwingReset >= 0.12` (CombatHelper warns if `swingReset/attackSpeed < 0.08`).

**Worked Examples:**
- Fractured_Kunai: 0.50 * 0.32 = 0.160
- Wyvern: 0.60 * 0.27 = 0.162 (was 0.23)
- ShootingStar: 0.80 * 0.25 = 0.200 (was 0.28)

---

### WeaponEntryData (Per-Weapon Override)

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `Archetype` | string | Yes | One of: Fists, Dagger, Sword, Spear, Scythe |
| `SwingAnimBase` | number? | If no `SwingReset` | HitEnd marker time (or clip Length) at 1x from Studio |
| `SwingReset` | number? | If no `SwingAnimBase` | Direct override (bypasses ratio) |
| `Damage` | number | Yes | Base damage |
| `Scaling` | number | Yes | WPN scaling multiplier (see StatFormulas) |
| `ChipDamage` | number | Yes | % of damage dealt through block |
| `HitboxSize` | Vector3 | Yes | Hitbox dimensions |
| `HitboxOffset` | CFrame | Yes | Hitbox offset from HRP |
| `BlockDmg` | number? | No | Override archetype BlockDmg |
| `Knockback` | number? | No | Override archetype Knockback |
| `SwingFade` | number? | No | Override archetype SwingFade |
| `StunTime` | number? | No | Override archetype StunTime |
| `BlockingWalkSpeed` | number? | No | Override archetype BlockingWalkSpeed |

---

### WeaponData (Resolved Flat Table — What Consumers Get)

| Field | Source |
|-------|--------|
| `Damage`, `Scaling`, `ChipDamage` | Entry |
| `HitboxSize`, `HitboxOffset` | Entry |
| `BlockDmg`, `Knockback`, `SwingFade`, `StunTime`, `BlockingWalkSpeed` | Archetype (or entry override) |
| `Weight` | Archetype.Weight |
| `SwingAnimBase` | Entry |
| `SwingRatio` | Archetype (if computed) |
| `SwingReset` | Computed OR entry override |
| `Archetype` | Entry |

---

## Weapon Entries (Current)

| Weapon | Archetype | SwingAnimBase | Damage | Scaling | ChipDamage | HitboxSize | HitboxOffset |
|--------|-----------|---------------|--------|---------|------------|------------|--------------|
| Bare_Fists | Fists | 0.45 (TODO) | 10 | 10 | 0 | (4,5,6) | (0,0,-2.3) |
| Fractured_Kunai | Dagger | 0.50 | 8 | 10 | 5 | (6,6,6) | (0,0,-2.3) |
| DrakeFang | Sword | 0.60 (TODO) | 18 | 10 | 0 | (6,6,6) | (0,0,-2.3) |
| Wyvern | Sword | 0.60 | 18 | 10 | 0 | (6,6,6) | (0,0,-2.3) |
| TwinSpears | Spear | 0.60 (TODO) | 18 | 9 | 0 | (6,5,9) | (0,0,-2.3) |
| ShootingStar | Scythe | 0.80 | 21 | 10 | 10 | (6,6,6) | (0,0,-2.3) |

**Computed SwingReset (at load):**
- Bare_Fists: 0.45 * 0.30 = 0.135
- Fractured_Kunai: 0.50 * 0.32 = 0.160
- DrakeFang: 0.60 * 0.27 = 0.162
- Wyvern: 0.60 * 0.27 = 0.162
- TwinSpears: 0.60 * 0.31 = 0.186
- ShootingStar: 0.80 * 0.25 = 0.200

---

## Global Tables

### LevelDmg (Level → Base Damage by Weight)

| Weight | Levels 1-11 |
|--------|-------------|
| Light | 6, 6.6, 7.2, 7.8, 8.4, 9, 9.6, 10.2, 10.8, 11.4, 12 |
| Med | 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 |
| Heavy | 20, 20.5, 21, 21.5, 22, 22.5, 23, 23.5, 24, 24.5, 25 |
| Fist | 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 |

**Used By:** `WeaponBases` → `LevelDmg[Config.Archetype][lvl]` (their `Config.Archetype` = Weight string — naming collision).

### DurabilityDamage

| Action | Durability Cost |
|--------|-----------------|
| Swing | 1 |
| Blocked | 2 |
| Parried | 5 |
| HyprParried | 25 |
| GroundBounce | 2 |

### ProficiencyPool (Star/Bonus System — WIP)

| Pool | SubStat | PerStar |
|------|---------|---------|
| STORAGE | (base stats) | — |
| Example | SomethingfromStorage | {1,2,3} |
| Precision | CritRate | {0.03, 0.06, 0.10} |

---

## Functions

### getStats(weapon: string): WeaponData

**Purpose:** Get resolved flat weapon stats.

**Parameters:** `weapon` (string) — Weapon name key.

**Returns:** `WeaponData` table or `nil` if not found.

**Execution Flow:** Returns `resolved[weapon]` (pre-computed at load).

---

## Load-Time Resolution (Module Body)

1. Iterates `info` entries.
2. Validates `Archetype` exists in `archetypes`.
3. Builds `stats` from archetype defaults + entry overrides.
4. Computes `SwingReset`:
   - If `SwingReset` provided → use directly.
   - Else requires `SwingAnimBase` → `SwingAnimBase * archetype.SwingRatio`.
   - Stores `SwingRatio` for reference.
5. Stores in `resolved[weaponName]`.

**Errors on:** Unknown archetype, missing both `SwingAnimBase` and `SwingReset`.

---

## Important Behaviour & Maintenance Notes

1. **Flat Table Contract:** Consumers call `getStats(name)` → get ONE table. Never require archetypes directly.

2. **Weight vs Archetype:** `Weight` (Light/Med/Heavy/Fist) ONLY picks `LevelDmg` row. `Archetype` (Fists/Dagger/Sword/Spear/Scythe) owns feel numbers. Two weapons of same Weight can have different tempo via different Archetypes.

3. **SwingRatio Direction:** Falls as weight rises. Heavy weapons have long anims → don't need extra dead time. Ratio compresses recovery gap.

4. **Adding a Weapon:** One `info` entry with Archetype + SwingAnimBase + Damage/Scaling/ChipDamage/HitboxSize/HitboxOffset. SwingReset auto-computes.

5. **Adding an Archetype:** Row in `archetypes` with Weight + stat block + SwingRatio inside band. Point entries at it.

6. **Removing a Weapon:** Delete `info` entry, then grep `CurrentWeapon` references (player gear, NPC loadouts, test scripts) — survivors crash combat with `nil` stats.

7. **Tuning Family Tempo:** Edit `Archetype.SwingRatio` (one edit moves all weapons in family). Keep computed `SwingReset >= 0.12`.

8. **One-Weapon Deviation:** Add `SwingReset` override on that entry (bypasses ratio).

9. **LevelDmg Keying:** `WeaponBases` use `Config.Archetype` = Weight string. **Naming collision** — "Sword" archetype has Weight "Med", so `LevelDmg["Med"]`. Document this clearly.

10. **SwingAnimBase Source:** Mirrors swing anim's `HitEnd` marker time (or clip `Length` if no marker) at 1x from Studio. **Does not auto-sync** — retiming anim means manual table update.

11. **DurabilityDamage:** Used by future weapon durability system. HyprParried = 25 (heavy cost).

12. **ProficiencyPool:** WIP star/bonus system. `Precision` grants CritRate per star.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]
- [[codebase/src/ServerStorage/Modules/Objects/WeaponModule/WeaponBases|WeaponBases]]
- [[codebase/src/ServerStorage/Modules/Objects/WeaponModule|WeaponModule]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] (WPN scaling)