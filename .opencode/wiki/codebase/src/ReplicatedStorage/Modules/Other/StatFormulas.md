---
title: StatFormulas
tags: [combat, shared, module, stats, formulas, scaling, leveling]
sourceRefs: [src/ReplicatedStorage/Modules/Other/StatFormulas.lua]
lastReviewed: 2026-11-23
---

# StatFormulas

**Path:** `src/ReplicatedStorage/Modules/Other/StatFormulas.lua`

## Overview

StatFormulas is the **central mathematical backbone** for all stat derivation, scaling, leveling, and PvE damage bonuses. It uses a **sigmoid curve with linear tail** for diminishing returns on primary stats (Mana, MF, Stamina, WPN, END), logistic curves for XP requirements, and a Deepwoken-shaped PvE damage multiplier. All formulas are pure functions — no side effects, no state.

**Role:** Single source of truth for "what does X stat points give me?" Used by both server (damage calc, resource maxes) and client (UI prediction, build planning).

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] — `GetStat`, `WeaponPoints`, `MaxHealth` for damage calc.
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `MaxStamina`, `MaxMana`, `MaxMF`, `GetStat` for resource management.
- [[codebase/src/ReplicatedStorage/Modules/ClientHelpfull|ClientHelpfull]] — client mirrors for prediction.
- Leveling system — `RequiredEXP`, `RequiredLevelUpExp`, `CanLevelUp`, `GetPowerLevelTier`.
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] — `TRANSFORM.StatMult` (2.5x boost in Mode2).

---

## Dependencies

None (pure math module — no external requires).

---

## Configuration (CONFIG Table)

### VIT (Vitality → Health)
| Param | Value | Description |
|-------|-------|-------------|
| `BASE_HEALTH` | 250 | Base HP at 0 VIT. |
| `VIT_HEALTH_MULTIPLIER` | 1 | Linear: each VIT = +1 HP. |
| `LOW_HEALTH_THRESHOLD` | 0.25 | 25% — used elsewhere for execute/desperation effects. |

### MANA (SPT → Max Mana)
| Param | Value |
|-------|-------|
| `Floor` | 80 |
| `Cap` | 320 |
| `K` | 0.045 |
| `Midpoint` | 110 |
| `TailStart` | 160 |

### MF (Mana Flux — SPT + END_SUB → Max MF)
| Param | Value |
|-------|-------|
| `Floor` | 40 |
| `Cap` | 120 |
| `K` | 0.045 |
| `Midpoint` | 110 |
| `TailStart` | 160 |
| `BuildupRate` | 1 (unused in formulas, for future MF gain rate) |
| `END_SUB` | Sub-curve: Floor=0, Cap=20, K=0.05, Midpoint=99, TailStart=99 |

### END (Endurance → Max Stamina)
| Param | Value |
|-------|-------|
| `Floor` | 80 |
| `Cap` | 240 |
| `K` | 0.045 |
| `Midpoint` | 110 |
| `TailStart` | 160 |

### WPN (Weapon → WeaponPoints for Damage Scaling)
| Param | Value |
|-------|-------|
| `Floor` | 0 |
| `Cap` | 160 |
| `K` | 0.05 |
| `Midpoint` | 99 |
| `TailStart` | 99 |

### EXP (Stat Points → XP for Next Stat Point)
| Param | Value |
|-------|-------|
| `k` | 0.08 |
| `MidPoint` | 50 |
| `Base` | 100 |
| `Gain` | 2300 |

### LEVEL_EXP (Level → XP for Next Level)
| Param | Value |
|-------|-------|
| `k` | 0.06 |
| `MidPoint` | 30 |
| `Base` | 150 |
| `Gain` | 8000 |

### POWER_LEVELS (Power Tier Gates)
| Tier | Name | LevelReq | StatCap (avg) | TotalCap (sum) |
|------|------|----------|---------------|----------------|
| 1 | Peasant | 1 | 15 | 105 |
| 2 | Squire | 15 | 25 | 175 |
| 3 | Knight | 30 | 35 | 245 |
| 4 | Nobel | 45 | 42 | 294 |
| 5 | Royal | 60 | 46 | 322 |
| 6 | Emperor | 80 | 48 | 336 |
| 7 | Calamity | 95 | 50 | 350 |

### MAX_LEVEL
| Value | 100 |

### TRANSFORM (Mode2 Boost)
| Param | Value | Description |
|-------|-------|-------------|
| `StatMult` | 2.5 | 2.5x stat multiplier when Mode2 active. Applied via `StatMult` attribute. |

### STAT_MULT_ATTRIBUTE
| Value | `"StatMult"` | Character attribute for Mode2/transform multiplier. |

---

## Core Curve Function

### Curve(x, cfg) — Local

**Purpose:** Sigmoid with linear tail for diminishing returns.

**Formula:**
```
range = Cap - Floor

If x <= TailStart:
  e = exp(-K * (x - Midpoint))
  return Floor + range / (1 + e)

Else (linear tail beyond TailStart):
  d = 1 + exp(-K * (TailStart - Midpoint))
  Value = Floor + range / d
  Slope = range * K * exp(-K * (TailStart - Midpoint)) / (d * d)
  return Value + Slope * (x - TailStart)
```

**Behavior:**
- **Sigmoid phase (x ≤ TailStart):** S-curve, steep around Midpoint, asymptotes to Cap.
- **Linear tail (x > TailStart):** Continues with constant slope = derivative at TailStart. Prevents hard cap, allows infinite scaling at reduced rate.
- All primary resources (Mana, MF, Stamina, WPN) use this curve with different params.

---

## Functions

### GetStat(char, stat, default)

**Purpose:** Read a character's base stat attribute, apply `StatMult` (Mode2/transform), ceil.

**Parameters:**
- `char` (Model) — Character with stat attributes (VIT, SPT, END, WPN, DEX, etc.).
- `stat` (string) — Attribute name (e.g., "WPN", "DEX", "SPT").
- `default` (number?) — Fallback if attribute missing (default 0).

**Execution Flow:**
1. `base = char:GetAttribute(stat) or default or 0`.
2. `mult = char:GetAttribute("StatMult") or 1`.
3. Returns `ceil(base * mult)`.

**Returns:** `number` — Effective stat value.

**Used By:** `HitService` (WPN/DEX/SPT for damage), `Helpful` (resource maxes), client prediction.

---

### MaxMana(SPT)

**Purpose:** Maximum Mana from SPT.

**Parameters:** `SPT` (number) — Effective Spirit stat.

**Returns:** `number` — `ceil(Curve(SPT, CONFIG.MANA))`.

**Curve:** Floor 80 → Cap 320, Midpoint 110, TailStart 160.

---

### MaxMF(SPT, END)

**Purpose:** Maximum Mana Flux (MF) from SPT + END contribution.

**Parameters:**
- `SPT` (number) — Spirit.
- `END` (number) — Endurance.

**Returns:** `number` — `ceil(Curve(SPT, CONFIG.MF) + Curve(END, CONFIG.MF.END_SUB))`.

**Components:**
- SPT curve: Floor 40 → Cap 120.
- END_SUB curve: Floor 0 → Cap 20, Midpoint 99, TailStart 99 (steeper, earlier tail).

---

### MaxStamina(END)

**Purpose:** Maximum Stamina from END.

**Parameters:** `END` (number) — Endurance.

**Returns:** `number` — `ceil(Curve(END, CONFIG.END))`.

**Curve:** Floor 80 → Cap 240, Midpoint 110, TailStart 160.

---

### WeaponPoints(WPN)

**Purpose:** Convert WPN stat to damage scaling points (used in `HitService` damage formula).

**Parameters:** `WPN` (number) — Effective Weapon stat.

**Returns:** `number` — `Curve(WPN, CONFIG.WPN)`.

**Curve:** Floor 0 → Cap 160, Midpoint 99, TailStart 99 (no sigmoid plateau — linear tail from 99).

---

### MaxHealth(VIT)

**Purpose:** Maximum Health from VIT.

**Parameters:** `VIT` (number) — Vitality.

**Returns:** `number` — `ceil(BASE_HEALTH + VIT * VIT_HEALTH_MULTIPLIER)` = `ceil(250 + VIT)`.

**Note:** Pure linear, no curve.

---

### RequiredEXP(StatPoints)

**Purpose:** XP required for next stat point at given total stat points spent.

**Parameters:** `StatPoints` (number) — Total allocated stat points.

**Returns:** `number` — Logistic curve: `Base + Gain / (1 + exp(-k * ((StatPoints+1) - MidPoint)))`.

**Params:** Base=100, Gain=2300, k=0.08, MidPoint=50.

---

### RequiredLevelUpExp(Level)

**Purpose:** XP required to reach next level.

**Parameters:** `Level` (number) — Current level.

**Returns:** `number` — Logistic curve: `Base + Gain / (1 + exp(-k * ((Level+1) - MidPoint)))`.

**Params:** Base=150, Gain=8000, k=0.06, MidPoint=30.

---

### CanLevelUp(level, avgStats, totalStats, powerLevel)

**Purpose:** Check if player can level up (not capped by power tier).

**Parameters:**
- `level` (number) — Current level.
- `avgStats` (number) — Average stat value (totalStats / 6?).
- `totalStats` (number) — Sum of all 6 stats.
- `powerLevel` (number) — Current power tier index (1-7).

**Execution Flow:**
1. If `level >= MAX_LEVEL (100)` → `false`.
2. Gets `tier = POWER_LEVELS[powerLevel]`.
3. If `tier` and (`totalStats > tier.TotalCap` or `avgStats > tier.StatCap`) → `false` (tier cap reached).
4. Returns `avgStats >= level * 0.5` (soft requirement: avg stats ≥ half level).

**Returns:** `boolean`.

---

### GetPowerLevelTier(level)

**Purpose:** Determine power tier index from level.

**Parameters:** `level` (number)

**Execution Flow:** Iterates `POWER_LEVELS` backwards, returns first where `level >= LevelReq`.

**Returns:** `number` (1-7).

---

### PveDmgBonus(level)

**Purpose:** PvE damage bonus multiplier (as bonus, i.e., multiplier - 1). Applied at END of M1 damage chain, NPC defenders only. Stored on `char:GetAttribute("PveDmgBonus")`.

**Parameters:** `level` (number) — Enemy/player level (1-100).

**Formula (Deepwoken-shaped, revised 2026-11-07):**
```
power = max(1, ceil(level / 5))  -- Maps Level 1-100 → Power 1-20 (5-level steps)
return 3 * (power + 3.33) * 0.089 - 1
```

**Progression:**
| Level | Power | Bonus | Multiplier |
|-------|-------|-------|------------|
| 1 | 1 | ~0.16 | 1.16x |
| 25 | 5 | ~1.16 | 2.16x |
| 50 | 10 | ~2.5 | 3.5x |
| 75 | 15 | ~4.2 | 5.2x |
| 100 | 20 | ~5.23 | 6.23x |

**Replaces:** Old `floor(Level/5) * 0.0225` (capped at +45%, too weak).

**Applied In:** `HitService.Normal_Hitbox` — after passives/crit/WPN, before final damage. NPC victims only.

---

## Exports

| Export | Type | Description |
|--------|------|-------------|
| `CONFIG` | table | Full config table (for debugging/inspection). |
| `STAT_MULT_ATTRIBUTE` | string | `"StatMult"` attribute name. |
| All functions | function | As documented above. |

---

## Important Behaviour & Maintenance Notes

1. **Pure Functions:** No side effects, no state. Safe for client/server sharing.

2. **Sigmoid + Linear Tail:** All primary resources use `Curve`. TailStart prevents hard caps — you can always invest more for reduced returns. TailStart values:
   - MANA/END: 160
   - MF: 160 (SPT) + 99 (END_SUB)
   - WPN: 99 (linear from 99)

3. **StatMult Attribute:** Mode2/transform sets `StatMult = 2.5` on character. `GetStat` applies it automatically. Base stats unchanged.

4. **Power Tier Gates:** `CanLevelUp` enforces both `TotalCap` and `StatCap` per tier. Prevents stat dumping before level requirement.

5. **PvE Bonus Application:** Only on NPC defenders, applied LAST (after passives, crit, WPN). Attribute `PveDmgBonus` set externally (likely on spawn/level up).

6. **Shared Module:** In `ReplicatedStorage` so client can mirror calculations (UI, build planner). `ClientHelpfull` uses `GetStat`, `MaxStamina`, etc.

7. **Deepwoken Formula:** `PveDmgBonus` explicitly modeled after Deepwoken's power scaling. 5-level steps, quadratic-ish growth.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ReplicatedStorage/Modules/ClientHelpfull|ClientHelpfull]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] (crit calculation uses WPN/DEX)