---
title: WeaponsServer.server
tags: [combat, server, script, weapons, equip, block, parry, transform, movement-input]
sourceRefs: [src/ServerScriptService/Combat/WeaponsServer.server.lua]
lastReviewed: 2026-11-23
---

# WeaponsServer.server

**Path:** `src/ServerScriptService/Combat/WeaponsServer.server.lua`

## Overview

WeaponsServer.server is a **multi-purpose server handler** for four RemoteEvent channels: weapon equip/unequip, blocking/parry, mode transforms (Mode1/Mode2/Revert), and movement input key updates. It validates gates via `Helpful.CheckForAttributes` and delegates to specialized modules.

**Role:** Weapon/defense/transform input router. Consolidates four event channels into one script.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — `GetPLRFromPlayer`, `FirstMovement`
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `CheckForAttributes` gates
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]] — `EquipDebounce`
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] — Mode1/Mode2/Revert
- [[codebase/src/ServerStorage/Modules/Combat/EquipModule|EquipModule]] — Equip/Unequip weapon
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — Activate/Deactivate blocking
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] — ParryAttempt
- `Events.WeaponsEvent`, `Events.Blocking`, `Events.Tranform`, `Events.UpdateMovement` — RemoteEvents

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Events |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules (dual require) |
| `Events.WeaponsEvent` | RemoteEvent | `RS.Events.WeaponsEvent` | Equip/UnEquip |
| `Events.Blocking` | RemoteEvent | `RS.Events.Blocking` | Blocking/Parry |
| `Events.Tranform` | RemoteEvent | `RS.Events.Tranform` | Mode1/Mode2/Revert |
| `Events.UpdateMovement` | RemoteEvent | `RS.Events.UpdateMovement` | CurrentMoveKey |
| `PLR` | Module | `SS.Modules.Objects.plr` | GetPLRFromPlayer |
| `HelpfullModule` | Module | `SSModules.Other.Helpful` | CheckForAttributes |
| `Combat_Data` | Module | `SSModules.Combat.Data.CombatData` | EquipDebounce |
| `Mode_Module` | Module | `SSModules.Combat.Mode_Module` | Transforms |
| `PlrObjectService` | Module | `SSModules.Objects.plr` | GetPLRFromPlayer (duplicate) |
| `BlockModule` | Module | `ServerStorage.Modules.BlockModule` | Block/Parry |
| `ParryModule` | Module | `ServerStorage.Modules.Parrying` | ParryAttempt |
| `EquipModule` | Module | `ServerStorage.Modules.Combat.EquipModule` | Weapon equip |

---

## Event Handlers

### WeaponsEvent.OnServerEvent (Equip/UnEquip)

**Parameters:** `plr` (Player), `action` (string)

**Gate:** `Helpful.CheckForAttributes(char, true, true, true, true, nil, true, true, nil)` — checks Stun, Attacking, Swing, Block, (Dodge=nil), Cast, Ragdoll, Death, (nil).

**Execution Flow:**
1. If gate passes → returns.
2. **Equip:** `action == "Equip/UnEquip"` AND `not Equipped` AND `not EquipDebounce[plr]`:
   - `EquipModule.EquipWeapon(char)`
3. **Unequip:** `action == "Equip/UnEquip"` AND `Equipped` AND `not EquipDebounce[plr]`:
   - `EquipModule.UnequipWeapon(char)`

**Debounce:** `Combat_Data.EquipDebounce[plr]` prevents spam.

---

### BlockingEvent.OnServerEvent (Blocking/Parry)

**Parameters:** `plr` (Player), `action` (string)

**Pre-set:** `char:SetAttribute("HoldingBlock", action ~= "UnBlocking")` — tracks hold state for parry→block transition.

**Gate:** `Helpful.CheckForAttributes(char, true, false, true, nil, true, false, true, nil)` — checks Stun, (Attacking=false), Swing, (Block=nil), Dodge, Cast, Ragdoll, Death, (nil). **Attacking=false** allows parry during swing (feint-parry).

**Execution Flow:**
1. If gate passes → returns.
2. **Blocking:** `action == "Blocking"` → `BlockModule.ActivateBlocking(char)`
3. **UnBlocking:** `action == "UnBlocking"` AND `IsBlocking` → `BlockModule.DeactivateBlocking(char)`
4. **Parry:** `action == "Parry"` AND `not IsBlocking` AND `not Parrying` → `ParryModule.ParryAttempt(char)`

**Note:** Parry only works when not already blocking/parrying.

---

### TransformEvent.OnServerEvent (Mode1/Mode2/Revert)

**Parameters:** `plr` (Player), `action` (string)

**Gate:** `Helpful.CheckForAttributes(char, true, true, true, nil, true, true, true, nil)` — checks Stun, Attacking, Swing, (Block=nil), Dodge, Cast, Ragdoll, Death, (nil).

**Execution Flow:**
1. `obj = PLR.GetPLRFromPlayer(plr)` (gets PLR object).
2. If gate passes → returns.
3. **Mode 1:** `action == "Mode 1"` → `Mode_Module.Mode1(obj)`
4. **Mode 2:** `action == "Mode 2"` AND `Mode1` attribute true → `Mode_Module.Mode2(obj)`
5. **Revert:** `action == "Revert"` → `Mode_Module.Revert(obj)`

**Note:** Mode2 requires Mode1 active (ladder: nothing → Mode1 → Mode2).

---

### updateEvent.OnServerEvent (CurrentMoveKey)

**Parameters:** `player` (Player), `keyName` (string)

**Execution Flow:**
1. `PLROBJ = PlrObjectService.GetPLRFromPlayer(player)`
2. If `PLROBJ.HasMoved == false` → `PLROBJ:FirstMovement()` (clears Iframes, destroys init Highlight).
3. `character:SetAttribute("CurrentMoveKey", keyName)` — drives dodge direction (Spot vs Directional).

---

## Important Behaviour & Maintenance Notes

1. **Four Channels in One Script:** Consolidates weapon equip, blocking/parry, transforms, and movement input. Consider splitting if channels grow.

2. **Gate Variations Per Channel:**
   - Weapons: Full gate (stun, attack, swing, block, cast, ragdoll, death)
   - Blocking: Attacking=false (allows parry during swing)
   - Transform: Full gate (block=nil, dodge checked)
   - UpdateMovement: No gate (pure input mirror)

3. **EquipDebounce:** `Combat_Data.EquipDebounce[plr]` prevents equip/unequip spam. Set/cleared in `EquipModule`.

4. **HoldingBlock Attribute:** Set on BlockingEvent for `ParryModule` → on whiff with `HoldingBlock` true, transitions to block.

5. **FirstMovement Trigger:** `UpdateMovement` fires `FirstMovement` on first input (clears Iframes, destroys init Highlight).

6. **CurrentMoveKey:** Drives `BlockModule.Dodging` direction (Spot = nil/"None", Directional = key).

7. **Duplicate PLR Require:** Both `PLR` and `PlrObjectService` require same module — consider deduplicating.

8. **No Cooldown Checks Here:** Equip debounce in CombatData; transform cooldowns in Mode_Module; block/parry cooldowns in BlockModule/Parrying.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerStorage/Modules/Combat/EquipModule|EquipModule]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]