---
title: ClientSkillMasterController
tags: [combat, client, module, skill, dispatcher, moveset]
sourceRefs: [src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController.lua]
lastReviewed: 2026-11-26
---

# ClientSkillMasterController

**Path:** `src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController.lua`

## Overview

ClientSkillMasterController is the **client-side skill dispatcher** (A0/A1 restructure of the P0 `RS.Modules.Combat.Skills` dispatcher). It has three jobs:

1. **Dispatch** — Routes server-fired skill phases to per-skill client modules under `Skills/Stats/<STAT>/<Skill>Client.lua`.
2. **GetMoveset** — Provides element moveset modules to the movement system (e.g., `Astral.SpotDuration`).
3. **DispatchMoveset** — Routes ByteNet `Net/Combat.InformClientSkill` packets to moveset client functions (e.g., `Astral.Dodge(char, Info)`).

**Role:** Client skill VFX dispatcher + moveset accessor. Mirrors server's `SkillMasterController`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ClientTypes` | Module | `RS.Modules.ClientTypes` | Types the `Extras: ClientTypes.SkillInfo` parameter of `Dispatch` / `DispatchMoveset` |
| `ReplicatedStorage` | Service | — | `script.Parent` = `RS.Modules.Skills` (scan root); `RS` also used by callers |

Not required by this module, but part of its contract: `Net/Combat.lua` (the packet whose `Info` table arrives as `Extras`), `EffectsModule` (primitives that skill client modules compose), `_TemplateClient` (phase API stub — lives at the Skills root outside `Stats/`/`Movesets/` so the scan skips it).

---

## Internal State

| Table | Key | Description |
|-------|-----|-------------|
| `SkillLookup` | `skillName → ModuleScript` | Scanned at require time from `Skills/Stats/<STAT>/` |
| `MovesetLookup` | `elementName → ModuleScript` | Scanned from `Skills/Movesets/` |
| `Loaded` | `skillName → module` | Lazy-cached required skill modules |
| `LoadedMovesets` | `elementName → module` | Lazy-cached required moveset modules |

---

## Configuration

### STAT_FOLDERS (Must Match Server)

```lua
local STAT_FOLDERS = { "WPN", "DEX", "STR", "AGL", "SPT" }
```

**Must match** `SkillMasterController.STAT_FOLDERS` on server. Scanner only checks these stat folders under `Skills/Stats/`.

---

## Scanning Logic (At Require Time)

### Skill Scan (`Skills/Stats/`)
1. For each `STAT_FOLDERS` folder under `Skills/Stats/`:
   - Iterates children.
   - If `ModuleScript` and name doesn't start with `_`:
     - `skillName = child.Name:gsub("Client$", "")`
     - `SkillLookup[skillName] = child`

### Moveset Scan (`Skills/Movesets/`)
1. Iterates children of `Skills/Movesets/`:
   - If `ModuleScript` and name doesn't start with `_`:
     - `MovesetLookup[child.Name] = child`

**Note:** Children starting with `_` (e.g., `_TemplateClient`) are **templates** and never dispatched.

---

## Functions

### Dispatch(char, skillName, phase, Extras) → boolean

**Purpose:** Route a server-fired skill phase to the per-skill client module (the plan A0 Stats path).

**Parameters:**
- `char` (Model) — Caster/subject character (`Data.Caster` from the packet).
- `skillName` (string) — Skill name (e.g., "SlashStorm"); must be a string or the call returns `false` early.
- `phase` (string) — `"Windup" | "Fire" | "End"`; must be a string or the call returns `false` early. Passed as `Info.Phase` by the listener — a packet without `Phase` falls out at this guard (silent `false`).
- `Extras` (ClientTypes.SkillInfo?) — the packet's `Info` table; `nil` is coerced to `{}` at the call site (`fn(char, Extras or {})`).

**Execution Flow:**
1. Validates `skillName` and `phase` are strings → else `false`.
2. `SkillLookup[skillName]` → `false` if missing (silent generic-path fallback).
3. Lazy-requires the module (pcall-guarded, cached in `Loaded`); require failure → warn + `false`.
4. `mod[phase]` → warn + `false` if the phase function is absent.
5. Calls `fn(char, Extras or {})` — the packet's `Info` table is the single second argument (there is **no** `part` argument; the old `(char, part, ...)` shape is gone).
6. Returns `true` if handled.

**Returns:** `true` = handled by a client module; `false` = no module / missing phase / bad types (skill keeps whatever generic actions already fire).

**Interactions:** Called by the `ClientSkillManager.client` listener's MovesetName-nil branch. **Zero server senders today**: `SkillMasterController.FireSkillPhase` still fires `Net/VFX.Skill`, whose client listener is pending — the branch is latent until that rewrite lands.

**Planned change (user, 2026-11-26):** each skill module will export one hub response function that routes on `Extras.Phase` (and part) to per-part handlers — the hub comment lives on `DispatchMoveset` in source. When that lands, `_TemplateClient`'s per-phase `Windup/Fire/End(char, part?)` stubs change shape too.

---

### GetMoveset(elementName) → module?

**Purpose:** Get element moveset module for movement system.

**Parameters:** `elementName` (string) — e.g., "Astral", "Time".

**Execution Flow:**
1. `MovesetLookup[elementName]` → returns `nil` if missing.
2. Lazy-requires (pcall-guarded, cached in `LoadedMovesets`).
3. Returns module or `nil`.

**Used By:** `Dodge.lua` (reads `Astral.SpotDuration`), movement system.

---

### DispatchMoveset(char, movesetName, SkillName, Extras) → boolean

**Purpose:** Route a moveset-function packet to the element moveset's client function (e.g., `Astral.Dodge`).

**Parameters:**
- `char` (Model) — Caster character (`Data.Caster`).
- `movesetName` (string) — Element/moveset name (e.g., "Astral"); non-string → `false`.
- `SkillName` (string) — Function name on the moveset table (e.g., "Dodge"); non-string → `false`.
- `Extras` (ClientTypes.SkillInfo?) — the packet's `Info` table; `nil` coerced to `{}`. For a dodge: `{ Kind = "air" | "ground" | "spot" }`.

**Execution Flow:**
1. Type-guards `movesetName` and `SkillName` → `false` if not strings.
2. `GetMoveset(movesetName)` → `false` if the element has no moveset (or require failed).
3. `mod[SkillName]` → warn + `false` if not a function.
4. Calls `fn(char, Extras or {})`.
5. Returns `true` if handled.

**Called By:** `ClientSkillManager.client` listener (ByteNet `Net/Combat.InformClientSkill`, MovesetName non-empty branch), via `task.spawn` so yielding VFX (e.g., `Astral.Dodge` tweens ~0.4s+) never blocks the wire. Silent `false` on unknown moveset/function — the listener never errors the packet handler.

---

## Adding a Skill's VFX

1. Create `Skills/Stats/<STAT>/<SkillName>Client.lua`.
2. Implement needed phases (`Windup`, `Fire`, `End`) — stubs in `_TemplateClient`.
3. **No dispatcher change** — scan picks it up at require time.
4. Skill modules compose `EffectsModule` primitives (`EmitEffect`, `GlassPulse`, `Flicker`, `Highlight`, etc.).
4. **NO raw `TweenService`/`Debris`** — locked rule (Multi-Part Skills plan P0).

---

## Wire Formats (two ByteNet packets, both Stage 1 migration)

**1. Moveset path — `Net/Combat.InformClientSkill` (LIVE):**
```lua
Combat.InformClientSkill.sendToAll({
    Caster = char,                 -- inst (required)
    MovesetName = "Astral",        -- optional string; present -> DispatchMoveset
    SkillName = "Dodge",           -- string (required)
    Info = { Kind = dodgeKind },   -- REQUIRED struct, members all optional
})
```
Sender: `PassiveManger.OnDodgeCast` → receiver: `ClientSkillManager.client` → `DispatchMoveset`. For a nil/empty `MovesetName` the same packet would hit `Dispatch` with `Info.Phase` — **no server sender does this yet**.

**2. Stats phase path — `Net/VFX.Skill` (sender live, listener PENDING):**
```lua
VFX.Skill.sendToAll({
    skillName = string,
    phase = "Windup" | "Fire" | "End",
    char = Model,
    part = number?,   -- multi-part index
})
```
`SkillMasterController.FireSkillPhase` fires this; its client listener (planned for `ClientSkillManager`) has not landed since the Events.VFX → ByteNet migration. Note `part` has **no home** in `InformClientSkill.Info` — the planned hub-function routing (per-skill hub on `Extras.Phase`/part, see the source comment on `DispatchMoveset`) is the intended replacement for the old `(char, part, ...)` call shape.

---

## Important Behaviour & Maintenance Notes

1. **STAT_FOLDERS Must Match Server:** `SkillMasterController.STAT_FOLDERS` on server must match exactly. Mismatch = skills not found.

2. **"Client" Suffix Convention:** Module name = `SkillName + "Client"` (e.g., `SlashStormClient.lua`). Dispatcher strips suffix to get `skillName`.

3. **Template Exclusion:** Files starting with `_` (e.g., `_TemplateClient`) are ignored by scanner.

4. **Silent Fallback:** Missing module → `false` (skill keeps generic CombatVFXHandler actions). Never errors.

5. **Lazy Require + Cache:** Modules required on first dispatch, cached in `Loaded`/`LoadedMovesets`. pcall-guarded so one broken module doesn't crash dispatcher.

6. **Phase Names = Wire Contract:** Renaming "Windup"/"Fire"/"End" requires server + client change (`SkillMasterController.FireSkillPhase`).

7. **Moveset Accessor for Movement:** `GetMoveset("Astral")` → returns `Astral` moveset module (e.g., for `SpotDuration`). Callers never hardcode tree path.

8. **DispatchMoveset Async:** Callers `task.spawn` this so yielding VFX (e.g., `Astral.Dodge` full-duration tweens) doesn't block the event wire.

---

## Related Pages

- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client (packet listener)]]
- [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat (InformClientSkill)]]
- [[codebase/src/ReplicatedStorage/Modules/Skills/_TemplateClient|_TemplateClient]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX (ByteNet)]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController (server)]]
- [[codebase/src/ReplicatedStorage/Modules/Skills/Movesets/Astral|Astral Client Moveset]]
- [[concepts/skill-event-routing|Skill-event routing]]