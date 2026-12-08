---
title: Keybinds.client
tags: [client, input, combat, movement]
sourceRefs: [src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client.lua]
lastReviewed: 2026-12-06
---

## Overview

`Keybinds.client.lua` is the LocalPlayer input router: a `LocalScript` under `StarterPlayer.StarterCharacterScripts` that runs once per spawn (it is cloned into each new character). It translates raw `UserInputService` input into game actions:

- **WASD tracking** — maintains an ordered table of held movement keys and mirrors the resolved key to the server as the `CurrentMoveKey` character attribute (consumed by dodge direction, block direction, and the Astral moveset).
- **Defence** — F parry/block press-release, right mouse button (RMB) dodge-cancel / feint, and auto-release when the guard-break `Blocking` attribute exceeds 100.
- **Q dodge** — tap fires a regular dodge; holding Q past a 0.20 s threshold fires a "boost" dodge and re-fires on a ~0.55 s cadence while charges allow.
- **M1 resolver** — left mouse button (M1) resolves to Blink (airborne + valid target), nothing (crouching), or Swing, plus a hold-to-swing resend loop that leans on the server's single-slot swing queue.
- **Target highlight** — a per-frame mouse raycast finds an enemy model that is climbing / wall-running / air-dodging and outlines it with a shared `Highlight`.
- **Transform (G), skills (R/Z/X/C/V), weapon equip (E), tool drop (Backspace)** — thin fire-and-forget remote senders.

Architecture-wise it is a pure client-side sender: every gameplay effect happens in server scripts that receive its remotes (see [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer]], [[codebase/src/ServerScriptService/Combat/CombatServer.server|CombatServer]], [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger]]). It holds no authoritative state — it caches `moveentobj` (the client `MovementObj`) and the current `char`, both invalidated on `CharacterAdded`.

> **Documentation note:** the task brief and the RAG index refer to a 707-line version of this file that began with an `AT A GLANCE` block describing GroundBounce M1 wiring (pre-landing press stamp, `GroundBounce.PlayAttempt` wind-up, grounded `GroundBounce.Start` diversion, and GroundBounce suppression inside the hold-to-swing loop). The file on disk (573 lines, reviewed 2026-12-06) contains **zero** GroundBounce references: no `GroundBounce` require, no M1 stamp, no divert branch, no hold-loop suppression. That wiring is **absent / missing** as of this review and is deliberately not documented as live behaviour. See [[#Important Behaviour & Maintenance Notes]].

## Dependencies

**Roblox services**
- `Players` — `LocalPlayer`, `GetPlayerFromCharacter` in [[#EnemyCheck|EnemyCheck]].
- `ReplicatedStorage` — `RS.Modules.*` requires, `RS.Events` remotes, parent for the parked `Highlight`.
- `RunService` — `RenderStepped` target-highlight loop.
- `UserInputService` — every `InputBegan` / `InputEnded` handler plus `GetMouseLocation` / `GetFocusedTextBox`.

**Required modules** (folder name `Mechnanics` is a source typo, preserved)
- `RS.Modules.Movement.Objects.Movement` — [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement]] (`GetMovementObj`).
- `RS.Modules.Movement.Mechnanics.Dodge` — [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge]] (`Dodge`, `DodgeCancel`, `GetDodgeCharges`).
- `RS.Modules.Movement.Mechnanics.Dive` — [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dive|Dive]] (`Start`). Note: `Dive`'s module top level does `workspace:WaitForChild` on `VFX`, `NPC`, and `Characters`, so this `require` can yield until those folders exist.

**RemoteEvents** (all under `ReplicatedStorage.Events`; central reference: [[codebase/src/ReplicatedStorage/Events/Remotes|Events & Remotes]])
- `Events.Blocking` ("Blocking" / "UnBlocking" / "Parry") → [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer]] → [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] / [[codebase/src/ServerStorage/Modules/Parrying|Parrying]].
- `Events.Tranform` (instance name misspelled "Tranform"; "Mode 1" / "Mode 2" / "Revert") → WeaponsServer → [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]].
- `Events.WeaponsEvent` ("Equip/UnEquip") → WeaponsServer → `EquipModule`.
- `Events.Combat` ("Swing" / "Blink" / "Feint") → [[codebase/src/ServerScriptService/Combat/CombatServer.server|CombatServer]] → [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]. Reference: [[codebase/src/ReplicatedStorage/Events/Remotes#CombatEvent|CombatEvent]].
- `Events.SkillEvent` ("R Move" / "Z Move" / "X Move" / "C Move" / "V Move") → Skills_Manger. Reference: [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]].
- `Events.UpdateMovement` (resolved WASD key string) → WeaponsServer (sets `CurrentMoveKey`, triggers `FirstMovement`).
- `Events.InventoryEvent` ("Drop", toolName, 1) → `InventoryServer` (`src/ServerScriptService/Misc/InventoryServer.server.lua`). Reference: [[codebase/src/ReplicatedStorage/Events/Remotes#InventoryEvent|InventoryEvent]].

**Assets** — none referenced directly. The only instance created is a runtime `Highlight` (no asset id).

**Character attributes consumed** (written by server-side systems): `Dodging`, `Swing`, `IsTransforming`, `Mode1`, `Mode2`, `Blocking`, `CanInteract` (set by [[codebase/src/StarterPlayer/StarterPlayerScripts/Promp_Handler/init.client|Promp_Handler]]), `IsWallRunning` (Wallrun), `IsClimbing` (MovementServer), `DodgeType` (**no writer found anywhere in `src/` — see edge cases**).

## Function Reference

### isActuallyTyping

- **Purpose**: Chat/textbox guard used by most input handlers.
- **Parameters**: none.
- **Execution Flow**: reads `uis:GetFocusedTextBox()`.
- **Logic & Calculations**: returns `true` when any `TextBox` has keyboard focus.
- **Returns**: `boolean`.
- **Dependencies**: `UserInputService`.
- **Side Effects**: none.
- **Edge Cases**: distinct from the second `InputBegan` parameter (which is `gameProcessedEvent`, often misleadingly named `isTyping` in this file — see [[#Important Behaviour & Maintenance Notes]]).
- **Interactions**: called by [[#InputBegan_RMB|RMB]], [[#InputBegan_Q|Q press]], [[#InputEnded_Q|Q release]], [[#InputBegan_F|F press]], [[#InputBegan_G|G]], [[#RenderStepped_TargetHighlight|RenderStepped loop is not guarded]], [[#InputBegan_M1|M1]], [[#HoldToSwingLoop|hold-to-swing loop]], and all five skill handlers.

### updateMovementAttribute

- **Purpose**: Resolve the held-keys table to one directional key string and push it to the server only when it changes.
- **Parameters**: none (reads module-local `heldKeys`, `lastSentKey`).
- **Execution Flow**:
  1. `currentKey = "None"`.
  2. If `heldKeys` is non-empty, take `heldKeys[1]` (most recently pressed key, since presses insert at index 1).
  3. **W priority rule**: if that key is `"W"` and any other key is held, scan `heldKeys` and take the first non-`"W"` key instead — W resolves forward only when it is the *only* key held; any strafe/back key beats it regardless of press order.
  4. If `currentKey ~= lastSentKey`, update `lastSentKey` and `updateEvent:FireServer(currentKey)`.
- **Logic & Calculations**: deduplicated edge-triggered send — the server receives at most one `UpdateMovement` per actual direction change, including `"None"` when everything is released.
- **Returns**: none.
- **Dependencies**: `Events.UpdateMovement`.
- **Side Effects**: server (`WeaponsServer`) sets `char.CurrentMoveKey` and fires `PLROBJ:FirstMovement()` the first time. `CurrentMoveKey` is read by `Dodge.Get3DMovement` (dodge/air-dodge direction), `BlockModule` (directional block), and the Astral moveset.
- **Edge Cases**: an empty `heldKeys` sends `"None"`; the W-priority scan always finds a non-W key when `#heldKeys > 1` and `heldKeys[1] == "W"`.
- **Interactions**: called by [[#InputBegan_WASD|WASD press]] and [[#InputEnded_WASD|WASD release]].

### getEquippedTool

- **Purpose**: Find the first `Tool` currently parented to the character.
- **Parameters**: `char` (`Model`) — character to search.
- **Execution Flow**: iterate `char:GetChildren()`, return the first child that `IsA("Tool")`.
- **Returns**: the `Tool` instance, or `nil` if none is equipped.
- **Dependencies**: none.
- **Side Effects**: none.
- **Edge Cases**: returns the first tool only; assumes `char` is non-nil (a nil `char` errors in `ipairs`).
- **Interactions**: called by [[#InputBegan_MiscBackspace|the Backspace drop handler]].

### startBlocking

- **Purpose**: Send the block-hold remote on F press (after the parry remote).
- **Parameters**: none.
- **Execution Flow**: set module-local `debounce = true` → `blockingEvent:FireServer("Blocking")` → `task.wait(1)` → `debounce = false`.
- **Logic & Calculations**: the one-second wait happens *after* the remote fires, so it does not delay the server message; it only stretches the lifetime of the `debounce` flag.
- **Returns**: none.
- **Dependencies**: `Events.Blocking`, `task.wait`.
- **Side Effects**: server sets `HoldingBlock` and calls `BlockModule.ActivateBlocking(char)` (subject to `Helpful.CheckForAttributes` gates).
- **Edge Cases**: **`debounce` is written but never read anywhere in the file — it is dead state** (see maintenance notes). The `task.wait(1)` desynchronises the caller coroutine for 1 s.
- **Interactions**: called by [[#InputBegan_F|F press]]; pair of [[#stopBlocking|stopBlocking]].

### stopBlocking

- **Purpose**: Release the block hold (F release or guard break).
- **Parameters**: none.
- **Execution Flow**: `blockingEvent:FireServer("UnBlocking")`.
- **Returns**: none.
- **Dependencies**: `Events.Blocking`.
- **Side Effects**: server calls `BlockModule.DeactivateBlocking(char)` when `IsBlocking` is set.
- **Edge Cases**: fires unconditionally; server-side attribute gates decide whether anything happens. Safe to call when not blocking.
- **Interactions**: called by [[#InputEnded_F|F release]] and [[#BlockingAttributeChanged|the `Blocking` > 100 watcher]].

### fireQDodge

- **Purpose**: Single entry point for Q dodges; lazily resolves the movement object, then delegates to `Dodge.Dodge`.
- **Parameters**: `isBoost` (`boolean`) — forwarded as `Dodge.Dodge`'s second argument (boost/charge semantics live inside `Dodge`).
- **Execution Flow**: if `moveentobj` is nil, `moveentobj = Movement.GetMovementObj(plr)` → `Dodge.Dodge(moveentobj, isBoost)`.
- **Logic & Calculations**: none beyond the lazy fetch.
- **Returns**: none.
- **Dependencies**: [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement]], [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge]].
- **Side Effects**: starts a dodge locally (client-authoritative mover) which sends `MovementObj:ServerRequest("Dodge", ...)`; consumes stamina / Astral charge inside `Dodge`.
- **Edge Cases**: if `GetMovementObj` returns nil, `Dodge.Dodge(nil, ...)` is nil-safe (early return inside `Dodge`). `Dodge.Dodge` itself gates on `IsDodgeLike`, attribute checks, `CheckStamina`, cooldown/charge bank.
- **Interactions**: called by [[#QThresholdDelayCallback|the 0.20 s threshold callback]], [[#QRepeatLoop|the 0.55 s repeat loop]], and [[#InputEnded_Q|Q release (tap)]].

### MouseCast

- **Purpose**: Raycast from the camera through the current mouse position and return the character model under the cursor.
- **Parameters**: none.
- **Execution Flow**:
  1. `uis:GetMouseLocation()` → `workspace.CurrentCamera:ViewportPointToRay(x, y)`.
  2. Build `RaycastParams` excluding the local `char`, `FilterType = Exclude`.
  3. `workspace:Raycast(ray.Origin, ray.Direction * 100, params)` — 100-stud reach.
  4. On hit: walk `FindFirstAncestorOfClass("Model")`; if that model contains a `Humanoid`, return it.
- **Logic & Calculations**: a model counts as a candidate only if the hit part resolves up to a humanoid-bearing model; anything else returns nil.
- **Returns**: the target `Model` or `nil`.
- **Dependencies**: `UserInputService`, `workspace.CurrentCamera`, `char`.
- **Side Effects**: one raycast per call (once per `RenderStepped` frame).
- **Edge Cases**: `workspace.CurrentCamera` may be nil in edge states (would error); no line-of-sight check beyond the single ray; the local character is excluded so self-hits never count.
- **Interactions**: called by [[#RenderStepped_TargetHighlight|the RenderStepped highlight loop]].

### EnemyCheck

- **Purpose**: Decide whether a candidate model is a *blink-vulnerable* target (climbing, wall-running, or air-dodging) — the same predicate gates the highlight, the Blink branch of M1, and (server-side, re-implemented) `CombatServer.ServerEnemyCheck`.
- **Parameters**: `character` (`Model` or nil).
- **Execution Flow**:
  1. `nil` → `false`. No `Humanoid` → `false`.
  2. `Players:GetPlayerFromCharacter(character)`:
     - **Player branch**: self → `false`; enemy's `MovementObj` missing → `false`; `movementObj.IsActing.Climbing` → `true`; `IsActing.WallRunning` → `true`; `IsActing.Dodging` **and** `movementObj.InfoTable.Dodge.Type == "Airdodge"` → `true`; otherwise `false`.
     - **NPC branch** (no player): attribute `IsWallRunning` → `true`; attribute `IsClimbing` → `true`; attribute `Dodging` **and** attribute `DodgeType == "Airdodge"` → `true`; otherwise `false`.
- **Logic & Calculations**: no combat math — pure state predicates against live movement state (players) or replicated attributes (NPCs).
- **Returns**: `boolean`.
- **Dependencies**: `Players`, [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement]] (`GetMovementObj`), character attributes set by Wallrun / MovementServer.
- **Side Effects**: none (read-only).
- **Edge Cases**: **two airdodge branches appear unreachable as written** — (a) `Dodge.lua` writes `InfoTable.Dodge.Type = "AirDodge"` (capital D) while this check compares `"Airdodge"` (case mismatch); (b) no script in `src/` ever writes the `DodgeType` attribute, so the NPC airdodge comparison never matches. Only the climbing / wall-running branches can currently return `true`. Documented as observed fact from source; the practical effect is that Blink targeting only accepts climbers/wall-runners.
- **Interactions**: called by [[#RenderStepped_TargetHighlight|RenderStepped loop]] (highlight gate) and [[#InputBegan_M1|M1 resolver]] (Blink gate). Server counterpart: `ServerEnemyCheck` in CombatServer (which reads the similarly-mismatched `"IswallRunning"` attribute).

### CharacterAdded handler

- **Purpose**: Refresh the cached character and drop the stale movement object on respawn / character swap.
- **Parameters**: `newChar` (`Model`) — the new character.
- **Execution Flow**: `char = newChar`; `moveentobj = nil`.
- **Returns**: none.
- **Dependencies**: `Players.LocalPlayer`.
- **Side Effects**: every handler in the file reads the shared `char` / `moveentobj` upvalues, so this invalidation propagates everywhere. The first later use re-fetches `moveentobj` lazily.
- **Edge Cases**: connections made at load time against the *old* instance (notably [[#BlockingAttributeChanged|BlockingAttributeChanged]]) are **not** re-attached to `newChar` by this handler.
- **Interactions**: none called; affects all handlers that touch `char` / `moveentobj`.

### InputBegan_MiscBackspace

- **Purpose**: Drop the currently equipped tool with Backspace.
- **Parameters**: `input` (`InputObject`), `isTyping` (`boolean` — actually `gameProcessedEvent`).
- **Execution Flow**: if `isTyping` → return → resolve `Tool = getEquippedTool(char)` (computed for *every* input, before the key check) → if `input.KeyCode == Backspace` and a Tool exists → `InventoryEvent:FireServer("Drop", Tool.Name, 1)`.
- **Logic & Calculations**: payload is positional: `(action = "Drop", uid = tool Name, Count = 1)`. Server (`InventoryServer`) validates types, `CheckForAttributes`, and rejects drops while `InCombat`, then calls `InventoryManager.DropItem`.
- **Returns**: none.
- **Dependencies**: [[#getEquippedTool|getEquippedTool]], `Events.InventoryEvent`.
- **Side Effects**: fires the drop remote; server mutates inventory.
- **Edge Cases**: nil `char` would error in `getEquippedTool` on *any* keypress (the tool lookup runs before the Backspace test); no drop happens with no tool equipped; no `IsTransforming` guard (server gate is the backstop).
- **Interactions**: receiver `InventoryServer`; other client users of `Events.InventoryEvent` are documented under [[codebase/src/ReplicatedStorage/Events/Remotes#InventoryEvent|InventoryEvent]].

### InputBegan_WASD

- **Purpose**: Record movement-key presses for [[#updateMovementAttribute|updateMovementAttribute]].
- **Parameters**: `input`, `isTyping` (`gameProcessedEvent`).
- **Execution Flow**: if `isTyping` → return → `keyName = MOVE_KEYS[input.KeyCode]` → if nil, ignore → if `keyName` already in `heldKeys`, return (dedupe) → `table.insert(heldKeys, 1, keyName)` (newest first) → call `updateMovementAttribute()`.
- **Logic & Calculations**: insert-at-front gives most-recent-press priority, which the W-priority rule in `updateMovementAttribute` then refines.
- **Returns**: none.
- **Dependencies**: `MOVE_KEYS`, `Events.UpdateMovement` (via callee).
- **Side Effects**: may fire `UpdateMovement` → server sets `CurrentMoveKey`.
- **Edge Cases**: auto-repeat key events are deduped; non-WASD keys ignored; game-processed input (GUI click) ignored.
- **Interactions**: pair with [[#InputEnded_WASD|WASD release]].

### InputEnded_WASD

- **Purpose**: Remove a released movement key and re-resolve.
- **Parameters**: `input` (no second parameter taken).
- **Execution Flow**: `keyName = MOVE_KEYS[input.KeyCode]` → if present, `table.remove` the first matching index → call `updateMovementAttribute()`.
- **Returns**: none.
- **Dependencies**: `MOVE_KEYS`.
- **Side Effects**: may fire `UpdateMovement` (possibly `"None"`).
- **Edge Cases**: releases of non-WASD keys are no-ops; only the first duplicate (should be the only one) is removed.
- **Interactions**: pair with [[#InputBegan_WASD|WASD press]].

### InputBegan_RMB

- **Purpose**: Right mouse button resolves to dodge-cancel while dodging, feint while mid-swing.
- **Parameters**: `input` (second param not taken; guard is `isActuallyTyping()`).
- **Execution Flow**: typing → return → if `input.UserInputType == MouseButton2`:
  1. `char:GetAttribute("Dodging")` → `Dodge.DodgeCancel(moveentobj)`.
  2. else `char:GetAttribute("Swing")` → `combatEvent:FireServer("Feint")`.
- **Logic & Calculations**: attribute dispatch — `Dodging` (set server-side by MovementServer / cleared by BlockModule spot-dodge) and `Swing` (set by `CombatHelper.Attack` during a swing) are mutually exclusive in practice; no else branch does nothing.
- **Returns**: none.
- **Dependencies**: [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge]], `Events.Combat`, `char` attributes.
- **Side Effects**: `DodgeCancel` plays the cancel anim, resets/refunds cooldown (Astral bank refunds exactly one charge), and sends `MovementObj:ServerRequest("DodgeCancel")`; "Feint" makes `CombatHelper.CancelAttack` abort the swing server-side.
- **Edge Cases**: `moveentobj` may be nil here (this handler does not lazily fetch it) — `Dodge.DodgeCancel` nil-guards (`if not MovementObj or not MovementObj.IsActing.Dodging then return end`), so a nil obj is a silent no-op. RMB is **not** gated on `IsTransforming` (server gates apply). No `gameProcessedEvent` check.
- **Interactions**: `Dodge.DodgeCancel`, `Events.Combat` → CombatServer → `CombatHelper.CancelAttack`.

### InputBegan_Q

- **Purpose**: Arm the Q hold-to-boost dodge machinery (or plain tap, resolved on release).
- **Parameters**: `input`, `gp` (`gameProcessedEvent`).
- **Execution Flow**: `gp or isActuallyTyping()` → return → if `KeyCode == Q`: lazily fetch `moveentobj` → `qPressTime = os.clock()`, `qBoostFired = false`, `qBoostActive = true` → `qHeldConn = task.delay(0.20, <QThresholdDelayCallback>)`.
- **Logic & Calculations**: press is recorded but no dodge fires immediately — the dodge decision is deferred 0.20 s (hold threshold) or resolved on release (tap).
- **Returns**: none.
- **Dependencies**: `Dodge`, `Movement`, `task.delay`.
- **Side Effects**: schedules a delayed thread; sets the Q state flags.
- **Edge Cases**: does **not** cancel a still-live `qHeldConn`/`qRepeatConn` from a previous hold before overwriting them (only [[#InputEnded_Q|release]] cancels) — a release swallowed by the typing/`gp` guard would leave the repeat loop armed until its own charge-exhaustion stop. Re-pressing Q while the previous loop still runs overwrites `qRepeatConn`, orphaning the old handle.
- **Interactions**: schedules [[#QThresholdDelayCallback|QThresholdDelayCallback]]; pair with [[#InputEnded_Q|InputEnded_Q]].

### QThresholdDelayCallback

- **Purpose**: Fired 0.20 s after a Q press — the hold threshold: emit the first boost dodge, then start the repeat loop.
- **Parameters**: none (reads module-local `qPressTime`, `qBoostActive`, `qBoostFired`).
- **Execution Flow**: if `qPressTime > 0 and qBoostActive and not qBoostFired` → `qBoostFired = true` → `fireQDodge(true)` → `qRepeatConn = task.spawn(<QRepeatLoop>)`.
- **Logic & Calculations**: triple guard means the callback is inert if Q was already released (`qBoostActive` false / `qPressTime` reset) or if a boost already fired.
- **Returns**: none (the `task.delay` thread's return value is discarded; its handle lives in `qHeldConn`).
- **Dependencies**: [[#fireQDodge|fireQDodge]], `task.delay`/`task.spawn`.
- **Side Effects**: fires a boost dodge; spawns the repeat loop.
- **Edge Cases**: if the release path already fired a tap dodge, `qBoostFired`/`qPressTime` reset makes this a no-op.
- **Interactions**: scheduled by [[#InputBegan_Q|InputBegan_Q]]; spawns [[#QRepeatLoop|QRepeatLoop]].

### QRepeatLoop

- **Purpose**: While Q stays held, re-fire boost dodges every ~0.55 s until release or charge exhaustion.
- **Parameters**: none (reads `qBoostActive`, `moveentobj`).
- **Execution Flow**: `while qBoostActive do task.wait(0.55)` → re-check `qBoostActive`, break if false → `charges = Dodge.GetDodgeCharges(moveentobj)` → if `charges <= 0`: `qBoostActive = false` and break (exhausted) → otherwise `fireQDodge(true)`.
- **Logic & Calculations**: 0.55 s mirrors `Data.DodgeCooldown`. `Dodge.GetDodgeCharges` returns the Astral charge-bank count for Astral Mode2, else `0` while the single cooldown runs / `1` when ready — so the loop self-terminates whenever no dodge would be available, and `Dodge.Dodge` performs the authoritative stamina/attribute/cooldown gating per fire.
- **Returns**: none (the `task.spawn` thread handle is stored in `qRepeatConn`).
- **Dependencies**: [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge]] (`GetDodgeCharges`, `Dodge`), `task.wait`.
- **Side Effects**: repeated `Dodge.Dodge(moveentobj, true)` calls (each may send `ServerRequest("Dodge", ...)`), sets `qBoostActive = false` on exhaustion.
- **Edge Cases**: `moveentobj` nil → `GetDodgeCharges` nil-guards and returns `0` → loop stops immediately. A release that never arrives (see [[#InputBegan_Q|press]]) is bounded by the exhaustion stop.
- **Interactions**: spawned by [[#QThresholdDelayCallback|QThresholdDelayCallback]]; cancelled by [[#InputEnded_Q|InputEnded_Q]] via `task.cancel(qRepeatConn)`.

### InputEnded_Q

- **Purpose**: Resolve a Q tap (short press = regular dodge), stop the boost queue, and release all scheduled threads.
- **Parameters**: `input`, `gp` (`gameProcessedEvent`).
- **Execution Flow**: `gp or isActuallyTyping()` → return → if `KeyCode == Q`: `qBoostActive = false` → `task.cancel(qHeldConn)` (if set, nil it) → `task.cancel(qRepeatConn)` (if set, nil it) → if `not qBoostFired and qPressTime > 0` (released before the 0.20 s threshold) → `fireQDodge(false)` (regular tap dodge) → reset `qPressTime = 0`, `qBoostFired = false`.
- **Logic & Calculations**: tap-vs-hold is decided entirely here: `qBoostFired == false` at release means the threshold never fired → regular dodge.
- **Returns**: none.
- **Dependencies**: `task.cancel`, [[#fireQDodge|fireQDodge]].
- **Side Effects**: cancels up to two threads; may fire a dodge; clears Q state.
- **Edge Cases**: **if the release arrives while a text box is focused (or `gp` is true), this handler returns early and the boost queue stays armed** — bounded only by [[#QRepeatLoop|QRepeatLoop]]'s charge-exhaustion stop. `task.cancel` on an already-finished `qHeldConn` thread is tolerated by the `if ... then` handle check but a thread that *completed* is still non-nil — cancelling a dead thread is harmless in Luau's `task` library only if the handle is still a live thread object; the code nils handles after cancelling to avoid repeats.
- **Interactions**: cancels threads created by [[#InputBegan_Q|InputBegan_Q]] / [[#QThresholdDelayCallback|QThresholdDelayCallback]] / [[#QRepeatLoop|QRepeatLoop]].

### InputBegan_F

- **Purpose**: F press initiates parry, then starts the block hold.
- **Parameters**: `key`, `istyping` (**unused** — the body calls `isActuallyTyping()` instead).
- **Execution Flow**: `isActuallyTyping()` → return → `char:GetAttribute("IsTransforming")` → return → if `key.KeyCode == F`: `blockingEvent:FireServer("Parry")` **then** `startBlocking()` (which fires `"Blocking"`).
- **Logic & Calculations**: two remotes fire per press, in order: Parry first (server attempts `ParryModule.ParryAttempt` only if not already blocking/parrying), then the block hold (server `ActivateBlocking`).
- **Returns**: none.
- **Dependencies**: `Events.Blocking`, [[#startBlocking|startBlocking]].
- **Side Effects**: fires "Parry" + "Blocking"; the caller coroutine blocks 1 s inside `startBlocking`.
- **Edge Cases**: the `istyping` parameter is ignored in favour of the focused-textbox check; `IsTransforming` gate means no parry/block during a transform; no `gameProcessedEvent` guard (GUI clicks that are not textboxes still pass).
- **Interactions**: pair with [[#InputEnded_F|InputEnded_F]]; receivers in [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer]] → [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] / [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]].

### InputEnded_F

- **Purpose**: F release ends the block hold.
- **Parameters**: `key`, `IsTyping` (`gameProcessedEvent` — this one *is* used).
- **Execution Flow**: if `IsTyping` → return → `IsTransforming` → return → if `key.KeyCode == F` → `stopBlocking()`.
- **Returns**: none.
- **Dependencies**: [[#stopBlocking|stopBlocking]].
- **Side Effects**: fires "UnBlocking".
- **Edge Cases**: guard style differs from the press handler (this one uses the `gameProcessedEvent` parameter, the press handler uses `isActuallyTyping()`).
- **Interactions**: pair with [[#InputBegan_F|InputBegan_F]].

### BlockingAttributeChanged

- **Purpose**: Auto-release the block when the guard-break meter tops out.
- **Parameters**: none (attribute-change signal carries no args).
- **Execution Flow**: on `char:GetAttributeChangedSignal("Blocking")` → if `char:GetAttribute("Blocking") > 100` → `stopBlocking()`.
- **Logic & Calculations**: `BlockModule` raises the `Blocking` attribute as the guard takes damage (values can exceed 100 on the guard-break path); crossing 100 means the guard broke, so the client stops holding.
- **Returns**: none.
- **Dependencies**: `Events.Blocking` (via [[#stopBlocking|stopBlocking]]); attribute written by [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] (decayed by `BlockingDecrease.server.lua`, reset to 0 by `plr`/`npc`/`Brain` init).
- **Side Effects**: fires "UnBlocking".
- **Edge Cases**: the connection is bound to the `char` instance that existed at script load — if `CharacterAdded` replaces the character *within this script's lifetime*, the watcher still watches the old model (in normal spawns the whole script is re-cloned, so a fresh connection is made). The signal never fires for an attribute that was never set.
- **Interactions**: server writers listed above; sibling UI reader: `BlockinhUiHandler.client.lua`.

### InputBegan_G

- **Purpose**: G cycles transformation: none → Mode 1 → Mode 2.
- **Parameters**: `input`, `gp` (`gameProcessedEvent`).
- **Execution Flow**: `gp or isActuallyTyping()` → return →
  - If `KeyCode == G` and **not** `Mode1`: inner guard `if Mode1 or Mode2 then return end` (effective check: Mode2 active blocks) → `Transform:FireServer("Mode 1")`.
  - Elseif `KeyCode == G` and `Mode1`: inner guard `if Mode2 then return end` → `Transform:FireServer("Mode 2")`.
- **Logic & Calculations**: a two-step state machine over the `Mode1`/`Mode2` attributes; there is **no G path back to base form** — revert is E-only ([[#InputBegan_E|InputBegan_E]]).
- **Returns**: none.
- **Dependencies**: `Events.Tranform`.
- **Side Effects**: server (`WeaponsServer` → `Mode_Module.Mode1/Mode2`) sets `IsTransforming` during the animation, then `Mode1`/`Mode2` + `Equipped`.
- **Edge Cases**: the first branch's outer `not Mode1` makes its inner `Mode1` check redundant; `Mode2` with `Mode1` false (transient states) falls through both branches and does nothing.
- **Interactions**: receiver [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer]] → [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]].

### RenderStepped_TargetHighlight

- **Purpose**: Every frame, find a blink-viable enemy under the mouse and maintain the shared outline `Highlight`.
- **Parameters**: none.
- **Execution Flow**: if `char:GetAttribute("IsTransforming")` → return (skip frame) → `target = MouseCast()` → `newEnemy = (target and EnemyCheck(target)) and target or nil` → if `newEnemy ~= enemy`: update `enemy`; if set, `hl.Parent = enemy; hl.Adornee = enemy`, else park it (`hl.Parent = RS; hl.Adornee = nil`).
- **Logic & Calculations**: change-detection avoids reparenting the `Highlight` every frame; parenting to the target model rather than keeping one highlight per enemy means only one outline exists at a time.
- **Returns**: none.
- **Dependencies**: [[#MouseCast|MouseCast]], [[#EnemyCheck|EnemyCheck]], `RunService.RenderStepped`, module-local `hl` / `enemy`.
- **Side Effects**: reparents the `hl` instance; updates the `enemy` upvalue that [[#InputBegan_M1|M1]] reads (so M1's Blink target is at most one frame stale).
- **Edge Cases**: skipped entirely while transforming (highlight freezes at its last value); if the highlighted model is destroyed between frames, the next miss pass parks `hl`; no typing guard (mouse raycast is harmless while chatting).
- **Interactions**: feeds [[#InputBegan_M1|M1 resolver]] via `enemy`; `hl` configured in [[#Internal State & Constants|internal state]].

### InputBegan_M1

- **Purpose**: The M1 resolver — one press picks Blink, nothing (crouching), or Swing.
- **Parameters**: `input` (no second parameter taken; guard is `isActuallyTyping()`).
- **Execution Flow**: typing → return → `IsTransforming` → return → if `input.UserInputType == MouseButton1`:
  1. `m1Held = true` (arms [[#HoldToSwingLoop|HoldToSwingLoop]]).
  2. Lazily fetch `moveentobj` if nil.
  3. If `EnemyCheck(enemy)` **and** `char.Humanoid:GetState()` is in `AirBorneStates` → `combatEvent:FireServer("Blink", enemy)`.
  4. Elseif `moveentobj.States.IsCrouching` → **empty branch, do nothing** (deliberate fall-through-free no-op: crouching suppresses both blink and swing).
  5. Else → `combatEvent:FireServer("Swing")`.
- **Logic & Calculations**: Blink is airborne-only *and* requires a live highlight target (`enemy`, refreshed by [[#RenderStepped_TargetHighlight|RenderStepped]]); Swing is the default for grounded, non-crouching presses — including airborne presses with no target, which the server drops (`CombatHelper.Attack` mirrors `AirBorneStates` and rejects airborne swings, so the mismatch is harmless but the client does send them).
- **Returns**: none.
- **Dependencies**: `Events.Combat`, [[#EnemyCheck|EnemyCheck]], `AirBorneStates`, `Movement`.
- **Side Effects**: sets `m1Held`; fires "Blink" (server re-validates the target via `ServerEnemyCheck` then `CombatHelper.Blink(char, nil, target)`) or "Swing" (server queues/executes via `CombatHelper.Attack`, subject to its single-slot `SwingQueue`, 0.2 s window, tool and airborne gates).
- **Edge Cases**: `moveentobj` may still be nil after the lazy fetch (no obj registered) → `moveentobj.States` would error in branch 4; `char.Humanoid` is indexed directly (a character without a `Humanoid` child would error); no `gameProcessedEvent` guard, so an M1 that is not a focused-textbox input reaches the resolver; the empty crouching branch is intentional — do not "clean it up" into a Swing.
- **Interactions**: sets state for [[#InputEnded_M1|InputEnded_M1]] and [[#HoldToSwingLoop|HoldToSwingLoop]]; target comes from [[#RenderStepped_TargetHighlight|RenderStepped_TargetHighlight]]; server receiver [[codebase/src/ServerScriptService/Combat/CombatServer.server|CombatServer]].

### InputEnded_M1

- **Purpose**: Clear the hold flag when M1 is released.
- **Parameters**: `input`.
- **Execution Flow**: if `input.UserInputType == MouseButton1` → `m1Held = false`.
- **Returns**: none.
- **Dependencies**: none.
- **Side Effects**: stops [[#HoldToSwingLoop|HoldToSwingLoop]] resends on its next tick.
- **Edge Cases**: no typing guard (release of a mouse button while typing still clears the flag — correct behaviour); no `IsTransforming` guard (clearing is always safe).
- **Interactions**: pair with [[#InputBegan_M1|M1 resolver]].

### HoldToSwingLoop

- **Purpose**: "Type Soul pattern" hold-to-swing: while M1 is held, resend `Swing` every 0.1 s; the server's single-slot queue turns resends into chained swings.
- **Parameters**: none (reads `m1Held`, `keybindsRunId`).
- **Execution Flow**: `task.spawn` an infinite loop → `task.wait(0.1)` → if `script:GetAttribute("RunId") ~= keybindsRunId` → **return** (stale run exits) → if `m1Held and not isActuallyTyping() and char and char.Parent` → resolve `h = char:FindFirstChildOfClass("Humanoid")` → if `h and h.Health > 0 and not char:GetAttribute("IsTransforming")` → `combatEvent:FireServer("Swing")`.
- **Logic & Calculations**: 0.1 s cadence vs the server's `SWING_BUFFER_WINDOW` (0.2 s) in `CombatHelper` — resends land inside the window and chain. Guards stack: held, not chatting, character alive in workspace, humanoid alive, not transforming.
- **Returns**: none (the thread handle is discarded; its lifetime is the script's).
- **Dependencies**: `Events.Combat`, `isActuallyTyping`, the `RunId` script attribute.
- **Side Effects**: up to 10 `Swing` fires per second while held; server dedupes/chains via `SwingQueue`.
- **Edge Cases**: **plain Swing only — no Blink/bounce spam from the hold** (per source comment). Unlike [[#InputBegan_M1|M1 press]], the loop has no airborne or crouching suppression: a hold that goes airborne keeps sending (server drops airborne swings anyway per `CombatHelper.Attack`), and the on-disk file has **no GroundBounce suppression** (see maintenance notes). Exits cleanly when the script instance is replaced.
- **Interactions**: armed by [[#InputBegan_M1|M1]], disarmed by [[#InputEnded_M1|InputEnded_M1]]; server receiver [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]].

### InputBegan_R (skill)

- **Purpose**: R fires the moveset's Special Move.
- **Parameters**: `input`, `gp` (`gameProcessedEvent`).
- **Execution Flow**: `gp or isActuallyTyping()` → return → `KeyCode == R` → `Moves_Event:FireServer("R Move")`.
- **Returns**: none.
- **Dependencies**: `Events.SkillEvent`.
- **Side Effects**: server Skills_Manger maps `"R Move"` → slot `R`, runs `Helpful.CheckForAttributes` gates (with the Time Mode1 R `§2.5 stun bypass` branch), clears parry flavour, resolves intent via `ResolveIntentType`, then calls `plrObj.Element:R(char)`.
- **Edge Cases**: **no `IsTransforming` guard on skill keys** (unlike M1/F) — the server attribute gate is the backstop; `SlotMap` on the server silently drops unknown action strings.
- **Interactions**: receiver [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger]]; reference [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]].

### InputBegan_Z (skill)

- **Purpose**: Z fires the moveset's First Move.
- **Parameters**: `input`, `gp`.
- **Execution Flow**: `gp or isActuallyTyping()` → return → `KeyCode == Z` → `Moves_Event:FireServer("Z Move")`.
- **Returns**: none.
- **Dependencies**: `Events.SkillEvent`.
- **Side Effects**: Skills_Manger dispatches `plrObj.Element:Z(char)` after gates/intent.
- **Edge Cases**: same gate profile as [[#InputBegan_R|InputBegan_R]] (no transform guard client-side).
- **Interactions**: Skills_Manger; [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]].

### InputBegan_X (skill)

- **Purpose**: X fires the moveset's Second Move.
- **Parameters**: `input`, `gp`.
- **Execution Flow**: `gp or isActuallyTyping()` → return → `KeyCode == X` → `Moves_Event:FireServer("X Move")`.
- **Returns**: none.
- **Dependencies**: `Events.SkillEvent`.
- **Side Effects**: Skills_Manger dispatches `plrObj.Element:X(char)`.
- **Edge Cases**: as above.
- **Interactions**: Skills_Manger; [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]].

### InputBegan_C (skill)

- **Purpose**: C fires the moveset's Third Move.
- **Parameters**: `input`, `gp`.
- **Execution Flow**: `gp or isActuallyTyping()` → return → `KeyCode == C` → `Moves_Event:FireServer("C Move")`.
- **Returns**: none.
- **Dependencies**: `Events.SkillEvent`.
- **Side Effects**: Skills_Manger dispatches `plrObj.Element:C(char)`.
- **Edge Cases**: as above.
- **Interactions**: Skills_Manger; [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]].

### InputBegan_V (skill)

- **Purpose**: V fires the moveset's ultimate Move.
- **Parameters**: `input`, `gp`.
- **Execution Flow**: `gp or isActuallyTyping()` → return → `KeyCode == V` → `Moves_Event:FireServer("V Move")`.
- **Returns**: none.
- **Dependencies**: `Events.SkillEvent`.
- **Side Effects**: Skills_Manger dispatches `plrObj.Element:V(char)`.
- **Edge Cases**: as above.
- **Interactions**: Skills_Manger; [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]].

### InputBegan_E

- **Purpose**: One key, three meanings: proximity interact (deferred), mid-air Dive, then grounded Revert / weapon equip.
- **Parameters**: `input`, `gp` (`gameProcessedEvent`).
- **Execution Flow**: `gp or isActuallyTyping()` → return → `KeyCode == E`:
  1. If `char:GetAttribute("CanInteract")` → **return** — the proximity-prompt system owns E while a prompt is shown (source comment: the prox script has the params the remote needs; `Promp_Handler` sets/clears this attribute).
  2. Lazily fetch `moveentobj`. If `moveentobj.States.IsInAir` → if `not moveentobj:StateChecker("Dive", false)` → `Dive.Start(moveentobj)` → **return** (mid-air E is always Dive; it never equips or reverts).
  3. If `Mode2` → return (Mode 2 has no E action).
  4. If `Mode1` → `Transform:FireServer("Revert")` else → `WeaponsEvent:FireServer("Equip/UnEquip")`.
- **Logic & Calculations**: priority ladder — interact > dive > revert > equip. `StateChecker("Dive", false)` returns `true` when the action is **blocked** (climbing, wall-running, resting, already dodge/dive-like, or not in air), so `not StateChecker(...)` means "allowed" — the inverted return convention is load-bearing.
- **Returns**: none.
- **Dependencies**: [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dive|Dive]], `Movement` (`StateChecker` on the `MovementObj`), `Events.Tranform`, `Events.WeaponsEvent`.
- **Side Effects**: `Dive.Start` creates a `LinearVelocity` mover, locks camera rotation, spends dodge-priced stamina, and sends `ServerRequest("Dive", ...)`; "Revert"/"Equip/UnEquip" mutate `Mode1`/`Equipped` server-side via Mode_Module / EquipModule.
- **Edge Cases**: grounded E "falls through to the equip logic 100% unchanged" (source comment) — but only if `moveentobj` resolved; a nil `moveentobj` skips the dive branch (the `if moveentobj and ...` guard) and proceeds to equip. `CanInteract` short-circuits everything, so E never equips a weapon while a dialogue/interact prompt is up.
- **Interactions**: attribute writer [[codebase/src/StarterPlayer/StarterPlayerScripts/Promp_Handler/init.client|Promp_Handler]]; receivers WeaponsServer (Tranform / WeaponsEvent).

## Internal State & Constants

| Name | Kind | Meaning / influence |
|---|---|---|
| `MOVE_KEYS` | const table | `KeyCode.W/A/S/D` → `"W"/"A"/"S"/"D"`; the only keys tracked for `CurrentMoveKey`. |
| `heldKeys` | state array | Held movement keys, **newest at index 1**; drives [[#updateMovementAttribute\|updateMovementAttribute]]. Never cleared explicitly — releases remove entries; a missed release would leave a phantom key until respawn. |
| `lastSentKey` | state string | Last string sent on `UpdateMovement` (init `"None"`); dedupe latch. |
| `debounce` | state (dead) | Written true/false in [[#startBlocking\|startBlocking]] with a 1 s wait; **never read anywhere** — no effect on behaviour. |
| `Events.*` aliases | const refs | `Blocking`, `Tranform` (sic), `WeaponsEvent`, `Combat`, `SkillEvent`, `UpdateMovement`, `InventoryEvent` — all `ReplicatedStorage.Events`. |
| `plr`, `char`, `moveentobj` | state | LocalPlayer; current character (refreshed by [[#CharacterAdded handler|CharacterAdded]]); cached client `MovementObj`, lazily fetched and invalidated on respawn. |
| `hl` | instance | Single shared `Highlight`: `FillTransparency = 1` (outline only), `OutlineColor` white, `OutlineTransparency = 0.5`, `DepthMode = Occluded`. Reparented between the target model and `ReplicatedStorage`; never destroyed. |
| `enemy` | state (Model?) | Current blink-viable target under the mouse; written only by [[#RenderStepped_TargetHighlight\|RenderStepped]], read by [[#InputBegan_M1\|M1]]. |
| `AirBorneStates` | const set | `{Jumping, Freefall, FallingDown}` → true; gates the Blink branch. Mirrored server-side as `CombatHelper.AIRBORNE_STATES`. |
| `m1Held` | state bool | M1 hold flag; arms [[#HoldToSwingLoop\|HoldToSwingLoop]]. |
| Q queue state | state | `qPressTime` (os.clock stamp, 0 = released), `qBoostFired` (threshold consumed), `qHeldConn` / `qRepeatConn` (cancellable thread handles), `qBoostActive` (loop run-flag). Threshold `0.20` s; repeat cadence `0.55` s (= `Data.DodgeCooldown`). |
| `keybindsRunId` | script attribute | `(script:GetAttribute("RunId") or 0) + 1`, written back to `script.RunId`; the run-token that makes a stale hold-loop exit (same pattern as `StaminaBars.client.lua`). |

## Events & Lifecycle

**Load / spawn** — the script is cloned into each new character; top-level code requires the three movement modules, grabs the remotes, creates `hl`, connects `plr.CharacterAdded`, connects all input handlers, and starts [[#HoldToSwingLoop|HoldToSwingLoop]] via `task.spawn`.

**Connections (none are ever disconnected explicitly — teardown relies on instance destruction with the character):**
- `Players.CharacterAdded` → [[#CharacterAdded handler|CharacterAdded handler]].
- `UserInputService.InputBegan` × 13: [[#InputBegan_MiscBackspace|Backspace]], [[#InputBegan_WASD|WASD]], [[#InputBegan_RMB|RMB]], [[#InputBegan_Q|Q]], [[#InputBegan_F|F]], [[#InputBegan_G|G]], [[#InputBegan_M1|M1]], and the five skill keys [[#InputBegan_R|R]] / [[#InputBegan_Z|Z]] / [[#InputBegan_X|X]] / [[#InputBegan_C|C]] / [[#InputBegan_V|V]], plus [[#InputBegan_E|E]].
- `UserInputService.InputEnded` × 4: [[#InputEnded_WASD|WASD]], [[#InputEnded_Q|Q]], [[#InputEnded_F|F]], [[#InputEnded_M1|M1]].
- `char:GetAttributeChangedSignal("Blocking")` → [[#BlockingAttributeChanged|BlockingAttributeChanged]] (bound to the load-time character).
- `RunService.RenderStepped` → [[#RenderStepped_TargetHighlight|RenderStepped_TargetHighlight]] (every frame, one raycast).

**Timers / tasks:**
- `task.delay(0.20, ...)` — Q hold threshold ([[#QThresholdDelayCallback|QThresholdDelayCallback]]), cancelled on Q release.
- `task.spawn` repeat loop — 0.55 s cadence ([[#QRepeatLoop|QRepeatLoop]]), cancelled on Q release, self-stops on charge exhaustion.
- `task.spawn` infinite hold-to-swing loop — 0.1 s tick ([[#HoldToSwingLoop|HoldToSwingLoop]]), exits only via the `RunId` token or script destruction.
- `task.wait(1)` inside [[#startBlocking|startBlocking]] — stretches the (dead) `debounce` write.

**Cleanup:** no explicit `Disconnect`/`Destroy` anywhere. The `Highlight` is parked in `ReplicatedStorage` rather than destroyed. Q threads are the only explicitly cancelled tasks (`task.cancel` on release).

## Important Behaviour & Maintenance Notes

1. **Missing GroundBounce wiring (flagged, verified absent).** The RAG index and the task brief describe a 707-line `AT A GLANCE` version whose M1 resolver stamped `States.LastM1PressTime`, played `GroundBounce.PlayAttempt`, diverted to `GroundBounce.Start` when grounded + in-window + weapon equipped + `LastFallSpeed` over threshold, and suppressed hold-loop resends while `IsActing.GroundBouncing`. **None of that exists on disk (573 lines, 2026-12-06):** no `GroundBounce` require, no stamp, no divert, no suppression. If that behaviour is intended, the wiring is missing and must be re-added; do not document or assume it as live. The current M1 order (Blink → crouch-noop → Swing) and the unconditioned hold loop are what the code actually does.
2. **Parameter naming trap:** the second `InputBegan` parameter is `gameProcessedEvent`, but several handlers name it `isTyping` / `istyping` / `IsTyping`. Conversely some handlers ignore that parameter and call `isActuallyTyping()` (focused `TextBox`) instead — e.g. F-press takes `istyping` and never uses it, F-release uses the parameter. The two guards are not equivalent; do not "unify" them casually.
3. **`debounce` is dead state.** `startBlocking` sets it, nothing ever reads it. The 1 s `task.wait` only delays the flag write; the remote fires before the wait. Removing either is behaviour-neutral, but the wait also delays the calling coroutine.
4. **`StateChecker` returns "blocked", not "allowed".** `moveentobj:StateChecker("Dive", false) == true` means the action is *forbidden*; the E handler dives on `not StateChecker(...)`. Inverting this silently disables diving.
5. **Fall-through defaults are load-bearing.** The empty crouching branch in [[#InputBegan_M1|M1]] must stay empty (crouch suppresses both actions); the airborne-with-no-target press intentionally falls through to `Swing` (server drops it); grounded E intentionally falls through to equip.
6. **Case/attribute mismatches make two EnemyCheck branches dead:** `InfoTable.Dodge.Type` is written as `"AirDodge"` in `Dodge.lua` but compared to `"Airdodge"` here, and no script writes the `DodgeType` attribute. Only climbing/wall-running currently qualify as blink targets (client-side). The server's `ServerEnemyCheck` has its own `"IswallRunning"` vs `"IsWallRunning"` mismatch — fix both sides together if airdodge/wallrun blink targeting is meant to work.
7. **Remote and module name typos are part of the API:** `Events.Tranform`, `Mechnanics` folder, `Skills_Manger`. Renames must be done across client + server + wiki links in one pass.
8. **Skill keys (R/Z/X/C/V) and M1 lack `gameProcessedEvent`/transform guards** relative to other handlers; the server's `CheckForAttributes` in Skills_Manger / CombatHelper is the authoritative backstop. Adding client-side `IsTransforming` to skills would be consistent but is not what the code does today.
9. **Positional payload convention:** `InventoryEvent:FireServer("Drop", Tool.Name, 1)` — action string first, then positional args; the server unpacks `local uid, Count = ...` and coerces. New actions must match the receiver's positional expectations.
10. **`CurrentMoveKey` consumers depend on the W-priority rule** (`Dodge.Get3DMovement` comment references `Keybinds.updateMovementAttribute` directly): with W+A held the resolved key is `"A"`, so dodges go clean-strafe instead of diagonal. Changing the priority order changes dodge/block/Astral aim direction.
11. **Hold-to-swing relies on the server's single-slot queue** (`CombatHelper.SwingQueue`, `SWING_BUFFER_WINDOW = 0.2`): the 0.1 s resend cadence only chains because the server keeps one slot fresh. The loop must stay plain-Swing-only — adding Blink or bounce fires would spam the queue.
12. **`RunId` run-token:** copied from `StaminaBars.client.lua`. The loop captures `(script:GetAttribute("RunId") or 0) + 1`, writes it back, and exits when the attribute no longer matches its captured token — intended so a re-run's stale loop dies instead of idling forever. The token lives on the script instance itself.
13. **`hl` and `enemy` are single-slot:** only one target can be outlined, and `enemy` is at most one `RenderStepped` old when M1 reads it. Do not assume `enemy` is a fresh raycast at press time.
14. **No explicit connection cleanup** — safe only because the script dies with its character. If this logic is ever moved to a persistent `StarterPlayerScripts` location, every connection and both `task.spawn` loops must gain explicit teardown.

## Related Pages

- [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer]] — receiver for Blocking / Tranform / WeaponsEvent / UpdateMovement.
- [[codebase/src/ServerScriptService/Combat/CombatServer.server|CombatServer]] — receiver for Swing / Blink / Feint (incl. `ServerEnemyCheck`).
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger]] — receiver for R/Z/X/C/V skill actions.
- [[codebase/src/ReplicatedStorage/Events/Remotes|Events & Remotes]] (also [[codebase/src/ReplicatedStorage/Events/Remotes#CombatEvent|CombatEvent]], [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|SkillEvent]], [[codebase/src/ReplicatedStorage/Events/Remotes#InventoryEvent|InventoryEvent]]).
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement]] — `GetMovementObj`, `StateChecker`, `IsActing` state table.
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — server swing queue, airborne swing drop, Blink/Feint execution.
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — writes the `Blocking` attribute the auto-release watcher reads.
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] — Mode 1 / Mode 2 / Revert behind `Events.Tranform`.
- `src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge.lua` and `Dive.lua` — the mechanics this script invokes (`Dodge`, `DodgeCancel`, `GetDodgeCharges`, `Start`).
- `src/ServerScriptService/Misc/InventoryServer.server.lua` — `"Drop"` receiver.
- `src/StarterPlayer/StarterPlayerScripts/Promp_Handler/init.client.lua` — writer of the `CanInteract` attribute that steals E.
- `src/StarterPlayer/StarterCharacterScripts/StaminaBars.client.lua` — source of the `RunId` run-token pattern.
