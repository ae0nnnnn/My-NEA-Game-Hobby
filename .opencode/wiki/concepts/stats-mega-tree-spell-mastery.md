# Stats Mega-Tree and Spell Mastery — Design

*Created 2026-09-18. Source: NEA stat dump + planning threads.*

## 0. Summary

- **Mega-tree** — one infinite canvas, sectioned per stat. Not 6 separate trees, not `Configuration` place-file blobs.
- **Spell mastery** — fully isolated per-spell trees. Spells are NOT mega-tree nodes. Learned via scroll/gold at spell NPCs, then advanced via `Cash + Level + SPT` per node. Variants can change `SlotType`.
- **Resets** — NPC-gated or Robux paywall for lazy players.

## 1. Why Tables Over Dialogue `Configuration` Nodes

| | Tables (`StatTreeInfo.lua`) | Dialogue `Configuration` (`RS.Dialogues.Dialogue_Configs`) |
|---|---|---|
| Git diff/review | Yes — plain Luau in `src/` | No — binary place file |
| Luau strict types | Yes (`ClientTypes.lua` / `ServerTypes.lua`) | No |
| Server validation | Trivial (`CanUnlock` pure function) | Requires `ObjectValue` walker |
| Editor | Code-first; optional viz plugin later | Plugin required; today's walker missing (`OnClientEvent` absent in `src/`) |

Current dialogue pattern — `src/ServerStorage/Modules/Other/DialogueModule/Dialogueinfo.lua`, `src/ServerStorage/NodePresets/Condition/Condition.lua` (`priority` branching), `src/StarterPlayer/StarterPlayerScripts/Promp_Handler/init.client.lua:183` — proves viz works but is wrong source-of-truth for balance data. Keep `Configuration` for Ultra quest scaffolding if you want, not for skill definitions. Viz can be built later as a read-only renderer of the table.

## 2. Mega-Tree — Sections

### 2.1 Layout

- **One `MegaTree`** with `Sections: {[Stat]: Section}` and flat `Nodes: {[Id]: Node}`.
- Sections are visual boxes on a single pan/zoom canvas (`CanvasGroup`).
- No cross-section edges except explicit synergy (e.g. `Delayed Slashes` for DEX/AGL) modelled as `AnyOf` prerequisites, not a line.

```
MegaTree
├── Sections
│   ├── VIT  Kind=TalentTree  (no classes — support)
│   ├── END  Kind=TalentTree  (no classes)
│   ├── AGL  Kind=TalentTree  (talent-heavy, no classes — DEX already covers AGL fantasy)
│   ├── WPN  Kind=TalentTree  (talents + some skills, no classes)
│   ├── STR  Kind=ClassTree   (3 Sub → 4 Class → 5 Ultra)
│   ├── DEX  Kind=ClassTree   (3 → 4 → 5)
│   └── SPT  Kind=ClassTree   (3 → 4 → 5)
├── Nodes
└── Edges
```

- Class sections: exactly 3 SubClasses → 4 Classes → 5 UltraClasses per `ClassTree` (WPN excluded). Enforced at data validation.
- Talent sections: linear tiers, no `ClassUnlock` nodes (`if Stat=="WPN" and Kind=="ClassUnlock" then error()`).

### 2.2 Node Type

```lua
-- src/ServerStorage/Modules/Dictionaries/StatTreeInfo.lua
export type NodeKind = "Talent" | "Skill" | "Innate" | "ClassUnlock"
export type StatTreeNode = {
    Id: string,            -- e.g. "DEX_TendonSlice"
    DisplayName: string,
    Description: string,
    Stat: StatName,        -- "VIT"|"END"|"STR"|"DEX"|"SPT"|"AGL"|"WPN"
    Kind: NodeKind,
    Tier: number,
    Cost: number,          -- SkillPoints; 0 for Ultra (sparring-gated)
    StatReq: {[StatName]: number}?,
    LevelReq: number?,
    Prerequisites: {string}?,        -- AND; use AnyOf: {{string}} for OR
    MutuallyExclusive: {string}?,    -- e.g. Dark Arts vs Arch-Wizard
    ClassLock: string?,              -- nil = universal (Raging Blow, Delayed Slashes)
    IsUniversal: boolean?,
    Slot: "Combat"|"Mobility"|"Support"|"WildCard"|"None"?, -- slot contention for mega skills if needed
    RequiresQuest: string?,          -- Ultra only
    RequiresWins: number?,           -- Ultra: 5 sparring
}
```

- Class progression is just `ClassUnlock` nodes: `Shinobi {Prereqs={"Rogue"}}`.
- Lockout: `ClassPath: {[Stat]: string}` + check — picking one branch blocks siblings unless reset.
- Ultra: `Cost=0`, gated by `RequiresQuest` + `RequiresWins`, no `SkillPoints`.
- WPN examples: `WPN_SlashStorm` stays as `Skill` in WPN section; no class chain.

### 2.3 Concrete Examples from Dump

- `DEX_TendonSlice -> DEX_AnkleCutter` (slide 360, disables mobility 20s)
- `STR_InTheZone` (5 parries → zone 20s, crit window)
- `STR_MartialArtist {Innate=VowOfTheFist, Talent=FlowingWaters (Capoeira/Boxing/Judo/Drunken)}`
- `AGL_FleetFoot -> FloatLikeAButterfly -> Slipstream -> Aceler8`
- `SPT_Necromancer {SoulCollection/Offering/Evolution/Summon} -> Marionette {Spool/Snare} vs Wraith`

## 3. Spell Mastery — Separate System

Spells are NOT mega-tree nodes. Current stubs: `src/ServerStorage/Modules/Dictionaries/SkillInfo.lua:Elements` (empty `Name`s), `src/ServerStorage/Modules/Element/_Template.lua`, `Astral.lua`/`Time.lua`, `Template.SLOT_1.Skills: {SkillData}`, `Cash`, `SPT`. No scroll/shop yet (`grep scroll|Tome` = 0). Clean slate.

### 3.1 Acquisition

- Scroll item: `ItemInfo.lua` new `Type="SpellScroll" {SpellId="Fireball"}`.
- Or gold purchase at spell NPC (new `Dialogueinfo.lua` entry `SpellTrainer_*` + `Dialogue_Configs/SpellShop`).
- On learn: `LearnSpell(plr, spellId)` → appends to `Skills[]`, creates `SpellMastery[spellId] = {Level=0, Variants={}}`.

### 3.2 Mastery Tree Per Spell

```lua
-- src/ServerStorage/Modules/Dictionaries/SpellMasteryInfo.lua
SpellMasteryTrees = {
  ["Fireball"] = {
    BaseSpell="Fireball",
    BaseSlotType="Combat", -- default equip slot
    Nodes: {
      ["FB_Amplify"]      = {SlotType="Combat",  CostCash={Gold=5}, LevelReq=10, SPTReq=20, Prereq=nil},
      ["FB_Negate"]       = {SlotType="Combat",  CostCash={Gold=5}, LevelReq=10, SPTReq=20, Prereq=nil, MutuallyExclusive={"FB_Amplify"}},
      ["FB_Variant_Heal"]= {SlotType="Support", CostCash={Gold=8}, LevelReq=15, SPTReq=28, Prereq="FB_Amplify"},
      -- variant SlotType may differ from base — see §3.4
    }
  }
}
```

- Per-node requirements: `Cash (Gold/Silver/Copper) + LevelReq + SPTReq`. No `SkillPoints`.
- Amplification vs negation as mutually exclusive children (your dump: "spell variants from both amplification and negation").

### 3.3 Persistence

```lua
-- src/ServerScriptService/Data/Template.lua — SLOT_1 additions
UnlockedNodes = {} :: {[string]: boolean}, -- mega-tree flat set
SpellMastery  = {} :: {[string]: {Level: number, Variants: {[string]: boolean}}},
UltraProgress = {} :: {[string]: {QuestDone:boolean, Wins:number}},
-- existing: STAT_POINTS, GeneralExp, Level, FreePoints, SkillPoints, AttributeExp, Cash, Element, Skills, Talents
```

`GENERAL` untouched. `ProfileStore.lua` / `DataManager.Profiles` already handle `Reconcile`.

### 3.4 Slot Contention — Variant Can Change Slot

- Slot is **per-variant**, not per-base-spell. A base heal (`Support`) can have a nuke variant (`Combat`) or a passive (`None`).
- Validation: `SpellMasteryService.CanEquipVariant(plr, variantId, targetSlot)` checks `Template.SLOT_1.Skill_Slots[SlotType]` occupancy (`Combat 4, Mobility 1, Support 2, WildCard 1`).
- Equip is explicit: unlock ≠ equip. Player swaps via `Skill_Slots` UI (`DataManager.SetLocation` pattern).
- Switch is atomic: `Unequip(Support1) -> Equip(Combat3)`. If target `SlotType` full, reject with `Reason="Combat slots full"` even though old slot would be freed.
- `SlotType="None"` variants are pure passives that free a slot entirely.
- Mega-tree and mastery slot checks are isolated — `StatTreeService` never checks spell slots.

### 3.5 Example Flow

1. Buy `Fireball` scroll at spell NPC for Gold.
2. Interact with same NPC → mastery tree UI (vertical, per-spell).
3. Node `FB_Amplify` requires `Gold 5, Lv 10, SPT 20` → unlock.
4. Variant `FB_Variant_Heal` requires `FB_Amplify` + `Gold 8, Lv 15, SPT 28`, `SlotType="Support"` → unlocking makes it available, equipping moves it from `Combat` to `Support` and may evict `END Bulk Up` if `Support` full.

## 4. Progression & Point Economy

- **Attribute EXP:** Fix `src/ServerScriptService/Combat/StatsManger.server.lua` — locals `EXP`/`Stat_EXP` never written back to `PLR.Data`. Should be `PLR.Data.GeneralExp -= cost; PLR.Data.AttributeExp[Stat] += cost; if >= StatFormulas.RequiredEXP(StatPoints) then IncreaseStat`.
- **Stat cap:** `STAT_POINTS` 99 per stat, 350 total cap (`if TotalPoints>=350 then return`).
- **Level gate:** Dump formula `NextLevelAllowed <= floor((avgStats + level)/1.3)` yields 76 at 99x7, 96 at 350 cap avg=50 — needs retune. Propose `RequiredLevelUpExp` sigmoid separate from `StatFormulas.RequiredEXP`, plus `CanLevelUp = avgStats >= level*0.85 and totalStats<=350`. Tune in `StatFormulas.lua`.
- **Level rewards:** Every 5 levels `+5 Health, +10 Balance Reserves, +2% PvE dmg` via `PLR:LevelUp()` -> `char:SetAttribute`.
- **Mega-tree costs:** `SkillPoints` (from levels `+2 free points per level` in dump) + `StatReq`.
- **Mastery costs:** `Cash + Level + SPT` only.

## 5. Resets & Gating

- **No reset exists today** — `plr.lua:IncreaseStat` has no `DecreaseStat/Reset` counterpart; `grep Reset` only hits `Helpful.ResetMobility`.
- **New:** `DataManager.ResetMegaTree(plr)` / `ResetSpellMastery(plr, spellId)` — refunds `SkillPoints` (or `Cash` if mastery) but optionally preserves `UltraProgress` vs full wipe (decide before Phase 2).
- **Gate:** New NPC `RespecNPC` in `Dialogueinfo.lua` with `Condition.lua` branching:
  ```lua
  -- Condition.Run(plr) -> priority
  if MarketplaceService:UserOwnsGamePassAsync(plr, PASS_ID) then return 1 end -- free
  if HasEnoughGold(plr) then return 2 end -- gold cost
  return 3 -- prompt Robux
  ```
  Monetization grep is 0 hits today — greenfield. `ProfileStore` is Money store equivalent.

## 6. Services & File Map

| File | Role |
|---|---|
| `src/ServerStorage/Modules/Dictionaries/StatTreeInfo.lua` | **NEW** — `MegaTree` + `StatTreeNode` definitions, one source of truth |
| `src/ServerStorage/Modules/Dictionaries/SpellMasteryInfo.lua` | **NEW** — per-spell mastery trees |
| `src/ServerStorage/Modules/Dictionaries/ItemInfo.lua` | Add `SpellScroll` type |
| `src/ServerStorage/Modules/Dictionaries/SkillInfo.lua` | Remains for combat resolution; mastery unlocks feed into it |
| `src/ServerScriptService/Data/Template.lua` | Add `UnlockedNodes`, `SpellMastery`, `UltraProgress` |
| `src/ServerScriptService/Data/Modules/DataManager.lua` | Fix `IncreaseStat`/`AddExperience` bugs, add `UnlockNode/CanUnlock/Reset*` |
| `src/ServerStorage/Modules/Other/StatFormulas.lua` | Add `RequiredLevelUpExp`, retune level gate |
| `src/ServerStorage/Modules/Other/StatTreeService.lua` | **NEW** — `IsPrereqsMet/IsMutuallyExclusive/HasStatReq/CanUnlock` (mega) |
| `src/ServerStorage/Modules/Other/SpellMasteryService.lua` | **NEW** — `CanUnlock/CanEquipVariant` (mastery, slot-aware) |
| `src/ServerScriptService/Combat/StatTreeManager.server.lua` | **NEW** — `StatsEvent`/`StatTreeEvent` remotes, deduct `SkillPoints`/`Cash`, apply effects |
| `src/ServerStorage/Modules/Objects/plr.lua:IncreaseStat:383` | Add `DecreaseStat`/`ResetStats` |
| `src/ReplicatedStorage/Modules/ClientTypes.lua` + `src/ServerStorage/Modules/ServerTypes.lua` | Sync `MovementObjMethods`/`PLRMethods` with new methods per `AGENTS.md` rule |
| `src/ServerStorage/Modules/Other/DialogueModule/Dialogueinfo.lua` | Add spell trainers + respec NPC entries |
| `src/StarterGui/StatTree/MegaTree.client.lua` | **NEW** — sectioned canvas, pan/zoom, tier columns, unlock RPC |
| `src/StarterGui/SpellMastery/SpellMastery.client.lua` | **NEW** — per-spell vertical tree, triggered at NPC/scroll |

## 7. UI Notes

- Imperative `TweenService` + `src/ReplicatedStorage/Modules/text/init.lua` — Fusion is installed (`src/ReplicatedStorage/Fusion/init.luau`) but unused; don't adopt now.
- Mega canvas: `CanvasGroup` + pan/zoom, sections as bordered frames, tiers as `UIListLayout` columns (Sub 3 / Class 4 / Ultra 5), edges as rotated `Frame` lines from `Edges`.
- Mastery canvas: small vertical tree per spell, reuses same node renderer filtered to one spell. Triggered via ProximityPrompt hook (`src/StarterPlayer/StarterPlayerScripts/Promp_Handler/Campfire.lua` pattern).

## 8. Phased Execution

1. **Phase 0 — Fix foundation (0.5d):** Repair `StatsManger` locals-not-persisted, `DataManager.AddExperience` wrong key, add `CanLevelUp`/`RequiredLevelUpExp`.
2. **Phase 1 — Mega data (2d):** Build `StatTreeInfo.lua` with full DEX + WPN sections as proof (covers `ClassTree` + `TalentTree`, `MutuallyExclusive`, universal nodes). Strict types synced.
3. **Phase 2 — Mega logic (2d):** `StatTreeService` + `StatTreeManager.server` remotes + NPC/Robux reset.
4. **Phase 3 — Mega UI (3d):** Sectioned canvas derived from `Edges`, unlock flow.
5. **Phase 4 — Spell mastery (3d):** `SpellMasteryInfo.lua` + `SpellMasteryService` (slot-aware `CanEquipVariant`) + scroll/gold acquisition + separate mastery UI.
6. **Phase 5 — Populate (ongoing):** Remaining sections (STR MartialArtist, SPT Necro→Marionette/Wraith, END Unfazed→Recursive Delusions, AGL FleetFoot chain), wire passives to `PassiveManger.lua`/`HitService.lua`.

## 9. Open Questions (Decide Before Phase 2)

- WPN `Cost` — `SkillPoints` like mega (current plan) or `Cash` like mastery?
- Reset refund — full `SkillPoints` refund or partial? Ultras kept or wiped?
- Variant passive (`SlotType="None"`) — allowed to free a slot entirely? Assumed yes.
- Level gate formula — adopt proposed `avgStats >= level*0.85` or keep dump's `/1.3` with cap correction?

## 10. References

- Dump stats: VIT/END/STR/DEX/SPT/AGL/WPN, sub-stats, class chains (3→4→5), 350 cap, 99 cap, general EXP → attribute EXP via `Dumbbell` training item, `Level <= (avg+level)/1.3`.
- Skills/talents dump: `TendonSlice→AnkleCutter`, `InTheZone`, `MartialArtist Vow/FlowingWaters`, `Zephyr Aftercut/FallingLeaves`, `LegSweep`, `Unfazed→Recursive Delusions`, `FleetFoot→Slipstream→Aceler8`, `Dark Arts vs Arch-Wizard`, `Necromancer SoulCollection/Offering/Evolution/Summon`, `Marionette Spool/Snare`, `Wraith`.
- Codebase: `Template.lua:1`, `DataManager.lua:1`, `StatFormulas.lua:1`, `StatsManger.server.lua:1`, `plr.lua:383`, `SkillInfo.lua:1`, `ItemInfo.lua:1`, `ProfileStore.lua`, `DialogueModule/*`, `HitService.lua`, `PassiveManger.lua`.
