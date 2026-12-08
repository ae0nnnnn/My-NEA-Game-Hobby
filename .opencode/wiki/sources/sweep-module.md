---
title: Sweep — task/cleanup module (open-source place 114546809215694)
tags: [sweep, cleanup, maid, trove, task-management, open-source-place]
sourceRefs: ["roblox://place 114546809215694 game.ReplicatedStorage.Sweep", "game.StarterPack.Throwing.LocalScript.Event.Script", "game.StarterPlayer.StarterPlayerScripts.VFXClientHandler"]
lastReviewed: 2026-11-29
---

# Sweep (external module, open-source place)

A Maid/Trove-style task-cleanup object found at `ReplicatedStorage.Sweep` in the open-source place
the user studies (placeId 114546809215694). Single self-contained ModuleScript, ~14.5 KB / 534 lines,
`--!strict`, authored by [@void_guy25]. Only deps: `RunService`, `HttpService`.

## Core model

- `Sweep.new()` → object with `Tasks: {[any]: Task}` dictionary + `_isDestroyed` flag.
- A `Task` is: `function` (run via `task.spawn` on clean), `RBXScriptConnection` (Disconnect),
  `thread` (`task.cancel` if alive), `Instance` (Destroy), or a table exposing
  `Destroy` / `Disconnect` / `cancel` / `Cancel` (each tried in order, pcall-wrapped,
  warn on failure).
- Cleaning is keyed: `Add(object, index?)` replaces+cleans any existing task at that key.

## API surface

| Member | Behavior |
|---|---|
| `Add/GiveTask(obj, idx?)` | Track; returns obj. If Sweep already destroyed → cleans immediately and returns (safe for deferred callbacks) |
| `Clone(instance, name?)` | Clone + track (clones get destroyed on cleanup) |
| `Get/GetAll/Remove/RemoveNoClean` | Registry access; `Remove` cleans, `RemoveNoClean` just unregisters |
| `Extend()/AddChild()` | Child Sweep destroyed with parent (hierarchy) |
| `Sweep.Bind(key)` / `Sweep.Unbind(key)` | Static global registry — one live Sweep per key; Bind destroys the old one first |
| `BindToEvent(signal, cb)` | Connect + track |
| `WaitFor(name, signal, cb)` | Fire-once connection, self-unregisters before cb |
| `WaitUntil(predicate, cb)` | Polls predicate every 0.1 s (see BUG below) |
| `Loop(name, interval, cb)` | Heartbeat interval loop, tracked connection |
| `Once(name, delay, cb)` | `task.delay`; cancelled (never fires) if Sweep destroyed first |
| `BindToRender(name, prio, cb)` | RenderStep bind; unbinds on clean |
| `StopOnAttribute(inst, attr, val)` | Destroys the Sweep when attr reaches val (debuff cancels action) |
| `LinkToInstance(s)` | Sweep dies when instance `Destroying` fires |
| `IsActive()` | `not _isDestroyed` — guard for async callbacks |
| `DoCleaning()` | Clean all, keep alive |
| `Destroy()` | One-shot lock + clean; metatable deliberately kept so late callbacks can still call `:IsActive()`/`:GiveTask()` safely |

## Usage pattern in that place

Four skill scripts (`Throwing`, `Combo`, `Slash Combo`, `SlamShit` under StarterPack) — one Sweep per
skill activation:

```lua
local Skill = Sweep.new()
Skill:LinkToInstance(Character)                      -- dies with character
Skill:GiveTask(function() SetSkillActive(false) end)  -- rollback fn
Skill:GiveTask(CombatUtils.AddState("Freezed", Character)) -- state cleanup
Skill:GiveTask(BodyVelocityInstance)                 -- instance destroyed
Skill:Once("DashPhase", DashDelay, function()
    if not Skill:IsActive() then return end          -- async guard
    ...
end)
-- character despawn / skill end → Skill:Destroy() tears everything down
```

## Known defect (verified in source)

`WaitUntil` registers its loop under key `"WaitUntil_" .. GUID` but the success branch calls
`self:Remove("WaitUntil")` — key never matches, so the loop is never stopped and `callback`
fires repeatedly (every 0.1 s) while the predicate holds. Fix: remove by the generated key
(or use a fixed key in both places) if adopted.

## Suitability for our place

- Zero external deps → drop-in single file.
- Our codebase has partial equivalents: `src/ReplicatedStorage/Fusion/Utility/cleanup.luau`
  (stateless one-shot cleanup fn) and `src/StarterPlayer/StarterPlayerScripts/PlayerModule/CommonUtils/ConnectionUtil.luau`
  (keyed connection tracker). Sweep is a stateful lifetime object — superset in scope
  (timers, loops, child Sweeps, global Bind registry, attribute-triggered cancel).
- Best fit: per-skill-activation lifetimes (mirrors the OS place's combat usage).

Related: [[codebase/src/ReplicatedStorage/Fusion/Utility/cleanup|Fusion cleanup]],
[[codebase/src/StarterPlayer/StarterPlayerScripts/PlayerModule/CommonUtils/ConnectionUtil|ConnectionUtil]]
