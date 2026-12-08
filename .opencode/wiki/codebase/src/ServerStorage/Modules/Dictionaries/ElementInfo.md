---
title: ElementInfo
tags: [combat, shared, module, dictionary, elements, modes, lore]
sourceRefs: [src/ServerStorage/Modules/Dictionaries/ElementInfo.lua]
lastReviewed: 2026-11-23
---

# ElementInfo

**Path:** `src/ServerStorage/Modules/Dictionaries/ElementInfo.lua`

## Overview

ElementInfo is the **central dictionary for element metadata**. It maps each element to its Mode1/Mode2 weapon associations, mode callouts, and lore text. Used by `WeaponsServer.server` (transform handling), `PLR`/`NPC` objects (element initialization), and potentially UI/lore systems.

**Role:** Element configuration registry. Simple key-value lookup.

---

## Dependencies

None (pure data module).

---

## Data Structure

### Element Entry

Each element key (e.g., `"Time"`, `"Astral"`, `"Brute"`) maps to a table with:

| Field | Type | Description |
|-------|------|-------------|
| `Mode1` | string | Weapon name for Mode 1 (e.g., `"DrakeFang"`). |
| `Mode2` | string | Weapon name for Mode 2 (e.g., `"TwinSpears"`). |
| `Mode2Callout` | string? | Callout text when entering Mode 2 (e.g., `"..."`). |
| `Text` | table<string> | Array of lore/dialogue strings with rich text tags. |

---

## Elements (Current)

### Time
| Field | Value |
|-------|-------|
| `Mode1` | `"DrakeFang"` |
| `Mode2` | `"TwinSpears"` |
| `Mode2Callout` | `"..."` |
| `Text` | 4 dialogue entries (Asmondaios/Lunara conversation with sound IDs, shake/colour tags) |

**Lore Text Format:** Uses custom tags: `<h>Name<h>` for speaker, `<sound:rbxassetid://...>` for audio, `<shake>` for shake effect, `<colour:#HEX>` for color.

### Astral
| Field | Value |
|-------|-------|
| `Mode1` | `"Fractured_Kunai"` |
| `Mode2` | `"ShootingStar"` |
| `Text` | 1 placeholder entry: `"Hello"` |

### Brute
| Field | Value |
|-------|-------|
| `Mode1` | `"Hakuda"` |
| `Mode2` | `"OGA"` |
| `Text` | 1 empty entry: `""` |

---

## Functions

### getStats(Element) → table?

**Purpose:** Get element metadata by name.

**Parameters:** `Element` (string) — Element name (e.g., `"Time"`, `"Astral"`, `"Brute"`).

**Returns:** Element table or `nil` if not found.

---

## Important Behaviour & Maintenance Notes

1. **Weapon Association:** `Mode1`/`Mode2` weapon names must match entries in `WeaponStats` and be valid weapons in `WeaponModule`.

2. **Transform Flow:** When player requests Mode1/Mode2 via `TransformEvent`, `WeaponsServer.server` calls `Mode_Module.Mode1/Mode2` which likely reads this data to equip the correct weapon.

3. **PLR/NPC Initialization:** On spawn, `PLR`/`NPC` objects read `Element` from data/profile, then use this to determine starting weapon and element module.

4. **Lore Text System:** `Text` array supports rich tags:
   - `<h>Name<h>` — Speaker name
   - `<sound:rbxassetid://...>` — Sound effect
   - `<shake>` — Screen shake
   - `<colour:#HEX>` — Text color
   - Likely parsed by a dialogue/UI system (not yet documented).

4. **Extensibility:** Adding a new element = add entry to `info` table with Mode1/Mode2 weapons, callout, and lore text.

5. **Mode2Callout:** Used for UI/announcement when entering Mode 2 (e.g., `"..."` for Time).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]]
- [[codebase/src/ServerStorage/Modules/Objects/WeaponModule|WeaponModule]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer.server]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]