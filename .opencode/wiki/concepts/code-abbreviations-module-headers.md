# Code Abbreviations and Module Headers

Date: 2026-10-20
Status: reference
Source docs: src/ (surveyed 2026-10-20, 124 game module files)

The house shorthand for Roblox services, containers, folders and modules — what
each abbreviation expands to, when to use it, and the copy-paste headers for
new files. Abbreviations are load-bearing: they are how a reader knows, before
reading a line, that a value is a Roblox container or a project folder.

## Container and service aliases

| Alias | Expands to | Notes |
|---|---|---|
| `RS` | `game:GetService("ReplicatedStorage")` | 61 files. The default for anything a client may also read. |
| `SS` | `game:GetService("ServerStorage")` | 42 files. Server-only modules. |
| `SSModules` | `SS.Modules` | 24 files. Bind it once, then require through it. |
| `RSModules` | `RS.Modules` | 19 files. Same, for the shared tree. |
| `Dictionaries` | `SSModules.Dictionaries` | The data tables (`NPC_Info`, `ItemInfo`, `SkillInfo`, `RaceInfo`, `WeaponStats`…). |
| `Players` | `game:GetService("Players")` | Spelled out in 32 files; `plr` is reserved for *player objects*, not the service. |
| `PS` | `game:GetService("PhysicsService")` | Collision groups. |
| `CS` | `game:GetService("CollectionService")` | Tags. |
| `TS` | `game:GetService("TweenService")` | |
| `UIS` | `game:GetService("UserInputService")` | `uis` (lowercase) in 2 files — pick one. |
| `Cast` | `RS.Modules.Cast` | The house raycast helper. **All raycasts go through `Cast.Ray`** — never raw `workspace:Raycast`. |

> **Naming trap:** `SS` = ServerStorage, `RS` = ReplicatedStorage. They are
> one letter apart and mean opposite halves of the replication boundary.
> Read them aloud when pairing them.

## Workspace / ReplicatedStorage folder aliases

| Alias | Expands to | Notes |
|---|---|---|
| `NPCFolder` | `workspace.NPC` | Where NPC models live (`npc.lua` parents into it). |
| `VFXFolder` | `workspace.VFX` | |
| `CharactersFolder` | `workspace.Characters` | |
| `Events` | `RS.Events` | 27 files — the project's event bus. |
| `Models` | `RS.Models` | |
| `Welds` | `RS.Welds` | |
| `Tool_Folder` | `RS.Tools` | |
| `WeaponAnimations` / `WeaponAnims` | `RS.Animations.Weapons` | Two spellings coexist; prefer `WeaponAnimations`. |
| `AnimationsFolder` | `RS.Animations` | |

## Module aliases

Modules are aliased by their **role**, not by their folder:

| Alias | Module | Notes |
|---|---|---|
| `ServerTypes` | `SS.Modules.ServerTypes` | Server-side type surface. **Type sync lives here** — when you add a method to a game object, its `export type ...Methods` must be updated here (and `ClientTypes.lua` for client-visible ones). |
| `ClientTypes` | `RS.Modules.ClientTypes` | Shared/client type surface. |
| `Movement` | `RS.Modules.Movement.Objects.Movement` | 12 files. |
| `MovementData` | `RS.Modules.Movement.Data` | 16 files — the movement tuning tables. |
| `SpeedMods` | `RS.Modules.Movement.Ultils.Speed` | 14 files. |
| `FlowManager` | `RS.Modules.Movement.Ultils.Flow` | 10 files. |
| `CameraLocks` | `RS.Modules.Movement.Ultils.CameraLocks` | The single owner of `Humanoid.AutoRotate`. |
| `CombatHelper` | `SS.Modules.Combat.CombatHelper` | |
| `Combat_Data` | `SS.Modules.Combat.Data.CombatData` | 10 files. |
| `HelpfullModule` | `SS.Modules.Other.Helpful` | Note the spelling — it is `Helpfull` in the source, not `Helpful`. |
| `NPC_Dictionary` | `SS.Modules.Dictionaries.NPC_Info` | `npc.lua` uses this name. |
| `NPC_Class` | `SS.Modules.Objects.npc` | Brains use this name. |
| `npcModule` | `SS.Modules.Objects.npc` | 5 files — the same module under a different alias. |
| `AcessoryManager` | `SS.Modules.Other.AccessoriesManager` | **Misspelled in the source** (`Acessory`, `AcessoryWelds`). It is consistent, so it works — but do not "fix" it in one place only; grep first. |

## Domain shorthands

| Short | Means | Notes |
|---|---|---|
| `char` | the character `Model` | 91 files. |
| `plr` | **ambiguous** — see below | 48 files. |
| `hum` | the `Humanoid` | 60 files. |
| `HRP` | the `HumanoidRootPart` | 40 files. |
| `obj` | the brain's `Object` blackboard (AI state) | 13 files. |
| `sm` | the `StateMachine` instance | Only in the FSM brains. |
| `Cast` | the raycast helper | See above. |
| `CharToNPC` | player → NPC lookup table | `npc.lua`. |

> **`plr` means two different things.** In `plr.lua` and the data layer it is
> the **PLR object** (the data wrapper around a player). In `InventoryManager`,
> `AccessoriesManager` and most gameplay code it is the **Roblox `Player`
> instance**. Both are common; mixing them in one scope is not. When both are
> needed, name the second one (`playerInstance`) rather than overloading.

## The standard headers

**Server-only module** (`src/ServerStorage/…`):

```lua
local ModuleName = {}

local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules

local ServerTypes = require(SSModules.ServerTypes)
local SomeDictionary = require(SSModules.Dictionaries.SomeDictionary)

-- module body
return ModuleName
```

**Shared module** (client + server, `src/ReplicatedStorage/…`):

```lua
local ModuleName = {}

local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local ClientTypes = require(RSModules.ClientTypes)

-- module body
return ModuleName
```

**With workspace filters** (movement modules that raycast):

```lua
local VFXFolder = workspace:WaitForChild("VFX")
local NPCFolder = workspace:WaitForChild("NPC")
local CharactersFolder = workspace:WaitForChild("Characters")
```

**Character-object module** (the `PLR` / `NPC` wrappers):

```lua
local plr = {}
plr.__index = plr

local SS = game:GetService("ServerStorage")
local RS = game:GetService("ReplicatedStorage")
local SSModules = SS.Modules
local RSModules = RS.Modules
local ServerTypes = require(SSModules.ServerTypes)

type PLR = ServerTypes.PLR
```

## Rules

1. **Alias the container once, at the top of the file.** `SS`, `RS`,
   `SSModules`, `RSModules` are bound before anything else that needs them.
2. **Prefer `SSModules.X` over `SS.Modules.X`** in require paths — 91 uses
   versus 28. Same for `RSModules` (62 versus 58). Binding the folder once
   and reusing it keeps the path short and the intent obvious.
3. **Do not bind the same container twice.** Six files declare both `SS` and
   `ServerStorage` (or both spellings of a service) — e.g.
   `AccessoriesManager.lua` has `local SS = …` *and* `local ServerStorage = …`
   for the same service. Pick the alias and delete the duplicate.
4. **A short name must be unambiguous to a reader who has never seen the
   file.** `SS`/`RS` pass because they are house-wide. A novel three-letter
   abbreviation for a one-off concept does not — name it in full.
5. **Never single-letter locals** (`c`, `h`, `v`, `e`) and no repeated inline
   casts — bind once with the type (`local rootPart = … :: BasePart?`) and use
   the name. `HRP`, `hum`, `char` are the accepted short forms; `sm` and `obj`
   are used sparingly and only inside the brain.
6. **Services keep their full names** unless the house already shortens them
   (`PS`, `CS`, `TS`, `UIS`, `SFX`). `Players`, `RunService`, `Debris`,
   `SoundService` are spelled out in practice.
7. **A module in `ReplicatedStorage` can never require a `ServerStorage`
   module** — the require fails by instance path. If a shared module needs
   server-only state, the data has to move (see the `StatFormulas` move from
   ServerStorage to ReplicatedStorage as the precedent).

## VS Code support (auto-import)

`.vscode/luau.code-snippets` carries the five house container aliases as
snippets:

| Prefix | Expands to |
|---|---|
| `ss` | `local SS = game:GetService("ServerStorage")` |
| `rs` | `local RS = game:GetService("ReplicatedStorage")` |
| `ssmodules` | `local SS = …` **and** `local SSModules = SS.Modules` |
| `rsmodules` | `local RS = …` **and** `local RSModules = RS.Modules` |
| `ts` | `local TS = game:GetService("TweenService")` |

The module snippets insert the **whole chain**, service line included,
because the `nearestAbsolute` require style can only write
`require(SSModules.X)` when `SSModules` is actually bound above it — one
`ssmodules` at the top of a file is what makes every later require
house-style.

Trade-off: in a file that *already* binds `SS`, `ssmodules` adds a second
`local SS = …`. That is harmless at runtime (same value, second binding
shadows the first) and costs one selene `shadowing` warning — the codebase
already carries 36 of those.

Two non-obvious details:

- **Snippets, not LSP auto-import.** luau-lsp's own auto-import cannot
  produce these *names*: offered a `ReplicatedStorage` service it proposes
  `local ReplicatedStorage = game:GetService("ReplicatedStorage")`, never
  `local RS = …`. The alias name is not inferable, so the binding is a
  snippet.
- **The file must be `luau.code-snippets`, not `lua.code-snippets`.** The
  extension registers the language id `luau` for both `.lua` and `.luau`, and
  a snippets file is matched by language id.

**Requires are written house-style too.** `.vscode/settings.json` sets:

```jsonc
"luau-lsp.completion.imports.requireStyle": "nearestAbsolute"
```

`nearestAbsolute` is the Roblox-only mode that writes a require **relative to
the nearest alias local** that resolves to a known ancestor instance — so the
LSP proposes `require(SSModules.Dictionaries.NPC_Info)` and
`require(RSModules.Movement.Data)` instead of a root-relative path. It
resolves the alias through the sourcemap, so the alias local must be in scope
for it to be chosen; where no alias is in scope it falls back to the absolute
root path, which is the one case that is not house style (bind `SSModules` /
`RSModules` first, or use the `modss` / `modrs` header snippets).

## Related

- Vault/Documentation/Movement - Rig Rotation Authority.md
- Vault/Documentation/Race Accessories.md
- Vault/Documentation/NPC Rig Lifecycle.md
