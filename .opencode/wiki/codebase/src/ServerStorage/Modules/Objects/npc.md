---
title: NPC Object
tags: [server, module, object, npc, ai, combat, movement, pack-tactics]
sourceRefs: [src/ServerStorage/Modules/Objects/npc.lua]
lastReviewed: 2026-11-23
---

# NPC Object

**Path:** `src/ServerStorage/Modules/Objects/npc.lua`

## Overview

NPC Object is the **server-side NPC runtime object**, analogous to PLR for players. Each NPC wraps a Character model with combat state, stats, element, movement object, and a behavior-tree Brain script. Tracked via `CharToNPC` lookup. Supports Pack Tactics (group coordination with Leader/Aggressor election), phase progression (Mode1 → Mode2), and element-based combat.

**Role:** Per-NPC server authority. Single instance per NPC (stored in `CharToNPC[Character]`). Retrieved via `npc.GetNpcFromCharacter(Character)`.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Dictionaries/NPC_Info|NPC_Info]] — NPC stats, difficulty, mob type, element, phase threshold
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — NPC movement mechanics (dodge, climb, wall run)
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — attacks, feints, cancel
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — block/parry/dodge
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] — parry attempts
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] — phase transforms
- [[codebase/src/ServerStorage/Modules/Combat/EquipModule|EquipModule]] — weapon equip/unequip
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — stats, mobility, weapon swap, combat states
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]] — skill cooldowns
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]] — combat state, idle anims, active groups
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]] — element modules
- [[codebase/src/ServerStorage/Modules/AI/StateMachine|StateMachine]] — (via Brain scripts)
- Brain scripts (`ServerStorage.Brains`) — behavior trees

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ServerStorage` | Service | `game:GetService("ServerStorage")` | Brains folder, modules |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Models, animations, modules |
| `NPC_Info` | Module | `SSModules.Dictionaries.NPC_Info` | NPC stats/templates |
| `BlockModule` | Module | `SSModules.BlockModule` | Block/parry/dodge |
| `ParryModule` | Module | `SSModules.Parrying` | Parry attempts |
| `DodgeModule` | Module | `RS.Modules.Movement.Mechnanics.Dodge` | NPC dodge |
| `ModeModule` | Module | `SSModules.Combat.Mode_Module` | Phase transforms |
| `CombatHelper` | Module | `SSModules.Combat.CombatHelper` | Attacks, cancel |
| `Combat_Data` | Module | `SSModules.Combat.Data.CombatData` | Idle anims, active groups |
| `EquipModule` | Module | `SSModules.Combat.EquipModule` | Weapon equip |
| `HelpfulModule` | Module | `SSModules.Other.Helpful` | Stats, mobility |
| `CooldownManager` | Module | `SSModules.Combat.CooldownManager` | Cooldowns |
| `Movement` | Module | `RS.Modules.Movement.Objects.Movement` | MovementObj |
| `ServerTypes` | Module | `SSModules.ServerTypes` | NPC type |
| `SpeedMods` | Module | `RS.Modules.Movement.Ultils.Speed` | Speed calcs |
| `Brain_Folder` | Folder | `SS.Brains` | Brain scripts |
| `NPCModels` | Folder | `RS.Models.NPC` | Character templates |
| `WeaponAnimations` | Folder | `RS.Animations.Weapons` | Idle/combat anims |

---

## NPCData Interface (State Fields)

| Field | Type | Description |
|-------|------|-------------|
| `FirstName` | string | Generated first name (TODO: name generator). |
| `LastName` | string | Generated last name. |
| `Difficulty` | string | `"Boss"`, `"SmallFry"`, `"SlashStormSpammer"`, etc. — picks model template + Brain script. |
| `MobType` | string | `"Humanoid"`, `"Human"`, etc. — affects model creation, element assignment, Brain selection. |
| `Character` | Model | Physical character model (in `workspace.NPC`). |
| `Element` | Module? | Element module (Time, Astral, etc.) — shared module (A2), `nil` for beasts. |
| `Brain` | Script? | Behavior-tree script (parented under Character). |
| `Talents` | table | Reserved (empty). |
| `Skills` | table | Reserved (empty). |
| `drops` | table | Loot table (TODO: `PickDrops`). |
| `MovementObj` | MovementObj | NPC movement mechanics (dodge, climb, wall run). |
| `Intent` | string | Queued combat action (`"None"`, `"Attack"`, etc.) — read by Brain. |
| `AIObject` | table? | Brain's Object table (`.Threats`, `.Target`, etc.) — set after Brain init. |
| `_GroupName` | string? | Internal Pack Tactics group id (set by `AssignGroup`). |

---

## NPCMethods (Instance Methods)

### new(NpcName, char?) → NPC

**Constructor:** Creates NPC from `NPC_Info` stats, generates/places model, equips weapon, starts idle.

**Execution Flow:**
1. Looks up `NPC_Info.getStats(NpcName)` → aborts if missing.
2. Sets `Difficulty`, `MobType` from info.
3. `Character = char or CreateModel(...)` → parents to `workspace.NPC`.
4. `MovementObj = Movement.new(self)` (server mirror).
5. Sets character name (if FirstName/LastName set).
6. Sets Humanoid Health from `NPCinfo.Health`.
7. **Brain Setup:**
   - If no `Brain` child: clones from `Brain_Folder` (name = `Difficulty` or `"Brain"`; `SlashStormSpammer` keeps bespoke). Parents to Character.
   - If `Brain` exists (dummy/test): reuses existing Brain + Element.
8. Applies `STAT_POINTS` from `NPCinfo` → NPC fields + character attributes.
9. Sets default `CurrentWeapon = "Fractured_Kunai"` (TODO: from data), `Blocking=0`, `Karma=0`.
10. Default `MaxMF=100`, `MF=0` (NPCs ignore Stamina/Mana — MF only resource).
11. `Helpful.ChangeWeapon(self, char, Torso)` + `EquipWeapon()`.
12. **Element Assignment:**
    - If `Difficulty == "Boss"` or `MobType == "Humanoid"`: loads element from `NPCinfo.Element` → `ElementModule` (A2: plain module).
    - Else: `Element = nil`, attribute `"None"`.
13. `Helpful.EnsureCombatStates(char)`.
14. Replaces default `Animate` script with `Brain_Folder.Animate` clone.
15. If `Element.Innate` → `Element:Innate(char)`.
16. `Helpful.ResetMobility(char)` + rebases `MovementObj.Flow` speeds to NPC's AGL.
17. Pre-warms combat anims (`_G.WarmUpCombatAnimations` if exists).
18. **Phase2At Trigger:** If `NPCinfo.Phase2At` (health fraction) → `HealthChanged` connection → `ProgressPhase()` when health drops below threshold. Auto-disconnects when `Mode2` latches.
19. `CharToNPC[char] = self`.
20. `Idle()` → starts idle anim.

**Returns:** `NPC` object.

---

### GetNpcFromCharacter(char) → NPC?

**Static:** Returns `CharToNPC[char]` or `nil`.

---

### GetActiveGroups() → { [string]: GroupData }

**Static:** Returns `Combat_Data.ActiveGroups` (Pack Tactics shared state).

---

### NotifyHit(groupName, hitNpc, attackerChar)

**Purpose:** Record hit on group member, re-elect Aggressor.

**Execution Flow:**
1. Updates `LastHitTimes[hitNpc] = os.clock()`.
2. If attacker is player → `TargetPlayer = attackerChar`.
3. **Anti-flicker:** 2s minimum tenure before Aggressor can change.
4. **Elect Aggressor:** Most recent hitter (by `LastHitTimes`). Ties → lexicographic `Character.Name`.

---

### AssignGroup(self, groupName, _role?)

**Purpose:** Add NPC to Pack Tactics group (max 5 members).

**Execution Flow:**
1. Creates group if missing (`Leader=nil`, `Aggressor=nil`, `Members={}`, etc.).
2. Enforces max 5 members.
3. `Members[self] = true`, `LastHitTimes[self] = 0`.
4. If first member → `Leader = self`, `Aggressor = self`.
5. Stores `self._GroupName = groupName`.

---

### newGroup(groupTemplateName, spawnCFrame?) → {NPC}

**Static:** Spawns a group from `NPC_Info` group template.

**Execution Flow:**
1. Looks up group template (Leader + Goons + count).
2. Generates `groupInstanceName = templateName_GUID`.
3. Creates Leader at index 0 → `AssignGroup(groupInstanceName, "Leader")`.
4. Creates `NumberOfGoons` subordinates at 90° offsets, 4+1.5*index distance.
4. Returns array of created NPCs.

---

### Destroy(self)

**Purpose:** Full cleanup — Pack Tactics removal, CharToNPC removal, Character destroy, Combat_Data scrub, table freeze.

**Execution Flow:**
1. `_cleaned` guard (idempotent).
2. **Element teardown FIRST:** `Element:Destory(char)` if exists.
3. Disconnects `_phaseConn` (Phase2At health trigger).
4. **Pack Tactics Removal:**
   - Removes from `Members`, `LastHitTimes`.
   - If was `Leader` → promotes most recent hitter (by `LastHitTimes`).
   - If was `Aggressor` → clears `Aggressor`.
   - If group empty → deletes `ActiveGroups[groupName]`.
5. `CharToNPC[Character] = nil`.
6. `CooldownManager.ClearForPlayer(self)`.
7. `Character:Destroy()`.
8. `table.clear(self)`, `table.freeze(self)`.
9. Scrubs `self` from all `Combat_Data` tables.

---

### CancelAttack(self)

**Purpose:** Cancel current swing if `Swing` attribute true.

**Execution:** `CombatHelper.CancelAttack(char, self)`.

---

### EquipWeapon / UnequipWeapon

**Proxy:** `EquipModule.EquipWeapon/UnequipWeapon(char, self)`.

---

### Start(self)

**Enables Brain:** `Brain.Disabled = false`.

---

### Idle(self)

**Plays weapon idle anim:** Loads `WeaponAnimations[CurrentWeapon].Main.Idle`, stores in `Combat_Data.IdleAnims[self]`, plays. No-op if already playing.

---

### Attack(self)

**Purpose:** Perform attack via CombatHelper with feint chance.

**Execution Flow:**
1. Returns if `IsTransforming`.
2. **Feint Logic (25% chance, 4s cooldown, 0.18s cut):**
   - If `now - _lastFeint > 4` and `random() < 0.25`:
     - `_lastFeint = now`
     - `CombatHelper.Attack(char, self)`
     - `task.delay(0.18)` → `CombatHelper.CancelAttack(char, self)` (feint cuts before HitEnd).
     - Returns.
3. Normal `CombatHelper.Attack(char, self)`.

**Note:** Feint pressures parry without stealing player's M1 buffer (cut before HitEnd).

---

### Block(self) / Unblock(self)

**Guards:** Returns if `IsTransforming` or `CheckForAttributes` blocks (stun, attack, swing, cast, ragdoll, death).

**Execution:** `BlockModule.ActivateBlocking/DeactivateBlocking(char, self)`.

---

### Dodge(self)

**Guard:** Returns if `IsTransforming`.

**Execution:** `DodgeModule.Dodge(MovementObj)`.

---

### Parry(self)

**Guards:** Returns if `IsTransforming` or `CheckForAttributes` blocks (full gate: stun, attack, swing, block, dodge, cast, ragdoll, death, iframes).

**Execution:** `ParryModule.ParryAttempt(char, self)`.

---

### ProgressPhase(self)

**Purpose:** Step mode ladder: `nothing → Mode1 → Mode2`. No-op if transforming, no element, or already Mode2.

**Critical Logic (Mode2 First Check):**
- Checks `Mode2` FIRST (not Mode1) — `Helpful.ChangeWeapon` clears `Mode1=false` on every swap, including inside Mode2's marker callback which sets `Mode2=true`. So fully-phased NPC reads `Mode1=false, Mode2=true`. Checking Mode1 first would misread as rung 0 and re-fire Mode1 ("boss drops back to Mode1" bug).
- If `Mode2` → return.
- If not `Mode1` → `ModeModule.Mode1(self)`.
- Else → `ModeModule.Mode2(self)`.

**Callers:** Brain's `Chase.Enter` (first aggro: nothing→Mode1), `Phase2At` health trigger (Mode1→Mode2).

---

### CastAblity / Climb / WallRun

**Stubs:** Not implemented. Reserved wrappers for future modules.

---

## Pack Tactics (Addendum B)

### GroupData Structure

| Field | Type | Description |
|-------|------|-------------|
| `Leader` | NPC? | First member added; re-promoted to most recent hitter on leader death. |
| `Aggressor` | NPC? | Most recent hitter; re-elected on `NotifyHit` with 2s anti-flicker tenure. |
| `Members` | `{ [NPC]: boolean }` | Set of live members (max 5). |
| `TargetPlayer` | Model? | Last player that hit a member. |
| `SharedWaypoints` | `{any}?` | Reserved (unused). |
| `LastHitTimes` | `{ [NPC]: number }` | `os.clock()` timestamp of last hit per member. |
| `lastAggressorChange` | number | `os.clock()` when Aggressor last changed (2s tenure). |

**Storage:** `Combat_Data.ActiveGroups[groupName]` — shared by NPC objects and Brain scripts.

---

### Aggressor Election (NotifyHit)

1. Updates `LastHitTimes[hitNpc]`.
2. If player attacker → `TargetPlayer = attackerChar`.
3. **Anti-flicker:** If `Aggressor` exists and `now - lastAggressorChange < 2` → return.
4. **Elect:** Most recent hitter (max `LastHitTimes`). Tie → lexicographic `Character.Name`.
5. Updates `Aggressor`, `lastAggressorChange = now`.

---

### Leader Promotion (Destroy)

On leader death: promotes member with highest `LastHitTimes` (most recent hitter).

---

### Group Limits

- Max 5 members per group.
- `AssignGroup` enforces cap.

---

## NPC Feint

**Constants:**
- `FEINT_CHANCE = 0.25` (25%)
- `FEINT_COOLDOWN = 4` (seconds)
- `FEINT_CUT = 0.18` (seconds before HitEnd)

**Behavior:** Feint starts swing, cuts at 0.18s (before HitEnd). Feint flags stay clear → player's M1 buffer survives. Pressures parry without stealing attack.

---

## Phase Progression (Phase2At)

**Trigger:** `NPCinfo.Phase2At` (health fraction, e.g., 0.5 = 50%).

**Execution:** `HealthChanged` connection in `npc.new`:
- If `health / maxHealth <= Phase2At` → `ProgressPhase()`.
- **Latch Condition:** Only disconnects when `Mode2` attribute actually true (ProgressPhase may have stepped Mode1 instead, or been swallowed by `IsTransforming`). Prevents stranding in Mode1 with threshold spent.

---

## Important Behaviour & Maintenance Notes

1. **Element Modules Are Shared (A2):** `require(ElementModules[elemName])` — no `.new()`. State on NPC/character.

2. **Brain Scripts:** One shared `Brain` per difficulty tier (varies via `NPC_Info.AIParams`). `SlashStormSpammer` keeps bespoke brain. Dummy/test NPCs with existing `Brain` child reuse it.

3. **MovementObj Server Mirror:** Created in `npc.new`, uses NPC as identifier. Server reads `MovementObj.IsActing/States` for validation.

4. **Pack Tactics:** `Combat_Data.ActiveGroups` shared state. `NotifyHit` drives Aggressor election. `Destroy` handles Leader promotion. Max 5/group.

5. **NPC Feint:** 25% chance, 4s CD, 0.18s cut. Pressures parry without committing. Player's M1 buffer survives (cut before HitEnd).

6. **Phase2At Health Trigger:** Auto-disconnects when `Mode2` latches. Prevents stranding in Mode1.

7. **ProgressPhase Mode2-First Check:** Critical bug fix — `Helpful.ChangeWeapon` clears `Mode1` on every swap. Fully-phased NPC = `Mode1=false, Mode2=true`. Check `Mode2` first.

8. **NPC Resources:** Ignores Stamina/Mana (Helpful ignore path + BlockingDecrease). MF only resource (`MaxMF=100` default). `BlockingDecrease` handles MF drain.

9. **Animations:** Replaces default `Animate` with `Brain_Folder.Animate` clone. Idle anims stored in `Combat_Data.IdleAnims`.

10. **Destroy Scrubs Combat_Data:** Iterates all `Combat_Data` tables, removes `self` via `table.remove(v, table.find(v, self))`.

11. **Weapon Default:** `CurrentWeapon = "Fractured_Kunai"` hardcoded (TODO: from data when Resonators added).

12. **MF Only:** `MaxMF=100`, `MF=0` default. NPCs ignore Stamina/Mana entirely.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Dictionaries/NPC_Info|NPC_Info]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]]
- [[codebase/src/ServerStorage/Modules/Combat/EquipModule|EquipModule]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]]
- [[codebase/src/ServerStorage/Modules/AI/StateMachine|StateMachine]] (Brain scripts)