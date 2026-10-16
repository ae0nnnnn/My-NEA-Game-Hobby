# Inventory Location Contract — LOCKED

> Status: Implemented 

Do not re-argue. This is source of truth for bag/hotbar/skills. Template: `src/ServerScriptService/Data/Template.lua`.

## 1. Tables (authoritative)

- `profile.Data[slot].Inventory: {ItemData}` — items/accessories/materials only.
  `ItemData = { Name: string (base name, e.g. "Hat"), UID: string, Stat_Rolls: {[string]: {[string]: number}}? (e.g. { Epic = { Flat_HP_Bonus = 50 } }), Count: number, Location: number?, Modifiers: string?, ArtefactType: ("Normal"|"Deformed"|"Refined")?, IsBound: boolean, BoundUserId: number? }`
- `AddItemPayload` (only input to `DataManager.AddItemData`, never saved directly):
  `{ Name: string*, Count: number? (=1), Stat_Rolls: {[string]: {[string]: number}}? (={}), Modifiers: string? (=nil), ArtefactType: string? (=nil, Artefact slot only), IsBound: boolean? (=false), BoundUserId: number? (=nil iff not bound) }`.
  `UID` + `Location` are server-assigned inside `AddItemData`, never trusted from caller.
- `profile.Data[slot].Skills: {SkillData}` — owned skills only, never moves tables.
  `SkillData = { Name: string (unique, variant = new Name), Location: number, Modifiers: {string}?, Level: number }`
- `profile.Data.GENERAL.Bank: {ItemData}` — items only, never skills.
- `Skill_Slots.Combat/Mobility/Support/WildCard: string?` — key-bound loadout, references `Skills[].Name`. Independent axis from `Location`.
- `PLR.Inventory / PLR.Skills` (`src/ServerStorage/Modules/Objects/plr.lua`) are runtime mirrors. `DataManager` (`src/ServerScriptService/Data/Modules/DataManager.lua`) is sole writer. Never write profile data from `InventoryManager` or client directly.

Rarity + pips live in `ItemInfo`, not `ItemData`. `ItemData` keeps only per-instance `Stat_Rolls`. Skill `Name` unique → no UID for skills. `Modifiers`: single `string?` on items, `{string}?` on skills.

## 2. Location truth-table (only position state)

| Where | Location value | Meaning |
|---|---|---|
| `Inventory` entry | `-1` | In bag (items: stashed, skills: bagged + clickable to cast) |
| `Inventory` entry | `1–10` | On hotbar slot N |
| `Inventory` entry | `nil` | BUG — quarantine, never save |
| `Skills` entry | `-1` | In bag, clickable to cast (`TriggerSkill(Name)`). Works even if also in `Skill_Slots` (equipped + bagged, e.g. one-time buffs) |
| `Skills` entry | `1–10` | On hotbar slot N (also castable via key) |
| `Skills` entry | `nil` | BUG — quarantine, never save. Skills can't be banked |
| `Bank` entry | `nil` | Always. Bank items have no hotbar position |
| `Accessories.Hat..Collar` | `nil` | Always. Equipped. Slot key is truth, Location forced nil |
| `Skill_Slots.*` | `string?` | Loadout ref by `Name`. Must exist in `Skills[]`. Dangling ref = clear slot on load. `nil` = empty slot (valid) |

Hotbar is full `1–10`. Bag is `-1` only. `0` means nothing — grep must return zero hits for `== 0` bag checks.

## 3. SLOT0 = 10 — LOCKED: keep SLOT0 + `%10` helper

- UI frames: `HOTBAR` children `SLOT1…SLOT9, SLOT0`. Logical mapping: `SLOT0 → Location 10`, `SLOT1→1 … SLOT9→9`.
- Code mapping: `slotsToNums = { SLOT1=1 … SLOT9=9, SLOT0=10 }`. `slotsToEnum = { [1]=One … [9]=Nine, [10]=Zero }`.
- Render (locked choice): `HOTBAR:FindFirstChild("SLOT" .. tostring(loc % 10))`. Do NOT rename frame to `SLOT10`. Replace manual `loc==10 and "SLOT0"` branches (`InventoryUI.lua:86,161,185,220`) with the helper, never mix.
- Keybind: `Zero` key = `Location 10`.

## 4. Tools are render puppets, no Value objects, no attributes

- `Tool` instances in `Backpack/Character` are icons for `EquipTool` only. Zero `IntValue/StringValue` children (`slotIn`, `ToolType`, `TrueName`, `AccessoryType` all deleted from `RS.Tools` templates and from `InventoryManager.AddItem` clone path). Zero attribute replacements (`GetAttribute("Location")` etc. forbidden — grep must be clean).
- Join key: `Tool.Name = UID` (ItemData.UID / Skills entry keyed by Name→UID map). `TrueName` Value is dead; base name comes from `entry.Name`.
- UI base render: iterate `backpack:GetChildren():IsA("Tool")` for `TextureId` + `Tool.Name`. Position + tooltip come from data join:
  `entry = byUID[tool.Name] → loc = entry.Location → bag if -1 else hotbar; category = ItemInfo[entry.Name].Category; tooltip = entry.Stat_Rolls / Count / Modifiers / Level`.
- Type comes from which table hits: `in Skills` = skill, `in Inventory` = item. No `ToolType` lookup.
- `Count` also from table, not `SetAttribute("Count")`.

## 5. Wiring (RemoteFunction + events)

- `RS.Events.GetInventory: RemoteFunction` — client fetches `{ Inventory, Skills, Skill_Slots }` snapshot. No `Backpack` scanning as source of truth.
- `RS.Events.InventoryChanged: RemoteEvent` (server→client) — re-render trigger after `SetLocation/Add/Remove`.
- `RS.Events.InventoryEvent "HotbarUpdate"` (client→server, `src/ServerScriptService/Misc/InventoryServer.server.lua:58-60`) — args `(kind:"Item"|"Skill", id:UID|Name, newLoc:-1|1-10)`. Server validates ranges + `nil` rules above, calls `DataManager.SetLocation`, then moves/spawns puppet Tool + fires `InventoryChanged`.
- `RS.Events.SkillCast` — bag skill click calls `TriggerSkill(entry.Name)` with true data `Name`, never mutated `Tool.Name`. Fixes current `InventoryClient:83` bug where `item.Name` includes `_Player_Random` suffix.
- Client sigs become `BagLoad(bag, backpack, inventory, skills, itemTemplate)`, `HotbarLoad(hotbar, backpack, inventory, skills)`, `MouseUp(...)` fires `HotbarUpdate` instead of `tool.Location.Value = x`.
- Server: delete `DataManager.UpdateHotbar` (reads dead `.Hotbar`), rewrite `UpdateInventory` to full `ItemData` with `HttpService:GenerateGUID()` UID. Creation rule (locked 2026-09-16): `AddItemData(plr, payload)` assigns `Location = FirstFreeHotbarSlot(1-10) or -1` — NOT `-1` default. Equip forces `nil`, unequip forces `-1`. Rewrite `InventoryManager.LoadInventory` stub to spawn puppets from table on join.
- `FirstFreeHotbarSlot`: scan `Inventory + Skills` for `Location 1-10`, return first free `n`, else `nil` → fallback `-1`.

## 5b. Creation + stacking (locked 2026-09-17 — partial-pickup, remainder stays in world)

- Non-stackable (`ItemInfo.StackType ~= "Stackable"`): always new UID entry, `Location` per creation rule above.
- Stackable (`StackType == "Stackable"`, `MaxStack`, e.g. `Glock = 20`): match key = `Name + Modifiers + Stat_Rolls` (exact match only).
  1. Fill existing partials (`Count < MaxStack`) first, hotbar order then bag order. `5 + 5 cap 20` → single entry `10/20`, same UID, same `Location`. No new table.
  2. When full, don't pickup: if every matching stack is `Count == MaxStack`, `AddOrphanItem` returns `nil, "StackFull"` — no data change, no puppet, world item stays with its `Count` + `OrphanedItems[uid]` intact. `PickupItem` checks `if not result then return end` and never destroys.
  3. When not full, pickup only enough to fill: `space = MaxStack - target.Count`, `add = min(space, stored.Count)`, `target.Count += add`. If `stored.Count > space`, set `stored.Count -= add`, keep `OrphanedItems[uid]` alive with remainder, update `workspace.ActiveItems[uid]:SetAttribute("Count", stored.Count)`, fire `InventoryChanged`, **do not** `item:Destroy()` — remainder stays in world (`18/20 + 5` → `20/20` and world `3` left). Only on `stored.Count <= space` do `OrphanedItems[uid]=nil` + `item:Destroy()`.
  4. `MaxStack` missing on a stackable = bug, warn and `return nil`.

## 6. Validation invariants (enforce on load/save)

1. Every `Skills[]` has `Location ~= nil`, every `Inventory[]` has `Location ~= nil`, every `Bank[]` has `Location == nil`, every `Accessories.*` has `Location == nil`.
2. Every `Skill_Slots` value exists in `Skills[].Name`, else clear.
3. Every `Stat_Rolls` entry validates against `ItemInfo[entry.Name].Pips`.
4. `Tool.Name` with no `byUID` hit = orphan puppet → destroy + log.
5. `Inventory/Skills` entry with no puppet is fine (data leads, puppet follows — spawn on demand for hotbar `1-10`).

## 7. Migration notes

- Test store: owner nukes it manually (locked 2026-09-16). No `Reconcile()` migration for `Hotbar[1-10]`, `Unlocked_Skills`, typo keys (`GENARAL`, `SpwanLocation`, `Diffculty`, `Modifers`). Fresh saves only. `Current_Slot` vs `CurrentSlot` attribute (`plr.lua:276`) — unify to `CurrentSlot`.
- Studio manual: delete Value instances on all `RS.Tools` templates; confirm `HOTBAR` has `SLOT0` (keep `%10` helper) or rename to `SLOT10`.
