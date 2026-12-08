---
title: IntentService
tags: [combat, server, module, intent, state-machine]
sourceRefs: [src/ServerStorage/Modules/Combat/IntentService.lua]
lastReviewed: 2026-11-23
---

# IntentService

**Path:** `src/ServerStorage/Modules/Combat/IntentService.lua`

## Overview

IntentService is a lightweight intent state machine for combat actors (players and NPCs). It tracks the current combat intent (`Swing`, `Feint`, `Blink`, `RevengeCounter`, `UpperCut`, `None`, etc.) on both the combat object (PLR/NPC) and the character's attributes, and fires a `BindableEvent` on every change so NPC FSMs and other systems can react instantly.

**Role:** Central intent authority. Single source of truth for "what is this actor trying to do right now?"

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — sets intent on Swing/Feint/Blink/RevengeCounter/UpperCut
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — player combat object storage
- NPC combat objects — direct `Intent` field write
- NPC FSMs / AI — listen to `IntentChanged` for instant reaction

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Players` | Service | `game:GetService("Players")` | Player lookup |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Module access |
| `SSModules.Objects.plr` | Module | `src/ServerStorage/Modules/Objects/plr.lua` | Lazy-required via pcall — PLR object service |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `IntentChanged` | `BindableEvent` | Fires `(character, intent)` on every `SetIntent`. Listeners: NPC FSMs, debug tools. |
| `IntentTick` | `table<Model, number>` | `os.clock()` timestamp of last intent change per character. Used for timing/debug. |

---

## Functions

### GetCombatObject(char, npc) — Local

**Purpose:** Resolve the combat object (PLR for players, NPC table for NPCs) for a character.

**Parameters:**
- `char` (Model) — Character model.
- `npc` (any) — NPC identifier (passed through from caller).

**Execution Flow:**
1. Tries `Players:GetPlayerFromCharacter(char)`.
2. If player: `pcall(require, SSModules.Objects.plr)` → `PlrObjectService.GetPLRFromPlayer(plr)`. Returns PLR object or `nil` on failure.
3. If not player: returns `npc` directly (NPC combat object).

**Returns:** Combat object (PLR table or NPC table) or `nil`.

**Note:** PLR require is lazy + pcall'd to avoid load-order cycles (Helpful ↔ PLR ↔ IntentService).

---

### SetIntent(char, npc, intent)

**Purpose:** Set the current combat intent for an actor and broadcast the change.

**Parameters:**
- `char` (Model) — Actor's character.
- `npc` (any) — NPC identifier or `nil`.
- `intent` (string) — Intent string: `"Swing"`, `"Feint"`, `"Blink"`, `"RevengeCounter"`, `"UpperCut"`, `"None"`, etc.

**Execution Flow:**
1. Resolves combat object via `GetCombatObject`.
2. If object exists: writes `obj.Intent = intent`.
4. If character exists:
   - Sets character attribute `Intent = intent`.
   - Sets `IntentService.IntentTick[char] = os.clock()`.
   - Sets character attribute `IntentTick = os.clock()`.
5. Fires `IntentService.IntentChanged:Fire(char, intent)`.
   - **Note:** NPC table is cyclic (self-references), so BindableEvent can't serialize it. Only `char` (Instance) and `intent` (string) are passed.

**Returns:** `nil`.

**Side Effects:**
- Updates combat object `Intent` field.
- Updates character attributes `Intent` and `IntentTick`.
- Updates internal `IntentTick` table.
- Fires `IntentChanged` event.

**Intent Values Used in Codebase:**
| Intent | Source | Meaning |
|--------|--------|---------|
| `"Swing"` | CombatHelper.Attack | M1 swing in progress |
| `"Feint"` | CombatHelper.CancelAttack | Swing cancelled mid-windup |
| `"Blink"` | CombatHelper.Blink | Combat teleport |
| `"RevengeCounter"` | CombatHelper.RevengeCounter | Revenge dash |
| `"UpperCut"` | CombatHelper.UpperCut | Uppercut skill (stub) |
| `"None"` | CombatHelper.CancelAttack (delayed), various | Idle/no action |

---

### GetIntent(char, npc)

**Purpose:** Read the current combat intent for an actor.

**Parameters:**
- `char` (Model) — Actor's character.
- `npc` (any) — NPC identifier or `nil`.

**Execution Flow:**
1. Resolves combat object via `GetCombatObject`.
2. If object exists: returns `obj.Intent`.
3. Else if character exists: returns `char:GetAttribute("Intent")`.
4. Else: returns `nil`.

**Returns:** `string?` — Current intent or `nil`.

**Note:** Prefers combat object (authoritative for PLR/NPC), falls back to character attribute (replicated to client for UI/animation sync).

---

## Events & Lifecycle

- **IntentChanged (BindableEvent):** Fires on every `SetIntent`. Payload: `(character: Model, intent: string)`. NPC FSMs connect to this for zero-latency reaction (e.g., parry windows, dodge timing).
- **IntentTick:** Updated on every change. Can be used for "time since last intent change" checks.

---

## Important Behaviour & Maintenance Notes

1. **Dual Write:** Intent is stored in TWO places — the combat object (PLR/NPC table) for server logic, and the character attribute for replication to clients (animations, UI). Keep them in sync.

2. **Lazy PLR Require:** `SSModules.Objects.plr` is `pcall`/`require`d inside `GetCombatObject` to break the load-order cycle: `Helpful` → `PLR` → `IntentService` → `Helpful`. Do not move the require to top-level.

3. **BindableEvent Serialization:** NPC combat objects are cyclic tables (contain self-references). `IntentChanged` only fires `(character, intent)` — both serializable. Listeners that need the NPC object must resolve it via `GetCombatObject(char, npc)` themselves.

4. **IntentTick Precision:** Uses `os.clock()` (high-resolution monotonic) not `tick()` (wall-clock). Suitable for measuring elapsed time between intent changes.

5. **No Validation:** `SetIntent` accepts any string. Callers must use consistent intent strings. No enum/validation layer exists.

6. **Attribute Replication:** Character attributes `Intent` and `IntentTick` replicate to clients automatically. Client animation controllers read `Intent` to sync swing/feint/blink animations.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server.lua|Skills_Manger.server.lua]]