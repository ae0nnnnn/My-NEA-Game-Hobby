---
title: InventoryManager
tags: [server, module, inventory, items, backpack, world-drops, stacking]
sourceRefs: [src/ServerStorage/Modules/Other/InventoryManager.lua]
lastReviewed: 2026-11-23
---

# InventoryManager

**Path:** `src/ServerStorage/Modules/Other/InventoryManager.lua`

## Overview

InventoryManager handles **server-side inventory operations**: adding/removing items, world drops (with bobbing physics), stacking logic, orphaned items (items on ground), and inventory loading. It bridges `DataManager` (profile data) with `Backpack` (Tool puppets) and world `ActiveItems` folder.

**Role:** Inventory operations authority. Called by `WeaponsServer`, `DataManager`, `PLR.LoadInventory`, and world interaction systems.

**Systems interacted with:**
- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]] — profile data, item payloads, UID lookup
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — player runtime object, `GetPLRFromPlayer`
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]] — item stats, stackability, max stack
- [[codebase/src/ServerScriptService/Data/Template|Template]] — `ItemData` type definition
- `Events.InventoryEvent` — client sync (`InventoryChanged`)
- `workspace.ActiveItems` — world-dropped items (bobbing MeshParts)
- `RS.Tools` / `RS.Models.Items` — Tool templates (Backpack) and MeshPart models (world drops)
- `CollectionService` — "Item" tag for world items

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Modules, events, Tools/Models |
| `ServerScriptService` | Service | `game:GetService("ServerScriptService")` | DataManager, Template |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | PLR, ServerTypes |
| `CollectionService` | Service | `game:GetService("CollectionService")` | "Item" tag |
| `TweenService` | Service | `game:GetService("TweenService")` | Bobbing pulse animation |
| `DataManager` | Module | `ServerScriptService.Data.Modules.DataManager` | Profile data, UID operations |
| `PLR` | Module | `SS.Modules.Objects.plr` | Player runtime object |
| `ServerTypes` | Module | `SS.Modules.ServerTypes` | `PLR` type |
| `ItemInfo` | Module | `RS.Modules.Dictionaries.ItemInfo` | Item stats, stackability |
| `Template` | Module | `ServerScriptService.Data.Template` | `ItemData` type |
| `InventoryEvent` | RemoteEvent | `RS.Events.InventoryEvent` | Client sync |

---

## Internal State

| Name | Type | Description |
|------|------|-------------|
| `OrphanedItems` | `table<string, Template.ItemData>` | Items currently on ground (world drops), keyed by UID. Includes bobbing MeshParts in `workspace.ActiveItems`. |

---

## Constants

| Constant | Value | Description |
|----------|-------|-------------|
| `VFX_GROUP` | `"VFX_Models"` | Collision group for dropped items (non-collidable with characters). |
| `PILE_RADIUS` | `8` studs | Radius to search for existing pile to merge stackable drops. |
| `BOB_HEIGHT` | `0.25` | Bobbing amplitude. |
| `BOB_SPEED` | `0.9` | Bobbing frequency (~7s cycle). |
| `DESPAWN_TIME` | `300s` (5 min) | Orphaned item cleanup timeout. |

---

## Functions

### AddItem(plr, payload)

**Purpose:** Add item to player's inventory from a payload (e.g., quest reward, purchase).

**Parameters:**
- `plr` (Player)
- `payload` (DataManager.ItemPayload) — `{ Name, Count?, ... }`

**Execution Flow:**
1. `PLR.GetPLRFromPlayer(plr)` → returns if nil.
2. `DataManager.AddItemData(obj, payload)` → creates `ItemData` with UID, returns entry.
3. Finds template in `ItemFolder` (RS.Tools.Items) by `payload.Name`.
4. Clones template → Tool puppet:
   - `Name = entry.UID`
   - Attributes: `BaseName`, `Count`
   - Destroys ValueBase children: `slotIn`, `ToolType`, `TrueName`, `AccessoryType`
5. Parents to `Backpack`.
6. `InventoryEvent:FireClient(plr, "InventoryChanged", obj.Data.Inventory, obj.Data.Accessories)`.

**Returns:** `nil` (side-effect only).

---

### AddOrphanItem(plr, uid) → Template.ItemData?

**Purpose:** Pick up an orphaned world item (from `OrphanedItems`) into inventory. Handles stacking logic.

**Parameters:**
- `plr` (Player)
- `uid` (string) — Orphaned item UID.

**Execution Flow:**
1. Validates `uid`, gets PLR object.
4. Checks `OrphanedItems[uid]` exists.
5. **Bound Check:** If `IsBound` and `BoundUserId ~= plr.UserId` → deny.
6. **Duplicate Check:** `DataManager.FindItembyUID(obj, uid)` → deny if already in inventory.
7. **Stacking Logic (Stackable items):**
   - Gets `ItemInfo` for `stored.Name`.
   - Validates `MaxStack`.
   - Searches inventory for existing stack of same name:
     - If found AND has space (< MaxStack) → adds to existing stack:
       - Updates `targetEntry.Count`
       - Updates puppet's `Count` attribute
       - If partial pickup (stored count > space) → reduces `stored.Count`, updates world MeshPart attribute, keeps `OrphanedItems[uid]`
       - Else → removes from `OrphanedItems`
     - If found BUT no space → deny.
     - If no existing stack → falls through to non-stackable path.
8. **Non-Stackable / First Stack:**
   - `stored.Location = DataManager.FirstFreeHotBarSlot(obj) or -1`
   - Inserts into `obj.Data.Inventory`
   - Removes from `OrphanedItems`
   - Creates new Tool puppet in Backpack (same as `AddItem`)
9. `InventoryEvent:FireClient(plr, "InventoryChanged", ...)`.

**Returns:** `Template.ItemData` (the added entry) or `nil`.

---

### RemoveItem(obj, uid) → boolean

**Purpose:** Remove item from inventory by UID.

**Parameters:**
- `obj` (PLR) — Player runtime object.
- `uid` (string) — Item UID.

**Execution Flow:**
1. `DataManager.FindItembyUID(obj, uid)` → returns if not found.
2. Removes from `obj.Data.Inventory` (table.remove).
3. Destroys Tool puppet in `Backpack` (by UID name).
4. Destroys Tool in character (if equipped/held).
5. Returns `true`.

---

### DropItem(obj, uid, count)

**Purpose:** Drop item from inventory to world (creates bobbing MeshPart in `ActiveItems`).

**Parameters:**
- `obj` (PLR)
- `uid` (string) — Item UID.
- `count` (number?) — Amount to drop (default 1, clamped to entry count).

**Execution Flow:**
1. `FindItembyUID` → returns if not found or `IsBound`.
2. `ItemInfo.getStats(entry.Name)` → returns if `Type == "Skill"` (skills non-droppable).
3. Validates character, HRP.
4. `count = clamp(floor(count or 1), 1, entry.Count)`.
5. **Partial vs Full Drop:**
   - If stackable AND `count < entry.Count` → partial:
     - `entry.Count -= count`
     - `dropCount = count`
     - `dropUID = GenerateGUID()`
     - Updates puppet/held `Count` attribute.
   - Else → full drop:
     - `dropCount = entry.Count`
     - `dropUID = entry.UID`
6. **Pile Merge (Stackable):**
   - Searches `ActiveItemFolder` for "Item"-tagged parts within `PILE_RADIUS` (8 studs) of drop position (HRP * CFrame(0,0,-5)).
   - If same name AND combined count ≤ `MaxStack` → merges:
     - Increments `orphan.Count`
     - Pulses pile size via TweenService (1.08x → 1x over 0.18s)
     - Removes from inventory if full drop.
     - Fires `InventoryChanged`.
     - Returns early.
7. **Spawn New Bobbing Item:**
   - Creates `stored` `ItemData` with `dropUID`, `dropCount`, copies `Stat_Rolls`, `Modifiers`, `ArtefactType`, `IsBound`, `BoundUserId`.
   - Stores in `OrphanedItems[dropUID]`.
   - Clones MeshPart from `ItemModelFolder` (Models.Items):
     - `Name = dropUID`
     - Attributes: `Count`, `BaseName`
     - `CollisionGroup = VFX_GROUP`
     - Wraps in Model with Highlight (white outline, 0.5 transparency)
     - Scales to 0.65
     - `CustomPhysicalProperties(0.3, 1, 0, 1, 0)` (light, bouncy)
     - CFrame: HRP * CFrame(0,0,-5)
     - Tagged "Item" via CollectionService
     - Anchored, CanCollide=false, CanTouch=true, CanQuery=true
   - **Bobbing Animation:** Heartbeat connection → `CFrame = startCF * CFrame.new(0, sin(tick()*BOB_SPEED)*BOB_HEIGHT, 0)`
   - **Despawn:** 300s (5 min) task.delay → disconnects bobbing, removes from `OrphanedItems`, destroys MeshPart.
8. **Cleanup:**
   - Full drop: `RemoveItem(obj, uid)`
   - Partial: Unequips tool (hum:UnequipTools), destroys held tool.
9. `InventoryEvent:FireClient(plr, "InventoryChanged", ...)`.

---

### LoadInventory(plr)

**Purpose:** Load saved inventory into Backpack on character spawn.

**Parameters:** `plr` (Player)

**Execution Flow:**
1. Validates character, backpack, current slot.
2. Gets `profile.Data[CurrentSlot].Inventory`.
3. For each `entry` in inventory:
   - If puppet exists in Backpack (by UID) → updates attributes (`BaseName`, `Count`), cleans ValueBase children.
   - Else clones template from `ToolBox` (RS.Tools — includes Skills) → sets UID, attributes, cleans children → parents to Backpack.
   - Warns if template missing.
4. **Skills:** Same process for `slotData.Skills` → clones from `ToolBox` by skill name.
4. Gets PLR object → `InventoryEvent:FireClient(plr, "InventoryChanged", obj.Data.Inventory, obj.Data.Skills)`.

**Note:** Comment explains contract is `(Inventory, Skills)` — Accessories used to clobber Skills when Hat was nil (shape check bug).

---

## Important Behaviour & Maintenance Notes

1. **UID Generation:** Uses `HttpService:GenerateGUID(false)` (random). TODO: "make causal UIDs rather than random num concatenation."

2. **Tool Puppet Pattern:** Inventory items represented as Tool clones in Backpack. UID = Tool name. Attributes: `BaseName`, `Count`. Cleanup destroys `slotIn`, `ToolType`, `TrueName`, `AccessoryType` ValueBases.

3. **Stacking Logic:**
   - Stackable: merges into existing stack if space, else new stack.
   - Partial pickup from world leaves remainder in `OrphanedItems`.
   - Pile merge on drop: searches nearby "Item"-tagged parts, merges if same name + space.

4. **World Drops (OrphanedItems):**
   - MeshPart with bobbing animation (Heartbeat, sin wave).
   - Highlight outline for visibility.
   - 5-minute despawn timer (cleanup).
   - `VFX_GROUP` collision group (non-collidable with characters).

5. **Bound Items:** `IsBound` + `BoundUserId` prevents trading/dropping by others.

5. **Skill Items:** `Type == "Skill"` items cannot be dropped (early return in `DropItem`).

6. **Template Sources:**
   - Inventory items: `ItemFolder` (RS.Tools.Items)
   - Skills: `ToolBox` (RS.Tools — broader, includes skills)
   - World models: `ItemModelFolder` (Models.Items)

7. **InventoryChanged Sync:** Fires `InventoryEvent` with `(Inventory, Skills)` — fixed bug where Accessories clobbered Skills when Hat was nil.

8. **TODOs:**
   - Causal UIDs (not random GUIDs).
   - Item type system (instead of direct DataManager calls).

---

## Related Pages

- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]]
- [[codebase/src/ServerScriptService/Data/Template|Template]]
- [[codebase/src/ReplicatedStorage/Events/InventoryEvent|InventoryEvent]]
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]]
- [[codebase/src/ReplicatedStorage/Modules/InventoryUI|InventoryUI]]