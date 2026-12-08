---
title: CombatVFXHandler.client (neutral VFX listeners)
tags: [client, localscript, bytenet, vfx, combat, packet-listeners]
sourceRefs: [src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua]
lastReviewed: 2026-11-26
---

# CombatVFXHandler.client

**Path:** `src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua`

## Overview

CombatVFXHandler is the **neutral/global combat VFX listener** LocalScript. After the skill-event refactor (step 6) it hosts only the neutral packet listeners on ByteNet [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]] — skill phases and moveset functions were moved off it. Each packet gets its own `.listen` connection (replacing the legacy single `Events.VFX.OnClientEvent` string-action if-chain from the Stage-1 ByteNet migration).

**Role:** forward every neutral VFX packet to [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]] (or the `Part_Icles` emitter for the EX-Sprint wash).

**What no longer comes through here:** Astral dodge choreography now rides [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]].`InformClientSkill` → [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] → `Astral.Dodge`; the skill-phase branch is pending (see trailing NOTE below).

**Architectural consideration:** all listeners in this file run on a **serial thread** — ByteNet processes one packet fully before the next — which is precisely why yielding skill VFX live in ClientSkillManager instead. See [[concepts/skill-event-routing|skill-event routing]].

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | `RS.Modules`, `RS.Effects` asset roots |
| [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule\|EffectsModule]] | Module | `RS.Modules.Combat.EffectsModule` | Target of almost every listener |
| `Part_Icles` | Module | `RS.Modules.Part_Icles` | Ice/glass particle emitter; activated at load, used by `Ex_Sprint` |
| [[codebase/src/ReplicatedStorage/Modules/Net/VFX\|Net/VFX]] | Module | `RS.Modules.Net.VFX` | Packet namespace providing `.listen` for 13 packets |
| `RS.Effects.Movement["EX-Sprint"]` | Asset | `ReplicatedStorage.Effects.Movement` | Emitter model for the sprint wash |
| `RS.Effects.Combat.HyprIndicator` | Asset | `ReplicatedStorage.Effects.Combat` | Emitter model for the revenge indicator |

Related: [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] (dispatch target of the moved skill events — not required here any more).

---

## Function Reference

The script defines no named functions. The startup code and the 13 anonymous `listen` callbacks are documented individually below.

### Startup banner `print` (top-level)

**Purpose:** Prints a large ASCII-art banner to the output/console when the LocalScript starts, so a developer can confirm the script loaded.

**Parameters:** None — one `print` call with a multi-line string literal.

**Execution Flow:** Runs first, before any requires or connections.

**Returns:** Nothing.

**Side Effects:** One output-console entry at startup.

**Edge Cases:** Cosmetic only; failure here (impossible for `print`) would abort the script.

**Interactions:** None.

### Top-level module body (load-time code)

**Purpose:** Requires dependencies, activates `Part_Icles`, and registers all 13 packet listeners.

**Parameters:** None (script scope).

**Execution Flow:**
1. Resolves `RS`, `Modules = RS.Modules`.
2. `require(RS.Modules.Part_Icles)` and `require(Modules.Combat.EffectsModule)` (aliased `CombatEffectsModule`).
3. `require(Modules.Net.VFX)` — Stage-1 ByteNet migration note in source: one listener per packet replaces the old `Events.VFX` string-action if-chain; named fields, Color3 passes natively.
4. `Part_Icles:Activate()` — activates the emitter system once at startup.
5. Registers the 13 `.listen` callbacks documented below.

**Returns:** Nothing (a Script/LocalScript, not a module).

**Side Effects:** `Part_Icles:Activate()`; 13 live ByteNet connections for the session.

**Edge Cases:** If `Net/VFX` fails to load or its namespace guard hangs, no listeners register and no VFX render — the banner still prints (it runs first).

**Interactions:** Everything downstream of [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]] senders: `HitService`, `BlockModule`, `CombatHelper`, `MovementServer`, `PassiveManger`.

### `VFX.CombatEffects` listener (anonymous)

**Purpose:** Generic combat particle effect (blood, sparks, etc.).

**Parameters:** `d` — packet data `{ effect, cframe, destroytime }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#CombatEffects).

**Execution Flow:** One call: `CombatEffectsModule.EmitEffect(d.effect, d.cframe, d.destroytime)`.

**Logic & Calculations:** Pure pass-through; the effect model, spawn CFrame, and auto-destroy delay are used verbatim.

**Returns:** Nothing.

**Side Effects:** Clones and emits the particle model; schedules its destruction after `destroytime`.

**Edge Cases:** No nil-guards — a malformed packet (missing `effect`/`cframe`) errors inside this handler (accepted: senders are trusted server code).

**Interactions:** Senders: `HitService` (blood), `BlockModule` (parry/block effects).

### `VFX.AfterImage` listener (anonymous)

**Purpose:** Neutral after-image trails (dodge, blink, wallrun) — **neutral `type == nil` afterimages only** after the skill-event refactor.

**Parameters:** `d` — packet data `{ char, anim? }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#AfterImage).

**Execution Flow:** Calls `CombatEffectsModule.AfterImage(d.char, d.anim, nil, nil)` — two explicit nils for the 3rd (`type`) and 4th (`overrideCF`) parameters of `EffectsModule.AfterImage(char, anim, type, overrideCF)`.

**Logic & Calculations:** No branching. Per the source comment (fact from file): the Astral dodge kind wire moved to `Net/Combat.InformClientSkill` → `Astral.Dodge`; every remaining sender (`HitService`/`BlockModule`/`PassiveManger` generic ghosts) sends only `(char, anim)`. The legacy 3rd wire value (`type`) was always nil at migration and was dropped; `overrideCF` is not carried on the wire (nobody sends it) → explicit nil.

**Returns:** Nothing.

**Side Effects:** Spawns the after-image ghost trail on `d.char` (via `EffectsModule`).

**Edge Cases:** `d.anim` optional — senders without an animation pass nil and the effect runs un-animated. Astral dodge choreography does **not** arrive here any more; a packet with an Astral kind would simply render as a neutral ghost (no sender does this).

**Interactions:** Senders: `HitService`, `BlockModule` (dodge), `CombatHelper` (Blink, Revenge), `PassiveManger` generic ghosts. Not to be confused with the skill path in [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]].

### `VFX.Ex_Sprint` listener (anonymous)

**Purpose:** Extended-sprint visual wash on the sprinting character.

**Parameters:** `d` — packet data `{ char }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#Ex_Sprint).

**Execution Flow:**
1. `local VFX = RS.Effects.Movement["EX-Sprint"]` — **shadows the outer `VFX` namespace variable** with the asset model.
2. `local HRP = d.char.HumanoidRootPart :: BasePart`.
3. `location = HRP.CFrame * CFrame.Angles(math.rad(90), 0, 0)` — rotates the emit frame 90 degrees about X (particle axis alignment).
4. `Part_Icles:AbsoluteEmitAt(VFX, location)`.

**Logic & Calculations:** Emitter anchored to the HRP CFrame with a fixed 90-degree pitch offset; emission is absolute (world-space) via `Part_Icles`.

**Returns:** Nothing.

**Side Effects:** Emits the EX-Sprint particles at the character's torso.

**Edge Cases:** No nil-guard on `d.char` or `HumanoidRootPart` — a character-less or R6-less packet errors. Shadowing of `VFX` is local to this callback and does not affect other listeners.

**Interactions:** Sender: `MovementServer` (ExSprint anim "Emit" marker). Depends on `Part_Icles:Activate()` having run at load.

### `VFX.SwingEffect` listener (anonymous)

**Purpose:** M1 swing particle effect.

**Parameters:** `d` — packet data `{ effect, char }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#SwingEffect).

**Execution Flow:** `CombatEffectsModule.triggerEffects(d.effect, d.char)`.

**Logic & Calculations:** Pass-through; note the field order differs from `DestroyVFX` (`effect` first here, `char` first there) — named struct fields make the swap impossible.

**Returns:** Nothing.

**Side Effects:** Emits the swing particle model relative to `d.char`.

**Interactions:** Sender: `CombatHelper` (M1 swing start).

### `VFX.DestroyVFX` listener (anonymous)

**Purpose:** Remove/destroy a VFX effect instance (feint cancel).

**Parameters:** `d` — packet data `{ char, effect }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#DestroyVFX).

**Execution Flow:** `CombatEffectsModule.DestroyEffects(d.char, d.effect)`.

**Returns:** Nothing.

**Side Effects:** Destroys the referenced effect.

**Interactions:** Sender: `CombatHelper.CancelAttack` (feint).

### `VFX.Trail` listener (anonymous)

**Purpose:** Start a movement trail (sprint, dodge, wallrun, jump).

**Parameters:** `d` — packet data `{ char, duration? }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#Trail).

**Execution Flow:** `CombatEffectsModule.Trail(d.char, d.duration)` — `duration` forwarded even when nil (EffectsModule applies its default).

**Returns:** Nothing.

**Side Effects:** Enables the trail on `d.char`.

**Interactions:** Senders: `MovementServer` (sprint/dodge/wallrun/jump), `CombatHelper` (Blink, WallRunJump).

### `VFX.TrailStop` listener (anonymous)

**Purpose:** Stop movement trails on a character.

**Parameters:** `d` — packet data `{ char }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#TrailStop).

**Execution Flow:** `CombatEffectsModule.StopTrails(d.char)`.

**Returns:** Nothing.

**Side Effects:** Disables trails on `d.char`.

**Interactions:** Senders: `MovementServer`, `CombatHelper`.

### `VFX.HyprParry` listener (anonymous)

**Purpose:** HyprParry visual for both participants.

**Parameters:** `d` — packet data `{ char, echar }` — `char` = attacker (got parried), `echar` = defender (parrier / revenge holder) (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#HyprParry).

**Execution Flow:**
1. `CombatEffectsModule.HyprVfx(d.echar, d.char, true)` — defender gets full camera + bars (`isMainSource = true`).
2. `CombatEffectsModule.HyprVfx(d.char, d.echar, false)` — attacker gets highlight only, so they can still hypr-parry the revenge.

**Logic & Calculations:** Deliberate asymmetry: the source comment states the defender is the main source (full treatment) while the attacker receives only a highlight. Argument order flips between the two calls.

**Returns:** Nothing.

**Side Effects:** Camera shake/bars on the defender; highlight on the attacker.

**Interactions:** Sender: `BlockModule.HyprParrying`.

### `VFX.Highlight` listener (anonymous)

**Purpose:** Character highlight (hit, crit, parry, guardbreak).

**Parameters:** `d` — packet data `{ char, duration, fill, outline }` — `fill`/`outline` are native Color3 values (3-byte wire layout) (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#Highlight).

**Execution Flow:** `CombatEffectsModule.Highlight(d.char, d.duration, d.fill, d.outline)`.

**Returns:** Nothing.

**Side Effects:** Creates a time-limited Highlight on `d.char`.

**Interactions:** Senders: `HitService` (hit/crit), `BlockModule` (parry).

### `VFX.HighlightBlink` listener (anonymous)

**Purpose:** Blinking highlight (parry/feint feedback).

**Parameters:** `d` — packet data `{ target, fill, duration, blinkSpeed }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#HighlightBlink).

**Execution Flow:** `CombatEffectsModule.HighlightBlink(d.target, d.fill, d.duration, d.blinkSpeed)`.

**Returns:** Nothing.

**Side Effects:** Timed blinking highlight on `d.target`.

**Interactions:** Senders: `Parrying` (HyprParry gold blink), `CombatHelper` (Blink/Revenge).

### `VFX.HyprIndicator` listener (anonymous)

**Purpose:** Revenge counter indicator on the target.

**Parameters:** `d` — packet data `{ char, cframe }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#HyprIndicator).

**Execution Flow:**
1. `local effect = RS.Effects.Combat.HyprIndicator` — asset lookup at call time.
2. `CombatEffectsModule.Highlight(d.char, 0.5, Color3.new(0.980392, 0.572549, 0.003922), Color3.new(0.980392, 0.572549, 0.003922), true)` — hardcoded orange fill/outline, 0.5s, with the 5th argument `true` (EffectsModule's extra flag, e.g. render-forcer — value as passed by source).
3. `CombatEffectsModule.EmitEffect(effect, d.cframe)` — emits the indicator asset at the packet CFrame.

**Logic & Calculations:** Constants are literal: 0.5s duration, `Color3.new(0.980392, 0.572549, 0.003922)` (orange, sRGB 250/146/1) for both fill and outline.

**Returns:** Nothing.

**Side Effects:** Short highlight plus indicator emission.

**Interactions:** Sender: `CombatHelper.RevengeCounter`.

### `VFX.Windup` listener (anonymous)

**Purpose:** Weapon windup telegraph (marker-based).

**Parameters:** `d` — packet data `{ char, weaponTarget }` — `weaponTarget` is an animation-marker value (falls back to `currentWeapon` inside EffectsModule) (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#Windup).

**Execution Flow:** `CombatEffectsModule.WindupVFX(d.char, d.weaponTarget)`.

**Returns:** Nothing.

**Side Effects:** Shows the windup telegraph on `d.char`.

**Interactions:** Sender: `CombatHelper` (M1 Windup marker).

### `VFX.Flicker` listener (anonymous)

**Purpose:** Brief character flicker (parry/feint).

**Parameters:** `d` — packet data `{ char }` (schema: [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]]#Flicker).

**Execution Flow:** `CombatEffectsModule.Flicker(d.char)`.

**Returns:** Nothing.

**Side Effects:** Momentary flicker on `d.char`.

**Interactions:** Senders: `BlockModule` (parry/feint) per the Net/VFX reference.

---

## Internal State & Constants

- **`RS` / `Modules`** — service and module-root aliases.
- **`Part_Icles`**, **`CombatEffectsModule`**, **`VFX`** — cached requires; `VFX` is the ByteNet namespace table (shadowed locally inside the `Ex_Sprint` callback by the `RS.Effects.Movement["EX-Sprint"]` asset).
- **Hardcoded highlight colors** in `HyprIndicator`: `Color3.new(0.980392, 0.572549, 0.003922)` and duration `0.5`.
- **Hardcoded emit rotation** in `Ex_Sprint`: `CFrame.Angles(math.rad(90), 0, 0)`.
- No mutable module state — the script is stateless beyond its requires.

---

## Events & Lifecycle

- **Startup:** banner `print` → requires → `Part_Icles:Activate()` → 13 `VFX.<Packet>.listen(...)` registrations (all at load, one connection each, live for the session).
- **Steady state:** each incoming neutral VFX packet invokes its callback serially — one packet fully processed before the next begins.
- **No cleanup path:** no `Disconnect`, no player-join/leave handling, no timers or `task.spawn` in this file (by design — everything here is synchronous and fast).
- **Not hosted here (pending/moved):** the skill-phase branch on `Net/VFX.Skill` (see NOTE below) and the moveset path on `Net/Combat.InformClientSkill` (lives in [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]]).

---

## Important Behaviour & Maintenance Notes

1. **Serial packet processing:** all 13 listeners share ByteNet's serial delivery — a handler that yields stalls every subsequent VFX packet. Keep handlers synchronous; anything that tweens or waits belongs in ClientSkillManager with `task.spawn`.
2. **Trailing NOTE (fact from source):** "skill-event refactor step 6: the Skill branch lives in ClientSkillManager.client, now listening on Net/Combat.InformClientSkill (Net/VFX.Skill's phase listener is still pending there)." So: `SkillMasterController.FireSkillPhase` sends `Net/VFX.Skill.sendToAll` and **no listener exists yet** — skill phases are currently dropped client-side. Pending, accepted by the user; do not re-add a Skill branch here.
3. **Stage-1 migration:** this file was a single `Events.VFX.OnClientEvent` if-chain on string actions; it is now one `.listen` per packet with named fields (Color3 passes natively via the `color3` data type). The legacy positional `local char, anim, type, kind = ...` unpacking is gone — `AfterImage` now takes only `{char, anim}`.
4. **`AfterImage` explicit nils are load-bearing:** `CombatEffectsModule.AfterImage(d.char, d.anim, nil, nil)` maps to `(char, anim, type, overrideCF)`. Do not "clean up" the trailing nils into a 3-arg call without checking EffectsModule's signature.
5. **`VFX` shadowing in `Ex_Sprint`:** the callback's `local VFX` is the asset model, not the namespace — renaming either without noticing will break one of them silently.
6. **No nil-guards:** packets are trusted server output; a nil `char`/`effect` errors inside the handler and, because handlers are serial, aborts only that packet (later packets still run).
7. **`CustomShake` is not handled here** — its listener lives in `src/StarterPlayer/StarterCharacterScripts/VFXclient.client.lua` (established by repo search); `Net/VFX.Skill` has no listener anywhere yet.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]] — packet schemas for all 13 listeners
- [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]] — skill packet (`InformClientSkill`) that replaced the skill branch
- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] — skill-event home (task.spawn'd, non-serial)
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]] — shared VFX primitives called by every listener
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] — pending `Net/VFX.Skill` dispatch target
- [[concepts/skill-event-routing|skill-event routing]]
