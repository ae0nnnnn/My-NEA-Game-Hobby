---
title: PlayerInit.server
tags: [server, script, player, initialization, plr, inventory]
sourceRefs: [src/ServerScriptService/Pre-Loading/PlayerInit.server.lua]
lastReviewed: 2026-11-23
---

# PlayerInit.server

**Path:** `src/ServerScriptService/Pre-Loading/PlayerInit.server.lua`

## Overview

PlayerInit.server is the **player join/leave entry point**. It creates the PLR (Player Runtime Object) on character spawn, loads inventory, and cleans up on player leave. It's the bridge between ProfileStore data loading (done externally) and the runtime PLR object.

**Role:** Player lifecycle coordinator. Single script handling `PlayerAdded` → `CharacterAdded` → `PLR.new` → `InventoryManager.LoadInventory`, and `PlayerRemoving` → `PLR:Destroy()`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Players` | Service | `game:GetService("Players")` | Player events |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `PLRModule` | Module | `SSModules.Objects.plr` | PLR constructor/cleanup |
| `InventoryManager` | Module | `SS.Modules.Other.InventoryManager` | `LoadInventory` |

---

## Event Handlers

### PlayerAdded → CharacterAdded

**Execution Flow:**
1. `plr.CharacterAdded:Connect(function(char))`
2. `char:SetAttribute("Iframes", true)` — grants iframes on spawn (cleared by `PLR.FirstMovement` on first input).
3. `task.wait(0.01)` — brief yield (allows character to fully initialize?).
4. **Cleanup Old PLR:** `oldPLR = PLRModule.GetPLRFromPlayer(plr)` → if exists, `oldPLR:Cleanup()`.
   - Handles respawns/slot changes where old PLR persists.
5. **Create New PLR:** `obj = PLRModule.new(plr, "SLOT_1")` — hardcoded slot "SLOT_1".
   - `PLR.new` loads profile data, creates MovementObj, loads element, equips accessories, sets stats.
6. `task.wait(0.1)` — brief yield (allows PLR construction to complete?).
7. `InventoryManager.LoadInventory(plr)` — loads saved inventory into Backpack.
8. `print` confirmation with UserId and PLR object.

**Note:** Hardcoded `"SLOT_1"` — multi-slot support not yet implemented in init path.

---

### PlayerRemoving

**Execution Flow:**
1. `PLR = PLRModule.GetPLRFromPlayer(plr)`
2. If exists → `PLR:Destroy()`
   - Saves `LastLocation` (HRP CFrame)
   - Calls `Cleanup()` (element teardown, accessory cleanup, MovementObj destroy, combat/mode/parry/skill/cooldown cleanup, clears `playertoPLR`)
   - Destroys character
   - `table.clear(self)`, `table.freeze(self)`

---

## Important Behaviour & Maintenance Notes

1. **Iframes on Spawn:** `Iframes = true` set immediately on `CharacterAdded`. Cleared by `PLR.FirstMovement` when player first moves (called from `WeaponsServer.updateEvent` on first `CurrentMoveKey`).

2. **Old PLR Cleanup:** Critical for respawns — `CharacterAdded` fires on every spawn, so old PLR must be cleaned before creating new one. `Cleanup()` is idempotent (`_cleaned` guard).

3. **Hardcoded Slot:** `"SLOT_1"` used in `PLRModule.new(plr, "SLOT_1")`. Multi-slot character select not yet wired here.

4. **Inventory Load Timing:** `InventoryManager.LoadInventory` called after `task.wait(0.1)` — ensures PLR construction complete (MovementObj ready, element loaded).

5. **Profile Loading:** ProfileStore profile loading happens **externally** (not in this script). `DataManager.Profiles[plr]` must be populated before `CharacterAdded` fires. Likely loaded in `Data_Innit.server` or similar.

6. **PLR Destruction on Leave:** `PlayerRemoving` calls `PLR:Destroy()` which:
   - Saves last location (HRP CFrame → `Data.LastLocation`)
   - Full cleanup (element, accessories, movement, combat, cooldowns)
   - Destroys character
   - Clears and freezes PLR table

7. **No Error Handling:** No `pcall`/`xpcall` around PLR creation or inventory load. If ProfileStore data not ready, `PLR.new` will wait in `while true` loop for `DataManager.Profiles[Player]`.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]]
- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]]
- [[codebase/src/ServerScriptService/Pre-Loading/Data_Innit.server|Data_Innit.server]]
- [[codebase/src/ServerScriptService/Pre-Loading/AnimationPreloader.server|AnimationPreloader.server]]