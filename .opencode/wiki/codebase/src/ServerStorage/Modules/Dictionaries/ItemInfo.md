---
title: ItemInfo
tags: [shared, module, dictionary, items, accessories, materials, modifiers, stats]
sourceRefs: [src/ServerStorage/Modules/Dictionaries/ItemInfo.lua]
lastReviewed: 2026-11-23
---

# ItemInfo

**Path:** `src/ServerStorage/Modules/Dictionaries/ItemInfo.lua`

## Overview

ItemInfo is the **central item/accessory/material dictionary**. It defines items (accessories, training items, materials), their stats, skills, stack behavior, and modifier templates. Used by `AccessoriesManager`, `InventoryManager`, and future drop/chest systems. Currently in alpha/debug state with placeholder items.

**Role:** Item configuration registry. Simple key-value lookup.

---

## Dependencies

None (pure data module).

---

## Data Structure

### Top-Level Keys

| Key | Description |
|-----|-------------|
| `thing` | Rarity stat templates (Corrupted, Legendary, Epic, Rare) — all zeros, placeholder for future pip system. |
| `info` | Main item definitions (Hat, Halo, Dumbbell, Glock, Modifiers). |
| `getStats` | Lookup function. |

---

### Rarity Templates (`thing`)

Stat templates per rarity (all zeros currently):

| Rarity | Stats |
|--------|-------|
| Corrupted | PhysPEN, MagicPEN, PhysArmour, MagicArmour, MaxStamina, MaxMana, MaxMF, CritRate, CritDmg, LuckBonus, SpeedBonus |
| Legendary | Same 11 stats |
| Epic | Same 11 stats |
| Rare | Same 11 stats |

**TODO:** "rather than having the stats declared here have the maximum number of each rarity of pip for each item."

---

### Item Definitions (`info`)

#### Accessories (Debug — "would be removed past alpha")

| Item | Type | EquipSlot | StackType | Stats | Skills |
|------|------|-----------|-----------|-------|--------|
| **Hat** | Accessory | Hat | Non-Stackable | Crit_RateBonus=0.05, Crit_DamageBonus=0.1, PEN=0, Flat_HP_Bonus=50, Percent_HP_Bonus=0.1 | Swift (5% move speed 5s after skill, CD 10s), Resilient (15% dmg reduction 3s after hit, CD 45s) |
| **Halo** | Accessory | Hat | Non-Stackable | Same as Hat | Same as Hat |

**Stat Fields:**
- `Crit_RateBonus` (flat)
- `Crit_DamageBonus` (flat)
- `PEN` (penetration)
- `Flat_HP_Bonus` (flat HP)
- `Percent_HP_Bonus` (percent HP)

**Skill Fields:**
- `Description` (string)
- `Cooldown` (seconds)

#### Training Items

| Item | Type | StackType | Uses |
|------|------|-----------|------|
| **Dumbbell** | TrainingItem | Non-Stackable | 350 |

#### Materials

| Item | Type | StackType | MaxStack |
|------|------|-----------|----------|
| **Glock** | Material | Stackable | 20 |

#### Modifiers (Templates for item prefixes/suffixes?)

| Modifier | Bonus_Stats |
|----------|-------------|
| **Template** (base) | All zeros: Crit_RateBonus, Crit_DamageBonus, PEN, Flat_HP_Bonus, Percent_HP_Bonus, Phyiscal_Resistance, Magical_Resistance, Speed_Bonus |
| **Warding** | Flat_HP_Bonus=10, Phyiscal_Resistance=1.1 (101%), Magical_Resistance=1.1, Speed_Bonus=0.95 (-5%) |
| **Agile** | Crit_RateBonus=0.05, Crit_DamageBonus=0.1, Speed_Bonus=0.05 |

**Modifier Stat Fields:**
- `Crit_RateBonus`, `Crit_DamageBonus`
- `PEN` (penetration)
- `Flat_HP_Bonus`, `Percent_HP_Bonus`
- `Phyiscal_Resistance`, `Magical_Resistance` (multipliers, e.g., 1.1 = 101%)
- `Speed_Bonus` (multiplier, e.g., 0.95 = -5%, 0.05 = +5%)

---

## Type Definition

```lua
export type ItemINFO = typeof(info.Hat)
-- "would tweak to handle the others later"
```

Currently only types the Hat structure. Other item types (TrainingItem, Material, Modifiers) not yet typed.

---

## Functions

### getStats(item) → ItemINFO

**Purpose:** Get item metadata by name.

**Parameters:** `item` (string) — Item name key.

**Returns:** Item table or `nil`.

---

## Important Behaviour & Maintenance Notes

1. **Alpha/Debug State:** Hat/Halo marked as "Debug accessory and would be removed past alpha". Dumbbell/Glock are placeholder items.

2. **Incomplete Typing:** `ItemINFO` only types `info.Hat`. TrainingItem, Material, Modifiers need proper type definitions.

3. **Rarity System Placeholder:** `thing` table has zeroed stats for 4 rarities. TODO mentions "pip" system for randomized stats per rarity.

4. **Modifier System:** Modifiers appear to be prefix/suffix templates (Warding, Agile) with `Bonus_Stats` that could apply to items. Not yet integrated.

5. **Skill System on Items:** Accessories have `Skills` table with `Description` and `Cooldown`. Not yet hooked into combat/skill system.

6. **NPC Drop/Chest System:** Comment notes "just dumping this here for now as once the npc drop and chest system is created it would be needed."

7. **Stacking Behavior:** Items have `StackType` ("Stackable"/"Non-Stackable") and `MaxStack` for stackables.

8. **Material vs Accessory vs Training:** Different `Type` values suggest different handling paths (equip vs consume vs craft).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]]
- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]]
- [[codebase/src/ServerStorage/Modules/Objects/WeaponModule|WeaponModule]]
- [[codebase/src/ReplicatedStorage/Modules/InventoryUI|InventoryUI]]