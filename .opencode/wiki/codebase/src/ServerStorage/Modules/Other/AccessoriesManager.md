---
title: AccessoriesManager
tags: [server, module, accessories, cosmetics, race, welds, hair]
sourceRefs: [src/ServerStorage/Modules/Other/AccessoriesManager.lua]
lastReviewed: 2026-11-23
---

# AccessoriesManager

**Path:** `src/ServerStorage/Modules/Other/AccessoriesManager.lua`

## Overview

AccessoriesManager handles **equipped accessories** (hats, faces, torsos, legs, rings, artefacts, collars) and **race cosmetics** (horns, ears, tails). It manages Motor6D welds from `ReplicatedStorage.Welds.Accessories`, accessory animations, hair mesh loading via `InsertService`, and race-specific body geometry from `RaceInfo`.

**Role:** Cosmetic/accessory authority. Called by `PLR.LoadCharacterAppearance`, `WeaponsServer` (equip/unequip), `PLR.ChangeElement`.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — `LoadCharacterAppearance`, `EquipAccessory`, `UnequipAccessory`, `LoadRaceAccessories`
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `ChangeWeapon` (calls EquipAccessory for Torso)
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]] — `EquipSlot` / `AccessoryType` for accessory classification
- [[codebase/src/ServerStorage/Modules/Dictionaries/RaceInfo|RaceInfo]] — `PhysicalTraits` for race cosmetics
- `ReplicatedStorage.Models.Items.Accessories` — accessory models
- `ReplicatedStorage.Welds.Accessories` — Motor6D weld templates (with C0 offsets)
- `ReplicatedStorage.Animations.Accessories` — accessory-specific animations
- `Events.AccessoryEvent` — client animation refresh ("RefreshAnimations")
- `InsertService` — hair asset loading (roblox catalog IDs)

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Models, Welds, Animations, Events |
| `InsertService` | Service | `game:GetService("InsertService")` | Hair asset loading |
| `Players` | Service | `game:GetService("Players")` | Player lookup |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `ServerTypes` | Module | `SS.Modules.ServerTypes` | PLR type |
| `ItemInfo` | Module | `SS.Modules.Dictionaries.ItemInfo` | EquipSlot/AccessoryType |
| `RaceInfo` | Module | `SS.Modules.Dictionaries.RaceInfo` | PhysicalTraits per race |
| `Models` | Folder | `RS.Models` | Accessories folder |
| `Welds` | Folder | `RS.Welds` | Accessories weld templates |
| `Events` | Folder | `RS.Events` | AccessoryEvent |
| `Tool_Folder` | Folder | `RS.Tools` | AccessoriesTools |

---

## Internal State

| Table | Key | Description |
|-------|-----|-------------|
| `AcessoryWelds` | `Player -> { [AccessoryType]: Motor6D, Race: { [PartName]: { Motor6D } } }` | Active welds per player. `Race` sub-table stores race cosmetic welds by body part. |
| `AccessoryAnims` | `Player -> AnimationTrack` | Currently playing accessory animation (one at a time). |
| `warnedRaceIssues` | `string -> true` | Dedupe keys for race accessory warnings (once per session). |

---

## Asset Structure

### Equipped Accessories (Accessory Instances)
- **Location:** `char.Accessories` (Folder) with `Welds` subfolder.
- **Source:** `RS.Models.Items.Accessories` (Accessory instances with Handle).
- **Welds:** `RS.Welds.Accessories[accessoryName]` (Motor6D with C0 offset).
- **Animations:** `RS.Animations.Accessories[accessoryName]` (optional).

### Race Cosmetics (Bare MeshParts)
- **Location:** `char.RaceAccessories` (Folder) with `Welds` subfolder.
- **Source:** `RS.Models.Items.Accessories` (bare MeshParts, no Handle).
- **Welds:** `RS.Welds.Accessories[Item]` (Motor6D templates).
- **Data:** `RaceInfo.GetRaceInfo(species, isAnomaly).PhysicalTraits` → `{ [PartName]: { ItemNames } }`.

---

## Functions

### GetAccessory(accessoryName) → Accessory? (Local)

Clones accessory from `Models.Items.Accessories`. Returns `nil` + warn if missing.

---

### RequestHair(ID) → number? (Local)

Loads asset via `InsertService:LoadAsset(ID)`, validates it's Hair/Hat/Face, extracts `SpecialMesh.MeshId`. Returns `MeshId` or `nil`.

---

### ReturnAccessory(char, plr, OldAccessory) (Local)

Destroys old accessory, clears weld's `Part1`. Uses `ItemInfo.getStats(OldAccessory.Name).EquipSlot` or `AccessoryType` attribute for type.

---

### DestoryAccessory(char, name) (Local)

Destroys accessory by name in character.

---

### Part0Finder(char, accessoryType) → BasePart? (Local)

Maps accessory type to R6 body part:
| Type | Part0 |
|------|-------|
| Hat | Head |
| Face | Head |
| Torso | Torso |
| Legs | Right Leg |
| Rings | Left Arm |
| Artefacts | Torso |
| Collar | Torso |
| Other | nil |

---

### LoadHairMesh(ID, colour) → SpecialMesh

Creates `SpecialMesh` with `MeshId` from `RequestHair` and `BrickColor` from colour. **Note:** Does not parent/return the mesh — incomplete?

---

### EquipAccessory(char, accessoryName)

**Purpose:** Equip an accessory by name.

**Execution Flow:**
1. Gets player, humanoid, LeftLeg.
2. `GetAccessory(accessoryName)` → clones from `Models.Items.Accessories`.
3. `accssoryType = ItemInfo.getStats(accessoryName).EquipSlot` or `AccessoryType` attribute.
4. Parents accessory to `char.Accessories`.
5. Ensures `AcessoryWelds[plr]` and `AcessoryWelds[plr][accssoryType]` exist (clones weld template from `WeldsFolder`).
5. **Swap Logic:** If weld already has `Part1` → `ReturnAccessory` (destroys old, clears weld).
6. Sets weld `Part0 = Part0Finder(char, accssoryType)`.
7. **Special Cases:**
   - **Legs:** Finds `AcessoryPair` child, sets its weld `Part0 = LeftLeg`, `Part1 = AcessoryPair`.
   - **Torso:** Finds `LeftSeleve`/`RightSeleve` children, sets their welds to Left/Right Arm.
8. Sets weld `Part1 = accessory`, `C0` from template.
9. `AccessoryEvent:FireClient(plr, "RefreshAnimations")` — client walk cycle refresh.
10. If animation exists in `AccessoryAnimations` → loads, plays, stores in `AccessoryAnims[plr]`.
11. `DestoryAccessory(char, accessoryName)` — removes any loose copy by name.

---

### UnequipAccessory(char, accessoryName)

**Purpose:** Unequip accessory, return to backpack (handled by caller).

**Execution Flow:**
1. Finds accessory in `char.Accessories`.
2. `ReturnAccessory(char, plr, accessory)` — destroys, clears weld.
3. `AccessoryEvent:FireClient(plr, "RefreshAnimations")`.

---

### LoadRaceAcessories(PLR)

**Purpose:** Load race-specific cosmetic body geometry (horns, ears, tail) from `RaceInfo`.

**Execution Flow:**
1. Validates PLR, character, player, race (`PLR.Data.Sub_Race`).
2. `RaceInfo.GetRaceInfo(Race, PLR.Data.IsAnomaly)` → `info` with `PhysicalTraits`.
3. Ensures `AcessoryWelds[plr].Race` structure.
4. Creates/uses `char.RaceAccessories` folder with `Welds` subfolder.
5. Iterates `info.PhysicalTraits`:
   - Validates `Items` is table (warns once on malformed).
   - For each `Item`:
     - Skips `"None"`.
     - Finds `modelTemplate` in `AccessoriesFolder` (warns once if missing).
     - Finds `weldTemplate` in `WeldsFolder` (warns once if missing).
     - Validates `bodyPart = char[PartName]` exists (R6 part names: Head, Torso, etc.).
     - Clones model → determines `attachPart`:
       - If model is BasePart → uses directly (race assets are bare MeshParts).
       - Else finds `BasePart` child or `Handle`.
     - Clones weld template → sets `Part0 = bodyPart`, `Part1 = attachPart`, `C0` from template.
     - Parents model to `raceFolder`, weld to `raceWelds`.
     - Stores weld in `AcessoryWelds[plr].Race[PartName]`.

**Key Differences from Equipped Accessories:**
- Race assets are **bare MeshParts** (no Handle, no Accessory instance).
- Live in `char.RaceAccessories` (separate folder).
- Welds stored in `AcessoryWelds[plr].Race[PartName]` array (multiple per body part).
- Physics defaults kept (mass-normalized wallrun/knockback systems handle it).
- **Dedupe Warnings:** `warnRaceIssueOnce` prevents log spam for missing models/welds/parts.

---

### cleanup(plr) / CleanupForPlayer(plr)

**Purpose:** Clean up player's welds and animations on leave/respawn.

**Execution Flow:**
- `AcessoryWelds[plr] = nil`
- `CleanupForPlayer`: Also stops `AccessoryAnims[plr]` if playing, nils it.

---

## Race Accessory Data Flow

```
RaceInfo.GetRaceInfo(species, isAnomaly)
  → { PhysicalTraits = { [PartName] = { ItemName, ... } } }
    → For each PartName (Head, Torso, etc.):
      → For each ItemName:
        → modelTemplate = AccessoriesFolder:FindFirstChild(ItemName) (MeshPart)
        → weldTemplate = WeldsFolder:FindFirstChild(ItemName) (Motor6D)
        → bodyPart = char[PartName]
        → attachPart = modelTemplate (or Handle child)
        → Clone model + weld → Parent to RaceAccessories/RaceAccessories.Welds
        → Store weld in AcessoryWelds[plr].Race[PartName]
```

---

## Important Behaviour & Maintenance Notes

1. **Two Accessory Systems:** Equipped (Accessory instances, `char.Accessories`) vs Race (bare MeshParts, `char.RaceAccessories`). Separate folders, separate weld tables.

2. **Weld Template Structure:** `RS.Welds.Accessories[accessoryName]` must exist with correct `C0`. Cloned per player.

3. **Special Cases (Equipped):**
   - **Legs:** Requires `AcessoryPair` child with own Weld → welds to Left Leg.
   - **Torso:** Requires `LeftSeleve`/`RightSeleve` children with `ExtraWeld` → weld to Left/Right Arm.

4. **Race Asset Conventions:**
   - Bare MeshParts (no Handle).
   - Model name = Item name.
   - Weld template name = Item name.
   - `PhysicalTraits` keyed by R6 part names (Head, Torso, Left Arm, Right Arm, Left Leg, Right Leg).

4. **Dedupe Warnings:** `warnRaceIssueOnce` keyed by `"model:"..Item`, `"weld:"..Item`, `"part:"..PartName..":"..Item`, `"norace:"..Race`, `"malformed:"..Race..":"..PartName`, `"nobasepart:"..Item`. Prevents log spam on repeated character loads.

5. **Physics Note (Comment):** Race cosmetic mass left at defaults. Wallrun force budget is mass-normalized (MaxAxesForce scales with AssemblyMass), knockback impulse is mass-scaled — stripping mass bought nothing.

6. **Animation Refresh:** `AccessoryEvent:FireClient("RefreshAnimations")` fired on equip/unequip → client walk cycle system reloads.

7. **Hair System:** `RequestHair` uses `InsertService` (catalog IDs). Validates asset is Hair/Hat/Face. Extracts `SpecialMesh.MeshId`. `LoadHairMesh` creates SpecialMesh but doesn't parent/return — appears incomplete.

8. **Cleanup:** `CleanupForPlayer` called from `PLR.Cleanup` (leave/respawn/slot-change). Nills weld tables, stops accessory anim.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/RaceInfo|RaceInfo]]
- [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer.server]]