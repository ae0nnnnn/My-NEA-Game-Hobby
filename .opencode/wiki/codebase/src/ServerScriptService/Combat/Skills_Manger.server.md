---
title: Skills_Manger.server
tags: [combat, server, script, skills, input, element]
sourceRefs: [src/ServerScriptService/Combat/Skills_Manger.server.lua]
lastReviewed: 2026-11-23
---

# Skills_Manger.server

**Path:** `src/ServerScriptService/Combat/Skills_Manger.server.lua`

## Overview

Skills_Manger.server is the **server entry point for all player skill inputs** (Z, X, C, R, V). It receives `SkillEvent` RemoteEvent calls from clients, validates the player/element, applies defensive gates (with a critical exception for Time Mode1 R), clears parry state (punish-cancel), sets combat intent, and delegates to the player's element object (`plrObj.Element:Z/X/C/R/V`).

**Role:** Skill input router + gatekeeper. Single server listener for all 5 skill slots.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — player combat object + element instance
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `CheckForAttributes` defensive gates
- [[codebase/src/ServerStorage/Modules/Combat/CombatModule|CombatModule]] — `stopAnims` (punish-cancel)
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] — `ClearParryState` (punish-cancel)
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]] — intent state machine
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]] — skill type resolution (Heavy/Light)
- `Events.SkillEvent` — RemoteEvent from client (Z/X/C/R/V Move)

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Events, modules |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Server modules |
| `HelpfullModule` | Module | `SSModules.Other.Helpful` | Defensive gates |
| `ServerCombatModule` | Module | `SSModules.CombatModule` | `stopAnims` |
| `SkillInfo` | Module | `SSModules.Dictionaries.SkillInfo` | Skill metadata (Heavy/Light) |
| `IntentService` | Module | `SSModules.Combat.IntentService` | Intent state |
| `plrModule` | Module | `SSModules.Objects.plr` | PLR object service |
| `Events.SkillEvent` | RemoteEvent | `RS.Events.SkillEvent` | Client → Server skill input |
| `Parrying` | Module | `SSModules.Parrying` | `ClearParryState` (lazy pcall) |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `SlotMap` | `table<string, string>` | Maps RemoteEvent action strings to slot letters: `"Z Move" → "Z"`, `"X Move" → "X"`, `"C Move" → "C"`, `"R Move" → "R"`, `"V Move" → "V"`. |
| `GetMode` | `function` | Reads character attributes: `Mode2` → `"Mode2"`, `Mode1` → `"Mode1"`, else `nil`. |

---

## Functions

### GetMode(char) — Local

**Purpose:** Determine current element mode from character attributes.

**Parameters:** `char` (Model)

**Execution Flow:**
1. If `char:GetAttribute("Mode2")` truthy → return `"Mode2"`.
2. Else if `char:GetAttribute("Mode1")` truthy → return `"Mode1"`.
3. Else → return `nil`.

**Returns:** `"Mode1" | "Mode2" | nil`.

---

### ResolveIntentType(element, slot, mode) — Local

**Purpose:** Resolve skill intent type (`"HeavySkill"` | `"LightSkill"`) from SkillInfo data.

**Parameters:**
- `element` (string) — Element name (e.g., "Time", "Astral").
- `slot` (string) — Slot letter ("Z", "X", "C", "R", "V").
- `mode` (string?) — "Mode1" or "Mode2" or `nil`.

**Execution Flow:**
1. `elementData = SkillInfo.Elements[element]` → if nil, return `nil`.
2. `slotData = elementData[slot]` → if nil, return `nil`.
3. If `mode` exists:
   - `skillData = slotData[mode]` → if nil, return `nil`.
   - If `skillData.Type == "Heavy"` → return `"HeavySkill"`.
   - If `skillData.Type == "Light"` → return `"LightSkill"`.
4. Return `nil`.

**Returns:** `"HeavySkill" | "LightSkill" | nil`.

**Note:** Used to set `IntentService` intent for NPC FSM reaction.

---

### MoveEvent.OnServerEvent Handler

**Purpose:** Main skill input handler. Connected to `Events.SkillEvent.OnServerEvent`.

**Parameters (from RemoteEvent):**
- `plr` (Player) — Firing player.
- `action` (string) — One of `"Z Move"`, `"X Move"`, `"C Move"`, `"R Move"`, `"V Move"`.

**Execution Flow:**

1. **Validation:**
   - `char = plr.Character` → return if nil.
   - `plrObj = plrModule.GetPLRFromPlayer(plr)` → return if nil or no `plrObj.Element`.

2. **Slot/Mode Resolution (Hoisted Above Gate):**
   - `slot = SlotMap[action]` → return if invalid.
   - `mode = GetMode(char)`.
   - **Hoisted** (comment §2.5): Time-R branch needs slot/mode to decide gate. Pure reads, no mutation.

3. **Defensive Gates — Two Paths:**
   
   **Path A: Time Mode1 R (WeaponSwap) — §2.5 Stun Bypass**
   - Condition: `slot == "R" and mode == "Mode1" and plrObj.Element.Name == "Time"`.
   - Gate: `HelpfullModule.CheckForAttributes(char, false, false, false, true, true, true, true, nil, true)`.
   - **Only hard states checked:** Stunned, Ragdoll, Death, Blocking?, Casting? (11 args: stun, attack, swing, block, dodge, cast, ragdoll, death, ?, iframes, ?).
   - **Deliberately NOT gated:** `Attacking`, `Swing`, `Casting`.
   - **Rationale:** WeaponSwap must land mid-stun, mid-swing (queue), mid-Casting (queue), and during Attacking recovery gap. Mode1_R owns this via its own `CooldownManager` gate + queue.
   
   **Path B: All Other Skills — Full Gate**
   - `HelpfullModule.CheckForAttributes(char, true, true, true, nil, true, true, true, nil, true, true)`.
   - Checks: Stunned, Attacking, Swing, (Block=nil), Dodging, Casting, Ragdoll, Death, (nil), Iframes, (true).
   - On block: `warn("CheckForAttributes blocked the move")`, returns.

   **CheckForAttributes Signature (11 args):**
   ```lua
   CheckForAttributes(char, 
       checkStun, checkAttacking, checkSwing, checkBlock, 
       checkDodge, checkCasting, checkRagdoll, checkDeath, 
       checkUnknown, checkIframes, checkUnknown2)
   ```

4. **Punish-Cancel (Skills) — Except Time Mode1 R:**
   - `isTimeMode1R = (slot == "R" and mode == "Mode1" and plrObj.Element.Name == "Time")`
   - If NOT Time Mode1 R:
     - `ServerCombatModule.stopAnims(hum)` — stops current anims (swing, etc.).
     - `Parrying.ClearParryState(char, nil)` (lazy pcall) — clears leftover parry flavor (ParryLanded track + parry slow).
   - **Exception Rationale:** Time Mode1 R is a utility weapon swap, not a punish skill. It must NOT `stopAnims` (would stop swing anim, fire Stopped, trigger `cleanupSwing`, end swing early, drain M1 buffer, reset combo).

5. **Intent Resolution:**
   - `intentType = ResolveIntentType(plrObj.Element.Name, slot, mode)`
   - If resolved: `IntentService.SetIntent(char, nil, intentType)` → `"HeavySkill"` or `"LightSkill"`.

6. **Element Delegation:**
   - `action == "Z Move"` → `plrObj.Element:Z(char)`
   - `action == "X Move"` → `plrObj.Element:X(char)`
   - `action == "C Move"` → `plrObj.Element:C(char)`
   - `action == "R Move"` → `plrObj.Element:R(char)`
   - `action == "V Move"` → `plrObj.Element:V(char)`

**Returns:** `nil` (side-effects only).

**Side Effects:**
- May set intent (`HeavySkill`/`LightSkill`).
- May stop animations, clear parry state.
- Delegates to element object's skill method (implementation in element modules).

---

## Events & Lifecycle

- **SkillEvent (RemoteEvent):** Client fires `"Z Move"`/`"X Move"`/`"C Move"`/`"R Move"`/`"V Move"`. Server validates, gates, delegates.
- **IntentChanged (BindableEvent):** Fired via `IntentService.SetIntent` for NPC FSM reaction.

---

## Important Behaviour & Maintenance Notes

1. **§2.5 Stun Bypass — Time Mode1 R (WeaponSwap):**
   - Only skill that bypasses `Attacking`/`Swing`/`Casting` gates.
   - Must land mid-stun, mid-swing (queue), mid-Casting (queue), during Attacking recovery gap.
   - Owns its safety via `CooldownManager` gate + internal queue.
   - **Does NOT** `stopAnims` or clear parry state (would break swing flow).

2. **Punish-Cancel Parity:** All other skills mirror M1 punish-cancel:
   - `stopAnims` kills current animation.
   - `ClearParryState` eats parry window.
   - Guards ran first in `CheckForAttributes` so refused skill keeps its parry window.

3. **Casting Gate Added (11th Arg):** Full gate now blocks on active `Casting` window. Time Mode1 R exempt.

4. **SlotMap Centralization:** Single source of truth for action→slot mapping. Add new slots here.

5. **Mode Resolution:** Reads `Mode1`/`Mode2` attributes on character. Set by element system (ModeChanger, etc.).

6. **Element Delegation:** Actual skill logic lives in element modules (`plrObj.Element:Z/X/C/R/V`). This script is purely routing + gating.

7. **Lazy Parrying Require:** `pcall(require, SSModules.Parrying)` avoids load-order issues.

8. **No Cooldown Check Here:** Skills manage their own cooldowns via `CooldownManager` inside element implementations.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatModule|CombatModule]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]]
- Element skill implementations (Time, Astral, etc.)