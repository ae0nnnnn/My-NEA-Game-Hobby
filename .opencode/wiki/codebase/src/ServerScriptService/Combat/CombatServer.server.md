---
title: CombatServer.server
tags: [combat, server, script, input, swing, feint, blink]
sourceRefs: [src/ServerScriptService/Combat/CombatServer.server.lua]
lastReviewed: 2026-11-23
---

# CombatServer.server

**Path:** `src/ServerScriptService/Combat/CombatServer.server.lua`

## Overview

CombatServer.server is the **server entry point for basic combat inputs** (Swing, Feint, Blink). It receives `CombatEvent` RemoteEvent calls from clients, validates tool/state gates, and delegates to `CombatHelper`.

**Role:** Basic combat input router. Separate from `Skills_Manger.server` (which handles Z/X/C/R/V skills).

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — Attack, CancelAttack, Blink
- `Events.Combat` — RemoteEvent from client (Swing, Feint, Blink)

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Events |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Modules |
| `Events.Combat` | RemoteEvent | `RS.Events.Combat` | Client → Server combat input |
| `CombatHelperModule` | Module | `SSModules.Combat.CombatHelper` | Combat actions |

---

## Functions

### ToolEquipped(char) → boolean (Local)

**Purpose:** Check if character is holding a Tool (disables combat actions).

**Parameters:** `char` (Model)

**Execution Flow:**
1. Iterates `char:GetChildren()`.
2. If any `IsA("Tool")` → returns `true` (blocked).
3. Else returns `false`.

**Returns:** `boolean` — true = has tool equipped.

---

### ServerEnemyCheck(char) → boolean (Local)

**Purpose:** Validate Blink target — must be an "enemy" state (wall running, climbing, or air dodging).

**Parameters:** `char` (Model) — Target character.

**Execution Flow:**
1. Returns `true` if target has:
   - `IswallRunning` attribute
   - `IsClimbing` attribute
   - `Dodging` attribute AND `DodgeType == "Airdodge"`
2. Else returns `false`.

**Returns:** `boolean` — true = valid Blink target.

---

### CombatEvent.OnServerEvent Handler

**Connected to:** `Events.Combat.OnServerEvent`

**Parameters (from RemoteEvent):**
- `plr` (Player) — Firing player.
- `action` (string) — `"Swing"`, `"Feint"`, or `"Blink"`.
- `target` (Model?) — Target for Blink.

**Execution Flow:**

#### Action: "Swing"
1. `ToolEquipped(plr.Character)` → return if true.
2. `CombatHelperModule.Attack(plr.Character)` (npc = nil for players).

#### Action: "Feint"
1. `CombatHelperModule.CancelAttack(plr.Character)` (no tool check — feint always allowed).

#### Action: "Blink"
1. `ToolEquipped(plr.Character)` → return if true.
2. Validates `target` exists AND `ServerEnemyCheck(target)` → return if false.
3. `CombatHelperModule.Blink(plr.Character, nil, target)`.

**Returns:** `nil` (side-effects only).

---

## Events & Lifecycle

- **CombatEvent (RemoteEvent):** Client fires `"Swing"`/`"Feint"`/`"Blink"`. Server validates, delegates.

---

## Important Behaviour & Maintenance Notes

1. **Tool Gate:** Swing and Blink blocked if holding Tool. Feint NOT blocked (allows feint while tool equipped?).

2. **Blink Target Validation:** Only works on targets in specific movement states (wall run, climb, air dodge). Prevents Blink abuse on grounded players.

3. **NPC Parameter:** `CombatHelper.Attack/Blink` called with `nil` for npc (players). NPCs use different code paths.

4. **Separation from Skills_Manger:** Basic combat (M1, Feint, Blink) here. Element skills (Z/X/C/R/V) in `Skills_Manger.server`.

5. **No Cooldown Check Here:** Blink cooldown handled inside `CombatHelper.Blink` via `CooldownManager`.

6. **Legacy Remote:** Uses `Events.Combat` (being migrated to ByteNet VFX).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ReplicatedStorage/Events/CombatEvent|CombatEvent]]