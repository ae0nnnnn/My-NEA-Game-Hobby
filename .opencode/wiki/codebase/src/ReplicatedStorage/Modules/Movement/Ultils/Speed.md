---
title: Speed
tags: [movement, shared, module, speed, agl, mobility, attack-speed, momentum]
sourceRefs: [src/ReplicatedStorage/Modules/Movement/Ultils/Speed.lua]
lastReviewed: 2026-11-23
---

# Speed

**Path:** `src/ReplicatedStorage/Modules/Movement/Ultils/Speed.lua`

## Overview

Speed is the **single choke point for all speed calculations** (movement, jump, dodge, attack, momentum pool). It applies AGL scaling, combat mobility debuffs, action multipliers, and global speed multipliers in one place. Used by both server (validation, CombatHelper) and client (FlowManager, MovementObj, mechanics).

**Role:** Speed formula authority. "If it moves, it goes through Speed."

**Systems interacted with:**
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]] — base speed constants.
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] — `GetStat` for AGL (includes StatMult/Mode2 transform).
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]] — `GetMaxMomentum`, `GetMobilityFactor`, `GetAttackSpeed`, live re-derivation.
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — `GetMovementSpeed`, `GetJumpSpeed`, `GetDodgeSpeed`, `GetAttackSpeed`.
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — `GetAttackSpeed` for swing anim speed.
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — `GetMovementSpeed` for NPC block walk speed.
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — rebases flow speeds on spawn.
- Character attributes — `GlobalSpeedMult`, `SpeedMultiplier`, `InCombat`, `IsLow`, `FightingMomentum`.

---

## Configuration (CONFIG)

### AGL Curve (Saturating Exponential — Rebalanced 2026-10-18)

```lua
AGL = {
    Gain = 0.668,   -- Hard asymptote: 1 + Gain = 1.668x max (never exceeded)
    K = 0.0155,     -- Tuned so AGL 99 → 1.50x
}
BASE_AGL = 10       -- Starting stat value; Data.lua speeds tuned here (mult = 1.0)
```

**Formula:** `mult(AGL) = 1 + Gain * (1 - exp(-K * (AGL - BASE_AGL)))`
- Normalized: `BASE_AGL (10)` → exactly `1.0`.
- Bounded by construction: never exceeds `1.668x` at ANY input (Mode2 StatMult x2.5 → AGL 247.5 → 1.652x).
- Dial: raise `Gain` to lift Mode2 ceiling; retune `K` to keep `mult(99)=1.5`.

### Combat Mobility Debuff (2026-10-18)

| State | Multiplier | Description |
|-------|------------|-------------|
| Untagged | 1.0 | No debuff. |
| `InCombat` | 0.75 | -25% movement speed. |
| `InCombat` + `IsLow` | 0.45 | **-55% TOTAL** (absolute, replaces 25%, not stacked). |

**Applied in:** `GetMovementSpeed`, `GetJumpSpeed` — every movement/jump channel inherits from one choke.
**Deliberately untouched:** Dodge (keeps `GetIsLowFactor` halving), Attack speed (own curve).

### Dodge AGL Strength

| Constant | Value | Description |
|----------|-------|-------------|
| `DodgeAGLStrength` | 0.43 | Dodge scales at fraction of AGL curve. Keeps 10→14.5 ratio (1 + 0.43*(AGLMult(99)-1) = 1.215). |

### Fighting Momentum Attack Boost

| Constant | Value | Description |
|----------|-------|-------------|
| `FightingMomentumAttackMult` | 1.25 | Swing-speed boost while `FightingMomentum` attribute true. CombatHelper derives anim speed AND swingReset/attackSpeed recovery from `GetAttackSpeed`, so one knob does both. |

---

## Action Attributes

| Action | Attribute |
|--------|-----------|
| Walk | `SpeedMultiplier` |
| Sprint | `SpeedMultiplier` |
| ExSprint | `SpeedMultiplier` |
| WallRun | `SpeedMultiplier` |
| Crouch | `SpeedMultiplier` |
| Climb | `SpeedMultiplier` |
| Vault | `SpeedMultiplier` |
| Jump | `JumpSpeedMultiplier` |
| Dodge | `DodgeSpeedMultiplier` |
| Attack | `AttackSpeedMultiplier` |

**Fallback Chain:** `ACTION_ATTRIBUTE[action]` → `SpeedMultiplier` → `1`.

---

## Functions

### GetAGL(char) → number

**Purpose:** Effective AGL for speed math. Pipes raw stat through `StatFormulas.GetStat` so Mode2 transform (StatMult attribute, ×2.5) applies to movement same as HP/mana/stamina.

**Parameters:** `char` (Model?)

**Returns:** `number` — `StatFormulas.GetStat(char, "AGL", BASE_AGL)` or `BASE_AGL (10)` if no char.

---

### AGLMult(AGL?) → number

**Purpose:** Saturating AGL → speed multiplier.

**Formula:** `1 + Gain * (1 - exp(-K * (AGL - BASE_AGL)))`

**Properties:**
- Normalized: `BASE_AGL (10)` → `1.0` (Data.lua speeds untouched at base stats).
- Bounded: Never exceeds `1 + Gain = 1.668x` at ANY input (Mode2 AGL 247.5 → 1.652x).
- No clamp needed — hard asymptote.

---

### GetSpeedMult(char, action) → number

**Purpose:** Per-action speed multiplier attribute.

**Execution Flow:**
1. `attr = ACTION_ATTRIBUTE[action] or "SpeedMultiplier"`.
2. Returns `char:GetAttribute(attr) or char:GetAttribute("SpeedMultiplier") or 1`.

---

### GetGlobalSpeedMult(char) → number

**Purpose:** Global speed multiplier (passives, NPC parry/block slow).

**Returns:** `char:GetAttribute("GlobalSpeedMult") or 1`. Mirrored to `Flow.GlobalSpeedMult` on client.

---

### GetMobilityFactor(char) → number

**Purpose:** THE mobility debuff for movement/jump channels. Single combat gate.

**Execution Flow:**
1. No char or not `InCombat` → `1`.
2. `IsLow` → `0.45` (-55% TOTAL, absolute, replaces 25%).
3. Else → `0.75` (-25%).

**Channels Affected:** Walk, Sprint, ExSprint, WallRun, Crouch, Climb height, Vault boost, Double-jump, Wall-jump (all via `GetMovementSpeed`/`GetJumpSpeed`).

**Channels NOT Affected:** Dodge (uses `GetIsLowFactor`), Attack speed (own curve).

**Flow Integration:** Heartbeat re-snapshots lerp target the frame this flips — lands mid-sprint, not at next action boundary.

---

### GetIsLowFactor(char) → number

**Purpose:** Non-movement channels only (dodge burst, attack speed, momentum pool).

**Execution Flow:**
1. No char → `1`.
2. `IsLow` AND `InCombat` → `0.5` (half).
3. Else → `1`.

**Used By:** `GetDodgeSpeed`, `GetMaxDodgeSpeed`, `GetAttackSpeed`, `GetMaxMomentum`.

**Note:** Movement no longer uses this — `GetMobilityFactor` replaced old ×0.5 movement penalty with steeper -55% low tier. Halving pool here still lowers Flow clamp ceiling — losing while low is measurably slower, not just jump-slower.

---

### GetMovementSpeed(char, dataKey, action?) → number?

**Purpose:** Movement speed for an action, scaled by AGL + action multiplier + mobility factor.

**Formula:**
```
value = MovementData.Data[dataKey]
return value * AGLMult(GetAGL(char)) * GetSpeedMult(char, action or dataKey) * GetMobilityFactor(char)
```

**Returns:** `number` or `nil` (warns on unknown `dataKey`).

---

### GetJumpSpeed(char, dataKey) → number?

**Purpose:** Jump-power speed (vertical action speed), scaled by AGL + Jump multiplier + mobility factor.

**Formula:**
```
value = MovementData.Data[dataKey]
return value * AGLMult(GetAGL(char)) * GetSpeedMult(char, "Jump") * GetMobilityFactor(char)
```

---

### GetMaxMomentum(char) → number

**Purpose:** Max momentum pool, scaled by AGL. Normalized so base AGL yields exactly 100.

**Formula:**
```
return 100 * AGLMult(GetAGL(char)) * GetIsLowFactor(char)
```

**Note:** Flow.lua's speed clamp breathes off `MaxMomentum / BaseMomentum` — this directly raises earned speed ceiling at high AGL (momentum compensation for 2026-10-18 AGL curve nerf).

---

### GetDodgeSpeed(char) → number

**Purpose:** Dodge burst speed, scaled softly by AGL.

**Formula:**
```
dodgeMult = 1 + DodgeAGLStrength * (AGLMult(GetAGL(char)) - 1)
return MovementData.Data.DodgeSpeed * dodgeMult * GetSpeedMult(char, "Dodge") * GetIsLowFactor(char)
```

**Design:** Kept weaker than movement speeds by design. `DodgeAGLStrength = 0.43` keeps standing 10→14.5 ratio.

---

### GetMaxDodgeSpeed(char) → number

**Purpose:** Dodge speed cap, scaled same soft way.

**Formula:** Same as `GetDodgeSpeed` but uses `MovementData.Data.MaxDodgeSpeed`.

---

### GetAttackSpeed(char) → number

**Purpose:** Attack animation speed, softly scaled by AGL + FightingMomentum boost.

**Formula:**
```
aglMult = AGLMult(GetAGL(char))
attackMult = 1 + 0.20 * (aglMult - 1)  -- 20% of AGL curve bonus
attackMult = clamp(attackMult, 1.0, 1.2) -- cap at 1.2
fightingMult = char:GetAttribute("FightingMomentum") ? FightingMomentumAttackMult (1.25) : 1.0
return attackMult * GetSpeedMult(char, "Attack") * GetIsLowFactor(char) * fightingMult
```

**Properties:**
- 20% of AGL curve bonus, capped at 1.2x.
- FightingMomentum multiplies AFTER AGL cap (up to ~1.5x at high AGL).
- Nerf lever: reduce 0.20 or lower cap.

---

## Exports

| Export | Type | Description |
|--------|------|-------------|
| `CONFIG` | table | Full config (for debugging/inspection). |
| `BASE_AGL` | number | 10. |
| All functions | function | As documented above. |

---

## Important Behaviour & Maintenance Notes

1. **Single Source of Truth:** All speed math centralized. No inline formulas in mechanics.

2. **StatFormulas Integration:** `GetAGL` uses `StatFormulas.GetStat` → Mode2 StatMult (×2.5) applies to movement same as HP/mana/stamina. No drift.

3. **AGL Curve Bounded by Construction:** Saturating exponential → never exceeds 1.668x. No clamp needed. Mode2 AGL 247.5 → 1.652x.

4. **Mobility Debuff Choke Point:** `GetMobilityFactor` is THE combat gate for all movement/jump channels. Flow heartbeat re-snapshots lerp target frame-perfect.

5. **IsLow Factor Separation:** Movement uses `GetMobilityFactor` (-55% absolute). Non-movement (dodge, attack, momentum pool) uses `GetIsLowFactor` (×0.5). Deliberate split.

6. **Dodge Soft AGL Scaling:** `DodgeAGLStrength=0.43` keeps dodge powerful but not runaway. Ratio 10→14.5 preserved.

7. **Attack Speed Soft Cap:** 20% of AGL bonus, capped at 1.2x. FightingMomentum (1.25×) applies after cap.

8. **MaxMomentum Drives Flow Ceiling:** `GetMaxMomentum` scales with AGL → Flow clamp ceiling rises at high AGL (momentum compensation for AGL curve nerf).

9. **Shared Module:** In `ReplicatedStorage` — client/server share identical formulas. Client FlowManager re-derives live every frame.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement Data]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]]