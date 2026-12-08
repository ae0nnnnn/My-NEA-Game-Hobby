---
title: CombatTagService
tags: [combat, server, module, tags, pvp, pve, combat-timer, party]
sourceRefs: [src/ServerStorage/Modules/Combat/CombatTagService.lua]
lastReviewed: 2026-11-23
---

# CombatTagService

**Path:** `src/ServerStorage/Modules/Combat/CombatTagService.lua`

## Overview

CombatTagService is the **single global choke point for combat tags (players only)**. It implements a **single-timer takeover model** with three combat types: Basic NPC (PVE, 45s), Player (PVP, 55s), Boss/MiniBoss (PVE, 600s/10min). Once in Player combat, NPC hits only refresh the Player timer — they never flip back to PVE nor extend to 600s. PVE vs PVE is upgrade-only (bigger timeout replaces smaller remaining, never shortens). NPC victims are never tagged. `FightingMomentum` follows `InCombat` so Flow/Speed systems need no changes.

**Role:** Combat state authority for leaving/healthpack logic, momentum, and PVP/PVE distinction.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — lazy `GetNPCDifficulty` (cycle-safe).
- [[codebase/src/ServerStorage/Modules/Party/PartyService|PartyService]] — lazy `AreAllied` (party members don't tag each other).
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] — calls `TagCombat` on every hit (dual mint: victim tags attacker + attacker tags victim).
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — calls `TagCombat` on parry/dodge/block.
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — (indirect) momentum affects flow.
- Leaving/healthpack systems — query `GetCombatType`, `IsInPlayerCombat`, `GetRemaining`, `GetTagOwners`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Players` | Service | `game:GetService("Players")` | Player lookup, UserId, PlayerRemoving |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Lazy module access |
| `NPC Object` | Module | `SS.Modules.Objects.npc` | Lazy `GetNPCDifficulty` (cycle breaker) |
| `PartyService` | Module | `SS.Modules.Party.PartyService` | Lazy `AreAllied` (cycle breaker) |

---

## Configuration

```lua
Config = {
    BasicNPCTimeout = 45,      -- seconds
    PlayerTimeout = 55,        -- seconds
    BossTimeout = 600,         -- seconds (10 mins)
}
BOSS_DIFFICULTIES = { Boss = true, MiniBoss = true }
```

---

## Internal State

| Name | Type | Description |
|------|------|-------------|
| `ActiveLoops` | `table<Model, boolean>` | Characters with live expiry loop (avoids duplicate loops per re-tag). |
| `TagOwners` | `table<number, table<number, boolean>>` | `victimUserId -> set of attackerUserIds` with live claim. **Module-side table (not attribute)** — attributes can't hold tables. Keyed by UserId (not char) so respawns don't leak entries. |
| `Config` | `table` | Timeouts as above. |

---

## Helper Functions (Local)

### IsPlayerChar(char)
Returns `Players:GetPlayerFromCharacter(char) ~= nil`.

### GetNPCDifficulty(attackerChar) — Lazy
`pcall(require, SS.Modules.Objects.npc)` → `GetNpcFromCharacter` → returns `npcObj.Difficulty` or `nil`. Cycle-safe: `npc` → `Helpful` → `BlockModule` would cycle back through callers.

### AreAllied(victimChar, attackerChar) — Lazy
`pcall(require, SS.Modules.Party.PartyService)` → `AreAllied(attackerChar, victimChar)`. Cycle-safe.

### GetPlayerUserId(char)
Returns `player.UserId` or `nil`.

### AddOwner(victimId, attackerId)
Adds `attackerId` to `TagOwners[victimId]` set.

### ClearOwners(victimId)
`TagOwners[victimId] = nil`.

### IsSetEmpty(victimId)
`next(TagOwners[victimId] or {}) == nil`.

### ResolveAttacker(attackerChar) → (type?, timeout)
| Attacker | Returns |
|----------|---------|
| `nil`/no parent | `nil, 0` (environmental damage not tagged) |
| Player | `"Player", 55` |
| NPC (Boss/MiniBoss) | `"PVE", 600` |
| NPC (other/unknown) | `"PVE", 45` |

### EnsureDefaults(char)
Initializes attributes if nil: `InCombat=false`, `LastCombatTime=0`, `CombatExpire=0`, `FightingMomentum=false`.

### ClearCombat(char)
Clears victim's `TagOwners` entry, sets `InCombat=false`, `CombatType=nil`, `FightingMomentum=false`.

---

## Functions

### Track(char)

**Purpose:** Start (or reuse) 1-second expiry loop for a player character. NPCs return immediately.

**Parameters:** `char` (Model)

**Execution Flow:**
1. Return if not player char.
2. `EnsureDefaults(char)`.
3. If `ActiveLoops[char]` exists → return (already tracking).
4. `ActiveLoops[char] = true`.
5. `task.spawn` loop:
   - `task.wait(1)`.
   - Break if `not char.Parent`.
   - If `InCombat == true` and `tick() >= CombatExpire` → `ClearCombat(char)`.
   - Loop ends → `ActiveLoops[char] = nil`.

**Returns:** `nil`.

**Note:** Uses `tick()` (wall-clock) for expiry stamps (replicates to clients). `os.clock()` is per-machine CPU time.

---

### TagCombat(victimChar, attackerChar?)

**Purpose:** **The ONLY writer of combat tags.** Called on every hit/parry/block/dodge.

**Parameters:**
- `victimChar` (Model) — Must be player char (NPCs never tagged).
- `attackerChar` (Model?) — Determines type + timeout via `ResolveAttacker`.

**Execution Flow:**

1. **Players-Only Gate:** Return if `victimChar` not player.
2. **Party Ally Gate:** If attacker is player and `AreAllied(victim, attacker)` → return (damage still flows, no tag).
3. `atkType, timeout = ResolveAttacker(attackerChar)` → return if `nil`.
4. `EnsureDefaults(victimChar)`.
5. `now = tick()`.
6. **State Machine:**

   **Case A: Not InCombat OR curType == nil (Fresh Tag)**
   - `ClearOwners(victimId)`
   - `AddOwner(victimId, attackerId)` (nil for NPC)
   - Set: `InCombat=true`, `CombatType=atkType`, `LastCombatTime=now`, `CombatExpire=now+timeout`, `FightingMomentum=true`.

   **Case B: curType == "Player" (Already in Player Combat)**
   - **Player combat owns the timer.** Any hit (player or NPC) refreshes Player window (55s).
   - `AddOwner(victimId, attackerId)` (player claims add to set; NPC adds nothing).
   - Update: `LastCombatTime=now`, `CombatExpire=now+55`, `FightingMomentum=true`.

   **Case C: atkType == "Player" AND curType == "PVE" (Takeover: PVE → Player)**
   - **Takeover:** Player window applies. New attacker joins claim set (old PVE had no owners).
   - `ClearOwners(victimId)`, `AddOwner(victimId, attackerId)`.
   - Set: `CombatType="Player"`, `LastCombatTime=now`, `CombatExpire=now+55`, `FightingMomentum=true`.

   **Case D: PVE vs PVE (curType == "PVE", atkType == "PVE")**
   - **Upgrade-Only:** Bigger timeout replaces smaller remaining. Never shortens.
   - `expire = CombatExpire`. If `timeout > (expire - now)` → update `LastCombatTime`, `CombatExpire=now+timeout`, `FightingMomentum=true`.

7. `Track(victimChar)` (starts loop if not already).

**Returns:** `nil`.

**Side Effects:**
- Updates attributes: `InCombat`, `CombatType`, `LastCombatTime`, `CombatExpire`, `FightingMomentum`.
- Modifies `TagOwners` (claim sets).
- Starts/continues expiry loop.

---

### GetCombatType(char)

**Purpose:** Query current combat type.

**Parameters:** `char` (Model)

**Returns:** `"Player" | "PVE" | nil` (nil if not in combat).

---

### IsInPlayerCombat(char)

**Returns:** `boolean` — true if `CombatType == "Player"`.

---

### IsInCombat(char)

**Returns:** `boolean` — true if `InCombat == true`.

---

### GetRemaining(char)

**Returns:** `number` — `max(0, CombatExpire - tick())`. 0 if not in combat.

---

### GetTagOwners(char)

**Purpose:** Get UserIds of player attackers with live claim on victim's window.

**Parameters:** `char` (Model)

**Returns:** `table<number>` — empty for PVE tag or not in combat. NPC hits never hold claims.

---

### ForgiveAll(forgiver)

**Purpose:** "Sorry-all" — releases ONLY the forgiver's claim on every victim. Victim walks only when **nobody else** still claims them. Cooperating players can no longer wipe each other's windows to dodge timer. PVE tags hold no claims, never touched.

**Parameters:** `forgiver` (Player)

**Execution Flow:**
1. `id = forgiver.UserId`.
2. For each player:
   - If `TagOwners[victimId][id]` exists:
     - `set[id] = nil`.
     - If victim char exists, in combat, `CombatType == "Player"`, and `IsSetEmpty(victimId)` → `ClearCombat(char)`, `released++`.
     - If `IsSetEmpty(victimId)` → `TagOwners[victimId] = nil`.
3. Returns `released` (count of victims who walked).

**Returns:** `number` — victims who walked.

---

### PlayerRemoving Cleanup

**Auto-connected:** `Players.PlayerRemoving:Connect(function(player))`

**Execution Flow:**
1. `TagOwners[id] = nil` (departed victim's entry dies with them — respawns re-tag fresh).
2. For each `victimId, set` in `TagOwners`:
   - If `set[id]` (departed attacker had claim):
     - `set[id] = nil`.
     - If `IsSetEmpty(victimId)`:
       - `TagOwners[victimId] = nil`.
       - If victim in combat, Player type → `ClearCombat(char)` (victim walks immediately).

**Returns:** `nil`.

---

## Attributes (Replicated to Clients)

| Attribute | Type | Description |
|-----------|------|-------------|
| `InCombat` | boolean | Currently in combat. |
| `CombatType` | string? | `"Player"` or `"PVE"` or `nil`. |
| `LastCombatTime` | number | `tick()` of last tag refresh. |
| `CombatExpire` | number | `tick()` when combat ends (if no refresh). |
| `FightingMomentum` | boolean | Mirrors `InCombat` — Flow/Speed systems read this. |

---

## Important Behaviour & Maintenance Notes

1. **Players-Only:** NPCs never enter combat (`IsPlayerChar` gate in `TagCombat` and `Track`). NPC victims take damage but get no tags/timers.

2. **Single-Timer Takeover Model:**
   - Fresh → sets type+timeout.
   - Player combat **owns** the timer: NPC hits refresh 55s, never flip to PVE/600s.
   - PVE → Player takeover: clears owners, new attacker claims, 55s window.
   - PVE vs PVE: upgrade-only (boss 600s overrides base 45s if remaining < 600s).

3. **Claim Sets (TagOwners):** Multi-attacker support. Player hits add to set. `ForgiveAll` removes one claim. Victim walks only when set empty. NPC hits add no claims.

4. **Party Immunity:** `AreAllied` check before tag. Allied players damage each other but don't tag (no combat timer, no momentum).

5. **tick() vs os.clock():** Uses `tick()` (wall-clock) for `CombatExpire`/`LastCombatTime` — replicates to clients for UI. `os.clock()` used elsewhere for high-res timing.

6. **Lazy Requires:** `GetNPCDifficulty` and `AreAllied` use `pcall(require)` to avoid cycles (`npc` → `Helpful` → `BlockModule` → `CombatTagService`; `PartyService` → ...).

7. **ForgiveAll Chat Integration:** Returns `released` count for chat message ("You forgave X players").

8. **Respawn Safety:** `TagOwners` keyed by UserId, not character. `PlayerRemoving` clears victim entry. New character on respawn starts fresh.

9. **Leaving/Healthpack Logic:** Should query `GetCombatType` / `IsInPlayerCombat` / `GetRemaining` / `GetTagOwners` — these are the only readers of `CombatType`.

10. **FightingMomentum:** Simply `InCombat` mirror. Flow/Speed systems read `FightingMomentum` attribute — no separate logic needed.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ServerStorage/Modules/Party/PartyService|PartyService]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|Speed]]