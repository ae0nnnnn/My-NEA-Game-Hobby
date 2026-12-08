# Race Accessories

Date: 2026-10-19
Status: reference
Source docs: Vault/Decision Logs/Race Accessory Physics and Mass Policy.md

How a character's `Sub_Race` turns into welded accessories on load, and the
three ways that pipeline can silently fail.

## Pipeline

1. `Template.SLOT_1.Sub_Race` (default `"Arch-Draculain"`, `Template.lua:67`)
   is stored in the player's data.
2. On character load, `plr.lua:69` calls
   `AccessoriesManager.LoadRaceAcessories(plr)` — **inside**
   `LoadCharacterAppearance`, between the normal accessory equip loop and the
   `BodyColors` / skin-tone block.
3. `RaceInfo.GetRaceInfo(species, isAnomaly)` walks the `info.Races`
   categories (Celestial, Mortal) for a **species** key and returns that
   entry, plus the anomaly overlay when the flag is set (see below).
4. The loader iterates `info.PhysicalTraits` → for each body-part slot
   (`Head` / `Torso` / `Extras`) → for each item name → clones the model from
   `RS.Models.Items.Accessories` and the weld from `RS.Welds.Accessories`,
   parents them under `char.RaceAccessories` / `char.RaceAccessories.Welds`,
   and sets `weld.Part0 = char[<slot>]` and `weld.Part1 = <accessory base
   part>`.

**`weld.Part1` must be a BasePart.** `Motor6D.Part1` is typed as a BasePart
property — the engine rejects assigning the accessory *Model* (or an
`Accessory` instance) with "Unable to cast to BasePart".

**Asset shape (user-confirmed 2026-10-19): the race accessories are bare
`MeshPart`s**, not `Accessory` instances and not Models with a `Handle`. A
cloned `MeshPart` has *no children*, so a `FindFirstChildWhichIsA("BasePart")`
lookup on the clone returns nil — the attach part must be resolved as
"**if the template itself is a BasePart, use the template**; otherwise look
for `Handle` / first `BasePart` inside a Model". (An earlier Handle-first
version of the loader skipped every race accessory with a misleading
"no BasePart to weld to" warning — that version was superseded, not shipped.)

**Physics is left at the asset's defaults** — the loader does not touch
`Massless`, `CanCollide`, `CanQuery` or `Anchored` on race parts, exactly as
the equipped-accessory path in the same module does not. An earlier version
stripped them behind a `RACE_ACCESSORIES_PHYSICAL` constant; that was
reverted on 2026-10-19 because the mass argument behind it was wrong. See the
decision log.

The practical consequence: **the asset is the knob.** Whatever the MeshPart
carries in `RS.Models.Items.Accessories` is what the character gets, so
`CanCollide = false` / `Massless = true` can be authored on the MeshPart in
Studio with no code involved — the same end state as the reverted code path,
decided in the place where the asset is made.

**Race parts live in their own folder**, `char.RaceAccessories` with a
`Welds` subfolder — *not* `char.Accessories`. The equipped-accessory system
expects `Accessory` instances under `char.Accessories`; keeping the cosmetic
geometry out of that folder means the two systems never see each other's
contents.

**The regular accessory path** (`EquipAccessory`) still assigns the
`Accessory` instance to `Part1` and is **unfixed — flagged**; it is only
reachable once a player wears a hat (all accessory slots default to `nil` in
`Template.SLOT_1`, so it has never run), and `ReturnAccessory` couples to the
old `Part1` semantics (it calls `Destroy()` on `Part1`), so the unequip path
has to be reworked alongside it.

## Key semantics (decided 2026-10-19)

Three different names were being used for two different things. The
resolution:

| Name | Meaning | Where |
|---|---|---|
| **category** | `Celestial`, `Mortal` — the top-level group of species | `RaceInfo.Races` keys |
| **species** | `Human`, `Elven`, `Dullahan`, `Seraphim`, `Arch-Draculain` — the thing a character *is* | `RaceInfo.Races.<Category>` keys, `PLR.Data.Sub_Race` |
| **base race** | `Human`, `Elven` — the race an anomaly is *layered onto* | `RaceInfo.AnomalyData` keys, `BaseRace` field on a species entry |

- **The lookup key is the species** (`Sub_Race`). `GetRaceInfo` takes a
  species key, not a category.
- **The anomaly overlay is keyed by base race.** A species declares its base
  race with an explicit `BaseRace` field (`Human` → `"Human"`, `Elven` →
  `"Elven"`); a species without one is its own base race. The loader resolves
  `AnomalyData[baseRace]`, not `AnomalyData[species]` — an infected Human is
  still the Human species with an overlay on top.
- **`IsAnomaly` is a real data field now**: `PLR.Data.IsAnomaly`, added to
  `Template.SLOT_1` (default `false`, nil-safe for profiles saved before it
  existed). `AccessoriesManager` passes it to `GetRaceInfo`. Before this, the
  overlay branch was unreachable — the only caller passed no flag at all.
- **`NPC_Info.Race` is a category label** (`"Anomaly"`, `"Celestial"`), *not*
  a species key. Nothing consumes it today, so it cannot crash anything —
  but `GetRaceInfo("Anomaly")` returns nil, so anyone who wires it up must
  either use a species key or add a matching species entry. Documented in a
  comment above `NPC_Info.info`.

## The shape contract (this is where it broke)

`PhysicalTraits` must be a **map of slot → array of item names**:

```lua
PhysicalTraits = {
    Head = {"Horns", "Pointed_Ears"},
    Torso = {"Tail"},
    Extras = {},
}
```

`Dullahan` shipped as a bare array `PhysicalTraits = { "None" }`. The loader's
`for PartName, Items in pairs(info.PhysicalTraits)` then received
`Items = "None"` (a string) and `pairs("None")` threw —
`invalid argument #1 to 'pairs' (table expected, got string)`.

**Impact:** the throw happened *inside* `LoadCharacterAppearance`, so it
aborted the rest of appearance loading — the Dullahan's `BodyColors` /
skin-tone block never ran. Not a cosmetic issue.

Fixed 2026-10-19: Dullahan reshaped to `Head/Torso/Extras`, and the loader now
guards with `type(Items) ~= "table"` plus explicit `warn`s for a missing
model, a missing weld, and a slot with no matching body part on the
character (e.g. `Extras` on an R6 rig has no part to weld to).

## Three place-file dependencies (not in the repo)

`RS.Models` and `RS.Welds` **do not exist in the Rojo source** — the repo's
`src/ReplicatedStorage/` only holds `Fusion`, `Modules`, `SimplePath.luau`,
`SmartBone`. So `RS.Models.Items.Accessories` and `RS.Welds.Accessories` live
in the place file, like the orphaned `AI_Trees` folders.

Consequences:

- Whether `Horns` / `Pointed_Ears` / `Tail` (and their welds) actually exist
  **cannot be verified from the repo** — it is a Studio-side check.
- Before the 2026-10-19 fix, a missing model or weld was a **silent no-op**
  (`continue` with no log). The loader now `warn`s, so a missing asset is
  visible in the output instead of a character with no horns.
- The warns are **deduped per item per session** (`warnedRaceIssues` table +
  `warnRaceIssueOnce`): a missing asset warns once, not on every character
  load. Keys: `model:<item>`, `weld:<item>`, `part:<slot>:<item>`,
  `malformed:<race>:<slot>`.
- **The dedupe is per server session.** After adding the missing assets to the
  place file you must restart the server for the warning to re-arm — otherwise
  a stale "skipping" line keeps claiming the asset is absent.
- **Until the assets exist, the whole path is dormant**: the loader warns once
  per item and skips, so no character is affected. The attach branch is
  correct by construction but only exercisable once `Horns` /
  `Pointed_Ears` / `Tail` exist as MeshParts in `RS.Models.Items.Accessories`
  — a Studio-side step.
- `AccessoriesManager` indexes `Models.Items.Accessories` and
  `Welds.Accessories` at **module load** — if the place file ever lacks those
  folders, requiring the module errors at boot.

## Known inconsistencies

- ~~`AnomalyData` is keyed `"Elf"`, but the race is keyed `"Elven"`.~~
  **Fixed 2026-10-19**: the overlay key *and* its `BaseRace` pointer are both
  `"Elven"` now, so `GetRaceInfo("Elven", true)` can actually return an
  overlay. (The Elven anomaly case still has empty `InfectionTalents` /
  `StatModifiers` — the wiring is live, the content is not written yet.)
- **Selene 0.31 cannot parse optional table properties** (`BaseRace?: string`).
  The codebase convention is `BaseRace: string?` (nil-able *value*). Keep to
  it — the `?:` form produces 15 parse errors and a broken build.
- `Arch-Draculain` is the **default** `Sub_Race` for new characters, so the
  race accessory path runs on every character load in the current build.

## Related

- Vault/Decision Logs/Race Accessory Physics and Mass Policy.md
- Vault/Documentation/NPC Rig Lifecycle.md
- Vault/Documentation/Movement - Rig Rotation Authority.md
