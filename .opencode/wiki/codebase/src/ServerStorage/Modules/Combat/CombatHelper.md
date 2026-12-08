---
title: CombatHelper
tags: [combat, server, module, swing, blink, revenge, feint]
sourceRefs: [src/ServerStorage/Modules/Combat/CombatHelper.lua]
lastReviewed: 2026-11-23
---

# CombatHelper

**Path:** `src/ServerStorage/Modules/Combat/CombatHelper.lua`

## Overview

CombatHelper is the central server-side module for handling all primary combat actions: M1 swings, feints, Blink teleports, Revenge Counters, and UpperCuts. It orchestrates hitbox creation, animation playback, stamina management, intent tracking, and the input-buffering logic that chains consecutive swings. It bridges the authoritative server state with client-facing VFX/audio via the `Net/VFX` ByteNet layer.

**Role:** Authoritative combat action resolver. Called by `CombatServer.server.lua` and `Skills_Manger.server.lua` when players or NPCs initiate attacks.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]] — intent state machine (Swing/Feint/Blink/RevengeCounter/None)
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]] — per-identifier action cooldowns
- [[codebase/src/ServerStorage/Modules/Combat/HitService|HitService]] — hit resolution (damage, knockback, effects)
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — stamina, global speed multipliers, mobility, flow bonuses
- [[codebase/src/ServerStorage/Modules/Combat/Data/CombatData|CombatData]] — active NPC pack membership for friendly-fire filtering
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]] — after-images, hit VFX
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]] — swing/hit audio
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]] — ByteNet packet sender for client VFX/shake
- [[codebase/src/ServerStorage/Modules/Hitboxes/MuchachoHitbox|MuchachoHitbox]] — vendor hitbox library (touched-based)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]] — GroundBounce thresholds and debug flags
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] — landing-window detection

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Assets, animations, modules |
| `Players` | Service | `game:GetService("Players")` | Player lookup |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Server-only modules |
| `SoundService` | Service | `game:GetService("SoundService")` | Weapon SFX |
| `RunService` | Service | `game:GetService("RunService")` | Heartbeat for Revenge lerp |
| `WeaponEffects` | Instance | `RS.Effects.Weapons` | Swing/hit particle containers |
| `WeaponSounds` | Instance | `SoundService.SFX.Weapons` | Weapon audio |
| `AnimationsFolder` | Instance | `RS.Animations` | Weapon animations |
| `WeaponsAnimations` | Instance | `AnimationsFolder.Weapons` | Per-weapon animation trees |
| `SoundsModule` | Module | `RS.Modules.Combat.SoundsModule` | Audio playback helper |
| `ServerCombatModule` | Module | `SSModules.CombatModule` | Combo counter, anim stop helper |
| `HitServiceModule` | Module | `SSModules.HitService` | Hit resolution |
| `MuchachoHitbox` | Module | `SSModules.Hitboxes.MuchachoHitbox` | Hitbox vendor |
| `WeaponsStatsModule` | Module | `SSModules.Dictionaries.WeaponStats` | Per-weapon stats (hitbox size, swing reset, etc.) |
| `HelpfullModule` | Module | `SSModules.Other.Helpful` | Stamina, speed mults, flow, mobility |
| `Combat_Data` | Module | `ServerStorage.Modules.Combat.Data.CombatData` | NPC pack data for FF filter |
| `IntentService` | Module | `SSModules.Combat.IntentService` | Intent state machine |
| `CooldownManager` | Module | `SSModules.Combat.CooldownManager` | Action cooldowns |
| `Cast` | Module | `RS.Modules.Cast` | (Unused in current source — likely legacy) |
| `EffectsModule` | Module | `RS.Modules.Combat.EffectsModule` | VFX helpers |
| `MovementData` | Module | `RS.Modules.Movement.Data` | GroundBounce constants |
| `MovementValidator` | Module | `SSModules.Movement.MovementValidator` | Landing detection |
| `VFX` | Module | `RS.Modules.Net.VFX` | ByteNet VFX packets |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `AIRBORNE_STATES` | `table` | HumanoidStateTypes that count as airborne (Jumping, Freefall, FallingDown). Used to drop airborne M1s for players. |
| `MaxCombo` | `number` | Maximum M1 combo count (4). |
| `FeintFlags` | `table<Identifier, boolean>` | Tracks whether a swing has passed its HitStart marker (feintable window). |
| `HitBoxes` | `table<Identifier, Hitbox>` | Active hitbox per fighter. |
| `SwingHitLog` | `table<Identifier, table<Humanoid, true>>` | Per-swing dedupe set — works around MuchachoHitbox multi-part same-frame bug. |
| `SwingQueue` | `table<Identifier, number>` | M1 input buffer: single slot per fighter storing `tick()` stamp. 0.2s window (`SWING_BUFFER_WINDOW`). |
| `SWING_BUFFER_WINDOW` | `number` | 0.2s — how long a buffered swing stays valid after the swing ends. |
| `Connections` | `table<Identifier, table<string, RBXScriptConnection>>` | Active animation marker connections per fighter (HitStart, HitEnd, Windup). |

---

## Functions

### Attack(char, npc)

**Purpose:** Execute an M1 swing for a player or NPC. Handles gating, stamina, animation, hitbox, VFX, and buffer chaining.

**Parameters:**
- `char` (Model) — Attacker's character model.
- `npc` (any) — NPC identifier (table/object) or `nil` for players. Used as `Identifier` key.

**Execution Flow:**
1. **Validation** — Returns early if no Humanoid, HRP, or Torso.
2. **Revenge Check** — If `CanRevenge` attribute set, delegates to `RevengeCounter` and returns.
3. **Airborne Gate (Players only)** — Drops swing if humanoid state ∈ `AIRBORNE_STATES` OR `FloorMaterial == Air`. This closes the ledge-frame race where state still reads Landed for one frame after feet leave ground. Logs debug if `GroundBounceDebug` enabled.
4. **Attribute Gates** — Calls `HelpfullModule.CheckForAttributes` with 11 boolean flags (stun, ragdoll, blocking, dodging, etc.). If any hard gate passes, returns.
5. **Stamina (NPCs)** — Calls `HelpfullModule.ManageStamina(char, "Swing")` for NPCs; returns on failure.
6. **Punish-Cancel Parry Clear** — If `Parrying.ClearParryState` exists, calls it to consume any active parry window (guards ran first so refused swing doesn't eat its own window).
7. **Post-Dodge Mark Consume** — Reads `PostDodgeMark` ("Spot" or "Manual"), copies to `PostDodgeSwing` for talent procs, clears mark, bumps `PostDodgeVer` (version) so stale 1.0s timeouts can't clear a newer window.
8. **Intent** — `IntentService.SetIntent(char, npc, "Swing")`.
9. **Weapon Resolution** — Reads `CurrentWeapon` attribute.
10. **Swing Start** — Sets `Attacking=true`, `Swing=true`. Calls `ServerCombatModule.ChangeCombo`, `ServerCombatModule.stopAnims`.
11. **Speed Mods** — Applies global swing slow: `HelpfullModule.ApplyGlobalMult(char, "swing", 0.45)`. Sets `JumpHeight=0`.
12. **Attack Speed Calc** — Gets `WeaponStats`, `HitAnim`, `SwingEffect`, `SwingAnim`. Computes `attackSpeed = SpeedMods.GetAttackSpeed(char) * HelpfullModule.GetCharFlowBonus(char)` (FLOW CHAIN step 4: swing snapshots flow's chain bonus at windup). Clamps minimum 0.08. Warns if `swingReset / attackSpeed < 0.08`.
13. **StatesViewer Stamps** — Extracts `HitEnd` marker time from animation track (falls back to track Length). Sets `SwingExpire = tick() + swingDur`, `AttackExpire = tick() + swingDur + recovery` (extra 0.7s on max combo). Warns if no marker/length.
14. **Connection Cleanup** — Disconnects any lingering `Connections[Identifier]`.
15. **HitStart Connection** — On `HitStart` marker:
    - Creates `MuchachoHitbox` with weapon `HitboxSize`, `HitboxOffset`, `VelocityPrediction`, `Visualizer`.
    - Builds `OverlapParams` excluding attacker + same NPC pack members (friendly fire filter via `Combat_Data.ActiveGroups`).
    - Starts hitbox. On `Touched`: dedupes via `SwingHitLog[Identifier][humanoid]`, calls `HitServiceModule.Normal_Hitbox`.
    - Sends `VFX.SwingEffect` packet to all clients.
    - Disconnects itself, sets `FeintFlags[Identifier]=true`.
16. **Windup Connection** — On `Windup` marker (optional `weaponTarget` param): sends `VFX.Windup` packet.
17. **HitEnd Connection** — On `HitEnd` marker:
    - Stops/clears hitbox, clears `SwingHitLog`.
    - Removes swing global mult, sets `Swing=false`.
    - Waits `swingReset / attackSpeed` (+0.7 on max combo).
    - Sets `Attacking=false`, disconnects self, `FeintFlags[Identifier]=false`.
18. **Stopped Fallback** — `playSwingAnimation.Stopped:Connect(cleanupSwing)` ensures cleanup if animation ends early.
19. **Playback** — Adjusts speed, plays with `swingFade`. Plays swing sound. Sends custom camera shake to player.

**Buffer Logic (cleanupSwing):**
- Clears connections, hitbox, hitlog, global mult, mobility, attributes, feint flag, intent.
- **M1 Buffer Drain:** Reads `SwingQueue[Identifier]` stamp. If fresh (< `SWING_BUFFER_WINDOW`) AND alive AND NOT `GroundBouncing` AND NOT `LandingWindowLocksQueue(plr)`, recursively calls `Attack` to chain. Landing-window lock drops the queued swing (bounce owns the rig).

**Returns:** `nil` (side-effect only).

**Side Effects:**
- Sets/clears attributes: `Attacking`, `Swing`, `PostDodgeSwing`, `PostDodgeMark`, `PostDodgeVer`, `Combo`, `SwingExpire`, `AttackExpire`.
- Creates/destroys hitbox, animation tracks, connections.
- Fires VFX packets (SwingEffect, Windup, CustomShake).
- Plays sound.
- Modifies global speed mult stack (swing 0.45).
- May recursively chain another swing via buffer drain.

**Edge Cases:**
- Airborne players: swing dropped, not buffered.
- Hard attribute gates (stun/ragdoll/death): swing dropped, not buffered.
- Busy but not hard-gated (mid-swing): swing buffered for drain.
- GroundBouncing or landing-window: buffer refused/dropped.
- `HitEnd` marker missing: warns, falls back to track Length, skips StatesViewer stamps.
- `swingReset / attackSpeed < 0.08`: warns but continues.
- NPC pack friendly-fire exclusion only applies when `npc` truthy and has `GetGroupName()`.

**Interactions:**
- Called by: `CombatServer.server.lua`, `Skills_Manger.server.lua`.
- Calls: `HelpfullModule.CheckForAttributes`, `HelpfullModule.ManageStamina`, `HelpfullModule.ApplyGlobalMult`, `HelpfullModule.RemoveGlobalMult`, `HelpfullModule.ResetMobility`, `HelpfullModule.GetCharFlowBonus`, `HelpfullModule.RefundStamina`, `ServerCombatModule.ChangeCombo`, `ServerCombatModule.stopAnims`, `ServerCombatModule.getSwingAnims`, `HitServiceModule.Normal_Hitbox`, `HitServiceModule.Revenge_Hitbox`, `HitServiceModule.Blink_Hitbox`, `IntentService.SetIntent`, `IntentService.GetIntent`, `CooldownManager.CanUse`, `CooldownManager.Set`, `VFX.SwingEffect.sendToAll`, `VFX.Windup.sendToAll`, `VFX.CustomShake.sendTo`, `VFX.DestroyVFX.sendToAll`, `VFX.Highlight.sendToAll`, `EffectsModule.AfterImage`, `SoundsModule.PlaySound`, `MovementValidator.WasRecentlyLanded`.

---

### ClearSwingQueue(identifier)

**Purpose:** Drop a buffered M1 (used by interrupts like transforms/movement actions taking character over).

**Parameters:**
- `identifier` (any) — Player or NPC identifier key.

**Execution Flow:** Sets `SwingQueue[identifier] = nil`.

**Returns:** `nil`.

**Side Effects:** Clears buffered swing stamp.

---

### CancelAttack(char, npc)

**Purpose:** Feint — cancel an in-progress swing before HitEnd. Eats the buffered M1 so feinting doesn't immediately chain into another swing.

**Parameters:**
- `char` (Model) — Attacker's character.
- `npc` (any) — NPC identifier or `nil`.

**Execution Flow:**
1. Returns early if `FeintFlags[Identifier]` false OR `Swing` attribute false (not in feintable window).
2. Clears `Attacking`, `Swing` attributes.
3. `ClearSwingQueue(Identifier)` — consumes buffered M1.
4. `ServerCombatModule.stopAnims`.
5. Kills pending marker connections (Windup, HitStart, HitEnd) immediately — prevents phantom VFX between `stopAnims` and `Stopped` event.
6. Stops/clears hitbox, clears hitlog.
7. Removes swing global mult, resets mobility, refunds stamina (`HelpfullModule.RefundStamina`).
8. Sends `VFX.DestroyVFX` (removes swing effect) and `VFX.Highlight` (feint flash).
9. `IntentService.SetIntent(char, npc, "Feint")`.
10. Delayed 0.35s: if intent still "Feint", sets to "None".
11. Destroys any "Swing" sound descendant.

**Returns:** `nil`.

**Side Effects:**
- Clears attributes, connections, hitbox, global mult.
- Refunds stamina.
- Sends VFX packets.
- Sets intent to "Feint" briefly.

**Edge Cases:**
- Only works during feintable window (after HitStart, before HitEnd).
- If called outside window, no-op.

---

### RevengeCounter(char, npc)

**Purpose:** Execute a Revenge Counter — a targeted dash-to-enemy + hitbox triggered by `CanRevenge` attribute (set when player is hit during specific windows).

**Parameters:**
- `char` (Model) — Revenger's character.
- `npc` (any) — NPC identifier or `nil`.

**Execution Flow:**
1. Reads `RevengeTarget` ObjectValue on character (set externally when revenge condition met).
2. Clears `CanRevenge`, sets `Iframes=true`, `Attacking=true`. Sets intent to "RevengeCounter".
3. Stops any active recovery track from `Combat_Data.ActiveRecoveryTracks`.
4. Disables collision on all BaseParts except HRP. Zeroes HRP velocity. Removes existing LinearVelocity/VectorForce.
5. Loads/plays `RevengeCounter` animation.
6. Sends `VFX.HyprIndicator` packet.
7. **Distance Check:** If initial distance > 36 studs, aborts (restores collision, mobility, attributes).
8. **Network Ownership:** Sets HRP network owner to `nil` (server) for dash duration, restores to player after 0.35s.
9. **Lerp Dash:** Computes target position behind enemy (3.5 studs back, wall-clamped). Lerps HRP CFrame over `REVENGE_DUR = clamp(dist/30, 0.08, 0.25)` with ease-out quadratic. On completion:
    - Snaps to target CF.
    - If distance > 40 (desync), aborts.
    - Triggers hitbox via animation marker "CastHitBox" (with 0.12s timeout fallback and Stopped fallback).
10. **Hitbox Creation (`createRevengeHitboxAtMarker`):**
    - Creates `MuchachoHitbox` with weapon stats size/offset, `DetectionMode="HitOnce"`.
    - Same pack friendly-fire filter as swings.
    - On `Touched`: calls `HitServiceModule.Revenge_Hitbox`.
    - Stops after 0.35s, clears `Attacking`, `Iframes`, restores mobility/collision, destroys `RevengeTarget` tag.

**Returns:** `RevengeHitbox`, `HitAnim` (from inner function).

**Side Effects:**
- Modifies collision, network ownership, HRP CFrame (lerp).
- Sets/clears `Iframes`, `Attacking`, `CanRevenge`.
- Plays animation, sends VFX.
- Creates hitbox on marker.

**Edge Cases:**
- Target > 36 studs away: instant abort.
- Desync > 40 studs on arrival: abort without hitbox.
- Marker "CastHitBox" missing: 0.12s timeout + Stopped fallback ensure hitbox still fires.
- Revenger stays iframed through dash + hitbox (0.35s total) so third-party can't steal trade.
- Victim stays hittable for hypr-parry (parry state cleared at swing start).

---

### Blink(char, npc, target)

**Purpose:** Teleport behind a target with a hitbox on arrival (combat blink).

**Parameters:**
- `char` (Model) — Blinker's character.
- `npc` (any) — NPC identifier or `nil`.
- `target` (Model) — Target character to blink behind.

**Execution Flow:**
1. Cooldown check: `CooldownManager.CanUse(Identifier, "Blink")` (0.5s CD). Sets cooldown.
2. Sets intent to "Blink".
3. Zeroes HRP velocity (fix: previously preserved momentum causing fling).
4. Computes landing position: 3 studs behind target's look vector, rotated 35° off-center, level Y.
5. Creates after-images along path (`EffectsModule.AfterImage`, count = `clamp(floor(dist/4), 1, 6)`).
6. Snaps HRP CFrame to landing position facing target.
7. Creates `MuchachoHitbox` at HRP with weapon `HitboxSize`/`HitboxOffset`, `DetectionMode="HitOnce"`.
8. On `Touched`: calls `HitServiceModule.Blink_Hitbox`.
9. Stops hitbox after 0.5s (TODO: replace with anim event when added).

**Returns:** `nil`.

**Side Effects:**
- Sets cooldown, intent.
- Zeroes velocity, teleports HRP.
- Creates after-images, hitbox.
- Sends no VFX packets currently (blink sound commented out).

**Edge Cases:**
- No target HRP: returns early.
- Travel distance < 0.1: falls back to above-target position.
- Hitbox uses M1 size/offset — lands behind facing in, so frontal M1 box covers target.

---

### UpperCut(char, npc)

**Purpose:** Placeholder for uppercut skill — currently only gates and sets intent.

**Parameters:**
- `char` (Model)
- `npc` (any)

**Execution Flow:**
1. Gates via `HelpfullModule.CheckForAttributes` (same 11 flags as Attack).
2. `IntentService.SetIntent(char, npc, "UpperCut")`.

**Returns:** `nil`.

**Note:** Incomplete — no animation, hitbox, or damage logic yet.

---

### CleanupForPlayer(identifier)

**Purpose:** Full cleanup for a fighter (called on death, reset, or character removal).

**Parameters:**
- `identifier` (any) — Player or NPC key.

**Execution Flow:**
- Disconnects all `Connections[identifier]`.
- Stops/clears `HitBoxes[identifier]`.
- Clears `FeintFlags`, `SwingHitLog`, `SwingQueue` for identifier.

**Returns:** `nil`.

**Side Effects:** Clears all per-fighter combat state.

---

## Events & Lifecycle

- **Swing Lifecycle:** `Attack` → `HitStart` (hitbox start, VFX) → `Windup` (VFX) → `HitEnd` (hitbox stop, cooldown wait) → `cleanupSwing` (buffer drain) → possible recursive `Attack`.
- **Feint Interrupt:** `CancelAttack` kills connections/hitbox immediately, refunds stamina, sets intent "Feint" → "None".
- **Revenge Counter:** Triggered by external `CanRevenge` + `RevengeTarget` → dash lerp → marker "CastHitBox" → hitbox → cleanup.
- **Blink:** Cooldown-gated → teleport → hitbox → 0.5s auto-stop.
- **Cleanup:** `CleanupForPlayer` called externally on character removal.

---

## Important Behaviour & Maintenance Notes

1. **Airborne M1 Gate:** Players cannot M1 while airborne (state OR FloorMaterial==Air). NPCs unaffected. This is authoritative — client also stops sending Swing airborne, but server gate catches races/stale clients.

2. **Landing-Window Buffer Lock (`LandingWindowLocksQueue`):** A player who just landed from a qualifying fall (inside `GroundBounceLandingWindow` with `LastFallSpeed >= GroundBounceFallThreshold`) must not buffer or drain M1s. The bounce owns that window. Implemented in both the refill gate (busy check) and the drain gate (`cleanupSwing`). Debug logs when `GroundBounceDebug` true.

3. **M1 Input Buffer (`SwingQueue`):** Single-slot, 0.2s window. Busy refusals (mid-swing) queue; hard gates (stun/ragdoll/death) drop; feints keep queue (cancel pressure). GroundBouncing clears queue on start (MovementServer branch). Landing-window lock drops queue on qualifying landing.

4. **Feint Flags:** `FeintFlags[Identifier]` set true at `HitStart`, false at `HitEnd`/cleanup. `CancelAttack` only works in this window. Prevents feinting after hitbox already ended.

5. **Per-Swing Dedupe (`SwingHitLog`):** Works around MuchachoHitbox multi-part same-frame bug without touching vendored code. Keyed by Humanoid.

6. **FLOW CHAIN (Step 4):** Swing snapshots `GetCharFlowBonus` at windup — chained movement pays into offense. Players read client-synced bonus, NPCs read server Flow via Helpful's char resolver.

7. **StatesViewer Stamps:** `SwingExpire` and `AttackExpire` attributes use `tick()` base for client UI. Extracted from `HitEnd` marker (per-weapon, ÷ live attackSpeed), falls back to track Length.

8. **Revenge Network Ownership:** HRP set to server (`nil`) during dash, restored to player after 0.35s. Prevents client-server desync on fast lerp.

9. **Blink Velocity Zeroing:** Critical fix — previously preserved AssemblyLinearVelocity causing fling off target HRP. Revenge already did this; Blink now does too.

10. **Pack Friendly-Fire Filter:** Only applied when `npc` truthy and has `GetGroupName()`. Uses `Combat_Data.ActiveGroups[groupName].Members`.

11. **Stamina Refund on Feint:** `HelpfullModule.RefundStamina(char, "Swing")` called in `CancelAttack`.

12. **TODO in Blink:** Hitbox duration hardcoded 0.5s — should use animation event when added.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ServerStorage/Modules/Combat/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/Data/CombatData|CombatData]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]]
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]]
- [[codebase/src/ServerStorage/Modules/Hitboxes/MuchachoHitbox|MuchachoHitbox]]