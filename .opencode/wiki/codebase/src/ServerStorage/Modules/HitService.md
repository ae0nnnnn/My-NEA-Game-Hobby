---
title: HitService
tags: [combat, server, module, hit-resolution, damage, stun]
sourceRefs: [src/ServerStorage/Modules/HitService.lua]
lastReviewed: 2026-11-23
---

# HitService

**Path:** `src/ServerStorage/Modules/HitService.lua`

## Overview

HitService is the central server-side hit resolution module. It handles three hitbox types: Normal (M1 swings), Revenge (Revenge Counter dash), and Blink (combat teleport). Each function computes damage, applies defensive checks (parry, dodge, armour), resolves elemental passives, applies knockback/stun, fires VFX/audio, and updates combat tags/threat tables.

**Role:** Authoritative damage/interaction resolver. Called by `CombatHelper` hitbox callbacks.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — defensive status checks (`CheckForStatus`), damage application (`DamageDealer`), stamina/mana/MF resources
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — elemental passives on hit (Time/Astral), Karma DoT, crit calculation
- [[codebase/src/ServerStorage/Modules/Other/StatFormulas|StatFormulas]] — stat scaling (WPN/DEX/SPT → damage)
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]] — base damage, scaling, knockback, stun time
- [[codebase/src/ServerStorage/Modules/Combat/CombatModule|CombatModule]] — animation stop (`stopAnims`)
- [[codebase/src/ServerStorage/Modules/Other/StunHandlerV2|StunHandlerV2]] — stun application
- [[codebase/src/ServerStorage/Modules/AI/ThreatTable|ThreatTable]] — NPC threat registration
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]] — combat tagging (momentum, PvP timers)
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — player element/state access
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — NPC element/state, pack tactics
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]] — ByteNet VFX packets (Blood, Highlight, AfterImage)
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]] — hit audio
- `Events.Combat`, `Events.UI_Update`, `Events.Movement` — legacy remotes (being migrated to ByteNet)

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Assets, events, modules |
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Server modules |
| `SoundService` | Service | `game:GetService("SoundService")` | Weapon SFX |
| `Debris` | Service | `game:GetService("Debris")` | BodyVelocity cleanup |
| `Events.Combat` | RemoteEvent | `RS.Events.Combat` | Legacy combat remote |
| `Events.UI_Update` | RemoteEvent | `RS.Events.UI_Update` | Legacy UI remote |
| `Events.Movement` | RemoteEvent | `RS.Events.Movement` | Movement events (ParryLanded, HitLanded) |
| `VFX` | Module | `RS.Modules.Net.VFX` | ByteNet VFX packets |
| `SoundsModule` | Module | `RS.Modules.Combat.SoundsModule` | Audio playback |
| `ServerCombatModule` | Module | `SSModules.CombatModule` | `stopAnims` |
| `WeaponsStatsModule` | Module | `SSModules.Dictionaries.WeaponStats` | Weapon data |
| `HelpfulModule` | Module | `SSModules.Other.Helpful` | Status checks, damage, resources |
| `StatFormulas` | Module | `RS.Modules.Other.StatFormulas` | Damage scaling |
| `StunHandler` | Module | `SSModules.Other.StunHandlerV2` | Stun application |
| `PassiveManger` | Module | `SSModules.Combat.PassiveManger` | Elemental passives, Karma |
| `Threarts` (ThreatTable) | Module | `SSModules.AI.ThreatTable` | NPC threat |
| `CombatTagService` | Module | `SSModules.Combat.CombatTagService` | Combat tags |
| `WeaponsAnimations` | Instance | `RS.Animations.Weapons` | Hit/dodge animations |

---

## Internal State & Constants

None (stateless module — all state in dependencies).

---

## Functions

### BodyVelocity(parent, hrp, Knockback, stayTime)

**Purpose:** Create a horizontal-only BodyVelocity for knockback.

**Parameters:**
- `parent` (Instance) — Parent for the BodyVelocity (usually attacker's HRP).
- `hrp` (BasePart) — HRP to get LookVector from.
- `Knockback` (number) — Velocity magnitude.
- `stayTime` (number) — Debris lifetime.

**Execution Flow:**
1. Creates `BodyVelocity` with `MaxForce = (huge, 0, huge)` (horizontal only), `P = 50000`.
2. `Velocity = hrp.CFrame.LookVector * Knockback`.
3. Parents to `parent`, `Debris:AddItem(bv, stayTime)`.

**Returns:** `nil`.

**Note:** Used for both attacker self-knockback (0.2s) and victim knockback (0.3s).

---

### Normal_Hitbox(char, weapon, eHum, npc, Hit, hitAnim)

**Purpose:** Resolve a normal M1 swing hit.

**Parameters:**
- `char` (Model) — Attacker character.
- `weapon` (string) — Weapon name (for stats/animations).
- `eHum` (Humanoid) — Victim humanoid.
- `npc` (any) — Attacker NPC object or `nil`.
- `Hit` (BasePart) — Hit part (for CFrame/position).
- `hitAnim` (Animation) — Hit animation to play on victim.

**Execution Flow:**
1. **Validation:** Returns `"Missed"` if no `eHum` or `eHum.Parent == char` (self-hit).
2. **Resolve Actors:**
   - `eChar = eHum.Parent`
   - `Eplr` = player from victim char
   - `Enpc` = NPC from victim char (`GetNPCFromCharacter`)
   - `attackerNpcObject` = NPC from attacker char
   - `attackerPlr` = player from attacker char
   - `attackerObj` = PLR (player) or NPC object (for element access)
   - `defenderObj` = PLR or NPC object (for dodge count)
3. **Weapon Stats:** `WeaponStatsModule.getStats(weapon)` → `BaseDmg`, `Scaling`, `Knockback`, `stunTime`.
4. **Stat Scaling:**
   - `WPN_Points`, `DEX_Points`, `SPT_Points` via `StatFormulas.GetStat(char, stat, npc?)`.
   - `P_eff = StatFormulas.WeaponPoints(WPN_Points)`.
   - `Truedamage = ceil(BaseDmg + P_eff * ((BaseDmg / 1000) * Scaling))`.
5. **Defender Dodge Count:** Reads `defenderObj.Element:GetState(eChar).Dodges` (default 0).
6. **Defensive Check (`HelpfulModule.CheckForStatus`):**
   - Passes `{ CheckHyprParry = false }` — M1s **do not** participate in 6-frame Hypr window (unreadable lottery). Fall through to regular Parry/AP. Skills (Revenge/Blink/SlashStorm) keep Hypr.
   - If `stop` and result not `"HyprArmoured"`/`"SuperArmoured"`:
     - If `"Parried"` or `"Hypr-Parried"`: `CombatTagService.TagCombat(victim, attacker)`, fires `MovementEvent:FireClient(victim, "ParryLanded")`.
     - Returns result (parried/dodged/blocked/etc.).
   - `armoured = stop` (true if HyprArmoured/SuperArmoured).
7. **Passive Resolution (`PassiveManger.M1LandedPassive`):**
   - Returns: `PassiveCheckDmg` (final damage), `isCrit` (boolean), `damageAlreadydealt` (boolean), `hitConnected` (boolean).
   - **4th return (`hitConnected`)** separates:
     - `false` + Time dodge: no refund (attack negated).
     - `true` + Karma DoT: attack connected, refund still owed.
8. **PvE Level Bonus:** If `Enpc` (victim is NPC), applies `char:GetAttribute("PveDmgBonus")` (percent) to `PassiveCheckDmg`. PvP untouched.
9. **Damage Application:** If `damageAlreadydealt == false`, calls `HelpfulModule.DamageDealer(eChar, PassiveCheckDmg)`.
10. **M1-Hit Resources (DMC Plan §2, MF corrected 2026-10-07):** If attacker is player (`attackerNpcObject == nil`) AND `hitConnected ~= false`:
    - `+10% max Stamina`
    - `+9% max Mana`
    - `-5% max MF` (aggression vents fatigue)
    - All percent-of-max so END/SPT builds aren't punished.
    - `HelpfulModule.BumpMFTimer(char)` — normal MF timer bump so touch never triggers overflow punish.
11. **Threat Registration:**
    - Attacker NPC → `Threarts.RegisterHit(attackerNpcObject.AIObject, eChar, PassiveCheckDmg)`.
    - Victim NPC → `Threarts.RegisterDamage(Enpc.AIObject, char, PassiveCheckDmg)`.
12. **Pack Tactics (Addendum B):** If victim NPC has `GetGroupName`, lazy-requires `npcModule` and calls `NotifyHit(groupName, Enpc, char)` — elects Aggressor by last hit. Lazy require avoids `npc` → `HitService` cycle.
13. **Combat Tags (Dual Mint):**
    - `CombatTagService.TagCombat(eChar, char)` — victim tags attacker.
    - `CombatTagService.TagCombat(char, eChar)` — attacker tags victim (momentum for landing hit; previously victim-only).
14. **Client Events:**
    - Attacker player → `MovementEvent:FireClient(attackerPlr, "HitLanded")`.
    - Victim player → `UI_Update:FireClient(Eplr, KarmaDamage, health, maxHealth, PassiveCheckDmg)`.
15. **Armoured Handling:** If NOT armoured:
    - `ServerCombatModule.stopAnims(eHum)` — wipe victim animations.
16. **VFX/Audio:**
    - If `defenderDodges > 1` (Twin Spears multi-dodge): prints "Dodged hitbox VFX" (no blood).
    - Else: `VFX.CombatEffects.sendToAll({ effect = Blood, cframe = Hit.CFrame, destroytime = 3 })`.
    - **Crit Highlight:** Astral element → magenta outline; else red.
    - **Non-crit Highlight:** White fill, pink outline.
    - `SoundsModule.PlaySound(WeaponSounds[weapon].Combat.Hit, eChar.Torso)`.
17. **Victim Animation:**
    - If `defenderDodges > 1`: plays Twin Spears dodge anim + AfterImage VFX.
    - Else if not armoured: plays `Truehit` (weapon hit anim).
18. **Attacker Self-Knockback:** `BodyVelocity(char.HRP, char.HRP, Knockback, 0.2)`.
19. **Combo 4+ Knockback Multiplier:**
    - If `defenderDodges > 1` AND `Combo >= 4`: TODO `BoneModule.DodgeRandomTP` (commented).
    - Else if `Combo >= 4`: `Knockback *= 9`.
20. **Victim Displacement + Stun (if not armoured):**
    - `BodyVelocity(eHRP, char.HRP, Knockback, 0.3)`.
    - `StunHandler.Stun(eHum, stunTime, 0, 0, nil, nil, "Reg")`.

**Returns:** `string` — Result: `"Missed"`, `"Parried"`, `"Hypr-Parried"`, `"HitLanded"`, `"HyprArmoured"`, `"SuperArmoured"`, `"Dodged"`, `"Blocked"`, etc.

**Side Effects:**
- Damage, stun, knockback.
- Resource changes (stam/mana/MF).
- Threat table updates.
- Combat tags (dual mint).
- VFX (Blood, Highlight, AfterImage).
- Audio.
- Animations (victim hit/dodge, attacker self-knockback).
- Client events (HitLanded, ParryLanded, UI_Update).

**Edge Cases:**
- Self-hit: returns `"Missed"`.
- HyprArmoured/SuperArmoured: no anim wipe, no hit-react, no displacement/stun.
- Karma DoT: `damageAlreadydealt = true`, `hitConnected = true` → damage deferred, but resources still granted.
- Time Dodge: `hitConnected = false` → no resources.
- NPC pack friendly-fire: **REMOVED** (comment) — same-group NPCs now damage each other. Pack coordination (ThreatTable, Aggressor election) untouched.

---

### Revenge_Hitbox(char, weapon, eHum, npc, Hit, hitAnim)

**Purpose:** Resolve Revenge Counter hit (dash-to-enemy).

**Parameters:** Same as `Normal_Hitbox`.

**Execution Flow:**
1. Validation (same).
2. `BaseDmg = 20` (flat, no scaling — TODO: replace with WPN scaling).
3. `HelpfulModule.CheckForStatus` with `nil` options (default includes HyprParry — Skills keep Hypr).
4. If stopped and not HitLanded/HyprArmoured/SuperArmoured:
   - Parried → TagCombat + ParryLanded event.
   - Returns result.
5. `armoured = (result == "HyprArmoured" or "SuperArmoured")`.
6. `HelpfulModule.DamageDealer(eChar, BaseDmg)` (no passive scaling).
7. **Dual Combat Tag Mint** (same as Normal).
8. **HitLanded Event** for attacker player.
9. **Defender Dodge Count:** Reads element state (player or NPC).
10. **VFX/Anim:**
    - `defenderDodges > 1`: Twin Spears dodge anim + AfterImage.
    - Else if not armoured: plays `Truehit`.
    - Blood VFX, white Highlight, hit sound.
11. **If not armoured:**
    - `BodyVelocity(eHRP, char.HRP, 12, 0.2)` (fixed 12 knockback).
    - `StunHandler.Stun(eChar.Humanoid, 0.35, 0, 0, nil, nil, "Revenge")`.

**Returns:** Result string.

**Differences from Normal:**
- Flat 20 damage (no WPN/DEX/SPT scaling).
- No passive resolution (no `PassiveManger` call).
- No M1-hit resources (stam/mana/MF).
- No threat registration (Revenge is player-only?).
- No pack tactics.
- Fixed knockback 12, stun 0.35s "Revenge" type.

---

### Blink_Hitbox(char, weapon, eHum, npc, Hit, hitAnim)

**Purpose:** Resolve Blink teleport hit.

**Parameters:** Same as `Normal_Hitbox`.

**Execution Flow:**
1. Validation (same).
2. `BaseDmg = 20` (flat — comment: "would replace with actual WPN scaling when we have it").
3. `HelpfulModule.CheckForStatus` with `nil` options (HyprParry active — Skills keep Hypr).
4. If stopped and not HitLanded/HyprArmoured/SuperArmoured:
   - Parried → TagCombat + ParryLanded.
   - Returns result.
5. `armoured = (result == "HyprArmoured" or "SuperArmoured")`.
6. **Passive:** Commented out — `PassiveManger.BlinkHitPassive` doesn't exist yet.
7. **Defender Dodge Count:** Reads element state.
8. **VFX/Anim:** Same as Revenge (dodge anim if >1, else hit anim; Blood VFX, dark Highlight).
9. **Damage:** `eHum:TakeDamage(20)` (direct, bypasses `DamageDealer` — inconsistent with others).
10. **Dual Combat Tag Mint** (same).
11. **HitLanded Event** for attacker player.

**Returns:** Result string.

**Known Issues/TODOs:**
- Flat 20 damage (no scaling).
- No passive resolution.
- Direct `TakeDamage` instead of `DamageDealer` (bypasses armour/mitigation?).
- No knockback/stun applied currently.
- No M1-hit resources.
- No threat registration.

---

## Events & Lifecycle

- **Hit Resolution:** Called synchronously from `CombatHelper` hitbox `Touched` callbacks.
- **Client Sync:** Fires `MovementEvent` (ParryLanded, HitLanded) and `UI_Update` for immediate client feedback.
- **VFX/Audio:** ByteNet `VFX` packets for blood, highlights, after-images.

---

## Important Behaviour & Maintenance Notes

1. **M1s Exclude HyprParry:** `{ CheckHyprParry = false }` passed to `CheckForStatus`. M1s fall through to regular Parry/APParry. Skills (Revenge, Blink, SlashStorm) keep Hypr. Design: "unreadable lottery on every trade".

2. **Dual Combat Tag Mint:** Both `TagCombat(victim, attacker)` AND `TagCombat(attacker, victim)`. Attacker gets momentum for landing hit (previously victim-only).

3. **HitConnected Flag (PassiveManger 4th Return):**
   - `false` = Time dodge (attack negated, no resources).
   - `true` = Karma DoT (attack connected, damage deferred, resources granted).
   - Critical for M1-hit resource logic.

4. **M1-Hit Resources (DMC Plan §2):**
   - `+10% max Stamina`, `+9% max Mana`, `-5% max MF`.
   - Percent-of-max so END/SPT builds not punished.
   - `BumpMFTimer` prevents MF overflow punish on hit.
   - Only on `hitConnected ~= false` (not Time dodge).
   - Only for players (NPCs have no pools).

5. **Pack Tactics Friendly-Fire REMOVED:** Same-group NPCs now damage each other. Comment explicitly notes this. Pack AI coordination (ThreatTable, Aggressor election via `NotifyHit`) untouched.

6. **PvE Damage Bonus:** Applied LAST, after passives/crit/WPN. NPC victims only. Attribute `PveDmgBonus` (percent).

7. **Combo 4+ Knockback ×9:** On 4th hit (max combo), knockback multiplied by 9. If defender has multi-dodge (>1), TODO teleport instead.

8. **Armoured Defenders Hold Ground:** No anim wipe, no hit-react, no displacement, no stun. `ServerCombatModule.stopAnims` skipped. `BodyVelocity` + `StunHandler` skipped.

9. **Twin Spears Multi-Dodge (`defenderDodges > 1`):** Plays dodge anim + AfterImage, no blood VFX, no hit anim, no stun/knockback (armoured path not taken but displacement skipped via `if not armoured` — wait, dodge >1 doesn't set armoured... actually the code plays dodge anim but then still runs displacement/stun if not armoured. Need to verify: `if defenderDodges > 1` plays dodge anim, then `elseif not armoured` plays hit anim. Then `if not armoured` runs displacement/stun. So multi-dodge still takes knockback/stun? That seems like a bug or intentional "dodge doesn't prevent displacement".)

10. **Inconsistencies Across Hit Types:**
    | Aspect | Normal | Revenge | Blink |
    |--------|--------|---------|-------|
    | Damage Scaling | Full WPN/DEX/SPT | Flat 20 | Flat 20 (TODO) |
    | Passives | `M1LandedPassive` | None | None (TODO) |
    | Resources | Yes (10%/9%/-5%) | No | No |
    | Threat | Yes | No | No |
    | Pack Tactics | Yes | No | No |
    | Knockback | WeaponStats × combo | Fixed 12 | None |
    | Stun | WeaponStats | 0.35s "Revenge" | None |
    | Damage Method | `DamageDealer` | `DamageDealer` | `TakeDamage` |

11. **Lazy NPC Require:** `GetNPCFromCharacter` and pack tactics `NotifyHit` use `pcall(require)` to avoid `npc` ↔ `HitService` require cycle.

12. **Legacy Remotes:** Still uses `Events.Combat`, `UI_Update`, `MovementEvent` — migration to ByteNet `VFX` in progress (Stage 1: VFX string actions → Net/VFX packets).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]]
- [[codebase/src/ServerStorage/Modules/Other/StatFormulas|StatFormulas]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatModule|CombatModule]]
- [[codebase/src/ServerStorage/Modules/Other/StunHandlerV2|StunHandlerV2]]
- [[codebase/src/ServerStorage/Modules/AI/ThreatTable|ThreatTable]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]]