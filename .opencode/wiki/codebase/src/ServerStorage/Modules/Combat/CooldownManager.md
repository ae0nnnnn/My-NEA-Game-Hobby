---
title: CooldownManager
tags: [combat, server, module, cooldown, skills]
sourceRefs: [src/ServerStorage/Modules/Combat/CooldownManager.lua]
lastReviewed: 2026-11-23
---

# CooldownManager

**Path:** `src/ServerStorage/Modules/Combat/CooldownManager.lua`

## Overview

Central server-authoritative cooldown store for combat skills. Pure timestamp-based (no loops, no `task.delay` booleans). Keyed by identifier (Player or NPC table) → skillName → entry. Base durations live in `SkillInfo`; skills without a data entry (e.g., Blink) pass an explicit `overrideDuration`. Costs (Stamina/Mana/MF) remain in `Helpful.ManageCosts` — this module handles time only.

**Role:** Single source of truth for "can this actor use this skill right now?" Used by `CombatHelper`, `Skills_Manger`, and NPC AI.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]] — base cooldown durations per skill
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — Blink cooldown (overrideDuration)
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]] — (indirect) skills check cooldown before setting intent
- NPC AI / Skills_Manger — `CanUse` gating
- Future GUI replication — `Snapshot` for Bridge

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Players` | Service | `game:GetService("Players")` | PlayerRemoving cleanup |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Module access |
| `SkillInfo` | Module | `SSModules.Dictionaries.SkillInfo` | Base cooldown data |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `Store` | `table<Identifier, table<string, CooldownEntry>>` | Main store. **Weak keys** (`__mode = "k"`) so destroyed NPCs don't leak entries. |
| `Fallbacks` | `table<string, number>` | Explicit durations for skills missing from SkillInfo. Currently: `Blink = 0.5`. |
| `ModifierMode` | `type` | `"Multiply" \| "Add" \| "Subtract"` — how a modifier applies to base duration. |
| `CooldownModifier` | `type` | `number \| { Mode: ModifierMode, Value: number }` — shorthand number = Multiply. |
| `CooldownEntry` | `type` | `{ Total: number, Started: number }` — `os.clock()` timestamp start. |
| `CooldownId` | `type` | `Player \| { [string]: any }` — Player for players, table for NPC objects. |
| `CooldownSnapshot` | `type` | `{ Remaining: number, Total: number }` — read-only for GUI replication. |

---

## Functions

### getLiveEntry(identifier, skillName) — Local

**Purpose:** Read a cooldown entry, pruning expired entries on touch.

**Parameters:**
- `identifier` (any) — Player or NPC table.
- `skillName` (string) — Skill name.

**Execution Flow:**
1. Returns `nil` if identifier nil or skillName not string.
2. Gets `inner = Store[identifier]`; returns `nil` if missing.
3. Gets `entry = inner[skillName]`; returns `nil` if missing.
4. **Expiry prune:** If `os.clock() - entry.Started >= entry.Total`, deletes `inner[skillName]`. If `inner` now empty, deletes `Store[identifier]`. Returns `nil`.
5. Returns live `entry`.

**Returns:** `CooldownEntry?` — Live entry or `nil` if expired/missing.

**Side Effects:** Deletes expired entries (lazy cleanup).

---

### resolveDuration(base, modifier) — Local

**Purpose:** Apply a modifier to a base duration.

**Parameters:**
- `base` (number) — Base duration in seconds.
- `modifier` (CooldownModifier?) — `nil`, number (Multiply shorthand), or `{ Mode, Value }`.

**Execution Flow:**
1. `nil` → `max(0, base)`.
2. Number → `max(0, base * modifier)`.
3. Table → switches on `Mode`:
   - `Multiply`: `base * value`
   - `Add`: `base + value`
   - `Subtract`: `base - value`
   - Unknown: warns, returns `base`.
4. Clamps to `>= 0`.

**Returns:** `number` — Resolved duration.

---

### GetBaseCooldown(skillName)

**Purpose:** Single source for base cooldown values. Priority: SkillInfo → Fallbacks → fail-closed 1s.

**Parameters:**
- `skillName` (string)

**Execution Flow:**
1. `pcall(SkillInfo.getSkill, skillName)` → if success and table, reads `.Cooldown` (number).
2. If nil, checks `Fallbacks[skillName]`.
3. If still nil: warns `"no duration for skill X; failing closed (1s)"`, returns `1`.
4. Returns `max(0, base)`.

**Returns:** `number` — Base cooldown in seconds.

**Note:** Fail-closed prevents unknown skills from spamming free. Prefer adding real Cooldown to SkillInfo.

---

### CanUse(identifier, skillName)

**Purpose:** Check if a skill is off cooldown.

**Parameters:**
- `identifier` (any) — Player or NPC.
- `skillName` (string)

**Execution Flow:**
1. Invalid args → `false`.
2. No `inner` store → `true` (never used).
3. `getLiveEntry` → if nil (missing or expired) → `true`.
4. Returns `(os.clock() - entry.Started) >= entry.Total`.

**Returns:** `boolean` — True if ready.

**Used by:** `CombatHelper.Blink`, `Skills_Manger`, NPC AI.

---

### GetRemaining(identifier, skillName)

**Purpose:** Seconds remaining on a cooldown (0 if ready/unknown).

**Parameters:**
- `identifier` (any)
- `skillName` (string)

**Execution Flow:**
1. Invalid args → `0`.
2. No `inner` → `0`.
3. `getLiveEntry` → if nil → `0`.
4. `remaining = entry.Total - (os.clock() - entry.Started)`.
5. Returns `max(0, remaining)`.

**Returns:** `number` — Seconds remaining.

---

### GetTotal(identifier, skillName)

**Purpose:** Total duration of a skill's cooldown (nil if not on cooldown/unknown).

**Parameters:**
- `identifier` (any)
- `skillName` (string)

**Execution Flow:**
1. Invalid args → `nil`.
2. No `inner` → `nil`.
3. `getLiveEntry` → if nil → `nil`.
4. Returns `entry.Total`.

**Returns:** `number?` — Total cooldown duration.

---

### Set(identifier, skillName, overrideDuration?, modifier?)

**Purpose:** Start or restart a cooldown. Returns resolved total.

**Parameters:**
- `identifier` (any) — Player or NPC.
- `skillName` (string)
- `overrideDuration` (number?) — Skips SkillInfo lookup (e.g., Blink = 0.5).
- `modifier` (CooldownModifier?) — Multiply/Add/Subtract on top of base.

**Execution Flow:**
1. Invalid args → warns, returns `0`.
2. Base = `overrideDuration` if provided, else `GetBaseCooldown(skillName)`.
3. `total = resolveDuration(base, modifier)`.
4. Ensures `inner = Store[identifier]` exists.
5. `inner[skillName] = { Total = total, Started = os.clock() }`.
6. Returns `total`.

**Returns:** `number` — Resolved total duration.

**Side Effects:** Creates/updates store entry with current `os.clock()`.

**Alias:** `CooldownManager.Start = CooldownManager.Set`

---

### Snapshot(identifier, skillName)

**Purpose:** Read-only snapshot for future GUI replication (Bridge sends it, never IntValues).

**Parameters:**
- `identifier` (any)
- `skillName` (string)

**Execution Flow:**
1. `getLiveEntry` → if nil → `{ Remaining = 0, Total = 0 }`.
2. Computes `remaining = entry.Total - (os.clock() - entry.Started)`.
3. If `remaining <= 0` → `{ Remaining = 0, Total = entry.Total }`.
4. Else → `{ Remaining = remaining, Total = entry.Total }`.

**Returns:** `CooldownSnapshot`.

---

### Clear(identifier, skillName)

**Purpose:** Remove a specific skill's cooldown.

**Parameters:**
- `identifier` (any)
- `skillName` (string)

**Execution Flow:**
1. Invalid args → return.
2. Gets `inner`; if missing → return.
3. `inner[skillName] = nil`.
4. If `inner` now empty → `Store[identifier] = nil`.

**Returns:** `nil`.

---

### ClearForPlayer(identifier)

**Purpose:** Full wipe for an actor (death, reset, leave).

**Parameters:**
- `identifier` (any)

**Execution Flow:** `Store[identifier] = nil`.

**Returns:** `nil`.

**Auto-called:** `Players.PlayerRemoving:Connect(ClearForPlayer)`.

---

## Events & Lifecycle

- **PlayerRemoving:** Auto-clears player's cooldowns on leave.
- **Weak Keys:** NPC entries auto-GC when NPC object is destroyed (if not explicitly cleared).
- **Lazy Pruning:** Expired entries deleted on next `getLiveEntry` touch (CanUse, GetRemaining, etc.). Store only shrinks between Sets.

---

## Important Behaviour & Maintenance Notes

1. **Timestamp-Only Design:** No timers, no `task.delay`, no boolean flags. `os.clock()` comparisons only. Eliminates drift, leaked timers, and state desync.

2. **Weak Key Metatable:** Critical for NPCs — NPC identifier tables are cyclic and never replicated. Without `__mode = "k"`, a destroyed NPC that never hit `ClearForPlayer` would pin its entry (and the NPC object) forever. Player keys are cleared on leave anyway; weak is consistent.

3. **Fail-Closed Base Cooldown:** Unknown skills default to 1s cooldown with a warn. Prevents "free spam" bugs from typos/missing SkillInfo entries. Prefer adding real data.

4. **Modifier Modes:** Number shorthand = Multiply (e.g., `0.5` = half cooldown). Table form supports Add/Subtract for flat adjustments (e.g., talent `-0.2s`).

5. **OverrideDuration Escape Hatch:** Blink uses `overrideDuration = 0.5` because it has no SkillInfo entry. Prefer adding to SkillInfo; this is the escape hatch.

6. **Costs Separate:** Stamina/Mana/MF costs live in `Helpful.ManageCosts`. This module is **time only**. Callers must check both.

7. **Snapshot for Replication:** `Snapshot` returns a plain table (serializable) for future Bridge → GUI cooldown display. Never uses IntValues.

8. **Luau Strict:** File is `--!strict` with explicit type exports. Good pattern for new modules.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server.lua|Skills_Manger.server.lua]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]