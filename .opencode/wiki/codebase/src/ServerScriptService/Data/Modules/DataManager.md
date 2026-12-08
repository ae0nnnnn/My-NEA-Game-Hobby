---
title: DataManager
tags: [server, module, data, profile, inventory, stats, exp, accessories]
sourceRefs: [src/ServerScriptService/Data/Modules/DataManager.lua]
lastReviewed: 2026-11-23
---

# DataManager

**Path:** `src/ServerScriptService/Data/Modules/DataManager.lua`

## Overview

DataManager is the **central authority for all player profile data operations**. It stores `ProfileStore` profiles, provides slot-aware data access (via `CurrentSlot` character attribute), and exposes mutation functions for stats, skills, experience, accessories, inventory, and hotbar layout. All modules must access player data through DataManager — no local data stores elsewhere.

**Role:** Single source of truth for persistent player data. Slot-aware (multiple save slots per profile).

**Systems interacted with:**
- [[codebase/src/ServerScriptService/Data/Modules/ProfileStore|ProfileStore]] — profile persistence (loaded externally, stored in `DataManager.Profiles`)
- [[codebase/src/ServerScriptService/Data/Template|Template]] — type definitions (ProfileData, SlotData, ItemData, Settings)
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] — level up formulas, power tier gates
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — lazy-required for auto-level up (`PLR:LevelUp()`)
- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]] — inventory operations, hotbar slots
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]] — accessory equip/unequip
- `PLR` objects — read `CurrentSlot` attribute for slot resolution

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `HttpService` | Service | `game:GetService("HttpService")` | UID generation (`GenerateGUID`) |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | MovementData, StatFormulas |
| `ServerScriptService` | Service | `game:GetService("ServerScriptService")` | Template |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | PLR module (lazy) |
| `MovementData` | Module | `RS.Modules.Movement.Data` | (unused in current source?) |
| `Template` | Module | `ServerScriptService.Data.Template` | Type definitions |
| `StatFormulas` | Module | `RS.Modules.Other.StatFormulas` | Level up, power tiers |
| `PLR` | Module | `SS.Modules.Objects.plr` | Lazy-required (`PLRModule()`) |

---

## Data Structures

### Profile (from ProfileStore)
```lua
{
    Data: ProfileData,
    AddUserId: (userId) -> (),
    Reconcile: () -> (),
    EndSession: () -> (),
    OnSessionEnd: RBXScriptSignal
}
```

### ProfileData (Template)
```lua
{
    [SlotKey]: SlotData,  -- e.g., "SLOT_1"
    GENERAL: GenData,      -- cross-slot data (bank, GeneralExp)
}
```

### SlotData (Template)
```lua
{
    STAT_POINTS: { VIT, END, STR, DEX, SPT, AGL, WPN }, -- 7 stats
    SkillPoints: number,
    Level: number,
    Element: string,
    Accessories: { [SlotName]: ItemData? },
    Inventory: { ItemData },
    Skills: { SkillData },
    Settings: Settings,
    Appearance: { Hair_Colour: { R,G,B }, Skin_Tone: string }
}
```

### GenData (Template)
```lua
{
    GeneralExp: number,  -- cross-slot experience
    -- bank, etc.
}
```

### ItemPayload (Input)
```lua
{
    Name: string,
    Count?: number,
    Stat_Rolls?: { [string]: { [string]: number } },
    Modifiers?: string,
    ArtefactType?: string,
    IsBound?: boolean,
    BoundUserId?: number
}
```

### ItemData (Stored)
```lua
{
    Name: string,
    UID: string,           -- HttpService:GenerateGUID(false)
    Stat_Rolls: { [string]: { [string]: number } },
    Count: number,
    Location: number,      -- hotbar slot 1-10, or -1 (in bag)
    Modifiers: string?,
    ArtefactType: string?,
    IsBound: boolean,
    BoundUserId: number?
}
```

---

## Internal State

| Name | Type | Description |
|------|------|-------------|
| `Profiles` | `table<Player, Profile>` | Active ProfileStore profiles keyed by Player. |
| `_PLRModule` | `any?` | Lazy-loaded PLR module (breaks DataManager ↔ PLR require cycle). |

---

## Functions

### PLRModule() → Module (Local)

Lazy-requires `ServerStorage.Modules.Objects.plr` on first call. Breaks require cycle: `DataManager` (top-level) → `PLR` (top-level requires DataManager).

---

### IncreaseStat(plr, statName)

**Purpose:** Increment a stat in current slot (max 99).

**Parameters:** `plr` (Player), `statName` (string) — one of `VIT, END, STR, DEX, SPT, AGL, WPN`.

**Execution Flow:**
1. Gets profile, character, `CurrentSlot` attribute.
2. Reads current value from `profile.Data[currentSlot][statName]`.
3. If `< 99` → increments. Else prints "You can't invest anymore into X".

---

### IncreaseSkillPoints(plr, amount)

**Purpose:** Add skill points to current slot.

**Parameters:** `plr` (Player), `amount` (number).

**Execution Flow:** `profile.Data[currentSlot].SkillPoints += amount`.

---

### ChangeHairColor(plr, newColor: Color3)

**Purpose:** Update hair color in current slot appearance.

**Execution Flow:** Sets `SlotData.Appearance.Hair_Colour = { R, G, B }` from Color3 components.

---

### ChangeElemment(plr, newValue)

**Purpose:** Change player's element (moveset) in current slot.

**Parameters:** `plr` (Player), `newValue` (string) — element name (e.g., "Time", "Astral").

**Execution Flow:** `profile.Data[currentSlot].Element = newValue`.

**Note:** Typo in function name ("Elemment").

---

### AddExperience(plr, amount)

**Purpose:** Add cross-slot experience, trigger auto-level-up.

**Parameters:** `plr` (Player), `amount` (number).

**Execution Flow:**
1. `profile.Data.GeneralExp += amount`.
2. **Auto-Level Loop:** While `PLR.Data.GeneralExp >= RequiredLevelUpExp(PLR.Data.Level)`:
   - Computes `total` = sum of 7 stats, `avg = total / 7`.
   - Gets `powerLevel = GetPowerLevelTier(PLR.Data.Level)`.
   - Checks `CanLevelUp(level, avg, total, powerLevel)` → breaks if false (tier cap).
   - Deducts `RequiredLevelUpExp(level)` from `GeneralExp`.
   - Calls `PLR:LevelUp()` (grants +2 SkillPoints, increments Level, refreshes PvE bonus).
3. Uses lazy `PLRModule()` to avoid require cycle.

---

### UpdateAccessories(plr, accessoryType, accessoryItem?)

**Purpose:** Set/clear accessory in slot.

**Parameters:** `plr` (DumbPLR — `{Data: SlotData}`), `accessoryType` (string), `accessoryItem` (ItemData?).

**Execution Flow:**
- If `accessoryItem` provided → `Location = nil`.
- `plr.Data.Accessories[accessoryType] = accessoryItem`.

---

### FirstFreeHotBarSlot(plr) → number?

**Purpose:** Find first empty hotbar slot (1-10).

**Parameters:** `plr` (DumbPLR)

**Execution Flow:**
1. Builds `used` set from `Inventory` and `Skills` entries with `Location 1-10`.
2. Returns first `i=1..10` not in `used`, else `nil`.

---

### AddItemData(plr, payload) → ItemData?

**Purpose:** Create new ItemData and insert into inventory.

**Parameters:** `plr` (DumbPLR), `payload` (ItemPayload).

**Execution Flow:**
1. Validates `plr`, `plr.Data`, `payload.Name`.
2. `slot = FirstFreeHotBarSlot(plr) or -1`.
3. Creates `ItemData`:
   - `UID = HS:GenerateGUID(false)` (random GUID)
   - `Count = payload.Count or 1`
   - `Location = slot`
   - Copies `Stat_Rolls`, `Modifiers`, `ArtefactType`, `IsBound`, `BoundUserId`.
4. `table.insert(plr.Data.Inventory, item)`.
5. Returns `item`.

---

### FindItembyUID(plr, uid) → (number?, ItemData?)

**Purpose:** Find inventory item by UID.

**Returns:** `(index, entry)` or `(nil, nil)`.

---

### RemoveItembyUID(plr, uid) → ItemData?

**Purpose:** Remove item from inventory by UID.

**Execution Flow:** `FindItembyUID` → `table.remove` at index → returns entry.

---

### UnEquipAccessoryToInventory(plr, slot) → ItemData?

**Purpose:** Move equipped accessory to inventory bag.

**Parameters:** `plr` (DumbPLR), `slot` (string).

**Execution Flow:**
1. Validates slot (known types or any).
2. Gets `plr.Data.Accessories[slot]` → returns nil if none.
3. `entry.Location = -1`, inserts into `Inventory`, clears `Accessories[slot]`.
4. Returns `entry`.

---

### EquipAccessorySwap(plr, slot, newItem) → oldItemData?

**Purpose:** Swap equipped accessory, old goes to inventory.

**Parameters:** `plr`, `slot`, `newItem` (ItemData).

**Execution Flow:**
1. `old = plr.Data.Accessories[slot]`.
2. If `old` exists → `old.Location = -1`, insert into `Inventory`.
3. `UpdateAccessories(plr, slot, newItem)`.
4. Returns `old`.

---

### SetLocation(plr, Itemtype, uid, newLocation) → boolean

**Purpose:** Move item/skill between hotbar slots (1-10) or bag (-1). Swaps with occupant.

**Parameters:**
- `plr` (DumbPLR)
- `Itemtype` ("Item" | "Skill")
- `uid` (string) — Item UID or Skill Name
- `newLocation` (number) — -1 or 1-10

**Execution Flow:**
1. Validates `newLocation` (-1 or integer 1-10).
2. Finds `entry`:
   - `Item` → `FindItembyUID(plr, uid)`
   - `Skill` → searches `plr.Data.Skills` by `Name == uid`
4. Validates entry exists, `Skill` must have `Location ~= nil`.
5. If `entry.Location == newLocation` → `true`.
6. If `newLocation == -1` → `entry.Location = -1`, `true`.
7. **Swap Logic:** Searches `Inventory` then `Skills` for occupant at `newLocation`:
   - If found → `occupant.Location = oldLocation`, `entry.Location = newLocation`, `true`.
8. If no occupant → `entry.Location = newLocation`, `true`.

---

## Data Access Rules (Module Comment)

1. **Always access via `DataManager.Profiles[player]`**.
2. **No local data stores in other modules** — always access through DataManager.
3. **Slot resolution** via `character:GetAttribute("CurrentSlot")` (or "Current_Slot" — typo in comment).
4. **Modify data here only** — no new data stores in other modules.

---

## Important Behaviour & Maintenance Notes

1. **Slot-Aware:** All data operations use `CurrentSlot` attribute on character. Default slot is "SLOT_1".

2. **Require Cycle Break:** `PLR` module top-level requires `DataManager`; `DataManager` lazy-requires `PLR` via `_PLRModule`. Do not move `require(plr)` to top-level.

3. **Auto-Level Up:** `AddExperience` triggers level-up loop using `StatFormulas`:
   - Checks `CanLevelUp` (power tier caps: StatCap/TotalCap).
   - Deducts `RequiredLevelUpExp` per level.
   - Calls `PLR:LevelUp()` (grants +2 SkillPoints, refreshes PvE bonus).

4. **UID Generation:** `HS:GenerateGUID(false)` (random GUID). TODO: "make causal UIDs rather than random num concatenation."

5. **Hotbar Slots:** 1-10 for equipped, -1 for bag/inventory. `FirstFreeHotBarSlot` checks both `Inventory` and `Skills`.

6. **Cross-Slot Data:** `GeneralExp` (experience) and `GENERAL` (bank) are profile-level, not slot-level.

7. **ProfileStore Integration:** Profiles stored in `DataManager.Profiles[Player]`. External loader (PlayerInit) populates this.

8. **Data Mutation Rules:** Comment block at end enforces single-source-of-truth discipline.

---

## Related Pages

- [[codebase/src/ServerScriptService/Data/Template|Template]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]]
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]]
- [[codebase/src/ServerScriptService/Pre-Loading/PlayerInit.server|PlayerInit.server]]