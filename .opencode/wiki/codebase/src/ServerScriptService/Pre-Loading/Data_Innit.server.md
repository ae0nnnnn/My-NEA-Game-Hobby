---
title: Data_Innit.server
tags: [server, data, profilestore, startup, sessions]
sourceRefs: [src/ServerScriptService/Pre-Loading/Data_Innit.server.lua]
lastReviewed: 2026-12-06
---

# Data_Innit.server

**Path:** `src/ServerScriptService/Pre-Loading/Data_Innit.server.lua`

## Overview

Boot-time data script: creates the ProfileStore store (`Test` in Studio, `Live` in a real place), starts a profile **session** for every player (including ones already in game), reconciles their data against the template, and locks each profile into [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]].Profiles. Also force-disables `ResetOnSpawn` on every `LayerCollector` in `StarterGui` so the custom persistent UI (Inventory, HealthBar) survives respawns.

Session lifecycle is the safety mechanism: one profile = one session, a second join attempt on the same profile cancels, and session end (leave or lock loss) cleans the DataManager entry and kicks the player.

## Dependencies

| Dependency | Type | Path | Notes |
|---|---|---|---|
| `Players`, `RunService`, `StarterGui`, `ServerScriptService` | Services | global | |
| `ProfileStore` | Module | `ServerScriptService.Data.Modules.ProfileStore` | Third-party profile/session library |
| `Template` | Module | `ServerScriptService.Data.Template` | Data schema defaults |
| `DataManager` | Module | `ServerScriptService.Data.Modules.DataManager` | Owns the `Profiles[player]` registry |

Related startup scripts: [[codebase/src/ServerScriptService/Pre-Loading/AnimationPreloader.server|AnimationPreloader.server]], [[codebase/src/ServerScriptService/Pre-Loading/PlayerInit.server|PlayerInit.server]].

## Function Reference

### GetStoreName() — Local

**Purpose:** selects which ProfileStore store to open.

**Execution Flow:** `RunService:IsStudio() and "Test" or "Live"`.

**Returns:** `"Test"` inside Studio, `"Live"` in an actual experience — so Studio playtests never touch production data.

**Side Effects:** none.

---

### PlayerAdded(plr) — Local (also connected to `Players.PlayerAdded`)

**Purpose:** opens (or takes over) the player's profile session and registers it.

**Parameters:** `plr: Player`.

**Execution Flow:**
1. `PlayerStore:StartSessionAsync("Player_" .. plr.UserId, { Cancel = ... })` — the `Cancel` callback returns `plr.Parent ~= Players`, i.e. the session request abandons if the player has already left while waiting.
2. If a profile comes back:
   - `profile:AddUserId(plr.UserId)` (GDPR linkage).
   - `profile:Reconcile()` — fills missing keys from `Template`.
   - Connect `profile.OnSessionEnd`: clears `DataManager.Profiles[plr]` and kicks with `"Your session has ended. Please rejoin."` (this fires on leave, on lock loss, or on an externally-ended session).
   - If the player is still in `Players`, store `DataManager.Profiles[plr] = profile`; otherwise `profile:EndSession()` immediately (they left during the async start).
3. If no profile: `plr:Kick("Could not load your data. Please try again later.")` — no session, no play.

**Returns:** nothing (the store path is fire-and-forget through the connection).

**Logic & Calculations:** session locking means two simultaneous joins cannot both hold the profile — the loser receives the `OnSessionEnd` kick path.

**Side Effects:** creates a data session; mutates `DataManager.Profiles`; kicks the player in two failure modes; connects one `OnSessionEnd` connection per successful session.

**Edge Cases:**
- `StartSessionAsync` can yield for a long time under contention; the `Cancel` callback is the only exit.
- A player who leaves during the yield ends with the `else` branch's `EndSession()`, not the kick.
- `profile == nil` is the hard-fail path (data cannot load at all).

**Interactions:** fires in sequence with `DataManager` reads by the rest of the server; `PlayerRemoving` below closes the session normally.

---

### PlayerRemoving(plr) — event handler (top level)

**Purpose:** normal leave path — end the session and drop the registry entry.

**Execution Flow:** reads `DataManager.Profiles[plr]`; returns early if there is no profile; otherwise `profile:EndSession()` and `DataManager.Profiles[plr] = nil`.

**Side Effects:** ends the ProfileStore session (which triggers `OnSessionEnd` as well, so the kick text fires for a leaving player — harmless since they are already gone).

**Edge Cases:** a missing profile is a silent no-op, not an error.

---

### Early joiners loop — top level

**Purpose:** covers players who joined before this script's connections were live.

**Execution Flow:** `for i, plr in Players:GetPlayers() do task.spawn(PlayerAdded, plr) end` — each existing player gets an independent async session start.

**Side Effects:** same as `PlayerAdded`, concurrently; `task.spawn` means ordering between early players is not guaranteed.

**Edge Cases:** if a player is also caught by the `Players.PlayerAdded` connection below (joined during the loop), two session starts race — ProfileStore's lock resolves it, and the loser gets the session-end kick.

---

### ResetOnSpawn loop — top level block

**Purpose:** makes every `LayerCollector` (ScreenGui/BeamGui/etc.) in `StarterGui` persist across respawns.

**Execution Flow:** iterates `StarterGui:GetChildren()`, sets `gui.ResetOnSpawn = false` for any `IsA("LayerCollector")`.

**Why it exists (from source comment):** the Inventory client runs once from StarterPlayerScripts and caches GUI refs, so a GUI reset on respawn would orphan it (dead bag/drag). The Inventory GUI is not Rojo-synced, so this repo-side loop is the durable fix — there is no global setter; `ResetOnSpawn` is per-GUI.

**Side Effects:** permanently changes `ResetOnSpawn` on all StarterGui layer collectors for the server session.

## Internal State & Constants

| Name | Value / shape | Meaning |
|---|---|---|
| `PlayerStore` | `ProfileStore.New(GetStoreName(), Template)` | Single store, created once at script start. |
| Profile key | `"Player_" .. plr.UserId` | Session id per player. |
| Store name | `Test` (Studio) / `Live` (production) | Data isolation between Studio and live. |
| `DataManager.Profiles` | `table<Player, Profile>` | The registry this script writes and clears (ownership shared with DataManager readers). |

## Events & Lifecycle

- **Script start:** `StarterGui` ResetOnSpawn sweep → store creation → early-joiner sweep.
- **`Players.PlayerAdded`** → `PlayerAdded` per new player.
- **`Players.PlayerRemoving`** → session teardown.
- **`profile.OnSessionEnd`** (per session) → registry clear + kick.
- **No shutdown path** beyond session end — the store lives for the server's lifetime.

## Important Behaviour & Maintenance Notes

1. **`DataManager.Profiles[plr]` is the contract.** Everything downstream reads it; this script is the writer. A profile entry that is present without an active session (or vice versa) means either `PlayerAdded` failed mid-way or `OnSessionEnd` raced a normal leave.
2. **Two kicks exist:** load failure (`Could not load your data`) and session loss (`Your session has ended`). Do not merge them — the second one is what a duplicate-login exploit sees.
3. **`Reconcile()` must run before anything reads the profile** — it is what fills template defaults for new players; the ordering here (AddUserId → Reconcile → register) is load-bearing.
4. **The ResetOnSpawn sweep runs once at boot.** GUIs parented into `StarterGui` later are not covered.
5. `GetStoreName()` is called exactly once (store construction); flipping Studio/Live behaviour later means editing that call site or the function itself.
6. **Load-order:** this script must be running before gameplay scripts read `DataManager.Profiles`; it lives in `Pre-Loading` alongside the other boot scripts for that reason.

## Related Pages

- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]] — owner of the `Profiles` registry
- [[codebase/src/ServerScriptService/Pre-Loading/PlayerInit.server|PlayerInit.server]] — player initialisation (sibling boot script)
- [[codebase/src/ServerScriptService/Pre-Loading/AnimationPreloader|AnimationPreloader.server]] — sibling boot script
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — per-player runtime built after data loads
