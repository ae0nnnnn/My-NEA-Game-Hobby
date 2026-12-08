---
title: AnimationPreloader.server
tags: [server, preloading, animations, startup, npc]
sourceRefs: [src/ServerScriptService/Pre-Loading/AnimationPreloader.server.lua]
lastReviewed: 2026-12-06
---

# AnimationPreloader.server

**Path:** `src/ServerScriptService/Pre-Loading/AnimationPreloader.server.lua`

## Overview

Startup script that removes first-use animation hitching in two phases: it **preloads animation assets** through `ContentProvider` (so the ids are downloaded before anyone swings), then **warms up Humanoid Animators** by loading and immediately destroying every track per character/NPC (so the `LoadAnimation` cost is paid once at spawn, not mid-combat).

It splits animations into two pools: `combatAnims` (preloaded and warmed **first**, so server scripts calling Swing/Hit/Block never hitch) and `allAnims` (everything under `RS.Animations`, deduplicated by `AnimationId`).

**Architectural note:** this is a script, not a module — it exposes no require API. Its only external surface is the global `_G.WarmUpCombatAnimations(humanoid)`.

## Dependencies

| Dependency | Type | Path | Notes |
|---|---|---|---|
| `Players` | Service | `game:GetService("Players")` | `PlayerAdded` → per-character warmup |
| `ReplicatedStorage` | Service | `RS.Animations` | Animation folder scanned at startup |
| `ServerStorage` | Service | required but unused | `SS` handle only |
| `ContentProvider` | Service | `game:GetService("ContentProvider")` | `PreloadAsync` asset warmup |
| `workspace.NPC` | Folder | lazy | Optional NPC warmup hook |

Related: [[codebase/src/ServerScriptService/Pre-Loading/Data_Innit.server|Data_Innit.server]] (the sibling startup script in the same folder), [[codebase/src/ServerStorage/Modules/Objects/npc|npc]] (the NPC runtime this warms up for).

## Function Reference

### WarmUpAnimations(humanoid, animList) — Local

**Purpose:** loads every animation in `animList` onto `humanoid`'s `Animator`, then immediately stops and destroys each track. Loading is what forces the engine to prepare the track; destroying it afterwards means the cost is cached rather than leaving tracks piled up.

**Parameters:**
- `humanoid: Humanoid` — the target whose animator is warmed.
- `animList: {Animation}?` — which set to warm. `nil` falls back to `allAnims` (the full pool).

**Execution Flow:**
1. Find the humanoid's `Animator`; if absent, create one and parent it to the humanoid.
2. Iterate `list` (or `allAnims`), `pcall` each `humanoid:LoadAnimation(anim)`.
3. On success, `track:Stop(0)` then `track:Destroy()` — the track is never played.

**Returns:** nothing.

**Side Effects:** may create an `Animator` instance under the humanoid; transiently creates then destroys one `AnimationTrack` per animation.

**Edge Cases:** every load is individually `pcall`ed — a bad/missing `AnimationId` is skipped silently and never aborts the loop. Humanoids with no animator get one created rather than being skipped.

**Interactions:** called from the `CharacterAdded` handler (twice: combat pool then full pool), from the `workspace.NPC` `ChildAdded` handler, and externally via `_G.WarmUpCombatAnimations`.

---

### PlayerAdded(player) — event handler (registered at top level)

**Purpose:** wires per-spawn warmup for players.

**Execution Flow:** connects `player.CharacterAdded`; on each spawn, waits for `Humanoid` (10s timeout), waits 0.2s, warms `combatAnims`, waits 0.05s, then warms `allAnims`.

**Side Effects:** spawns two warmup passes per character; the fixed `task.wait`s space the heavier full-pool pass off the spawn frame.

**Edge Cases:** if `Humanoid` never appears within 10s, the handler silently does nothing for that spawn. Characters that exist *before* the player joins are not warmed by this path (only `CharacterAdded` fires for later spawns).

---

### NPC folder hook — top-level block

**Purpose:** lazy warmup for NPCs parented into `workspace.NPC` after startup.

**Execution Flow:** `workspace:FindFirstChild("NPC")` is resolved once at script start; if present, `ChildAdded` waits 0.2s, finds the model's `Humanoid`, and warms `combatAnims` only.

**Side Effects:** registers one `ChildAdded` connection.

**Edge Cases:** if `workspace.NPC` does **not** exist at script start, the hook is never installed (no retry) — NPCs added to a folder created later get no warmup from this path. Only the combat pool is warmed for NPCs, not `allAnims`.

---

### `_G.WarmUpCombatAnimations(humanoid)` — global export

**Purpose:** explicit entry point so NPC creation code can warm a humanoid directly instead of racing the `ChildAdded` hook.

**Parameters:** `humanoid: Humanoid?` — `nil` is a no-op.

**Execution Flow:** delegates to `WarmUpAnimations(humanoid, combatAnims)`.

**Side Effects:** writes a global function (`_G`); requires `WarmUpAnimations` to remain the shared implementation.

## Internal State & Constants

| Name | Meaning |
|---|---|
| `allAnims` | Every `Animation` under `RS.Animations`, deduplicated by `AnimationId` (first occurrence wins). |
| `combatAnims` | Subset matched against the lowercased **full instance name**: contains `combat`, `blocking`, `.hit`, `main`, `skills`, or `dodge` (the last covers hit-react reuse). |
| `seenIds` | Dedup set keyed by `AnimationId`. |
| Timing | `0.2s` settle before a warmup pass, `0.05s` gap between combat and full passes, NPC `ChildAdded` delay `0.2s`. |

Classification is **name-heuristic, not path-precise**: `full:find("main")` and `full:find("combat")` match anywhere in the instance's full name, so an unrelated animation named e.g. `Maintenance` would be classified combat.

## Events & Lifecycle

1. **Script start:** scans `RS:WaitForChild("Animations")` (blocks until the folder exists), partitions, then `ContentProvider:PreloadAsync(combatAnims)` first and `PreloadAsync(allAnims)` second — both wrapped in `pcall`. This runs before any character spawns, so the download cost is paid during server startup.
2. **`Players.PlayerAdded` → `player.CharacterAdded`:** the two-phase humanoid warmup described above. Note `PlayerAdded` is connected *after* the script has started, so players already in game when it runs would be missed — in practice the script runs during server boot, before players join.
3. **`workspace.NPC.ChildAdded`:** combat-pool warmup per NPC model.
4. **No cleanup:** connections live for the lifetime of the server (intentional — this is a boot-time service).

## Important Behaviour & Maintenance Notes

1. **Preload ≠ warmup.** `PreloadAsync` downloads assets; `LoadAnimation` prepares tracks on a specific animator. Both phases are required — dropping either reintroduces hitching (download stalls or per-spawn load stalls).
2. **Combat pool goes first, twice over:** preloaded before the full pool at startup, and warmed before the full pool on every spawn.
3. **Heuristic partitioning is fragile.** Renaming a `Skills`/`Combat` folder or a `Dodge` animation changes the partition silently; an animation matching none of the keywords still gets warmed (it is in `allAnims`) but loses its *first* (combat) slot.
4. **Warmup tracks are destroyed immediately** — nothing at runtime can assume a track already exists on an animator after warmup.
5. **`workspace.NPC` existence is checked once** at script start; the hook cannot attach later.
6. The `SS` (`ServerStorage`) handle is required but unused in the current source.

## Related Pages

- [[codebase/src/ServerScriptService/Pre-Loading/Data_Innit.server|Data_Innit.server]] — sibling startup script (profile sessions, ResetOnSpawn)
- [[codebase/src/ServerScriptService/Pre-Loading/PlayerInit.server|PlayerInit.server]] — player initialisation in the same folder
- [[codebase/src/ServerStorage/Modules/Objects/npc|npc]] — NPC runtime warmed by the `ChildAdded` hook
