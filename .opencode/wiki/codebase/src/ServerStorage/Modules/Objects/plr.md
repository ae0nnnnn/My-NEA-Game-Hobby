---
title: PLR Object
tags: [server, module, object, player, combat, movement, element, stats]
sourceRefs: [src/ServerStorage/Modules/Objects/plr.lua]
lastReviewed: 2026-11-23
---

# PLR Object

**Path:** `src/ServerStorage/Modules/Objects/plr.lua`

## Overview

PLR (Player Runtime Object) is the **central server-side player combat/movement object**. It owns the player's data reference, element module, movement object, stats, skills, talents, and intent. Created on player join/slot select (`plr.new`), cleaned up on leave/respawn/slot change (`Cleanup`/`Destroy`), and provides element swapping (`ChangeElement`). It's the backbone that ties together data, combat, movement, elements, and accessories.

**Role:** Per-player server authority. Single instance per player (stored in `playertoPLR[Player]`). Retrieved via `plr.GetPLRFromPlayer(Player)`.

**Systems interacted with:**
- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]] — profile data, slot data, element persistence
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — client movement state machine (server mirror)
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]] — skill ownership, cooldowns
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]] — skill cooldowns
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — combat actions, cleanup
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]] — combat state registry
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] — Mode1/Mode2 transforms
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] — parry state
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — stats, mobility, weapon swap, combat states
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]] — accessory equip/cleanup
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — (via element) passive hooks
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] — stat scaling, max resources, PvE bonus
- Element modules (Time, Astral, etc.) — `Innate`, `Destory`, skill methods (Z/X/C/R/V)

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Modules, MovementObj |
| `PhysicsService` | Service | `game:GetService("PhysicsService")` | Collision groups |
| `ServerScriptService` | Service | `game:GetService("ServerScriptService")` | DataManager |
| `Workspace` | Service | `game:GetService("Workspace")` | Characters folder |
| `DataManager` | Module | `ServerScriptService.Data.Modules.DataManager` | Profile data |
| `Movement` | Module | `RS.Modules.Movement.Objects.Movement` | MovementObj |
| `ServerTypes` | Module | `SSModules.ServerTypes` | `PLR` type alias |
| `AccessoryManager` | Module | `SSModules.Other.AccessoriesManager` | Accessories |
| `CombatData` | Module | `SSModules.Combat.Data.CombatData` | Combat state |
| `HelpfulModule` | Module | `SSModules.Other.Helpful` | Stats, mobility, weapon |
| `StatFormulas` | Module | `RSModules.Other.StatFormulas` | Scaling, maxes |
| `CombatHelper` | Module | `SSModules.Combat.CombatHelper` | Combat actions |
| `ModeModule` | Module | `SSModules.Combat.Mode_Module` | Transforms |
| `ParryModule` | Module | `SSModules.Parrying` | Parry state |
| `SkillMasterController` | Module | `SSModules.Combat.SkillMasterController` | Skills |
| `CooldownManager` | Module | `SSModules.Combat.CooldownManager` | Cooldowns |
| `ElementModules` | Folder | `SSModules.Combat.SkillMasterController.Movesets` | Element modules (Time, Astral, etc.) |

---

## PLR Structure (Fields)

| Field | Type | Description |
|-------|------|-------------|
| `IsReady` | boolean | Set true after construction complete. |
| `HasMoved` | boolean | First movement flag (clears Iframes, destroys init Highlight). |
| `Highlight` | Highlight? | Green init highlight (destroyed on first move). |
| `Player` | Player | Roblox Player instance. |
| `Data` | table | Current slot data (`profile.Data[Slot]`). |
| `GlobalData` | table | General data (`profile.Data.GENERAL`). |
| `Settings` | table | Slot settings (keybinds, etc.). |
| `Party` | any? | Party reference (nil initially). |
| `FirstName` | string | — |
| `LastName` | string | — |
| `Character` | Model | Player character (parented to `Workspace.Characters`). |
| `CurrentSlot` | string | Slot key (e.g., "SLOT_1"). |
| `HairColor` | Color3 | From appearance data. |
| `Element` | Module | Element module (Time, Astral, etc.) — **shared module, no `.new()`**. |
| `MovementObj` | MovementObj | Server mirror of client movement object. |
| `Intent` | string | Current combat intent ("None", "Swing", etc.). |
| `Talents` | table | Talent data (empty initially). |
| `Skills` | table | Skill data (empty initially). |
| `Stats` | table | `{VIT, END, STR, SPT, DEX, AGL, WPN}` — mirrored to character attributes. |

---

## Collision Groups

| Group | Purpose |
|-------|---------|
| `Characters` | Player character parts. |
| `VFX_Models` | VFX models. |
| **Interaction** | `Characters` vs `VFX_Models` = non-collidable. |

**Setup:** `GroupSeter(char)` applies `CHAR_GROUP` to all BaseParts (existing + `DescendantAdded`).

---

## Functions

### LoadCharacterAppearance(plr) — Local

**Purpose:** Apply accessories, race accessories, skin tone.

**Execution Flow:**
1. Sets `Humanoid.DisplayDistanceType = None`.
2. Creates `Accessories` folder with `Welds` subfolder.
3. Equips accessories from `plr.Data.Accessories` via `AccessoryManager.EquipAccessory`.
4. Loads race accessories via `AccessoryManager.LoadRaceAccessories`.
5. Applies skin tone from `plr.Data.Appearance.Skin_Tone` (hex → BrickColor) to all BodyColors.

---

### SetupStats(plr) — Local

**Purpose:** Initialize combat stats (Health, Mana, MF, Stamina) from data + level bonus, wire attribute change sync.

**Level Bonus:** `floor(Level / 5)` → +3 Mana/MF per 5 levels, +5 Health per 5 levels, +3 Stamina per 5 levels.

#### SPT (Spirit) → Mana + MF
- `sync()`: `SPT = GetStat(char, "SPT")`, `END = GetStat(char, "END")` → `MaxMana = MaxMana(SPT) + levelBonus*3`, `MaxMF = MaxMF(SPT, END) + levelBonus*3`.
- Sets `MaxMana`, `Mana`, `MaxMF`, `MF` attributes.
- **On SPT change:** `sync()`, preserves current Mana/MF if `InCombat`.
- **On StatMult change:** `sync()`, preserves Mana if `InCombat`, clamps MF to new MaxMF.

#### Health (VIT)
- `sync()`: `VIT = GetStat(char, "VIT")` → `hum.MaxHealth = MaxHealth(VIT) + levelBonus*5`, `hum.Health = MaxHealth`.
- **On VIT/StatMult change:** `sync()`.
- **Low Health Monitor:** `HealthChanged` → if `Health <= MaxHealth * 0.25` → `IsLow=true`, `Helpful.ResetMobility`; else `IsLow=false`, `ResetMobility`.

#### Stamina (END)
- `sync()`: `END = GetStat(char, "END")` → `MaxStamina = MaxStamina(END) + levelBonus*3`.
- Sets `MaxStamina`, `Stamina` attributes.
- **On END/StatMult change:** `sync()`, preserves Stamina if `InCombat`.

#### Base Stats Mirror
- Copies `plr.Data.STAT_POINTS` → `plr.Stats[stat]` + `char:SetAttribute(stat, value)`.
- Sets `Level`, `PveDmgBonus` (from `StatFormulas.PveDmgBonus(level)`).

---

### SetupStates(plr) — Local

**Purpose:** Initialize combat state attributes on character.

**Attributes Set:**
| Attribute | Value |
|-----------|-------|
| `CurrentWeapon` | `"Bare_Fists"` (TODO: from data when Resonators added) |
| `Element` | `plr.Element.Name` |
| `InCombat` | `false` |
| `MF` | `0` |
| `Blocking` | `0` |
| `Karma` | `0` |
| `StatMult` | `1` |
| Combat states | via `Helpful.EnsureCombatStates(char)` |

---

### plr.new(Player, Slot) → PLR

**Constructor:** Creates player runtime object.

**Execution Flow:**
1. Builds base table with defaults, `setmetatable(self, plr)`.
2. Waits for `DataManager.Profiles[Player]` (loops until ready).
3. `self.MovementObj = Movement.new(Player)` — waits for `IsReady`.
4. Loads `Data`, `GlobalData`, `Settings` from profile.
5. Parents character to `Workspace.Characters` if needed.
6. Restores `LastLocation` CFrame to HRP if exists.
7. Creates green init `Highlight` ("InitializeHighlight").
6. Sets `CurrentSlot` attribute.
7. Computes `HairColor` from appearance data.
8. **Element Load (A2 refactor):** `require(ElementModules[target])` — shared module, no `.new()`. Defaults to Time if missing.
9. Calls `LoadCharacterAppearance`, `SetupStats`, `SetupStates`.
10. If `Element.Innate` exists → `Element:Innate(char)`.
11. `Helpful.ResetMobility(char)`, `GroupSeter(char)`.
12. Disables `CanTouch`/`CanQuery` on accessory BaseParts.
13. `Helpful.ChangeWeapon(Player, char, Torso)` — equips starting weapon.
14. Stores in `playertoPLR[Player]`, `IsReady = true`.

**Returns:** `PLR` object.

---

### Cleanup(self) — Instance Method

**Purpose:** Teardown all per-player systems. Called from `Destroy`, `PlayerInit` (CharacterAdded), `ChangeElement` (forced respawn). **Idempotent** — `_cleaned` guard ensures exactly once.

**Execution Flow (Order Matters):**
1. **Element teardown FIRST** (while char + element intact): `Element:Destory(char)` if exists.
2. `AccessoryManager.CleanupForPlayer(Player)`.
3. `MovementObj:Destroy()` (pcall).
4. **Combat/Mode/Parry/Skill/Cooldown cleanup** via `ClearForPlayer(Identifier)`:
   - `CombatData.ClearForPlayer`
   - `CombatHelper.CleanupForPlayer`
   - `ModeModule.CleanupForPlayer`
   - `ParryModule.CleanupForPlayer`
   - `SkillMasterController.CleanupForPlayer`
   - `CooldownManager.ClearForPlayer`
5. `playertoPLR[Player] = nil`.

---

### Destroy(self) — Instance Method

**Purpose:** Full destroy — saves location, calls Cleanup, destroys character, clears table.

**Execution Flow:**
1. If character + HRP + Data: saves `HRP.CFrame` components to `Data.LastLocation`.
2. `self:Cleanup()`.
3. `pcall(Character:Destroy())`.
4. `table.clear(self)`, `table.freeze(self)`.

---

### ChangeElement(self, newElementName) → boolean

**Purpose:** Swap player's element at runtime, persist, force respawn to rebuild.

**Load-Bearing Order (Commented):**
1. Destroy OLD element while char exists (idempotent — Cleanup called again by respawn).
2. Write profile **BEFORE** respawning — `PlayerInit` reads `profile.Data[slot].Element` on `CharacterAdded`.
3. `LoadCharacter` → `CharacterAdded` → old PLR `Cleanup` → new `plr.new` reads new element → `SetupStates` writes Element attribute → `Innate` fires.

**Validation:**
- Must be real ModuleScript in `ElementModules` (not `_Template`).
- Cannot change while `InCombat == true`.
- Cannot change if `self._cleaned` (already cleaning up).
- No-op if already equipped.

**Execution Flow:**
1. `Element:Destory(char)` if exists.
2. `DataManager.ChangeElemment(Player, newElementName)` (writes profile).
3. `Player:LoadCharacter()` (triggers respawn pipeline).
4. Returns `true` (respawn kicked off). **Does NOT wait for new PLR** — `Cleanup` clears `playertoPLR`. Re-fetch with `GetPLRFromPlayer` after.

---

### GetPLRFromPlayer(Player) → PLR?

**Static:** Returns `playertoPLR[Player]` or `nil` + warn.

---

### IncreaseStat(self, statName, amount?)

**Purpose:** Increment stat in profile data.

**Execution:** `Data.STAT_POINTS[statName] += amount or 1`.

---

### LevelUp(self)

**Purpose:** Level up player, grant skill points, refresh attributes.

**Execution Flow:**
1. `Data.Level += 1`, `Data.SkillPoints += 2`.
2. If char: `char:SetAttribute("Level", Level)`, `char:SetAttribute("PveDmgBonus", PveDmgBonus(Level))`.
3. **LevelUp VFX:** Disabled (ByteNet migration — no LevelUp effect asset). Comment shows re-enable pattern with real Instance effect.

---

### EquipAccessory / UnequipAccessory

**Purpose:** Proxy to `AccessoryManager` (DataManager updates commented out).

---

### FirstMovement(self)

**Purpose:** Called on first movement input — clears Iframes, destroys init Highlight.

**Execution Flow:**
1. `HasMoved = true`.
2. `char:SetAttribute("Iframes", false)`.
3. Destroys `Highlight` if exists.

---

## Important Behaviour & Maintenance Notes

1. **Element Modules Are Shared (A2 Refactor):** `require(ElementModules[target])` — no `.new()`. Element modules are plain modules with `Innate`, `Destory`, `Z/X/C/R/V` methods. State stored on PLR/character, not in module.

2. **Cleanup Idempotency:** `_cleaned` guard + `Destory` idempotent. Called from 3 places: `Destroy`, `PlayerInit` (CharacterAdded), `ChangeElement` (respawn). Single hook covers leave, slot-change, element-swap.

3. **ChangeElement Load-Bearing Order:**
   - Element destroy FIRST (while char exists).
   - Profile write BEFORE respawn (PlayerInit reads it).
   - Respawn triggers full rebuild via PlayerInit.

4. **Stat Sync Preserves In-Combat Resources:** On stat/StatMult change, `sync()` recomputes maxes but preserves current Mana/MF/Stamina if `InCombat`. Prevents resource flicker mid-fight.

5. **Low Health IsLow Gate:** `HealthChanged` monitors 25% threshold → `IsLow` attribute + `ResetMobility`. Used by walk cycles (IsLow anims) and combat gates.

6. **PvE Bonus Refresh:** `LevelUp` updates `PveDmgBonus` attribute (otherwise spawn-time only, goes stale mid-session).

7. **Profile Data Aliasing:** `self.Data` = `profile.Data[slot]`. New PLR after respawn uses SAME table. Changes persist across respawns.

8. **Slot Hardcode:** `DataManager.ChangeElemment` resolves slot from `CurrentSlot` attribute; `PlayerInit` hardcodes `SLOT_1`. Both SLOT_1 today — if slots become real, fix the hardcode.

9. **MovementObj Server Mirror:** Created in `plr.new`, destroyed in `Cleanup`. Server reads `MovementObj.IsActing/States` for validation (CombatHelper, MovementValidator).

10. **Combat/Mode/Parry/Skill/Cooldown All Cleared:** `Cleanup` calls `ClearForPlayer` on all. Ensures no stale state on respawn/slot-change.

---

## Related Pages

- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]]
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]]
- Element modules (Time, Astral, etc.)