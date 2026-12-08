---
title: ThreatTable
tags: [ai, server, module, threat, aggro, targeting]
sourceRefs: [src/ServerStorage/Modules/AI/ThreatTable.lua]
lastReviewed: 2026-11-24
---

# ThreatTable

**Path:** `src/ServerStorage/Modules/AI/ThreatTable.lua`

## Overview

ThreatTable is a **lightweight threat/aggro management module** for NPC AI. It tracks damage dealt and healing received per target, applies a recency decay, and provides a scored target selection. Used by NPC Brain scripts and `HitService` for aggro management.

**Role:** NPC threat/aggro authority. Simple, stateless module operating on NPC Object's `Threats` table.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — `Init`, `Threats` table, `AggroRange`
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] — calls `RegisterHit`/`RegisterDamage` on every hit
- NPC Brain scripts — call `GetTopThreat` for target selection

---

## Dependencies

None (pure module — no external requires).

---

## Configuration

| Constant | Value | Description |
|----------|-------|-------------|
| `RECENCY_DECAY_RATE` | `0.5` | Threat points lost per second since last hit. |

---

## Data Structure

### Object.Threats Table (per NPC)

| Field | Type | Description |
|-------|------|-------------|
| `entries` | `table<Model, ThreatEntry>` | Keyed by target character. |
| `currentTarget` | `Model?` | Current highest-threat target. |
| `maxRange` | `number` | `Object.AggroRange` or default 30. |

### ThreatEntry (per target)

| Field | Type | Description |
|-------|------|-------------|
| `damage` | `number` | Total damage dealt to/from this target. |
| `lastHit` | `number` | `os.clock()` timestamp of last interaction. |
| `healing` | `number` | Total healing received from this target. |

---

## Functions

### Init(Object)

**Purpose:** Initialize the Threats table on an NPC object.

**Parameters:** `Object` (NPC object with `AggroRange` attribute).

**Execution Flow:**
1. Creates `Object.Threats = { entries = {}, currentTarget = nil, maxRange = Object.AggroRange or 30 }`.

**Returns:** `nil`.

---

### getEntry(Object, char) → ThreatEntry (Local)

**Purpose:** Get or create threat entry for a target character.

**Parameters:** `Object` (NPC), `char` (target Model).

**Execution Flow:**
1. `entries = Object.Threats.entries`.
2. If `entries[char]` missing → create `{ damage = 0, lastHit = 0, healing = 0 }`.
3. Returns entry.

---

### RegisterHit(Object, targetChar, damage)

**Purpose:** Register damage dealt BY the NPC TO a target.

**Parameters:**
- `Object` (NPC)
- `targetChar` (Model) — Victim
- `damage` (number)

**Execution Flow:**
1. Returns if no `Object.Threats`.
2. Gets/creates entry for `targetChar`.
3. `entry.damage += damage`.
4. `entry.lastHit = os.clock()`.

**Called By:** `HitService` when NPC lands a hit.

---

### RegisterDamage(Object, attackerChar, damage)

**Purpose:** Register damage dealt TO the NPC BY an attacker.

**Parameters:**
- `Object` (NPC)
- `attackerChar` (Model) — Attacker
- `damage` (number)

**Execution Flow:**
1. Returns if no `Object.Threats`.
2. Gets/creates entry for `attackerChar`.
3. `entry.damage += damage`.
4. `entry.lastHit = os.clock()`.

**Called By:** `HitService` when NPC takes damage.

---

### RegisterHealing(Object, targetChar, amount)

**Purpose:** Register healing received FROM a target (support aggro).

**Parameters:**
- `Object` (NPC)
- `targetChar` (Model) — Healer
- `amount` (number)

**Execution Flow:**
1. Returns if no `Object.Threats`.
2. Gets/creates entry for `targetChar`.
3. `entry.healing += amount`.
4. `entry.lastHit = os.clock()`.

---

### threatScore(entry) → number (Local)

**Purpose:** Compute threat score for an entry.

**Formula:**
```
recency = max(0, 1 - (now - entry.lastHit) * RECENCY_DECAY_RATE)
score = entry.damage * 1.0 + (entry.healing > 0 and 0.5 or 0) + recency
```

**Returns:** `number` — Threat score.

**Components:**
- Base damage (1.0x)
- Healing bonus: +0.5 if any healing
- Recency bonus: 1.0 → 0 over 2 seconds (decay rate 0.5/s)

---

### GetTopThreat(Object) → Model?

**Purpose:** Get highest-threat valid target.

**Parameters:** `Object` (NPC)

**Execution Flow:**
1. Returns `nil` if no `Object.Threats`.
2. Iterates `Object.Threats.entries`:
   - Skips dead/invalid targets (no parent, no Humanoid, Health ≤ 0).
   - Computes `threatScore(entry)`.
   - Tracks highest score.
2. Sets `Object.Threats.currentTarget = best`.
3. Sets `Object.Target = best` (for Brain scripts).
3. Returns `best` (Model or `nil`).

**Returns:** Highest-threat target Model or `nil`.

**Called By:** NPC Brain scripts for target selection.

---

### ClearDead(Object)

**Purpose:** Remove dead/invalid entries from threat table.

**Parameters:** `Object` (NPC)

**Execution Flow:**
1. Returns if no `Object.Threats`.
2. Iterates entries:
   - `dead = not char or not char.Parent or (Humanoid and Health <= 0)`.
   - If dead → removes entry, clears `currentTarget` if it was the dead target.

**Called By:** NPC Brain periodically or on target death.

---

### Reset(Object)

**Purpose:** Full threat table wipe.

**Parameters:** `Object` (NPC)

**Execution Flow:**
1. `Object.Threats.entries = {}`.
2. `Object.Threats.currentTarget = nil`.

**Called By:** NPC reset, phase transition, combat end.

---

## Important Behaviour & Maintenance Notes

1. **Recency Decay:** Threat decays at 0.5 points/second since last hit. After 2 seconds of no interaction, recency bonus is 0.

2. **Healing Bonus:** Any healing adds flat +0.5 to threat score (not scaled). Encourages targeting healers.

3. **Target Validation:** `GetTopThreat` validates targets are alive, parented, and have Humanoid > 0 HP.

4. **Dual Registration:** `RegisterHit` (NPC→target) and `RegisterDamage` (attacker→NPC) both add to same `damage` field. NPC aggro considers both outgoing and incoming damage.

4. **Aggro Range:** `maxRange` stored but not enforced in this module — Brain scripts handle range checks.

5. **CurrentTarget Sync:** `GetTopThreat` updates both `Object.Threats.currentTarget` and `Object.Target` (legacy field for Brain scripts).

5. **ClearDead:** Should be called periodically by Brain to clean up dead targets and prevent stuck `currentTarget`.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/AI/StateMachine|StateMachine]]
- [[codebase/src/ServerStorage/Brains/Brain.server.lua|Brain.server.lua]]