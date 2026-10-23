# Plan — Resonators, Weapon Objects, Durability-Break and Weapon Modding

Date: 2026-10-15
Last amended: 2026-10-21 — build in progress; vessel storage, entry plumbing and type naming amended (§0.1, §5, §11, §20.1, §20.2, §21.3, §21.6)
Status: Building — full Q&A locked 2026-10-15; spec amended during implementation 2026-10-21
Scope: New `Resonator`/`StatStick` moveset classes + `WeaponBase → Class → Specific` object hierarchy + invisible `Durability` meter with break flow + weapon-entry storage (`ResonatorData` for resonator/stat-stick, `VesselInfo` for elemental vessels) + global `Proficiency` pool + `M3` Weapon Arts + weapon-specific taunts + elemental Mode1 weapon modding
Author: Luna (archived conversation 2026-10-15)  and Aeon (only section 0)

---
## 0. Quick notes Since I am actually buliding It

All Prop Models would live in Models.Props in Replicated Storage
All Prop Welds  would live in Welds.Props

Now each taunt action would only need to directly index for the prop they want rather than having it be under some weapon folder. 

Also this also works for emotes as well for when i need to do them

Also for statsticks there is no need to create a new type for them as we would just make their lettered move use the base class' moves which would all be prints or just by empty.

### 0.1 Build-time amendments (2026-10-21)

* **Elemental weapons are called Vessels.** A vessel's slot record is `SlotData.VesselInfo` (§21.6) — it is NOT part of `ItemData` and NOT the `SlotData.Resonator` field.
* **Vessel durability is session-scoped.** It lives only on the runtime weapon object, is never written to the slot, and resets on leave/respawn/rejoin (§5).
* **The weapon constructor takes the entry, never the player.** `WeaponGet(obj, name, entry?)` resolves the entry; a class constructor is `X.new(entry: ServerTypes.WeaponEntry)`. `obj` is used only to *resolve* the entry and to own durability writes (§20.2). The level is entry state — it can never be derived from the weapon name.
* **Entry shapes — three distinct concepts, three names:** `Template.ResonatorData` (resonator/stat-stick entry), `Template.VesselInfo` (vessel record), `ServerTypes.WeaponEntry` (the structural shape handed to a weapon constructor). The *weapon object* type in `ServerTypes.lua` is still named `ServerTypes.Resonator` — the `WeaponObject` rename is open (§17.8).
* **`module.LevelDmg`** in `Dictionaries/WeaponStats.lua` holds the §10 archetype rows (`Light` / `Med` / `Heavy` / `Fist`), indexed `LevelDmg[archetype][level]` — one global table, not per-class copies.
* **Weapon fields are flat on the instance** (§8) — `self.Durability`, `self.BaseDamage`, `self.DamageType`, `self.WeaponLevel`, not `self.Data.*`. A `Data` table is the class-level *config* inside a class file, copied onto the instance by the constructor.




## 1. Context & Motivation

User arrived with ~25-30 minutes of planning/ramblings (self-described messy, feeling something was forgotten) and two asks:

1. **A moveset class called Resonators** — like Elements (having `R, Z, X, C, V`) but with no Mode1 nor Mode2, equipped like an accessory, writing directly into `CurrentWeapon`. Element-type moveset users can't use them. Invisible `Durability` meter drains on hypr-parry and other combat options (weaker than hypr-parry punish). Element weapons also get a durability meter but only used for hypr-parry punish. On depletion the weapon breaks: half original damage + broken-variant model. Elements forced to hand-to-hand for 5s then hit `G` to resummon (Mode2 users disarmed to fists but keep passives, can't use moves until resummon; Mode1s force-reverted to base). Resonators finally use equip/unequip — `E` while broken changes nothing, just the busted model (`Name: OGWeapon_Broken`). Plus 1pt.2: another subset of resonators **without letter moves**.
2. **A Weapon class object** — because swing VFX + weapon stats are being reworked and Weapon Arts / Criticals (bound to `M3`) are coming. Some weapons get custom Criticals with unique behaviour/better stats/swing VFX, most default to their base. Mechanism: **inheritance**. Also stores weapon-level info, enables per-weapon on-hit passives (global parent passive = all weapons of this type always do this; specific weapon = I'd-rather-do-this), enables weapon modding for element movesets (change Mode1 weapon alone), and realistic taunts (idle anims are actually just taunts) become weapon-specific not element-specific via a `Taunt()` method. All Mode1s get the basic taunt per weapon class; Mode2 / special N-spec weapons always get their own unique taunt. Create Spear, Sword, Scythe, Scepter, Fist objects etc. as different fighting styles need different "weapons". Expand item definition in `Template` with weapon level, proficiency, proficiency level (name resolves the rest, scaling off level), plus `baseWeapon` equip attribute.

Reference snippet from `WeaponStats.lua:3-6` already anticipates this: *"this might be turned into an object so i can also script their weapon arts / also it would allow me to add the different types (Resonator/Elemental)"*.

---

## 2. Inheritance Pattern (Corrected)

User's `Animal`/`Dog` sketch was conceptually right:

```lua
Dog.super = Animal
setmetatable(Dog, { __index = Animal })
-- constructor: local instance = Dog.super:new(name); setmetatable(instance, self)
-- override: Dog.super.speak(self)
```

But the `Sword` sketch had fatal typos, corrected here (must match the `Astral.lua:38-50` house pattern + strict typing):

* `Sword,__Index = Sword` → `Sword.__index = Sword` (comma → dot, capital I → lowercase)
* `function sowrd.new()` → `function Sword.new(): SwordObject` (typo + return type)
* `setmetatable({}:Sword,self)` → `setmetatable({ Name = ..., Data = { ... } }, Sword) :: any) :: SwordObject`
* `require(Sword)` → real path form, e.g. `local Sword = require(SS.Modules.Objects.Weapons.Sword)`
* Missing `DrakeFang.__index = DrakeFang` + `DrakeFang.super = Sword` + `setmetatable(DrakeFang, { __index = Sword })`

`DrakeFang:WeaponArt()` once-only gimmick shape (conditional-super fallback, §7):

```lua
function DrakeFang:WeaponArt(char: Model)
  if not self.Data.UsedArt then
    self.Data.UsedArt = true
    -- super weapon art (gimmick, once)
  else
    self.super.WeaponArt(self, char) -- conditional super fallback: the whole point of super
  end
end
```

---

## 3. Resonators (Lettered) — Full Spec (Locked)

* Moveset class with `R, Z, X, C, V` like Elements, but **no `Mode1Init`/`Mode2Init`, no `Mode1`/`Mode2` attributes ever**.
* Equipped like an accessory, but writes directly into `char:GetAttribute("CurrentWeapon")`.
* **Element users cannot equip.** Gate definition (locked + corrected 2026-10-15, §20): **dual gate** — reject iff `plr.Element ~= nil AND plr.Data.Element ~= "..."`. `"..."` = unset slot (the debug Astral fallback in `plr.new` is slated for removal; once deleted, the `nil` half carries the gate with zero changes). No `"Base"` sniffing, no Mode-state check. Stat-sticks skip the gate entirely.
* Has `Equip`/`UnEquip` (via `E`, same `WeaponsEvent "Equip/UnEquip"` path as normal weapons).
* Has own `Weapon: WeaponObject` instance holding stats + durability.
* Type shape (new, does not fit `ServerTypes.ElementBase` which *requires* `R/Z/X/C/V + Mode1Init/Mode2Init`):

```lua
ResonatorObject = {
  Name: string,
  Data: { WeaponName: string },
  Weapon: WeaponObject,
  R/Z/X/C/V: (self, char: Model) -> (),
  Equip/UnEquip: (self, char: Model) -> (),
}
```

---

## 4. Stat-Sticks (Letter-less Resonators) — Full Spec (Locked)

* Second subset, **no letter moves at all** — pure stat holders.
* **Anyone can equip** — the element-user block does NOT apply (locked: check is resonators-only).
* Otherwise **identical to resonators**: same `Weapon` instance, same durability drain, same break flow (stay + broken model + half dmg, §7), same NPC-fix-only repair.
* Type shape: `{ Name, Data: { WeaponName: string }, Weapon: WeaponObject, Equip/UnEquip }` — no move dispatch.

---

## 5. Durability System (Locked)

* **Storage — two paths (amended 2026-10-21, see §21.6):**
  * **Resonator / stat-stick:** `WeaponBase.Durability` + `MaxDurability` live on the runtime object instance (`Resonator.Weapon` / `StatStick.Weapon`), **plus** `ResonatorData.Durability` persisted to the database (locked 2026-10-15, §20). Session flow uses the live object (`plr.ResonatorCache[uid]`); every damage/repair writes back to the entry (`entry.Durability = obj.Durability`) so the DB always matches across death and sessions. Persists until cleared by resummon or NPC fix. `WeaponBroken` stays derived (`Durability <= 0`), never stored. Not a char attribute.
  * **Vessel (elemental weapon):** runtime object only (`Element.Weapon`). **No durability is stored in the slot** — it exists purely for the hypr-parry break punish and resets on leave/respawn/rejoin, so a vessel is rebuilt at full durability each session and break state does not survive a session. No writeback.
* **Visibility:** invisible meter by design (no UI bar; `StatesViewer` debug mirror optional).
* **Element weapons (vessels)** also carry durability but it is **only consumed by hypr-parry punish** — and it is session-scoped, never persisted (§5 storage, §21.6).
* **Resonator/stat-stick weapons** drain on **every aggressive combat action except spells** (spells don't exist yet, excluded by default). Locked drain table (tunable):

```lua
{ Swing = 1, Blocked = 2, Parried = 5, HyprParried = 25 }
```

Hypr is the real punish by an order of magnitude, per user's "much weaker than getting hypr parried".

* **Hook points:** `BlockModule.HyprParrying` (attacker punished, large) + `BlockModule.Parrying` (medium) + `ServerCombatModule` swing-hit loop (small per swing / per blocked hit). New method `Weapon:DamageDurability(amount, reason)` called at these sites; `BreakWeapon()` fires at `Durability <= 0`.
* Drain values are placeholders — tune after playtest.

---

## 6. Break Flow (Locked, incl. 2026-10-15 Correction)

User initially said resonators go to fists on break, then corrected: **fists is only for elementals; resonators/stat-sticks stay on the broken weapon**. Final two-row matrix:

### 6a. Elemental break → lose the weapon

* `CurrentWeapon -> "Fists"` (or sidearm if slotted, §21.5), damage = fists row (§10). No lockout (deleted 2026-10-15) — you stay disarmed until you choose `G` resummon (NOT transform), which costs MF + Mana: flat base, scaling up with successive resummons (§22.3). Spend-or-fail like skill `Costs`, except the summon plays but fizzles on fail (pools untouched).
* Mode1 victim: force-revert already sets `Mode1 = false`, so `E`/Revert is naturally a no-op after. **Changed 2026-10-15 (§21.5):** fall back to the sidearm if one is slotted (`SlotData.Resonator`), else `CurrentWeapon -> Fists`. Set broken flag either way.
* Mode2 victim: cannot use the revert path (`Keybinds.client.lua` `E` early-returns on `Mode2`, `EquipModule` also early-returns on `Mode1 or Mode2`). Needs a **new `Disarmed` flag**: keep `Mode2 == true` + passives (e.g. `Astral Mode2Init` `ApplyGlobalMult(char, "astral", 1.25)`) but block `R/Z/X/C/V` dispatch in `Element:R/Z/...` + force fists model + half dmg until `G` resummon.
* Repair paths: `G` resummon (`Weapon:Repair()` resets to `MaxDurability`) or NPC fix.

### 6b. Resonator / stat-stick break → keep the weapon, weakened

* Stay on same weapon, `CurrentWeapon` string **unchanged**, model swaps to `OGWeapon_Broken`, damage × 0.5 via `WeaponBase:GetDamage()`.
* No fists fallback, no lockout anywhere (deleted 2026-10-15), moves still usable, just weak.
* `E` equip/unequip works as normal but welds the broken model both ways until repaired (locked: "if equip/unequip while broken nothing changes, just the busted model").
* Repair path: **NPC fix only** — no `G` resummon (no base form to return to).

### 6c. Model-swap rule (Locked)

**Only the model swaps; lookup keys never change.** `CurrentWeapon` stays `"DrakeFang"`; visual lookup becomes `RS.Models.Weapons["DrakeFang_Broken"]` when broken. All of `RS.Animations.Weapons[DrakeFang]`, `RS.Welds.Weapons[DrakeFang]`, `SoundService.SFX.Weapons[DrakeFang]` stay on the OG name. This avoids duplicating anim/weld/sfx folders per broken variant. Touch points: `Helpful.ChangeWeapon` (`WeaponsModels[currentWeapon]:clone()` + `IdleWeaponWeld` clone + `SecondWeapon`/`SecondWeld` handling), `EquipModule.EquipWeapon/UnEquipWeapon` weld `C0` swaps.

### 6d. `E` / `G` keybind collisions (existing code)

* `Keybinds.client.lua` `E`: `CanInteract` → return (NPC/prox prompt wins, so NPC fix never collides) → air dive check → `Mode2` → return → `Mode1` → `Transform "Revert"` → else `WeaponsEvent "Equip/UnEquip"`.
* `Keybinds.client.lua` `G`: `not Mode1` → `Transform "Mode 1"`; `Mode1 and not Mode2` → `Transform "Mode 2"`. **No resummon path exists today** — build must add the state machine: `if WeaponBroken then Resummon else Transform`.

---

## 7. Weapon Object Hierarchy (Locked — 2 Levels; OnHit Replaces, Arts Use Super)

```
WeaponBase.lua
  Sword.lua / Spear.lua / Scythe.lua / Scepter.lua / Fist.lua / ...
    DrakeFang.lua / Katana.lua / TwinSpears.lua / ShootingStar.lua / Fractured_Kunai.lua / ...
```

* `WeaponBase`: `Durability` plumbing, `GetDamage()` (level table × broken 0.5 × `DamageMult`), `WeaponArt()` (basic crit), `Taunt()`, `OnHitPassive()`, `DamageDurability()`, `Repair()`, `BreakWeapon()` branch (elemental → sidearm-or-fists + MF/Mana-gated resummon vs resonator → stay+halved).
* `Class` (Sword etc): sets `WeaponClass`, default `DamageType.Phys`, `BonusSubStats`, class `WeaponArt`/`Taunt`/`OnHitPassive` (e.g. swords bleed — *"ooooo bleeeed"*).
* `Specific` (DrakeFang etc): split semantics (clarified 2026-10-15). **`OnHitPassive` replaces**: specific does NOT call `self.super.OnHitPassive(self, ...)`; if bleed + gimmick are both wanted, the bleed code is pasted into the new function. **`WeaponArt` uses conditional super**: the override handles its gimmick case, otherwise falls back via `self.super.WeaponArt(self, char)` — conditionals like DrakeFang's once-only art are the whole point of super. `Taunt`: full override assumed (a unique taunt replaces the basic); super available if a conditional is ever needed.
* Factory: `WeaponFactory.Get(name: string): WeaponObject` — `require(Objects/Weapons/[name])` with fallback to class default. `CurrentWeapon: string` stays the key; the object is resolved server-side on swing/hit. Never store the object itself in `ItemData`.
* Migration: `WeaponStats.getStats(weapon)` becomes a shim to `Factory.Get(name).Data` so `BlockModule.Parrying` (`BlockDmg` calc), swing server, and `Helpful` keep working during the transition.

---

## 8. `WeaponBase` — Full Field Table (Locked — flat instance fields, amended 2026-10-21)

> **Amended 2026-10-21:** the weapon's fields live **flat on the instance** — `self.Durability`, `self.BaseDamage`, `self.DamageType`, `self.WeaponLevel`, `self.HitboxSize`, … — **not** nested under `self.Data`. A `Data` table exists only as the *class-level config* inside each class file (`Sword.lua`'s `Config`), which the constructor copies onto the instance field by field. Every `Data.`-prefixed reference elsewhere in this plan that meant a weapon field is hereby flat; `Element.Data.Mode1Weapon` / `Resonator.Data.WeaponName` are unrelated and stay nested.

Migrated from `WeaponStats.info` (existing values: `Fists Damage 10 / BlockDmg 6.6 / Knockback 4 / SwingReset 0.14 / SwingFade 0.15 / StunTime 0.25 light`; `Katana 10 / 10 / 5 / 0.225 / 0.2 / 0.3 medium`; `DrakeFang 18 / 12 / 5 / 0.23 / 0.2 / 0.3`; `TwinSpears 18 / 12 / 5 / 0.2 / 0.2 / 0.3`; `ShootingStar 21 / 25 / 6 / 0.28 / 0.25 / 0.4 heavy`; all `BlockingWalkSpeed 6`, `ChipDamage 0` except `Fractured_Kunai 5`/`ShootingStar 10`, `HitboxSize` per weapon, `HitboxOffset CFrame(0,0,-2.3)`):

* `Damage` — now derived from §10 table, not per-weapon static (plus `DamageMult`, plus broken 0.5)
* `Scaling`, `BlockDmg` (**keep this name — NOT `Weight`**; `BlockDmg` is read in `BlockModule.Parrying`, renaming is a pure `find_usages` chore for zero gain), `Knockback`, `SwingReset`, `SwingFade`, `StunTime`, `BlockingWalkSpeed`, `ChipDamage`, `HitboxSize: Vector3`, `HitboxOffset: CFrame`
* `WeaponClass: "Sword"|"Spear"|"Scythe"|"Scepter"|"Fist"|...` — set once per class file
* `Archetype: "Light"|"Med"|"Heavy"|"Fist"` — drives §10 lookup
* `DamageType: { Phys: "Slash"|"Pierce"|"Blunt"?, Elem: string? }` — structured, not flat string; covers pure phys, pure elemental (water/fire…), hybrid `{Phys="Slash", Elem="Fire"}` (needs two resistance pens)
* `Durability: number`, `MaxDurability: number`, `Unbreakable: boolean?` — only base `Fists` sets true (§9)
* `SwingVFX: Instance?` — ref into `RS.Effects` (e.g. `RS.Effects.Swings.DrakeFang`), cloned on swing, fired via `VFX_Event`. Locked `Instance` (not asset-id string). **Never in `ItemData`** (Instances don't serialize to DataStore); factory resolves. `nil` = default swing so day-one doesn't need 30 VFX.
* `TauntAnim: string` — anim id in the Data table (locked). Class sets basic; Mode2/special N-spec overrides unique.
* `BonusSubStats: {[string]: number}` — fixed per class (e.g. wands `{Spell=15, ElemPierce=10}`), applied on equip, stacks additively with proficiency
* `Proficiency: string`, `ProficiencyLevel: 1|2|3`, `WeaponLevel: number` — applied from `ItemData` at build time (§11, §12)
* `WeaponArtCooldown: number`, `WeaponArtUses: number?` — `nil` = infinite; DrakeFang gimmick uses an internal `UsedArt` flag + `self.super.WeaponArt(self, char)` fallback (conditional-super, §7)
* `DamageMult: number?` — default 1; lets boss/gimmick weapons hit above archetype without forking the table

---

## 9. Fists vs Gauntlets (Locked 2026-10-15)

* **Base `Fists` = unbreakable.** `Unbreakable = true` (or `Durability = math.huge`); `DamageDurability()` early-returns. This is the elemental fallback + base brawler weapon; never enters the break flow.
* **`Fist` class weapons (Gauntlets etc) = breakable like everything else**, normal `Durability/MaxDurability`, break to `_Broken` at half dmg, NPC fix (or `G` resummon if it's an elemental Mode1 gauntlet — same elemental/resonator split as §6).

---

## 10. Weapon Level — Hardcoded Table, Archetype Split (Locked 2026-10-15)

Max level 11 (1–10 + MAX). **Hardcode, don't formula** — user's curves are non-linear (`Light` +0.6/level, `Med` +1/level). **Split by archetype, NOT weapon type** (no Sword-table + Spear-table; drowning risk). `WeaponClass → Archetype`: Scepter/wands → Light, Sword/Spear → Med, Scythe/greats → Heavy, Gauntlets → Fist.

```lua
LevelDamage = {
  Light = {6, 6.6, 7.2, 7.8, 8.4, 9, 9.6, 10.2, 10.8, 11.4, 12},
  Med   = {10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20},
  Heavy = {20, 20.5, 21, 21.5, 22, 22.5, 23, 23.5, 24, 24.5, 25}, -- FILL-IN, needs tuning
  Fist  = {10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20},
}
```

`GetDamage() = LevelDamage[Archetype][WeaponLevel] × (Broken and 0.5 or 1) × (DamageMult or 1)`. Sanity: current statics line up (`DrakeFang 18 = Med Lv9`, `ShootingStar 21 ≈ Heavy Lv3`) so migration = assign each weapon its archetype. Aligns with existing `-- light/medium/heavy` `StunTime` comments in `WeaponStats`. Heavy + Fist rows still need a tuning pass.

---

## 11. `Template.ItemData` Additions (Locked — amended 2026-10-21)

> **Amended 2026-10-21:** these fields were **not** added to `ItemDataTemplate` — `ItemData` stays item/accessory-shaped. Weapon state lives on the slim `ResonatorData` entry (§21.2, resonator/stat-stick) and on `VesselInfo` (§21.6, vessel). The field list below is the union of what those two records carry.

```lua
WeaponLevel: number?,      -- on the ENTRY (resonator/stat-stick) or on VesselInfo (vessel); wiped to 1 by weapon-mod
Proficiency: string?,       -- rolled at drop — resonator/stat-stick only (vessels are not drops)
ProficiencyLevel: number?,  -- 1|2|3 stars
BaseWeapon: string?,        -- pre-mod name, revert/debug
Durability: number?,        -- resonator/stat-stick entries ONLY: persisted to DB; write back on every damage/repair
```

* `Name` stays the resolver key: `Factory.Get(entry.Name)` builds the object, then applies `entry.WeaponLevel` into `obj.WeaponLevel`. A vessel has no `Name` — its name is derived (§21.6).
* `DataManager.AddItemData` must copy the new fields through; `InventoryManager.AddItem` puppets keep `BaseName` pattern.
* **Two separate NPC paths, two remotes — never combined (dupe risk):**
  * Proficiency-mod: rewrites `Proficiency`/`ProficiencyLevel` only, **preserves `WeaponLevel`** (locked: "doesnt wipe level as it not a complete weapon swap"). Resonator/stat-stick entries only — vessels have no proficiency.
  * Weapon-mod: **elemental Mode1 only**, any-to-any (locked: "any can mod to any", only validation is the Mode1 gate; NPC UI only offers Mode1 path but server still gates in case of manual remote fire). Rewrites `SlotData.VesselInfo.WeaponMod` (the modded vessel's weapon name — the element's own `Data.Mode1Weapon` stays as the default) + **wipes `VesselInfo.WeaponLevel` to 1** ("wiped by the modding process").

---

## 12. Proficiency Pool (Locked Global)

User spec: *"pool is legit just a noun + the sub stat it would buff. For example Precision → Crit Rate UP!"* + *"pool will stay global because some people might want to become warrior mages and who knows the stats from the proficiency would make their build viable."*

```lua
ProficiencyPool = {
  Precision = { SubStat = "CritRate", PerStar = {0.03, 0.06, 0.10} },
  Ferocity  = { SubStat = "CritDmg",  PerStar = {...} },
  -- ... one entry per PLR.SubStats field worth buffing:
  -- PhysPEN, MagicPEN, PhysArmour, MagicArmour, MaxStamina, MaxMana, MaxMF,
  -- CritRate, CritDmg, LuckBonus, SpeedBonus
}
```

* Global dictionary (next to `ItemInfo`/`WeaponStats`), not per class. Any weapon can roll any noun — swords CAN roll caster stats, wands CAN roll crit. Off-meta is intentional; balance by numbers (wand's `BonusSubStats` keep it best-in-slot for casters anyway), not by locks.
* Payout = purely `PerStar[star]` — `WeaponLevel` never touches proficiency (damage scaling and build scaling stay separate, no triple-dip at level 11).
* Equip applies `Pool[key].PerStar[star]` to `PLR.SubStats[Pool[key].SubStat]` (stacks with class `BonusSubStats`); unequip removes both.
* **Owed:** full noun list (6–10 to start) + mapped `SubStats` + 1/2/3 numbers — user to supply or Luna drafts at build time.

---

## 13. Taunts (Locked)

* "Idle anims are actually just taunts" + "realistic taunts should be weapon specific not element specific" → new `Weapon:Taunt()` method.
* `TauntAnim` id lives in `Weapon.Data` (§8). Class file sets the basic taunt per weapon class (all Mode1s inherit it); Mode2 / special N-spec weapons override with their own unique taunt (full override, §7).
* Wiring change: `EquipModule` currently loads `IdleAnims[Id] = LoadAnimation(WeaponsAnimations[currentWeapon].Main.Idle)` — must switch to `Weapon.TauntAnim or fallback`.

---

## 14. Weapon Arts / Criticals on M3 (Locked)

* New input: `M3` → `WeaponsEvent:FireServer("WeaponArt")` → server dispatches to `PLR.Element.Weapon:WeaponArt(char)` (or `Resonator.Weapon`). No M3 binding exists today (`Keybinds.client.lua` has LMB swing/Blink, `R/Z/X/C/V`, `E`, `F` parry, `G` transform).
* Defaults: class-level basic critical; specifics override with custom behaviour/stats/VFX (DrakeFang once-only gimmick).
* Needs `SkillInfo` entry per art (interrupt flags `ParryInterupt`/`CanParry`/`CanHyprParry`, `Costs`, `Cooldown`) + `IntentService` intent so NPC defence (`HitService` single-vs-multi roll) treats it correctly.
* `OnHitPassive` dispatch hook: `ServerCombatModule` swing-hit loop (not `Helpful.DamageDealer` — that only applies HP/ragdoll/down logic). Note `PassiveManger.OnSkillLanded` / `BackStabPassive` stubs exist as the neighbouring pattern.

---

## 15. Non-Negotiable Project Rules Applied

* **TYPE SYNC:** every new method (`WeaponArt`, `Taunt`, `OnHitPassive`, `Equip`, `Unequip`, `DamageDurability`, `Repair`) MUST be added to the corresponding `export type ...Methods` in `RS.Modules.ClientTypes` (+ `ServerTypes` re-export). Precedent: forgotten `CancelConflictingActions`/`CleanupOrphanPhysics` broke strict checking.
* **`find_usages` before editing** `BlockDmg`, `getStats`, `CurrentWeapon`, `Mode1Weapon` — all widely referenced.
* `read` shows `Template.ItemDataTemplate` has NO weapon fields today; `ServerTypes.ElementBase` REQUIRES `R/Z/X/C/V` (+ optional `Innate/Mode1Init/Mode2Init/RevengeCounter`) so Resonators need their own type (§3), not a reuse.

---

## 16. File-by-File Touch List (for Build Mode)

1. `Objects/Weapons/WeaponBase.lua` (new) + `Sword/Spear/Scythe/Scepter/Fist.lua` (new) + specifics incl. `DrakeFang.lua` (new) + `WeaponFactory` (new) + `ProficiencyPool` dictionary (new, global).
2. `Dictionaries/WeaponStats.lua` — shim `getStats` → factory (keep static table until cutover).
3. `ServerTypes.lua` (+ `ClientTypes.lua`) — `WeaponObject`/`WeaponBase` types, `WeaponEntry` (the entry shape handed to a weapon constructor), `ResonatorObject`/`StatStickObject` types, `Element.Weapon` field, `...Methods` sync. Naming is open (§17.8).
4. `ServerScriptService/Data/Template.lua` — slim `ResonatorData` (§21.2) + `VesselInfo` (§21.6). §11's field list lives on those records, **not** on `ItemData`.
5. `Data/Modules/DataManager.lua` (`AddItemData`, equip/swap, wipe rules) + `Modules/Other/InventoryManager.lua` (puppet attrs).
6. `Combat/EquipModule.lua` (broken-model weld rule, `TauntAnim` idle load, Mode-gates) + `Other/Helpful.lua` (`ChangeWeapon` broken-model clone rule).
7. `BlockModule.lua` (`Parrying`/`HyprParrying` durability hooks) + swing-hit loop (`Swing`/`Blocked` tax) + `BreakWeapon()` two-row branch (§6).
8. `StarterCharacterScripts/Combat/Keybinds.client.lua` (`E`/`G` state machines, new `M3` binding) + server `WeaponsEvent`/`Transform` handlers (`Disarmed` flag, resummon path, dual resonator element-gate §20) + resonator equip request carrying entry `UID` + server move-dispatch Resonator-first branch + `plr.ResonatorCache[uid]` + `ItemData.Durability` writeback on damage/repair.
9. `Dictionaries/SkillInfo.lua` (Weapon Art entries) + NPC mod/fix handlers (two-path remotes, §11).
10. `Element/*.lua` (`Astral`, `Time`, …) — add `Weapon` field, `Mode1Weapon` mod rewrite point, `Disarmed` move-block in `R/Z/X/C/V` dispatch.

---

## 17. Open Bits Remaining

1. Proficiency noun list + `SubStat` map + 1/2/3 numbers (user owes, or Luna drafts at build).
2. Heavy + Fist `LevelDamage` tuning pass (Med/Light done).
3. M3 WeaponArt dispatch detail + durability drain-amount tuning (placeholder table `{Swing=1, Blocked=2, Parried=5, HyprParried=25}`) + resummon cost numbers + successive-resummon scaling reset rule (suggested: NPC repair or death, §22.3).
4. DrakeFang-style once-only `WeaponArt` reset trigger undefined — repair? resummon? death? NPC fix? (Original sketch said "can only be used once before being reset", never defined the reset.)
5. Resonator init: CLOSED (§20). Spawn-into-fists assumed; building straight to the Mode1 weapon at `plr.new` remains an open alternative.
6. Sidearm storage + Mode1-break fallback: CLOSED (§21).
7. **Vessel level across two archetypes (added 2026-10-21, §21.6):** one `WeaponLevel` covers mode 1 and mode 2, but the two weapons can sit in different archetypes — Astral's vessel is Fractured_Kunai (Light) → ShootingStar (Heavy), so at level 9 that is `10.8` vs `23.5` damage from one level number. Either accepted as intended (the transform form hits harder) or split into `Mode1Level`/`Mode2Level`. Time's vessel is Med → Med and is unaffected.
8. **Weapon-object type rename (added 2026-10-21, §0.1):** the weapon object type in `ServerTypes.lua` is still `Resonator` while the entry shape is `WeaponEntry` and the entry records are `ResonatorData` / `VesselInfo`. Rename the weapon object to `WeaponObject` (and the moveset to `ResonatorObject`) before the surface spreads — every new file inherits the choice.
9. **Hook naming drift (added 2026-10-21):** the code spells the hooks `OnM1Hit` and `DamageDurablity` (typo); this plan specifies `OnHitPassive` and `DamageDurability`. Settle on the plan's spelling, or amend the plan — but not both.

---

## 18. Chronological Q&A Log (No Detail Spared)

* **Plan v1:** Resonator = `R/Z/X/C/V`, no modes, accessory-equip → `CurrentWeapon`, element users blocked, invisible durability (hypr big, other combat small), break = half dmg + `OGWeapon_Broken`, elements → H2H 5s → `G` resummon (Mode2 disarmed+fists+passives, Mode1 reverted); broken + `E` = no-op w/ broken model. Subset 1pt.2 with no letter moves. Weapon object via inheritance: level info, global-vs-specific on-hit, Mode1 weapon modding, weapon-specific taunts (`Taunt()`), Sword/Spear/Scythe/Scepter/Fist classes, `Template` += level/proficiency/star + `baseWeapon`, name-resolves-rest scaling off level. DrakeFang-extends-Sword sketch with once-only `WeaponArt` → `super` fallback.
* **Luna review:** fixed 4 syntax errors (§2); surfaced collisions — `ElementBase` requires modes (needs new type), `CurrentWeapon`-as-string-key everywhere (keys must not change), `EquipModule` Mode-gates, `G` transform collision, durability storage location, `BlockModule` hook sites, `BlockDmg` rename cost, `M3` binding absence, `TauntAnim` storage, H2H fallback identity, no-letter subset typing, `Mode1Weapon` string mod path, TYPE SYNC.
* **User locks (round 1):** (1) Element kept + new `Weapon` field holding the obj. (2) Only the model becomes broken. (3) Resonators have no modes; element-check for resonators only, not stat-sticks. (4) Mode1 already reverted so Revert no-ops; Mode2 needs the new handling; resonator `E` normal w/ broken model. (5) Durability as attribute inside base class, persists until elemental resummon or NPC fix. (6) Every aggressive combat action drains except spells (not yet existent). Part 2: (1) yes 2 levels. (4) Modding = elemental Mode1 → whatever weapon. (5) Specific replaces, manual paste for chains. (6) TauntAnim in Data table. (8) Any-to-any mod, Mode1 gate only, NPC only attempts Mode1 but server still gates.
* **User correction:** resonator/stat-stick break does NOT go to fists — stays on broken weapon (§6b). Fists only for elementals.
* **Stat-sticks:** same as resonators for break/durability (§4).
* **Element gate:** non-nil element obj (§3).
* **Data-table pass:** max level 11 + user table (§10) → hardcoded archetype table agreed; proficiency rolled per drop + modifiable without level wipe (§11); `SwingVFX` = `Instance` (§8).
* **Fists:** base unbreakable, Gauntlets breakable (§9).
* **Proficiency pool:** global noun→substat, warrior-mage justification (§12).

---

## 19. Verbatim Source Material (Unaltered — Typos Preserved)

### 19.1 Original inheritance example (opening message)

```lua
local Animal = {}
Animal.__index = Animal

function Animal:new(name)
    local instance = setmetatable({}, self)
    instance.name = name or "Unknown Animal"
    return instance
end

function Animal:speak()
    print(self.name .. " makes a generic sound.")
end

return Animal
```

```lua
local Animal = require("Animal") -- Import parent module

local Dog = {}
Dog.__index = Dog
Dog.super = Animal -- Assign 'super' manually right here

-- Establish inheritance chain
setmetatable(Dog, { __index = Animal })

function Dog:new(name, breed)
    -- Call parent constructor via 'self.super' or 'Dog.super'
    local instance = Dog.super:new(name)

    -- Switch the instance metatable over to Dog
    setmetatable(instance, self)

    -- Apply child properties
    instance.breed = breed or "Mixed"
    return instance
en

function Dog:speak()
    -- Explicitly invoke the parent logic passing 'self' manually
    Dog.super.speak(self)
    print("Woof!")
end

return Dog
```

### 19.2 Original Sword / DrakeFang sketches (opening message)

```lua
// lets say the DrakeFang


-- so first we would have the sword class

local Sword = {}
Sword,__Index = Sword

type sword = {
data = {
hitbox: vect3
SwingVFX: instance
Damage : number
DamageType: --> this would need to be some type that says Pierce,Blunt,Slash,  for Phys or What ever element (for example water, fire dmg, water dmg) for elemental or hybrid which could be any combination of phys and elemental
Durability :number
Weight: number --> better name for block dmg
Swing Reset: number
BonusSubStats: {} --.>bonuses for using the weapon for example wands would have bonus spell and elemental pintcy .
proficiency: string --> this would be the main substat of the weapon basically just the accessory modifier for weapons
Proficiency Level: number --> 1,2,3 for 1 stars 2 stars and 3 stars
WeaponLevel: number --> sourced from new plr data attribute called weapon level that  would be cleared if the unequipped (the level is now in the item itself) or did a weapon mod (for elemental )("It got wiped by the modding processs")
-- so on and so forth
Scaling
Knockback
ChimpDamamge
}
}



function sowrd.new()
local self = setmetatable({}:Sword,self) --> but we use our actual syntax and type casting
Set default data declared here

end

function Sword:WeaponArt()  print ("Basic Weapon Art")end ---> Super basic critcal
Function Sword:Taunt() print ("Nah nah bo bo") end --> super basic taunt
Function  Sword:OnHitPassive() print("ooooo bleeeed") end --> lets say sword has bleeed

return sword



-- Then in Objects/Weapons/DrakeFang.lua

Local Drakefang = {}
require(Sword)
Drakefang.__index =  Drakefang
Drakefang.Super =  Sword


Function DrakeFang:WeaponArt() -- this is for a gimmick weapon where it busted weapon art can only be used once befriend being reset
	If not have  used  then
	Print("super weapon art)
	Else
		self.super.WeaponArt(self)
	End
end




return drakefang
```

> **Evolution note (corrected 2026-10-15):** the original DrakeFang sketch fell back via `self.super.WeaponArt(self)` — and that stands. The replace-don't-chain ruling turned out to be **OnHit-only**; for `WeaponArt` the conditional super fallback is the intended pattern (the whole point of super). Reset trigger for the once-only flag was never defined (§17.4).

### 19.3 Original level table (user message, blanks preserved)

|                        | Still Needs adjustin |                 |                |
| ---------------------- | -------------------- | --------------- | -------------- |
| Med - Done  <br>weapon | Heavy  <br>weapon    | Light weapon    | Fist weapon    |
| Lv 1 - 10dmg           | Lv 1 - 20dmg         | Lv 1 - 6dmg     | Lv 1 - 10dmg   |
| Lv 2 - 11dmg           | Lv 2 - dmg           | Lv 2 - 6.6dmg   | Lv 2 - 11dmg   |
| Lv 3 - 12dmg           | Lv 3 - dmg           | Lv 3 - 7.2dmg   | Lv 3 - 12dmg   |
| Lv 4 - 13dmg           | Lv 4 - dmg           | Lv 4 - 7.8dmg   | Lv 4 - 13dmg   |
| Lv 5- 14dmg            | Lv 5 - dmg           | Lv 5 - 8.4dmg   | Lv 5- 14dmg    |
| Lv 6 - 15dmg           | Lv 6 - dmg           | Lv 6 - 9dmg     | Lv 6 - 15dmg   |
| Lv 7 - 16dmg           | Lv 7 - dmg           | Lv 7 - 9.6dmg   | Lv 7 - 16dmg   |
| Lv 8 -17dmg            | Lv 8 - dmg           | Lv 8 - 10.2dmg  | Lv 8 -17dmg    |
| Lv 9 - 18dmg           | Lv 9 - dmg           | Lv 9 - 10.8dmg  | Lv 9 - 18dmg   |
| Lv 10 - 19dmg          | Lv 10 -  dmg         | Lv 10 - 11.4dmg | Lv 10 - 19dmg  |
| Lv MAX - 20dmg         | Lv MAX - 25 dmg      | Lv MAX - 12dmg  | Lv MAX - 20dmg |

User note attached: "although its still needs tweaking for hvy, and fist and do you think we should split it up into the weapon types?" — answered in §10 (archetype split, Heavy filled 20→25 linear pending tuning).

### 19.4 Verbatim follow-up rulings

* *"for break it would also be go to broken for resonators not fists (fists is only for elementals)"* (admitted with *"excatly for 4 i lied"*)
* *"statsticks are same as reonstor"*
* *"anyone with a non-nil element obj"*
* *"for 2. No they will break since there would be Gauntlets but for base fist no"*
* *"1. the max is 11 so lets Balance it or we could hard code it in a table like [table]"* / *"2. rolled per drop and can be modifed --. doesnt wipe level as it not a complete weapon swap"* / *"3. INstance"*
* *"profiency pool is legit just a noun + the sub stat it would buff. For exmaple Precision --> Crit Rate UP!"*
* *"pool will stay global becuase some people might want ot become warrior mages and who knows the stats from the profienicy would make thier build viable enough to be used"*
* *"ok whats next. Lets valut log this is absolutly no detail spared"*
* **Clarification (2026-10-15):** *"i only meant replace not chain for the OnHit — the whole point of super [is] for conditionals like the Drakefang [that] require previous behaviour."* So: `OnHitPassive` = replace (paste to combine), `WeaponArt` = conditional super fallback. §§2, 7, 8, 13, 19.2 corrected accordingly; round-1 bullet (5) above is superseded in part.
* **Init flows walked (2026-10-15, §20):** spawn-into-fists assumed (straight-to-Mode1-weapon alternative left open); factory fresh-instance-per-character rule (shared singletons would leak durability/`UsedArt` across players); resonator equip needs a NEW route carrying entry `UID` (`InventoryUI.UseItem` only routes Accessories today).
* **Gate collision found + resolved (2026-10-15, §20):** `plr.new` falls back to Astral when `Data.Element == "..."`, so a literal `Element ~= nil` gate would reject every player. Resolved as the dual gate (`~= nil AND ~= "..."`); Astral fallback flagged debug-only, slated for removal.
* **Persistence locked (2026-10-15, §20):** death does NOT repair (cache lives on session-persistent `PLR`); durability ALSO written to the database via `ItemData.Durability` + writeback on damage/repair.
* **Item types locked (2026-10-15, §20):** new `ItemInfo` `Type="Resonator"` / `"StatStick"` (`StackType="Non-Stackable"`, equip metadata TBD at build).
* **Terminology fix (2026-10-15, §21.1):** *"Unequip is setting the weld back to HoldingWeaponWeld and Equipped to false (the substat bonus still appies)"* vs *"Removing is getting back into an inv object (the subststat bonus is now removed)"*. Unequip = stays on body, bonuses stay, `CurrentWeapon` stays, instance stays live. Remove = back to bag-object, bonuses stripped, instance stashed. Flow C step 7 (strip-on-unequip) superseded.
* **Slim entries v2 (2026-10-15, §21.2):** *"since the worth flieds aret needed - we only need Level, Duraablity, Proficency and its star level"*; *"Location wont be needed becuase it not an item anymore at that point its its own moveset/weapon and un remove all it will occupy first hotbar or move to bag"*; *"Bound yes"*.
* **Sidearm rulings (2026-10-15, §21.4):** types = *"stats sticks only"*; on transform *"it gets hidden compltely and the stats arent given (I dont even think should have any)"*; *"no moveset resontors and elements are always muttlay exculsuve"* (both directions).
* **Sidearm storage (2026-10-15, §21.3):** *"how sidearms are stored --> lowkey lets just use Resontor again"* → single `SlotData.Resonator` field for whichever weapon entry is live.
* **Mode1-break fallback changed (2026-10-15, §21.5):** *"when a mode1 breaks it goes to thier sidearm if they have one if not -->fists"*.
* **Lockout deleted (2026-10-15, §§6, 21.5):** *"lets get rid of that lock out since i forgot to mention that its costs MF and Mana to resummon"* — resummon is spend-or-fail, not a timer. G-resummon composition *"yup"*-confirmed (repair + wield element weapon, sidearm re-hidden).
* **Edge-case rulings (2026-10-15, §22):** respawn = *"base or sidearm for elemenatals and needs manual mode1 - unequipped tho"*; mod target = *"you need it to be equippeed - dont worry about this, it would require creating a dialogie trree to open a ui element that would handle it"*; resummon = *"Flat each time but we can actuall scale it with successive resummons, it does the summmon but fails"*; sidearm base kit = *"yeah duh it only gets no letter skills"* (swings + art work).

---

## 20. Init Flows & Session/DB Persistence (Locked 2026-10-15)

Grounding: `plr.new` (`Objects/plr.lua`) builds the element via `require(Element[target]).new()` (falls back to Astral when `Data.Element == "..."` — debug only, slated for removal); `SetupStates` hardcodes `CurrentWeapon = "Fists"` with the comment *"I would replace this with the player's weapon in .Data when i add non moveset restricted weapons"*. `npc.lua` hardcodes `CurrentWeapon = "Fractured_Kunai"` + `ChangeWeapon` for mobs, `Element.new()` for Boss/Humanoid. Client `Keybinds` fires `Moves_Event "R/Z/X/C/V Move"`, `WeaponsEvent "Equip/UnEquip"`, `Transform "Mode 1/2/Revert"` (no M3, no resummon path — both new at build).

### 20.1 Flow A — Player spawn (elemental, e.g. Time/DrakeFang)

1. `plr.new(Player, Slot)` → profile → `ElementModule.new()`.
2. **New:** `self.Element.Weapon = WeaponFactory.Get("Fists", nil)` — spawn state is always bare fists (unbreakable, §9). `CurrentWeapon` attribute stays `"Fists"` (existing `SetupStates` line unchanged). `SlotData.VesselInfo` is `nil` at spawn — the player owns no vessel yet (§21.6).
3. `G` → `Transform "Mode 1"` → `Mode1Init` → **new:** `plr.Element.Weapon = WeaponFactory.Get(vesselName, vesselEntry)` — `vesselName = SlotData.VesselInfo.WeaponMod or plr.Element.Data.Mode1Weapon` (the mod wins over the element's default, §21.6); `vesselEntry` carries **only** `WeaponLevel` (vessels have no proficiency and no persisted durability — §5).
4. `Helpful.ChangeWeapon` welds `RS.Models.Weapons["DrakeFang"]` (unchanged path, keyed on `CurrentWeapon`).
5. `E` → `EquipModule.EquipWeapon` → **changed:** idle anim loads from `plr.Element.Weapon.TauntAnim`, not `WeaponsAnimations[currentWeapon].Main.Idle`.
6. Assumed (open alternative): spawn-into-fists, build the Mode1 weapon at first transform — NOT building straight to the Mode1 weapon inside `plr.new`.

### 20.2 Flow B — `WeaponFactory.Get(name, entry)` (amended 2026-10-21)

1. **Resolve the module:** `specific = require(Objects/Weapons[name])`, falling back to the class default when the specific is absent (§7). A `name → class` map doubles as the whitelist — never `require` an unvalidated string.
2. **Resolve the entry** (`WeaponGet(obj, name, entry?)` — the caller may pass it; otherwise it is derived from the owner):
   * **Resonator / stat-stick:** `obj.Data.Resonator` (the live slot entry, §21.3) when its `Name` matches the requested name.
   * **Vessel:** `obj.Data.VesselInfo` does **not** hold a name — the vessel's names are derived from the element: mode 1 = `VesselInfo.WeaponMod or Element.Data.Mode1Weapon`, mode 2 = `Element.Data.Mode2Weapon`. If the requested name matches either, the entry is `{ Name = name, WeaponLevel = VesselInfo.WeaponLevel or 1 }` — **no `Durability`, no proficiency** (§5, §21.6).
   * **NPC / no owner data:** `{ Name = name, WeaponLevel = 1 }`. NPCs have no slot data, so they never take a vessel or resonator entry.
3. `obj = specific.new(entry)` — stamps Base → Class → Specific (§7): universal defaults → class defaults (`WeaponClass`, `Archetype`, bleed, basic art/taunt, `BonusSubStats`) → specific overrides (OnHit replaces, art uses conditional super, `DamageMult`, VFX, `TauntAnim`). The constructor receives the **entry**, never the owner.
4. Apply entry: `WeaponLevel` (clamped 1–11, default 1) → `obj.WeaponLevel`; `Proficiency`/`ProficiencyLevel` where present; `Durability` where present, else fresh `MaxDurability` (vessels always take the fresh path).
5. Return; caller assigns `Element.Weapon` / `Resonator.Weapon`. Swing-time: `GetDamage() = LevelDmg[Archetype][WeaponLevel] × (broken and 0.5 or 1) × (DamageMult or 1)`.
6. **Iron rule:** factory NEVER returns a shared instance — `Durability`/`UsedArt` are per-character mutable state. Two DrakeFang holders = two objects (NPCs included). A cache hit would leak one player's hypr-parry onto everyone's sword.

### 20.3 Flow C — Resonator / stat-stick session

1. Hotbar activation → **new route:** `ItemInfo` `Type="Resonator"` / `"StatStick"` → resonator equip request carrying the entry `UID` (new remote or `WeaponsEvent "EquipResonator"`). `InventoryUI.UseItem` only routes Accessories today.
2. **Dual gate:** `hasElement = plr.Element ~= nil and plr.Data.Element ~= "..."` → `if isResonator and hasElement then reject`. Stat-sticks skip. (Why dual: the Astral fallback makes literal non-nil true for every player today.)
3. **Build or rehydrate:** `plr.ResonatorCache[uid]` hit → reuse instance (keeps `Durability`/`UsedArt`/broken — this is what makes "persists until NPC fix" true across unequips; fresh builds would silently repair). Miss → `ResonatorModules[name].new()` + `WeaponFactory.Get(res.Data.WeaponName, entry)`.
4. Assign: `plr.Resonator = res`; `CurrentWeapon` = weapon name; `ChangeWeapon` welds model (`_Broken` variant if flagged); apply `BonusSubStats` + proficiency payout; mirror `WeaponBroken` (+ resonator name) to char attributes.
5. Moves: server move handler gets a **new first branch** — `if plr.Resonator then plr.Resonator:R/Z/X/C/V(char) ... return` — ahead of Element dispatch. Usable while broken (half dmg). Stat-stick equipped + move pressed → no-op (must NOT fall through to a nil Element).
6. M3 → `plr.Resonator.Weapon:WeaponArt(char)`. Swings resolve damage/VFX/passive from the instance, not `getStats(CurrentWeapon)`.
7. `E` unequip → unweld, `CurrentWeapon → "Fists"`, strip buffs, stash instance to `plr.ResonatorCache[uid]`. Durability untouched.
8. NPC fix (`CanInteract` prompt path, which already preempts `E`) → `Weapon:Repair()` on active/cached instance, clears flag, re-welds clean model if equipped.
9. Death → no repair; cache rides session-persistent `PLR` through respawn.
10. DB → `entry.Durability` writeback on every damage/repair; profile save persists it across sessions; re-equip rehydrates from entry (§11).

---

## 21. Entry Storage, Equip Terminology & Sidearms (Locked 2026-10-15)

### 21.1 Terminology: equip / unequip / remove (user correction)

Prior Flow C step 7 (strip buffs + stash on unequip) was wrong. Locked meanings:

* **Equip (`E`):** hand weld + `Equipped = true`.
* **Unequip (`E`):** torso/idle weld + `Equipped = false`. Substat bonus **stays**, `CurrentWeapon` stays, live instance stays. (Name note: user said "HoldingWeaponWeld"; `EquipModule.UnequipWeapon` writes the torso `IdleWeaponWeld` — intent adopted, exact weld name TBD at build.)
* **Remove:** entry back to a bag-object (first free hotbar slot, else bag). Substat bonus **stripped**, live instance stashed to `plr.ResonatorCache[uid]`, durability preserved.

Rule of thumb: stats count while the weapon is anywhere on your person (hand or back); they stop the moment it's an inventory object.

### 21.2 `ResonatorData` v2 (slim — replaces the 4-field `ItemData` subset for these)

```lua
ResonatorData = {
  Name: string,                -- resonator / stat-stick name (resolver key)
  UID: string,                 -- rehydrate key for plr.ResonatorCache
  WeaponLevel: number,         -- 1-11
  Durability: number?,         -- nil = full; write back on damage/repair (§20)
  Proficiency: string?,        -- rolled noun
  ProficiencyLevel: number?,   -- 1|2|3 stars
  IsBound: boolean?,           -- kept: boss-drop binding matters
  BoundUserId: number?,
}
```

Dropped: `Location` (not an item — its own moveset/weapon), `Stat_Rolls`, `ArtefactType`, `Modifiers`, `Count`. Routing consequence stands: no `Location` means hotbar-Location routing can't address these — equip/activation rides the UID-keyed resonator path + storage UI.

### 21.3 `SlotData.Resonator` — the weapon entry field (amended 2026-10-21)

```lua
	Resonator = nil :: ResonatorData?, --> whichever weapon entry is live (see below); nil = none
```

Single field, three occupants depending on build: brawler's lettered resonator, brawler's stat-stick, or element user's sidearm stat-stick. Equip moves bag → slot (cf. `EquipAccessorySwap`); remove moves slot → bag, hotbar-first (cf. `UnEquipAccessoryToInventory`). Single-active-slot enforcement by replacement: equipping B removes A to a bag-object (bonuses stripped per §21.1).

**Amended 2026-10-21:** vessels are **not** stored here — a vessel has its own slot field, `VesselInfo` (§21.6). This field still carries the element user's *sidearm* stat-stick; their elemental weapon (the vessel) lives in `VesselInfo`.

### 21.4 Sidearm rules

* Element users: **stat-sticks only, base only.** In base the sidearm is a real weapon — model, stats, swings (letters never exist). On `G` transform: **hidden completely, stats stripped** — fully inert, not even passives. On revert: restored as-was.
* **Lettered resonators ↔ elements: mutually exclusive, both directions.** Element user can never take a resonator; resonator user gaining an element loses the resonator to a bag-object. No sidearm exception, no base exception.

### 21.5 Mode1 break → sidearm-or-fists (changed 2026-10-15)

Break in Mode1 → forced revert to base (unchanged, §6) → wield the sidearm immediately if `SlotData.Resonator` holds one, else fists. **Lockout deleted 2026-10-15** — no 5s window in either case; you stay as-is until you `G`-resummon, and resummon costs MF + Mana (spend-or-fail, same pattern as skill `Costs`; can't pay = stay disarmed). **Confirmed 2026-10-15:** `G` with the sidearm out and a broken element weapon resummons — element weapon repaired + wielded, sidearm re-hidden per normal transform behavior (§21.4).

### 21.6 Vessel records — `SlotData.VesselInfo` (added 2026-10-21)

Elemental weapons are **Vessels**. A vessel's slot record:

```lua
local VesselInfo = {
	["WeaponLevel"] = nil :: number?, --> 1 to 11; applies to BOTH mode1 and mode2 weapons
	["WeaponMod"] = nil :: string?, --> the weapon-swap mod for mode 1 (the modded vessel's weapon name)
}
```

* **No `Name`** — a vessel's identity is derived, never stored: mode 1 = `VesselInfo.WeaponMod or Element.Data.Mode1Weapon`, mode 2 = `Element.Data.Mode2Weapon` (elements carry both — `Astral.lua:41-42`, `Time.lua:69-70`). `WeaponMod` *is* the modded weapon's name (§11 weapon-mod), and it persists across sessions.
* **No `Durability`** — vessel durability is session-scoped and lives only on the runtime weapon object (§5). No writeback; break state does not survive a session.
* **No `UID` / `IsBound` / `Proficiency`** — a vessel is not a droppable item, is not bound, and does not roll proficiency (§12 rolls on drops).
* **One level for the whole vessel** — mode 1 and mode 2 share `WeaponLevel` even though they are different weapons and can be different archetypes (open balance item, §17.7).
* **Lifecycle:** `nil` at spawn (bare fists, §20.1) → created on the first Mode 1 transform → `WeaponLevel` persists for the slot's life → weapon-mod wipes `WeaponLevel` to 1 (§11) → the vessel is rebuilt at full durability every session/respawn.
* **Type:** `Template.VesselInfo`. The factory entry is *synthesized* from it (`{ Name = <derived>, WeaponLevel = ... }`), never persisted as an entry of its own (§20.2).
* **Sourcing the element's weapons:** `Mode_Module` already resolves the element object (`getElementObj`) and computes the Mode 1 weapon name — that lookup must honour `VesselInfo.WeaponMod` for players, with the element's own `Data.Mode1Weapon` as the default and `elementStats.Mode1` as the NPC fallback.

---

## 22. Edge Cases & Final Rulings (Locked 2026-10-15)

Grounded in code: `Mode_Module` transform destroys every weapon model on the character by name before `ChangeWeapon`, and `Combat_Data.Welds[Identifier]` is a single slot overwritten per transform — so destroy-on-transform / rebuild-on-revert is the only sidearm implementation, and revert must re-read `SlotData.Resonator`.

### 22.1 Respawn

Base, unequipped, always. Elementals come back with sidearm (if slotted) or fists, `Equipped = false`; re-transform is manual Mode1. Respawn never rebuilds a transformed state. (Cache + slot entries + DB all survive death; only the live character model is gone, so respawn re-welds from slot data.) **Vessel durability does not survive the respawn** — it is session-scoped (§5, §21.6), so the vessel is rebuilt at full durability; the slot keeps only `WeaponLevel` and `WeaponMod`.

### 22.2 Mod target ownership

The target weapon must be equipped. Enforced by the mod NPC's dialogue-tree UI at build time — no server-side catalog validation needed for planning.

### 22.3 Resummon costs

Flat MF + Mana base, scaling up with successive resummons. Failed afford: the summon plays but fizzles, pools untouched (atomic fail per the `ManageCosts` convention). Scaling-counter reset rule TBD — suggested: NPC repair or death (§17.3).

### 22.4 Sidearm base kit

Full weapon minus letters: swings + M3 WeaponArt work, `R/Z/X/C/V` don't exist. (Confirmed with an entirely reasonable "yeah duh".)

### 22.5 Already covered — no new rules needed

* Single weld slot → sidearm + element weapon can never both be welded; destroy/rebuild is the implementation, not a choice.
* Transform destroy-loop matches models by name — it must also match `_Broken` variants or broken models survive transforms as ghosts.
* Hypr-punish vs unbreakable fists: `DamageDurability` early-returns, punish proceeds. No special-casing.
* M3 while broken: allowed (resonators stay usable broken) at half damage; elemental-broken means fists art.
* Bag-full on forced removal: bag is unbounded, only hotbar caps at 10 — removal always succeeds, worst case it lands in bag.
* Trading/dropping damaged gear: durability rides the entry, stays broken for the buyer, any NPC can fix. Just don't "repair on trade" by accident.

---

*Next action when approved:* supply §17.1–17.2 numbers (or delegate), detail §17.3 (M3 dispatch + drain amounts + resummon numbers/scaling reset), answer §17.4 (art reset trigger), then build in the §16 order (factory + `Sword`/`DrakeFang` proof-of-concept first so the `getStats` shim keeps everything else green).
