---
title: InventoryUI
tags: [client, module, ui, inventory, hotbar, drag-drop]
sourceRefs: [src/ReplicatedStorage/Modules/InventoryUI.lua]
lastReviewed: 2026-11-24
---

# InventoryUI

**Path:** `src/ReplicatedStorage/Modules/InventoryUI.lua`

## Overview

InventoryUI is the **client-side inventory/hotbar UI controller**. It handles rendering inventory bags and hotbars, drag-and-drop item movement between bag/hotbar, skill triggering, item equipping/unequipping, and accessory equipping. It bridges client UI state with server via `InventoryEvent` and `AccessoryEvent` remotes.

**Role:** Client inventory UI authority. Driven by server-authoritative data (via `InventoryEvent:FireClient("InventoryChanged", inventory, skills)`).

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]] — server inventory operations
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]] — accessory equip/unequip
- `Events.InventoryEvent` — `InventoryChanged` (bag/hotbar sync), `HotbarUpdate` (drag-drop result)
- `Events.AccessoryEvent` — `EquipAccessory` (from UseItem)
- `Events.SkillCast` — skill triggering
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]] — item stats, types

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `UserInputService` | Service | `game:GetService("UserInputService")` | Mouse drag |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Modules, Events |
| `ItemInfo` | Module | `RSModules.Dictionaries.ItemInfo` | Item stats, types |
| `Events.InventoryEvent` | RemoteEvent | `RS.Events.InventoryEvent` | Bag/hotbar sync, HotbarUpdate |
| `Events.AccessoryEvent` | RemoteEvent | `RS.Events.AccessoryEvent` | EquipAccessory |
| `Events.SkillCast` | RemoteEvent | `RS.Events.SkillCast` | Skill triggering |

---

## Type Definitions

### ItemDataTemplate

```lua
export type ItemData = {
    Name: string,                    -- Item name (matches ItemInfo key)
    UID: string,                     -- Unique ID (GenerateGUID)
    Stat_Rolls: { [string]: { [string]: number } }?,  -- Rarity substat rolls
    ArtefactType: string?,           -- "Normal" | "Deformed" | "Refined"
    Count: number,                   -- Stack count
    Location: number?,               -- Hotbar slot (1-10) or -1 (bag)
    Modifiers: string?,              -- Single modifier string
    IsBound: boolean,                -- Bound to player (non-tradeable)
    BoundUserId: number?,            -- Bound player's UserId
}
```

### SkillData

```lua
export type SkillData = {
    Name: string,                    -- Skill name (matches Tool name)
    Location: number?,               -- Hotbar slot (1-10) or -1 (bag)
    Modifiers: { string }?,          -- Infused modifiers
    Level: number,                   -- Skill level
}
```

---

## Internal State

| Variable | Type | Description |
|----------|------|-------------|
| `slotsToNums` | table<string, number> | Maps hotbar frame names to slot numbers (`SLOT1`-`SLOT9`, `SLOT0`=10) |
| `currentFrameBeingHoveredOn` | Instance? | Currently hovered UI frame |
| `currentItemSelected` | Tool? | Tool being dragged |
| `isDraggingItem` | boolean | Drag state flag |

---

## Functions

### TriggerSkill(skillName)

**Purpose:** Fire skill cast to server.

**Parameters:** `skillName` (string)

**Execution Flow:** `skillevent:FireServer(skillName)`.

---

### HoverFrameChange(toggle, frame)

**Purpose:** Track hovered frame for drag-and-drop.

**Parameters:**
- `toggle` (boolean) — true = hover enter, false = hover leave
- `frame` (Instance) — UI frame

**Execution Flow:** Sets/clears `currentFrameBeingHoveredOn`.

---

### BagLoad(bag, backpack, inventory, skills, itemTemplate)

**Purpose:** Populate bag UI from inventory/skills data.

**Parameters:**
- `bag` (Instance) — Bag UI (has `ScrollingFrame`)
- `backpack` (Backpack) — Player's Backpack (Tool puppets)
- `inventory` (ItemData[]) — Inventory items
- `skills` (SkillData[]) — Skills
- `itemTemplate` (Instance) — Template frame for items

**Execution Flow:**
1. Builds `bagUIDs` set from `inventory`/`skills` entries with `Location == -1`.
2. Hides all frames in `bag.ScrollingFrame` not in `bagUIDs`.
3. **Inventory items (`Location == -1`):**
   - Reuses existing frame by UID or clones `itemTemplate`.
   - Sets `Name = entry.UID`, `itemImage.Image` from Backpack Tool's `TextureId`.
   - Parents to `bag.ScrollingFrame[category].Bag` (category from `ItemInfo.Type` or "Items").
   - Adds `MouseEnter`/`MouseLeave` for hover tracking.
4. **Skills (`Location == -1`):**
   - Similar to inventory, parents to `Skills.Bag` or fallback.
   - Uses skill name as frame name.

---

### HotbarLoad(hotbar, backpack, inventory, skills)

**Purpose:** Populate hotbar slots (1-10) from inventory/skills.

**Parameters:**
- `hotbar` (Instance) — Hotbar UI (has `SLOT1`-`SLOT9`, `SLOT0`)
- `backpack` (Backpack)
- `inventory` (ItemData[])
- `skills` (SkillData[])

**Execution Flow:**
1. Clears all slot `itemImage.Image`.
2. For each inventory entry with `Location 1-10`:
   - Maps slot (10→`SLOT0`, else `SLOT<n>`).
   - Sets `SlotFrame.itemImage.Image` from Backpack Tool's `TextureId`.
3. Same for skills with `Location 1-10`.

---

### MouseDown(MosPos, slotdragger, bp, bag, hotbar, itemplate, inv, skills)

**Purpose:** Start drag operation on mouse down.

**Parameters:** Mouse position, dragger UI, backpack, bag UI, hotbar UI, item template, inventory, skills.

**Execution Flow:**
1. If not dragging and `currentFrameBeingHoveredOn` exists:
   - **From Bag:** Sets `isDraggingItem = true`, shows `slotdragger` with item image, hides source frame, finds `currentItemSelected` Tool in Backpack by name.
   - **From Hotbar:** Similar, but finds target slot via `slotsToNums`, gets UID/name from inventory/skills at that slot.
2. While dragging: updates `slotdragger.Position` to mouse position (in loop with `task.wait()`).

---

### MouseUp(slotDragger, hotbar, bag, backpack, itemTemplate, inventory, skills)

**Purpose:** End drag operation on mouse up.

**Execution Flow:**
1. `isDraggingItem = false`.
2. If `currentItemSelected` and `currentFrameBeingHoveredOn`:
   - **Dropped on Hotbar:** `newLocation = slot number`.
   - **Dropped on Bag:** `newLocation = -1`.
   - **Dropped elsewhere:** Restores visuals on next `InventoryChanged`.
3. If valid drop:
   - Determines `isSkill` (checks skills by name, falls back to inventory UID).
   - `kind = isSkill ? "Skill" : "Item"`.
   - `id = currentItemSelected.Name` (UID for items, Name for skills).
   - `InventoryEvent:FireServer("HotbarUpdate", kind, id, newLocation)`.
4. Hides `slotDragger`, clears `currentItemSelected`.
5. **No local BagLoad/HotbarLoad** — waits for server `InventoryChanged` to sync.

---

### ItemEquip(item, hum, hotbar, loc?)

**Purpose:** Equip tool, highlight hotbar slot.

**Execution Flow:**
1. `hum:EquipTool(item)`.
2. If `loc` provided (1-10): sets `hotbar.SLOT<loc>.UIStroke.Color = white`.

---

### ItemUnequip(hum, hotbar)

**Purpose:** Unequip all tools, reset hotbar highlights.

**Execution Flow:**
1. `hum:UnequipTools()`.
2. Resets all hotbar slot `UIStroke.Color = dark gray (20,20,20)`.

---

### UseItem(plr, Item, hotbar, baseName?)

**Purpose:** Use item (currently only accessories).

**Parameters:**
- `plr` (Player)
- `Item` (Tool) — UID in `Name`, base name in `BaseName` attribute
- `hotbar` (Instance)
- `baseName` (string?) — Fallback to `BaseName` attribute or `Name`

**Execution Flow:**
1. Resolves `name` from `baseName`/`BaseName`/`Name`.
2. `ItemInfo.getStats(name)` → gets `Type`.
3. If `Type == "Accessory"`:
   - `AccessoryEvent:FireServer("EquipAccessory", Item.Name)` (server derives slot from ItemInfo).

---

## Slot Mapping

| Frame Name | Slot Number |
|------------|-------------|
| `SLOT1`-`SLOT9` | 1-9 |
| `SLOT0` | 10 |

---

## Important Behaviour & Maintenance Notes

1. **Server-Authoritative UI:** Local UI only shows drag visuals; actual inventory changes wait for server `InventoryChanged` event. No local `BagLoad`/`HotbarLoad` on drop.

2. **Drag Loop:** `MouseDown` runs a `while isDraggingItem do task.wait() end` loop — blocks until `MouseUp` clears `isDraggingItem`.

3. **Skill vs Item Distinction:** Skills use `Name` as ID (Tool name), Items use `UID`. `UseItem`/`MouseUp` detect via `skills` array search.

4. **Slot Mapping:** `SLOT0` = slot 10. Hotbar frames named `SLOT1`-`SLOT9`, `SLOT0`.

5. **Category Folders:** Bag UI expects `ScrollingFrame[category].Bag` where category = `ItemInfo.Type` or "Items".

6. **Skill Bag Parent:** Falls back to `ScrollingFrame.Skills.Bag` or `ScrollingFrame` if no Skills folder.

7. **No Local State Persistence:** On drop, waits for server `InventoryChanged` — no optimistic UI update.

8. **Hover State:** `HoverFrameChange` tracks `currentFrameBeingHoveredOn` for drag source detection.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]]
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]]
- [[codebase/src/ReplicatedStorage/Events/InventoryEvent|InventoryEvent]]
- [[codebase/src/ReplicatedStorage/Events/AccessoryEvent|AccessoryEvent]]