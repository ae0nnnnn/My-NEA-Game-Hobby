---
title: Transformations
tags: [server, module, transformation, mode1, mode2, element]
sourceRefs: [src/ServerStorage/Modules/Other/Transformations/init.lua]
lastReviewed: 2026-11-23
---

# Transformations

**Path:** `src/ServerStorage/Modules/Other/Transformations/init.lua`

## Overview

Transformations module contains **legacy/early implementation** of Mode2 transformation and Mode energy drain logic. It's largely superseded by `Mode_Module` (which handles Mode1/Mode2/Revert with full animation, weapon swap, stat multiplier, MF drain, etc.). This module only has two functions: `Mode2Transform` (visual swap via Dummy) and `Modedecrease` (energy drain loop).

**Role:** Legacy transformation visuals + energy drain. Superseded by `Mode_Module`.

**Systems interacted with:**
- Character appearance (Accessory, Shirt, Pants, BodyColors, CharacterMesh, Highlight)
- Element-specific behavior (Astral → JoinMode2Faitwing)
- `ModeEnergy` attribute drain loop

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `RunService` | Service | `game:GetService("RunService")` | (Unused in Mode2Transform) |
| `Players` | Service | `game:GetService("Players")` | (Unused) |

---

## Functions

### Mode2Transform(char, rootPart, torso)

**Purpose:** Visual Mode2 transformation — swaps character appearance to element-specific "Dummy" model.

**Parameters:**
- `char` (Model) — Character to transform.
- `rootPart` (BasePart) — Unused.
- `torso` (BasePart) — Unused.

**Execution Flow:**
1. Gets `element = char:GetAttribute("Element")`.
2. `Dummy = script[element]` — expects child ModuleScript/Folder named after element (e.g., `script.Astral`).
3. If `Dummy` exists:
   - **Destroys** old: Accessory, Shirt, Pants, BodyColors, CharacterMesh, Highlight.
   - **Clones** new from Dummy: Accessory, Shirt, Pants, BodyColors, CharacterMesh, Highlight.
   - **Element-specific:** If `element == "Astral"` → `module.JoinMode2Faitwing(char, torso)` (function not defined in this file — likely missing/elsewhere).

**Returns:** `nil`.

**Note:** `rootPart` and `torso` parameters unused. `JoinMode2Faitwing` not defined here.

---

### Modedecrease(char)

**Purpose:** Drains `ModeEnergy` attribute over time, reverts on depletion.

**Parameters:** `char` (Model)

**Execution Flow:**
1. Returns if `ModeEnergy` attribute missing.
2. **Loop:** While `char` exists and `ModeEnergy > 0`:
   - `currentEnergy = ModeEnergy`
   - `newEnergy = max(0, currentEnergy - 0.8333333333)` (drains ~0.833/s)
   - Sets `ModeEnergy = newEnergy`
   - If `newEnergy == 0`: waits 1s, prints "Energy depleted! Removing extra instances..."
   - `task.wait(1)`
3. **Cleanup:** Destroys `Shadow Fait` child if exists.

**Returns:** `nil`.

**Drain Rate:** ~0.833/s → ~120s (2 minutes) from 100 to 0.

---

## Important Behaviour & Maintenance Notes

1. **Superseded by Mode_Module:** This module is legacy. `Mode_Module` handles:
   - Mode1/Mode2/Revert with full animation, weapon swap, stat multiplier (×2.5), MF drain, element init.
   - Proper debounce, Iframes, attack state clearing, element init callbacks.
   - Player-only MF drain coroutine with auto-revert on depletion.

2. **Incomplete:** `JoinMode2Faitwing` referenced but not defined. `Modedecrease` destroys "Shadow Fait" but no creation logic here.

3. **Dummy Pattern:** Expects `script[element]` (e.g., `script.Astral`) to contain appearance parts (Accessory, Shirt, Pants, BodyColors, CharacterMesh, Highlight). Not integrated with `ElementInfo` weapon system.

4. **No Debounce/Guard:** `Modedecrease` can be called multiple times, creating multiple drain loops.

5. **ModeEnergy Attribute:** Not documented elsewhere — unclear who sets initial value.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] (supersedes this)
- [[codebase/src/ServerStorage/Modules/Dictionaries/ElementInfo|ElementInfo]] (Mode1/Mode2 weapons)
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] (StatMult ×2.5, MF drain, auto-revert)