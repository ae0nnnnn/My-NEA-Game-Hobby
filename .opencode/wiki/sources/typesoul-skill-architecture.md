---
title: Type Soul — client-side skill architecture (reverse-engineered)
tags: [typesoul, research, skills, networking, remotes, vfx, external-source]
sourceRefs:
  - "Studio place: Type Soul (Subscribe to FrenchBread).rbxlx (UniversalSynSaveInstance dump)"
  - "game.ReplicatedStorage.Modules.ClientModules.ClientSkills"
  - "game.StarterPlayer.StarterPlayerScripts.PlayerManager"
  - "game.ReplicatedStorage.ClientComponents.Character"
  - "game.StarterPlayer.StarterCharacterScripts.ClientHandler"
  - "game.ReplicatedStorage.Modules.Utility.SkillReqs"
lastReviewed: 2026-11-14
---

# Type Soul — client-side skill architecture

Research against a **client-only dump**. Server code is absent by construction:
`ServerScriptService` has 0 descendants and `ServerStorage` has 0 scripts (a
client cannot see them), while `ReplicatedStorage` (3886 scripts) and
`StarterPlayer` (73) are fully present. Everything shared therefore *is*
genuinely shared; anything server-only below is **inferred** from the client
contract and marked as such.

Dump caveats: produced by *UniversalSynSaveInstance*, so every module carries
that header, locals are renamed to `uNN`/`vNN`, and all `Docs/*` type modules
have been reduced to `return nil` — exported types are **not** recoverable.

## 1. Three separate name spaces

A skill has three unrelated identifiers. Confusing them is the main trap.

| Namespace | Example | Where |
|---|---|---|
| Display / catalogue name (spaces) | `Death Flair` | `ReplicatedStorage.Modules.Utility.SkillReqs.<Name>` |
| VFX module name (PascalCase, no spaces) | `DeathFlair` | `ClientSkills.Skills.MoveVFX.<Class>.<Name>` |
| Keybind letter | `Z` `X` `C` `G` `T` `Y` `H` `F` | character attributes + `heldMoves` |

`SkillReqs` is the **canonical client-visible skill catalogue**: the Cmdr type
`skill` / `skills` (`CmdrClient.Types.Skill`) builds its fuzzy finder directly
from `SkillReqs`' keys, so "the set of skills" == "the set of SkillReqs
children". Each entry is unlock/metadata data, not behaviour:

```lua
{
    Race        = {},
    Description = "brrrrr those who know.",
    SkillBox    = true,                    -- equippable into a skill box
    StatReq1    = { SP = 30, Category = "Hakuda" },
    HakudaType  = "Both",                  -- subtype-specific fields vary
}
```

## 2. The VFX registry — `ClientSkills`

```
ReplicatedStorage.Modules.ClientModules.ClientSkills (ModuleScript)
├── ClientSkillConstants   -- SSCombo, HumanCheck, HollowCheck, CeroColors
├── ClientSkillTypes       -- returns nil (stripped)
├── ClientSkillLocals      -- shared VFX helper library, 304 lines
└── Skills (Folder)
    ├── TEMPLATE                 -- returns function() end
    ├── MoveVFX/<Class>/<Skill>  -- one ModuleScript per skill
    │     Class: Hakuda Hollow Kendo Shinigami Speed Special Healing
    │            Quincy Universal Hybrid OldHakuda Fullbringer
    ├── CameraShakes/            -- ScreenShake, ScreenShake3/4, CeroScreenShake(2)
    └── GeneralScreenChanges/    -- GrayScreen, BlinkofAnEye
```

Registry build — flat, name-keyed, collision-warned:

```lua
require(script.ClientSkillTypes)
local t = {}
for _, m in script.Skills:GetDescendants() do
    if m:IsA("ModuleScript") then
        local v = require(m)
        if t[m.Name] then warn("Duplicate ClientSkill", m.Name)
        else t[m.Name] = v end
    end
end
return t
```

Note the scan is `GetDescendants()`, so `CameraShakes.ScreenShake` and
`MoveVFX.Speed.GhostCleave` land in the **same flat table** — bucket folders are
organisation only, not namespaces at lookup time.

Sibling registries with the identical shape exist elsewhere and are worth
copying as a pattern: `ClientClanSpecials.Skills.MoveVFX.{Passives,Skills}`,
`ClientShikaiCriticals.Criticals.*`, `Vollstandig`, `Res`, `Shikais`.

### Skill module contract

```lua
return function(character, phase, ...) end
```

- `character` — the **target** Model, indexed directly (`char.Head`,
  `char.HumanoidRootPart`, `char.Name`).
- `phase` — a **string** (`"1"`, `"2"`, `"3"`), not a number. One module
  serves every visual beat of its skill.
- varargs — phase-specific payload.

`Speed.GhostCleave` is the reference implementation:

- `phase == "1"` → `SharedFunctions:CreateClone(char, extra, nil, "NoCollide")`,
  recolour to grey, disable billboards/emitters, strip decals + clothing,
  `Debris:AddItem(clone, 1)`, fire `SkillSounds.Speed.GhostCleaveSlash` via the
  `PlayOnRemove` + `:Destroy()` trick, tween the clone out at 0.5s.
- `phase == "2"` → clone `Assets.Effects.Speed.GhostCleave`, anchor, parent to
  `workspace.Effects[char.Name]`, `Emit`, play `GhostCleavePhase`.
- `phase == "3"` → second effect part `GhostCleave2`.

**Pure VFX.** No hitbox, no damage, no cooldown logic — those live server-side.
Common building blocks: `SharedFunctions` (`CreateClone`, `Emit`),
`Shared.Debris`, `TweenService`, `ClientSkillLocals`.

### `ClientSkillLocals` — the shared VFX helper library

Name-keyed table of utilities every skill module pulls in:
`roundNumber`, `RandomOffset`, `RandomNumber`, `CreateJoint`, `Flash`,
`TeleportFx`, `InvisStuff`, `flyingrocks`, `string_to_clock`, `tweenTime`,
`GetXandZPosition`, `color3ToVector3`, `PaleColor`.

`InvisStuff(char, true/false)` is the flashstep-style mass hide/restore —
it honours per-part attributes `LockedTransparency`, `TrueTransparency`,
`FlashstepWhitelist`, `DisableFlashstepDisable`, `DisableFlashstepReenable`,
`MaintainLockedToPart`, `NotLockedToPart`, and mirrors state into
`workspace.Effects[<charName>][<charName>.."Head"]`.

## 3. Client → server: only a key, never a skill name

`ReplicatedStorage.ClientComponents.Character` is the input façade. Slot map:

```lua
local slotToKey = { ["1"]="Z", ["2"]="X", ["3"]="C", ["4"]="G", ["5"]="T", ["6"]="Y" }
local bankaiKeys = { "T", "G" }   -- else ShikaiSkill
```

| Facade method | Fire |
|---|---|
| `ability(slot, down)` | `ServerCombatHandler:FireServer("CyberneticSkill"\|"BankaiSkill"\|"ShikaiSkill", key, "Pressed"/"Released")` |
| `inventory(key, down)` | `ServerCombatHandler:FireServer("Skill", key, "Pressed"/"Released")` |
| `lightAttack()` | `ServerCombatHandler:FireServer("LightAttack")` |
| `heavyAttack(isHold)` | `"CriticalAttack"` / `"ReleaseRHold"` |
| `carry()` | `"Carry"` |
| `m2/block/sprint/flashStep/quincyBow` | dedicated per-action remotes (`Character` remotes, not `ServerCombatHandler`) |

Full action vocabulary observed on `ServerCombatHandler`:
`Skill`, `ShikaiSkill`, `BankaiSkill`, `CyberneticSkill`, `ClanSpecialSkill`,
`LightAttack`, `CriticalAttack`, `ReleaseRHold`, `Carry`.

The client **sends the keybind letter, not a skill id** — so keybind→skill
resolution, ownership, cooldown and damage are all server-authoritative. The
only client-side gate found:

```lua
local state = (LocalPlayer.Character:GetAttribute(key) == true or not down)
              and "Released" or "Pressed"
```

i.e. the server parks a **per-key-letter boolean attribute on the character**
(`"Z"`, `"X"`, …). No `SetAttribute("Z"` exists anywhere client-side, so those
attributes are written server-side. Local held-state is mirrored in
`Character.heldMoves[KeyCode]`, read back by `ClientHandler` (L822) and written
by its ContextAction bindings (L927/L982/L1037/L1111/L1187/L1478).

Keybind metadata is pulled once at boot in `ClientHandler` L43-49, results
deliberately discarded — a sync barrier before the `Keybinds` UI is awaited:

```lua
task.spawn(function()
    local _,_,_,_ = ReplicatedStorage.Requests.GetShikaiKeybindInfo:InvokeServer()
    local _,_     = ReplicatedStorage.Requests.GetSkillsKeybindInfo:InvokeServer()
    LocalPlayer.PlayerGui:WaitForChild("Keybinds").Keybinds.Container
end)
```

## 4. Server → client: two channels, both in `PlayerManager`

`StarterPlayer.StarterPlayerScripts.PlayerManager` (LocalScript) is the single
dispatcher. On boot it builds a **flat** module index — note this one is
`Modules.ClientModules:GetDescendants()`, so every nested skill module is also
reachable directly by bare name:

```lua
local registry = {}
for _, m in ReplicatedStorage.Modules.ClientModules:GetDescendants() do
    if m:IsA("ModuleScript") then
        xpcall(function() registry[m.Name] = require(m) end, warn)
    end
end
```

### Channel A — `Replicate` / `UnreliableReplicate`

Payload is a **table**:

```lua
Replicate.OnClientEvent:Connect(function(p)
    local mod = registry[p.name] or registry["Client" .. p.name]
    if mod and mod[p.key] then mod[p.key](p) end
end)
```

- `p.name` → module, `p.key` → member of that module's returned table.
- The `"Client"..name` fallback lets the server omit the `Client` prefix.
- `UnreliableReplicate` (`UnreliableRemoteEvent`) is byte-identical logic for
  high-frequency updates.

### Channel B — `ClientEffects` / `QuickClientEffects`

Positional, with **range + line-of-sight gating**. Both funnel into one local
function (`u51`, PlayerManager L147):

```lua
ClientEffects.OnClientEvent:Connect(function(targetChar, range, pathData, ...)
    u51(targetChar, range, pathData, ...)
end)
-- QuickClientEffects (UnreliableRemoteEvent) → same handler
```

Handler contract:

1. `pathData` must be a **table** with `.Module` (an `Instance`) and `.Skill`
   (a string). Wrong types produce
   `"Given path data must be a table and not %*"` /
   `"Path data must have a module value"`.
2. `local v = require(pathData.Module)`; `if v then v = v[pathData.Skill] end`.
   Missing handler → error `"No skill effect handler for %* | %*"`.
   **Consequence:** Channel B's target module must return a *table* of named
   handlers. Bare-function modules are reached through the registry instead.
3. Gating: if `range > 0`, the closure only runs when the target passes the
   visibility test `u26(char)` **and** is within `range` studs of the caster;
   if `range <= 0` it always runs.
4. `pcall(v, targetChar, unpack(args, 1, argCount))`, errors surfaced as
   `"Error in skill method: %*"`; on error in Studio it dumps Module + Skill +
   traceback, and returns.

`u26` visibility test (PlayerManager L98): requires `HumanoidRootPart`; returns
true for the local player's own character or for a fixed set of place ids;
otherwise requires distance < 40 from *either* the local character or the
camera, falling back to a raycast with a 15-stud right-vector spread to allow
partial occlusion. Raycast is `Include`-filtered on `workspace.Map`.

Studio-only instrumentation: `debug.profilebegin("ClientEffects: Effect Method - "..skill)`.

`QuickClientEffects` is an `UnreliableRemoteEvent` — same handler, dropped
packets acceptable.

### Which channel for what (inferred)

`pathData` is never constructed client-side (no `Skill =` literal exists in the
dump) and `Modules.Shared.EffectsHelper` turned out to be particle utilities
only (`Emit`, `EmitByTable`, `EnableParticles`, `MultiplySequence`) — so the
server authors both payloads. Given Channel B requires a table-returning module
and supplies `(character, ...)`, it is the natural fit for
`{Module = ClientSkills, Skill = "<SkillName>"}` plus a phase string, which is
exactly the `(character, "1", ...)` signature `GhostCleave` expects. Channel A's
single-argument `mod[p.key](p)` shape instead matches state/notification-style
modules. **This mapping is inference, not observed** — the fire sites are
server-side and stripped.

## 5. Other client surfaces

- **`CooldownUIUpdate`** — one remote, many meanings. `ClientHandler` L4249
  branches on the first argument (`p677 == "CombatTag"` drives combat music
  start/stop); `ClientComponents.UI.DisplayUI` L214 also listens. Cooldown and
  combat-tag state are pushed, not polled.
- **`SkillLearnedEvent`** — consumed only by `ClientComponents.UI.SkillTree`
  (L2385).
- **`ClientComponents.UI.SkillTree`** requires `SkillReqs` for the tree UI.
- **`SkillReqs` registry** is built with `pcall`-per-child so one bad entry
  warns (`"<name> didn't require"`) instead of breaking the whole catalogue.
- **`ClientHandler`** (`StarterCharacterScripts`, 5658 lines / 195 KB) is the
  legacy monolith; `ClientComponents.*` is the newer component split that
  superseded parts of it. Both are live.

## 6. Takeaways worth stealing

1. **Registry-by-scan, not hand-wired dispatch.** Every family
   (`ClientSkills`, `SkillReqs`, `ClientClanSpecials`, `PlayerManager`'s module
   index) is a `GetDescendants()` + `require` loop keyed by instance name. Adding
   a skill means adding a file — no central table to edit.
2. **Closures with a phase string**, not one function per phase. One module
   owns every visual beat of a skill, so timing and assets stay co-located.
3. **Client never names a skill.** It reports key + press state; the server
   resolves identity, ownership, cooldown and damage. Client-side skill modules
   are therefore safe to treat as cosmetic.
4. **`range <= 0` means "no gating"** — a clean way to express "always play"
   vs "only if visible and in range" without a second remote.
5. **Module Instance, not module name, in `pathData`.** Removes ambiguity when
   dozens of modules share a flat name-keyed registry.
6. **Per-key attributes on the character** as the server→client slot gate —
   cheap, replicates automatically, and readable from any script.

## See also

- [[concepts/astral-zigzag-dodge]] — our own dodge choreography, for comparison
- [[concepts/combat-passive-hooks]] — our server-side passive/skill hooks
