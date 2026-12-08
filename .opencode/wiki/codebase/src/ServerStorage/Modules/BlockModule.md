---
title: BlockModule
tags: [combat, server, module, defense, parry, block, dodge, guardbreak]
sourceRefs: [src/ServerStorage/Modules/BlockModule.lua]
lastReviewed: 2026-11-23
---

# BlockModule

**Path:** `src/ServerStorage/Modules/BlockModule.lua`

## Overview

BlockModule is the central server-side defensive resolution module. It handles all defensive interactions: **HyprParry** (heavy skill parry with hitstop/knockback), **Parry** (standard parry with posture damage), **AP Parry** (auto-parry chain window), **Guard Break** (block meter overflow), **Blocking** (held block with chip damage), and **Dodging** (Spot/directional evade with punish windows). It manages posture/blocking meter, animates defenses, applies stuns, fires VFX/audio, and coordinates with `PassiveManger` for elemental dodge effects.

**Role:** Authoritative defense resolver. Called by `HelpfulModule.CheckForStatus` (which is called by `HitService` and `Parrying` module) and `CombatHelper`/`Skills_Manger`.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]] — animation tables (`BlockingAnims`, `ParryAnims`, `SuccessfulParry`, `SuccessfulHyprParry`), AP frames
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]] — attacker intent for interrupt checks
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — `DodgeLanded` elemental effects
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]] — BlockDmg, ChipDamage, BlockingWalkSpeed
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]] — `ParryInterupt` flag for uninterruptible skills
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]] — combat tagging (momentum)
- [[codebase/src/ServerStorage/Modules/Combat/CombatModule|CombatModule]] — `stopAnims`
- [[codebase/src/ServerStorage/Modules/Other/StunHandlerV2|StunHandlerV2]] — stun application
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `ResetMobility`, `ApplyGlobalMult`, `RemoveGlobalMult` (lazy-required to break cycles)
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — NPC movement/flow (lazy-required)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — `IsActing.Dodging`, `FlowManager.OnDodgeEnd`
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]] — ByteNet VFX packets
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]] — defensive audio
- `Events.Movement` — legacy remotes (ForceAction, ParryLanded, DodgeLanded, DodgeSuccessCancel, HyprParry)

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Players` | Service | `game:GetService("Players")` | Player lookup |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Assets, modules, events |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Server modules |
| `SoundService` | Service | `game:GetService("SoundService")` | Weapon SFX |
| `Debris` | Service | `game:GetService("Debris")` | Physics cleanup |
| `Events.Movement` | RemoteEvent | `RS.Events.Movement` | Legacy movement remotes |
| `VFX` | Module | `RS.Modules.Net.VFX` | ByteNet VFX |
| `SoundsModule` | Module | `RS.Modules.Combat.SoundsModule` | Audio |
| `ServerCombatModule` | Module | `SSModule.CombatModule` | `stopAnims` |
| `WeaponStatsModule` | Module | `SSModule.Dictionaries.WeaponStats` | Weapon defensive stats |
| `PassiveManger` | Module | `SSModule.Combat.PassiveManger` | Elemental dodge effects |
| `StunHandler` | Module | `SSModule.Other.StunHandlerV2` | Stuns |
| `IntentService` | Module | `SSModule.Combat.IntentService` | Attacker intent |
| `SkillInfo` | Module | `SSModule.Dictionaries.SkillInfo` | Skill interrupt data |
| `CombatTagService` | Module | `SSModule.Combat.CombatTagService` | Combat tags |
| `Combat_Data` | Module | `SSModule.Combat.Data.CombatData` | Anim tables, AP frames |
| `Helpful` | Module | `SSModule.Other.Helpful` | Lazy-required (cycle breaker) |
| `Parrying` | Module | `SSModule.Parrying` | Lazy-required `ClearParryState` (cycle breaker) |
| `Movement` | Module | `RS.Modules.Movement.Objects.Movement` | Lazy-required (cycle breaker) |
| `FlowManager` | Module | `RS.Modules.Movement.Ultils.Flow` | Lazy-required (cycle breaker) |
| `NPC Object` | Module | `SSModule.Objects.npc` | Lazy-required (cycle breaker) |

---

## Internal State & Constants

| Name | Type | Description |
|------|------|-------------|
| `BlockingAnims` | `table` | From `Combat_Data.BlockingAnims` — active block animation tracks per identifier. |
| `ParryAnims` | `table` | From `Combat_Data.ParryAnims` — active parry animation tracks per identifier. |
| `SucessfulParry` | `table` | From `Combat_Data.SuccessfulParry` — boolean flags per identifier (parry landed this window). |
| `SuccssfulHypr` | `table` | From `Combat_Data.SuccessfulHyprParry` — boolean flags per identifier (hypr parry landed). |
| `AP_WINDOW` | `number` | 0.3s — standard AP parry window duration. |
| `AP_CHAIN_WINDOW` | `number` | 0.18s — chained AP parry window (tighter). |
| `AP_Table` | `table<Identifier, boolean>` | Tracks whether current AP window is a chain (`true`) or fresh (`false`). |
| `APFrames` | `table` | In `Combat_Data.APFrames` — `tick()` expiry per identifier for StatesViewer. |

---

## Functions

### ResetMobility(char) — Local

**Purpose:** Delegate to `Helpful.ResetMobility` (lazy-required to avoid Helpful ↔ BlockModule cycle).

**Parameters:** `char` (Model)

**Returns:** `nil`.

---

### clearParryState(char, npc) — Local

**Purpose:** Lazy-require `Parrying` module and call `ClearParryState` (breaks BlockModule ↔ Parrying cycle — Parrying requires BlockModule at top).

**Parameters:** `char` (Model), `npc` (any)

**Returns:** `nil`.

---

### FreezeAnims(hum, duration) — Local

**Purpose:** Hitstop animation freeze — snapshots all playing tracks, freezes them (speed=0), catches new tracks started during hitstop, restores after duration.

**Parameters:**
- `hum` (Humanoid)
- `duration` (number) — Hitstop duration in seconds.

**Execution Flow:**
1. Gets/creates Animator.
2. **Snapshot:** For each playing track with valid AnimationId, saves `{ animationId, timePosition, speed, weight }`. Sets `anim:AdjustSpeed(0)`.
3. **Catch new tracks:** Connects `animator.AnimationPlayed` → snapshots and freezes any track started during hitstop.
4. `task.wait(duration)`.
5. Disconnects catcher.
6. **Restore:** Stops all current tracks. For each snapshot: creates new Animation instance with saved ID, loads, plays at saved `weight`, `speed`, `timePosition`.

**Returns:** `nil`.

**Note:** Used by `HyprParrying` for 0.2s hitstop. Immutable AnimationId-based restore avoids track reference issues.

---

### HyprKnockback(Char) — Local

**Purpose:** Apply heavy HyprParry knockback physics to the parried attacker (who gets knocked back, not the parrier).

**Parameters:** `Char` (Model) — Attacker character.

**Execution Flow:**
1. Validates HRP/Humanoid.
2. `hum.AutoRotate = false`.
2. Creates/uses `HyprAtt` attachment on HRP.
3. **Impulse:** `ApplyImpulse((backward * 40 + up * 25) * mass)`.
4. **LinearVelocity:** `slideSpeed = 75`, backward direction, `MaxForce = huge`, parents to HRP.
5. `Debris:AddItem(lv, 0.25)`, `Debris:AddItem(att, 0.25)`.
6. `task.delay(0.25)`: restores `hum.AutoRotate = true`.

**Returns:** `nil`.

**Note:** Called on NPC attackers. Players get `MovementEvent:FireClient("HyprParry")` instead (client-side knockback).

---

### HyprParrying(char, eChar, npc)

**Purpose:** Heavy Skill HyprParry — attack knocks **attacker** back (not parrier). 0.2s hitstop, camera shake, revenge window opens at knockback end.

**Parameters:**
- `char` (Model) — Attacker (gets parried).
- `eChar` (Model) — Defender (parrier).
- `npc` (any) — Attacker NPC object or `nil`.

**Execution Flow:**
1. Validates HRPs.
2. `EcurrentWeapon` = attacker's weapon.
3. `SuccssfulHypr[identifier] = true` (Combat_Data flag).
4. Clears `HyprParry`, `Parrying` attributes on defender.
5. `CombatTagService.TagCombat(eChar, char)` — parrier tags attacker.
6. Stops defender's `ParryAnims[identifier]`.
7. **Positioning:** Snaps attacker HRP to defender HRP * DistOffset(0,0,-3.5) * rotation(180°) — attacker behind defender, facing them.
8. **VFX/Audio:** `VFX.HyprParry`, dual CustomShake (magnitude 6/roughness 12, fadeOut 0.45) for both players.
9. **RevengeTarget Tag:** Creates `ObjectValue` "RevengeTarget" on attacker pointing to defender (enables RevengeCounter).
10. **Hitstop:** Loads defender's `HyprParryLanded` (1-frame anim), plays. `FreezeAnims(attackerHum, 0.2)` — freezes attacker anims. Both `AutoRotate=false`, both HRPs `Anchored=true`.
11. Sets `Iframes=true`, `Stunned=true` on both. `IntentService.SetIntent` → "None" for both.
12. `task.wait(0.2)` — hitstop duration.
13. Stops hitstop anim. **Release shake:** magnitude 4/roughness 8/fadeOut 0.6 for both.
14. Clears `Stunned`, `Iframes` on attacker. Unanchors both HRPs.
15. `clearParryState(eChar, npc)` — clears defender's parry state.
16. **BreakMeter:** If attacker has `BreakMeter`, subtracts 50. If ≤0: prints "You messed up!" (TODO: weapon break logic).
17. **Recovery:** Loads defender's `Hypr_Recover` anim, plays. Stores in `Combat_Data.ActiveRecoveryTracks[targetPlr]`.
    - NPC attacker: `HyprKnockback(eChar)` (defender gets knocked back? Wait — this is the defender... actually `HyprKnockback(eChar)` applies to defender? No, the comment says "Heavy Skill HyprParry (When the attack knocks the parrier back and not the attacker)" — but the code does `HyprKnockback(eChar)` for NPCs. Let me re-read: "Light HyprParries would knock the attacker back... Heavy... knock the parrier back". So for NPC attackers, the defender (parrier) gets knocked back via `HyprKnockback`. For players, `MovementEvent:FireClient(plr, "HyprParry", eChar)` — client handles it.
18. `SoundsModule.PlaySound(HyprSound, EHRP)`.
19. **Revenge Window:** `task.delay(0.45)` (0.2 hitstop + 0.25 slide): sets `CanRevenge=true`, `RevengeExpire = tick() + 1.2`. `task.delay(1.2)`: clears `CanRevenge`, `Iframes`, calls `ResetMobility` on both, restores `AutoRotate`, destroys `RevengeTarget` tag.
20. **Attacker Stun:** `StunHandler.Stun(char.Humanoid, 0.8, 2, 0, true, nil, "Hypr")` — 0.8s stun, 2s? (params: duration, ?, ?, pierceArmour, ?, type).

**Returns:** `"Hypr-Parried"`.

**Side Effects:**
- Position snap, HRP anchor, anim freeze.
- Dual camera shake (impact + release).
- RevengeTarget tag + 1.2s revenge window.
- BreakMeter damage.
- Defender recovery anim + ActiveRecoveryTracks.
- Attacker stun (0.8s, pierces armour).
- NPC attacker: defender gets HyprKnockback (heavy parry = parrier knocked back).

**Design Notes (from comments):**
- Heavy HyprParry = attack knocks **parrier** back (not attacker). Light would knock attacker back with followthrough.
- Multi-part skills need `isMultPart` + `MultiPartTable` — each part parriable, last always Heavy.
- Revenge opens at **knockback end** (0.45s total), not at impact.

---

### Parrying(char, eChar, hitPos, npc)

**Purpose:** Standard parry — posture damage, interrupts attacker (if interruptible), stuns attacker.

**Parameters:**
- `char` (Model) — Attacker.
- `eChar` (Model) — Defender (parrier).
- `hitPos` (CFrame) — Hit position for VFX.
- `npc` (any) — Attacker NPC object.

**Execution Flow:**
1. `identifier` = defender's player or NPC.
2. `SucessfulParry[identifier] = true`.
3. `Combat_Data.APFrames[identifier] = tick() + AP_WINDOW` (0.3s). `AP_Table[identifier] = false` (fresh window). `eChar:SetAttribute("APExpire", ...)` for StatesViewer.
4. Stops `ParryAnims[identifier]`.
5. `clearParryState(eChar, npc)` — explicit clear (TryParry stopped above).
6. **Posture Damage:** Attacker `Blocking += BlockDmg` (capped 100). Defender `Blocking -= BlockDmg` (min 0). Parry = pure defense + posture damage. GuardBreak only from block path at full meter.
7. `CombatTagService.TagCombat(eChar, char)` — parrier tags attacker.
8. Clears defender's `Parrying`, `HyprParry` attributes.
9. **VFX/Audio:** Parry effect at hitPos, parry sound on defender torso.
10. **Interrupt Check:** Gets attacker's intent via `IntentService.GetIntent`. `SkillInfo.getSkill(intent)`. `interrupt = not skillData or skillData.ParryInterupt ~= false` (default true = interruptible).
11. If interruptible:
    - `ServerCombatModule.stopAnims(attackerHum)`.
    - Attacker plays `GotParried` anim (punish pierces armour by design — earned punish).
    - `StunHandler.Stun(attackerHum, 0.35, 0, 0, true, nil, "Parried")` — 0.35s stun, pierces armour.
12. Defender plays `ParryLanded` anim.
13. Attacker player: CustomShake (mag 4, rough 8, fadeOut 1.2).
14. Defender Highlight: Yellow/gold (1s).

**Returns:** `"Parried"`.

**Side Effects:**
- Posture transfer (attacker +BlockDmg, defender -BlockDmg).
- Combat tag.
- Attacker stun + anim interrupt (if interruptible).
- Defender parry landed anim.
- VFX/audio.

**Interrupt Logic:** Uninterruptible skills (`ParryInterupt = false`) keep hitbox ticking but attacker is rooted + marked. Stun pierces armour ("earned punish" rule).

---

### APParrying(char, eChar, hitPos, npc)

**Purpose:** Auto-Parry chain — tighter window (0.18s), +5 posture to attacker, no posture damage to defender, interrupts attacker (if interruptible), shorter stun.

**Parameters:** Same as `Parrying`.

**Execution Flow:**
1. `identifier` = defender.
2. If `identifier` and `not AP_Table[identifier]` (not already chaining):
   - `Combat_Data.APFrames[identifier] = tick() + AP_CHAIN_WINDOW` (0.18s).
   - `AP_Table[identifier] = true` (now chaining).
   - `eChar:SetAttribute("APExpire", ...)` for StatesViewer.
3. Stops `ParryAnims[identifier]`.
4. `clearParryState(eChar, npc)`.
5. **Posture:** Attacker `Blocking += 5` (capped 100). Defender unchanged.
6. `CombatTagService.TagCombat(eChar, char)`.
7. Clears defender's `Parrying`, `HyprParry`.
8. **VFX/Audio:** Same parry effect + sound.
9. Defender plays `ParryLanded` anim.
10. Defender Highlight: Yellow/gold (0.2s — shorter).
11. **Interrupt Check:** Same as Parrying (attacker intent → SkillInfo → interruptible?).
12. If interruptible: `ServerCombatModule.stopAnims(attackerHum)`.
13. Attacker plays `GotParried` anim.
14. `StunHandler.Stun(attackerHum, 0.35, 0, 0, true, nil, "AP")` — 0.35s stun, pierces armour.
15. Attacker player: CustomShake (mag 2, rough 4, fadeOut 0.5 — lighter).

**Returns:** `"Parried"`.

**Differences from Parrying:**
- Window: 0.18s (vs 0.3s).
- `AP_Table` tracks chain state.
- Attacker +5 posture only (no defender posture damage).
- Shorter highlight (0.2s vs 1s).
- Lighter shake.

---

### GuardBreak(char)

**Purpose:** Block meter overflow (≥100) — full guard break punish.

**Parameters:** `char` (Model) — Victim (block broken).

**Execution Flow:**
1. VFX: GuardBreak effect at HRP, Yellow highlight (2s).
2. `ServerCombatModule.stopAnims`.
3. Plays `GuardBreak` anim.
4. GuardBreak sound.
5. `Blocking = 0`, `IsBlocking = false`, `IntentService.SetIntent(char, nil, "None")`.
6. Attacker player: CustomShake (mag 6, rough 12, fadeOut 2 — heavy).
7. **Stun:** `StunHandler.Stun(char.Humanoid, 1.35, 0, 0, true, nil, "GB")` — 1.35s stun, pierces armour (earned punish).

**Returns:** `nil`.

**Triggered by:** `Blocking` function when `Blocking >= 100` after adding BlockDmg.

---

### ActivateBlocking(char, npc)

**Purpose:** Start held block.

**Parameters:**
- `char` (Model)
- `npc` (any)

**Execution Flow:**
1. Plays `BlockingStart` sound.
2. Loads/plays weapon `Blocking` anim → stores in `BlockingAnims[identifier]`.
3. `IsBlocking = true`, `IntentService.SetIntent(char, npc, "Block")`.
4. **Player:** `MovementEvent:FireClient("ForceAction", "StopSprint")`, `JumpHeight = 0`. (No hard WalkSpeed=6 slow anymore — just kill sprint, keep jump lock).
5. **NPC:** Flow-aware slow via `Helpful.ApplyGlobalMult(char, "block", mult)` where `mult = BlockingWalkSpeed / walkBase`. `JumpHeight = 0`.

**Returns:** `nil`.

---

### DeactivateBlocking(char, npc)

**Purpose:** End held block.

**Parameters:**
- `char` (Model)
- `npc` (any)

**Execution Flow:**
1. Plays `BlockingStop` sound.
2. Stops `BlockingAnims[identifier]`.
3. `IsBlocking = false`, `LastStopTime = tick()`, `IntentService.SetIntent(char, npc, "None")`.
4. **NPC:** `Helpful.RemoveGlobalMult(char, "block")`.
5. `ResetMobility(char)` (delegates to Helpful).

**Returns:** `nil`.

---

### Dodging(char, eChar, hitpos)

**Purpose:** Resolve a successful dodge (Spot or Directional). Called by `HelpfulModule.CheckForStatus` when dodge check passes.

**Parameters:**
- `char` (Model) — Attacker.
- `eChar` (Model) — Defender (dodger).
- `hitpos` (CFrame) — Hit position (for future directional VFX).

**Execution Flow:**
1. Validates chars.
2. `currentWeapon` = attacker's weapon. `dir` = `eChar:GetAttribute("CurrentMoveKey")`.
3. **Spot Dodge (`dir == "None" or nil`):**
   - **Visual:** If weapon has `Dodging.None` anim → `VFX.AfterImage` on dodger.
   - **State Release:** Sets `Dodging = false`. Lazy-requires `Movement` + `FlowManager` + `NPC` (cycle breakers) → gets `MovementObj` → `IsActing.Dodging = false`, `FlowManager.OnDodgeEnd`.
   - **Spot Punish Mark (1.0s, version-guarded):**
     - `ver = PostDodgeVer + 1`, sets `PostDodgeVer`, `PostDodgeMark = "Spot"`.
     - `PostDodgeExpire = tick() + 1.0` (StatesViewer).
     - `task.delay(1.0)`: if version matches, clears `PostDodgeMark`.
   - **Got-Dodged Punish (locked 2026-10-18):** Clean spot read earns parry treatment.
     - Checks attacker intent via `IntentService` → `SkillInfo`. If interruptible (`ParryInterupt ~= false`):
       - `ServerCombatModule.stopAnims(attackerHum)`.
       - Attacker plays `GotParried` anim.
       - `StunHandler.Stun(attackerHum, 0.35, 0, 0, true, nil, "Spot")` — 0.35s stun, pierces armour ("earned punish parity with Parried/AP").
     - **StunHandler wipes PostDodgeMark on STUNNED char (attacker) only** — so dodger's bank survives its 1.0s window.
   - **Client Event:** `MovementEvent:FireClient(dodgerPlr, "DodgeSuccessCancel")` — mints client pool.
4. **Directional Dodge (`dir` set):**
   - **Client Event:** `MovementEvent:FireClient(dodgerPlr, "DodgeLanded")` — mints client pool. (Spot mints via DodgeSuccessCancel — one mint per evade).
   - TODO: Directional landed VFX at hitpos.
5. **Shared:** `PassiveManger.DodgeLanded(eChar, char)` — elemental effects (Time/Astral).
6. Returns `"Dodged"`.

**Returns:** `"Dodged"` or `"Missed"`.

**Key Mechanics:**
- **Spot = Active Punish:** Attacker stunned 0.35s (parry parity), spot mark banked for 1s (consumed by next swing for talent procs).
- **Directional = Passive Whiff:** No attacker stun, no spot mark. Just dodger momentum mint.
- **Version Guard:** `PostDodgeVer` prevents stale 1s timeouts from clearing a newer mark.
- **Cycle Breakers:** Lazy requires for `Movement`, `FlowManager`, `NPC` to avoid `npc` → `CombatHelper` → `Helpful` → `BlockModule` cycle.

---

### Blocking(char, enemyChar, damage, hitPos)

**Purpose:** Resolve a hit against held block. Chip damage + posture gain. GuardBreak at 100.

**Parameters:**
- `char` (Model) — Attacker.
- `enemyChar` (Model) — Defender (blocking).
- `damage` (number) — Raw attack damage (pre-mitigation).
- `hitPos` (CFrame) — Hit position for VFX.

**Execution Flow:**
1. If `enemyChar:GetAttribute("Blocking") <= 100`:
   - `BlockDmg` = weapon's BlockDmg. `ChipDmgPercent` = weapon's ChipDamage.
   - `ChipDmg = damage * (ChipDmgPercent / 100)`.
   - `enemyChar.Blocking += BlockDmg`.
   - `CombatTagService.TagCombat(enemyChar, char)` — blocker tags attacker.
   - `enemyChar.Humanoid:TakeDamage(ChipDmg)` (direct, bypasses DamageDealer).
   - If `Blocking >= 100` → `GuardBreak(enemyChar)`, returns `"GuardBroken"`.
   - VFX: Yellow highlight (0.5s), Block effect at hitPos.
   - Sound: `Blocked` on defender torso.
   - Anim: `Blocked` anim on defender.
   - Returns `"Blocked"`.
2. Else: Returns `"WasHit"` (block meter already broken? shouldn't happen).

**Returns:** `"Blocked"`, `"GuardBroken"`, or `"WasHit"`.

**Note:** Chip damage uses `TakeDamage` directly (not `DamageDealer`). Posture gain is additive per hit.

---

## Events & Lifecycle

- **Parry/AP:** Triggered by `Helpful.CheckForStatus` → `Parrying` module → `BlockModule.Parrying/APParrying`.
- **HyprParry:** Triggered by `Helpful.CheckForStatus` (HyprParry check) → `BlockModule.HyprParrying`.
- **GuardBreak:** Triggered by `Blocking` when meter ≥100.
- **Block:** Triggered by `Helpful.CheckForStatus` (block check) → `HitService` → `BlockModule.Blocking`.
- **Dodge:** Triggered by `Helpful.CheckForStatus` (dodge check) → `BlockModule.Dodging`.
- **Recovery Tracks:** `Combat_Data.ActiveRecoveryTracks` stores HyprParry recovery anims for interruption.

---

## Important Behaviour & Maintenance Notes

1. **Require Cycles — Lazy Requires Are Mandatory:**
   - `Helpful.ResetMobility` / `ApplyGlobalMult` / `RemoveGlobalMult` → lazy `require` in `ResetMobility` local.
   - `Parrying.ClearParryState` → lazy `require` in `clearParryState` local (Parrying requires BlockModule at top).
   - `Movement`, `FlowManager`, `NPC` in `Dodging` → lazy `pcall(require)` (npc → CombatHelper → Helpful → BlockModule cycle).
   - **Do not move these to top-level.**

2. **Three Parry Tiers:**
   | Tier | Window | Posture (Atk/Def) | Stun | Highlight | Shake | Interrupt |
   |------|--------|-------------------|------|-----------|-------|-----------|
   | Hypr | N/A (skill) | N/A | 0.8s "Hypr" | N/A | 6→4 mag | N/A |
   | Parry | 0.3s | +BlockDmg / -BlockDmg | 0.35s "Parried" | 1s Gold | 4 mag | Yes (if interruptible) |
   | AP Parry | 0.18s | +5 / 0 | 0.35s "AP" | 0.2s Gold | 2 mag | Yes (if interruptible) |

3. **Interrupt Gate (`ParryInterupt`):** Default `true` (interruptible). Skills set `ParryInterupt = false` to keep hitbox ticking. Stun still applies (pierces armour) — "earned punish".

4. **Spot Dodge = Parry Parity:** 0.35s stun, pierces armour, same interrupt gate. "Locked 2026-10-18". Directional = passive whiff.

5. **PostDodgeMark Version Guard:** `PostDodgeVer` increments on each Spot dodge. 1s timeout only clears if version matches. Prevents stale clear of newer mark. Consumed by `CombatHelper.Attack` at swing start.

6. **HyprParry Positioning:** Attacker snapped to defender back (3.5 studs, 180° rotation). Both anchored + anim frozen for 0.2s hitstop.

7. **Heavy vs Light HyprParry (Design):**
   - **Heavy (current):** Attack knocks **parrier** back. NPC: `HyprKnockback(defender)`. Player: client handles.
   - **Light (planned):** Knocks attacker back, followthrough anim. Multi-part skills: each part parriable, last always Heavy. Needs `isMultPart` + `MultiPartTable`.

8. **Revenge Window Timing:** Opens at knockback end (0.45s = 0.2 hitstop + 0.25 slide), lasts 1.2s. `RevengeExpire` stamp for StatesViewer.

9. **BreakMeter Integration:** HyprParry subtracts 50 from attacker's `BreakMeter`. ≤0 triggers weapon break (TODO).

10. **GuardBreak = Earned Punish:** 1.35s stun, pierces armour. Resets `Blocking=0`, `IsBlocking=false`, intent=None.

11. **Player vs NPC Blocking Slow:**
    - Player: No WalkSpeed multiplier (removed hard 6). Just `StopSprint` + `JumpHeight=0`.
    - NPC: Flow-aware `GlobalSpeedMult("block", mult)` stacked.

12. **Chip Damage:** `TakeDamage` directly (bypasses `DamageDealer`/armour). Percent of raw damage via weapon's `ChipDamage`.

13. **Combat Tag on Every Defense:** Parry, AP, Block, Dodge all call `CombatTagService.TagCombat(defender, attacker)` — defender gains momentum.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatModule|CombatModule]]
- [[codebase/src/ServerStorage/Modules/Other/StunHandlerV2|StunHandlerV2]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]]