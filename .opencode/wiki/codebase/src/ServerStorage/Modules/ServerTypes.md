---
title: ServerTypes
tags: [server, types, contract, movement, element, plr, npc, resonator, weapon]
sourceRefs: [src/ServerStorage/Modules/ServerTypes.lua]
lastReviewed: 2026-11-24
---

# ServerTypes

**Path:** `src/ServerStorage/Modules/ServerTypes.lua`

## Overview

ServerTypes is the **server-side type contract** that re-exports shared types from `ClientTypes` and defines server-only types for PLR, NPC, Element, Resonator (Weapon), Party, and status checks. It's the central type registry for all server-side modules.

**Role:** Server type contract authority. Re-exports `ClientTypes` movement/element types and defines server-specific types.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | ClientTypes |
| `ServerScriptService` | Service | `game:GetService("ServerScriptService")` | DataManager, Template |
| `ClientTypes` | Module | `RS.Modules.ClientTypes` | Re-exported movement/element types |
| `DataManager` | Module | `ServerScriptService.Data.Modules.DataManager` | SlotData, GenData, etc. |
| `Template` | Module | `ServerScriptService.Data.Template` | ItemData, ProfileData |

---

## Re-exported Types (from ClientTypes)

```lua
export type MovementObjData = ClientTypes.MovementObjData
export type MovementObjMethods = ClientTypes.MovementObjMethods
export type MovementObj = ClientTypes.MovementObj

export type ElementBase<Data = { [string]: any }> = ClientTypes.ElementBase
export type ElementObject = ElementBase<any>
```

---

## Server-Only Types

### ElementBase (Extended)

```lua
export type ElementBase<Data = { [string]: any }> = {
    Name: string,
    Data: Data,
    R: (self: ElementBase<Data>, char: Model) -> (),
    Z: (self: ElementBase<Data>, char: Model) -> (),
    X: (self: ElementBase<Data>, char: Model) -> (),
    C: (self: ElementBase<Data>, char: Model) -> (),
    V: (self: ElementBase<Data>, char: Model) -> (),
    Innate: ((self: ElementBase<Data>, char: Model) -> ())?,
    Mode1Init: ((self: ElementBase<Data>, char: Model) -> ())?,
    Mode2Init: ((self: ElementBase<Data>, char: Model) -> ())?,
    Destory: ((self: ElementBase<Data>, char: Model) -> ())?,  -- typo: "Destory"
    GetState: (self: ElementBase<Data>, char: Model) -> { [string]: any }?,
}
export type ElementObject = ElementBase<any>
```

**Note:** `Destory` is misspelled (should be "Destroy") — used by PLR/NPC cleanup.

---

### Resonator (Weapon)

The complete weapon type with all assets, stats, and methods.

#### ResonatorData

| Category | Fields |
|----------|--------|
| **Hitbox** | `HitboxSize: Vector3`, `HitboxOffset: CFrame` |
| **Animations** | Blink, Blocked, Blocking, Idle, UnEquip?, Equip, UpperCut?, TryParry, HyprParryLanded, Hypr_Recover, HyprParryStagger?, ParryLanded, RevengeCounter, GuardBreak, GotParried, Swing[1-4], Hit[1-4], Movement (WalkCycles IsLow/Normal, Dodging) |
| **SFX** | Equip, UnEquip, Swing, HyprParrySFX, Hit, Parry, GuardBreak, BlockingStart, BlockingStop, Blocked, Blink? |
| **VFX** | Swing[1-4] (Instance) |
| **Welds** | HoldingWeaponWeld, IdleWeaponWeld? (Motor6D) |
| **Models** | Model, Model_Broken? (Instance) |
| **Damage** | BaseDamage, DamageType (Elem/Phys), Durability, MaxDurability, BlockDmg, SwingReset, SwingFade |
| **Super** | WeaponParent? (WeaponArt, Taunt) |
| **BonusSubStats** | PhysPEN, MagicPEN, PhysArmour, MagicArmour, MaxStamina, MaxMana, MaxMF, CritRate, CritDmg, LuckBonus, SpeedBonus |
| **Proficiency** | Proficiency (string), ProficiencyLevel (number), WeaponLevel (number) |

#### ResonatorMethods

```lua
export type ResonatorMethods = {
    WeaponArt: (self:Resonator) -> (),
    Taunt: (self:Resonator) -> (),
    OnM1Hit: (self:Resonator) -> (),
    DamageDurablity: (self:Resonator, Action: string) -> (),
    BreakWeapon: (self:Resonator) -> (),
    RepairWeapon: (self:Resonator) -> (),
    ReturnDmg: (self:Resonator) -> number,
    Z: (self:Resonator) -> (),
    X: (self:Resonator) -> (),
    C: (self:Resonator) -> (),
    V: (self:Resonator) -> (),
}
export type Resonator = ResonatorData & ResonatorMethods
```

---

### WeaponEntry (Inventory)

```lua
export type WeaponEntry = {
    Name: string,
    WeaponLevel: number?,
    Durability: number?,
    Proficiency: string?,
    ProficiencyLevel: number?,
}
```

---

### PLR (Player Runtime Object)

#### PLRData

| Category | Fields |
|----------|--------|
| **Core** | `_cleaned?`, `Party?`, `IsReady`, `Highlight?`, `HasMoved`, `Player`, `Data` (SlotData), `GlobalData` (GenData), `Settings`, `Character`, `CurrentSlot`, `FirstName`, `LastName`, `HairColor` |
| **Combat** | `Weapon` (Resonator), `Element` (ElementObject), `MovementObj`, `Intent` |
| **Stats** | `VIT, END, STR, SPT, DEX, AGL, WPN` |
| **SubStats** | `PhysPEN, MagicPEN, PhysArmour, MagicArmour, MaxStamina, MaxMana, MaxMF, CritRate, CritDmg, LuckBonus, SpeedBonus` |
| **Progression** | `Talents`, `Skills` |

#### PLRMethods

```lua
export type PLRMethods = {
    Cleanup: (self: PLR) -> (),
    Destroy: (self: PLR) -> (),
    ChangeElement: (self: PLR, newElementName: string) -> boolean,
    IncreaseStat: (self: PLR, statName: string, amount: number) -> (),
    LevelUp: (self: PLR) -> (),
    EquipAccessory: (self: PLR, accessoryType: string, accessoryItem: Template.ItemData?) -> (),
    UnequipAccessory: (self: PLR, accessoryType: string) -> (),
    FirstMovement: (self: PLR) -> (),
}
export type PLR = PLRData & PLRMethods
```

---

### PartyInfo

```lua
export type PartyInfo = {
    ID: string,
    IsOwner: boolean,
}
```

---

### NPC

#### NPCData

| Category | Fields |
|----------|--------|
| **Identity** | `FirstName`, `LastName`, `Difficulty`, `MobType`, `Character`, `Element?`, `Weapon` (Resonator), `Brain` (Script) |
| **Progression** | `Talents`, `Skills`, `Stats`, `SubStats` (same as PLR), `drops` |
| **Runtime** | `MovementObj`, `Intent`, `AIObject?`, `_cleaned?`, `_phaseConn?` |

#### NPCMethods

```lua
export type NPCMethods = {
    Destroy: (self: NPC) -> (),
    EquipWeapon: (self: NPC) -> (),
    UnequipWeapon: (self: NPC) -> (),
    Start: (self: NPC) -> (),
    Idle: (self: NPC) -> (),
    Attack: (self: NPC) -> (),
    Block: (self: NPC) -> (),
    Unblock: (self: NPC) -> (),
    Dodge: (self: NPC) -> (),
    Parry: (self: NPC) -> (),
    ProgressPhase: (self: NPC) -> (),
    CancelAttack: (self: NPC) -> (),
    CastAblity: (self: NPC) -> (),
    Climb: (self: NPC) -> (),
    WallRun: (self: NPC) -> (),
    AssignGroup: (self: NPC, groupName: string, role: string?) -> (),
    GetGroupName: (self: NPC) -> string?,
}
export type NPC = NPCData & NPCMethods
```

---

### StatusCheckOptions

```lua
export type StatusCheckOptions = {
    CheckBlocking: boolean?,
    CheckParrying: boolean?,
    CheckDodging: boolean?,
    CheckHyprParry: boolean?,
    CheckHyprArmour: boolean?,
    CheckSuperArmour: boolean?,
}
```

---

## Important Behaviour & Maintenance Notes

1. **Re-exports ClientTypes:** MovementObj and ElementBase flow from ClientTypes → ServerTypes → server modules. Single source of truth.

2. **Destory Typo:** `Destory` in ElementBase is misspelled (should be "Destroy"). Used in PLR.Cleanup and NPC.Destroy.

3. **Resonator = Weapon:** "Resonator" is the internal name for the weapon system (includes durability, proficiency, sub-stats, assets).

4. **PLR/NPC Symmetry:** Both share similar structure (Stats, SubStats, Weapon, Element, MovementObj, Intent). PLR has Party/DataManager integration; NPC has AIObject/Phase.

5. **SubStats Mirror:** Both PLR and NPC have identical SubStats structure (PhysPEN, MagicPEN, PhysArmour, MagicArmour, MaxStamina, MaxMana, MaxMF, CritRate, CritDmg, LuckBonus, SpeedBonus).

5. **Template Integration:** Uses `DataManager.SlotData`, `DataManager.GenData`, `DataManager.Settings`, `Template.ItemData` from shared Template module.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/ClientTypes|ClientTypes]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ServerStorage/Modules/Objects/WeaponModule|WeaponModule]]
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]]