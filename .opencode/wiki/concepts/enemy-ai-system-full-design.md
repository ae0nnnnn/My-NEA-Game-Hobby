# Enemy AI System - Full Design

> Status: Implemented then replaced
## Architecture Overview

Three layers:
1. **Threat Table** — per-NPC data tracking who to target and why
2. **AI Task Modules** — Lua modules implementing each behaviour tree leaf node
3. **Behavior Tree** — Instance tree built in Studio's BT editor, wiring modules together

Brain scripts get updated to initialize threat data and AI parameters on the Object table. The BT runs every frame (already does this) and the Task modules read/write from the Object.

All combat mechanics already work for NPCs — `npc:Attack()`, `npc:Block()`, `npc:Parry()`, `npc:Dodge()` all delegate to the same modules players use. The AI just needs to decide *when* to call them.

---

## 1. Threat Table Module

**File:** `src/ServerStorage/Modules/AI/ThreatTable.lua`

Singleton module. Each NPC gets its own threat table stored on `Object.Threats`.

### Structure

```lua
Object.Threats = {
    entries = {},          -- { [character] = { damage = 0, lastHit = 0, healing = 0 } }
    currentTarget = nil,   -- character reference
    maxRange = 40,         -- aggro range, pulled from NPC_Info
}
```

### API

- `ThreatTable.RegisterHit(Object, targetChar, damage)` — called by HitService when NPC lands a hit
- `ThreatTable.RegisterDamage(Object, attackerChar, damage)` — called when NPC takes damage
- `ThreatTable.GetTopThreat(Object)` — returns the character with highest threat score
- `ThreatTable.ClearDead(Object, char)` — removes dead/destroyed characters
- `ThreatTable.Reset(Object)` — clears all entries (on death/despawn)

### Threat Formula

`damage * 1.0 + (1 if healed target) * 0.5 + recency_decay(lastHit)`

Simple but functional.

---

## 2. AI Task Modules

**Directory:** `src/ServerStorage/NodePresets/AI/`

Each file is a ModuleScript with `start()`, `run()`, `finish()` — matching the BT framework's Task contract. All tasks receive `Object` as their first argument.

### Condition Tasks (return SUCCESS/FAIL only)

| Module | What it checks |
|--------|---------------|
| `Conditions/IsAlive` | `Object.human.Health > 0` |
| `Conditions/IsStunned` | `Object.model:GetAttribute("Stunned") == true` |
| `Conditions/IsTargetValid` | `Object.Threats.currentTarget ~= nil` and target exists and isn't dead |
| `Conditions/IsInRange` | Distance to target <= `Object.AttackRange` |
| `Conditions/IsLowHealth` | `Object.human.Health / Object.human.MaxHealth < Object.LowHealthThreshold` |
| `Conditions/IsTargetAttacking` | Target has `Attacking == true` attribute |
| `Conditions/IsBlocking` | `Object.model:GetAttribute("IsBlocking") == true` |
| `Conditions/ShouldParry` | Random roll based on `Object.ParryChance` + target is attacking + in range |
| `Conditions/ShouldDodge` | Random roll based on `Object.DodgeChance` + target is attacking + in range |
| `Conditions/HasStamina` | `Object.model:GetAttribute("Stamina") > Object.StaminaCost` |
| `Conditions/IsTargetInRange` | Distance to target <= `Object.AggroRange` |

### Action Tasks (return SUCCESS/FAIL/RUNNING)

| Module | What it does |
|--------|-------------|
| `Actions/FindTarget` | Runs `ThreatTable.GetTopThreat(Object)`. If no threats, scans for nearest player in AggroRange. Sets `Object.Target`. Returns SUCCESS if found, FAIL if not. |
| `Actions/ChaseTarget` | Uses `Humanoid:MoveTo()` toward target. Returns RUNNING while moving, SUCCESS when within AttackRange, FAIL if target dies/escapes. |
| `Actions/Attack` | Calls `Object.npc:Attack()`. Returns RUNNING until attack completes (listens for `Attacking` attribute going false), then SUCCESS. |
| `Actions/Block` | Calls `Object.npc:Block()`. Returns RUNNING while blocking. Timer or target stops attacking → unblock → SUCCESS. |
| `Actions/Unblock` | Calls `Object.npc:Unblock()`. Returns SUCCESS immediately. |
| `Actions/Parry` | Calls `Object.npc:Parry()`. Returns RUNNING briefly, then SUCCESS. |
| `Actions/Dodge` | Calls `Object.npc:Dodge()`. Returns RUNNING briefly, then SUCCESS. |
| `Actions/Retreat` | `Humanoid:MoveTo()` away from target. Returns RUNNING for a duration, then SUCCESS. |
| `Actions/Idle` | Plays idle animation via `Object.npc:Idle()`. Returns SUCCESS. |
| `Actions/Wait` | `task.wait(Object.ReactionTime)` then SUCCESS. Adds human-like delay. |
| `Actions/UpdateThreat` | Runs `ThreatTable.ClearDead()` and `ThreatTable.GetTopThreat()`. Returns SUCCESS. |

---

## 3. Behavior Tree Structure

What gets built in the Studio BT editor:

```
Root
└── Selector (Main)
    ├── Sequence (Survival)
    │   ├── [Condition] IsAlive
    │   ├── [Condition] IsStunned → Invert
    │   └── Selector (Survival Responses)
    │       ├── Sequence (Retreat)
    │       │   ├── [Condition] IsLowHealth
    │       │   ├── [Condition] HasStamina
    │       │   ├── [Task] Retreat
    │       │   └── [Task] Wait
    │       └── [Task] Idle
    │
    ├── Sequence (Defensive)
    │   ├── [Condition] IsTargetValid
    │   ├── [Condition] IsTargetAttacking
    │   ├── Selector (Defensive Choice)
    │   │   ├── Sequence (Parry Response)
    │   │   │   ├── [Condition] ShouldParry
    │   │   │   ├── [Task] Parry
    │   │   │   └── [Task] Wait
    │   │   ├── Sequence (Dodge Response)
    │   │   │   ├── [Condition] ShouldDodge
    │   │   │   ├── [Task] Dodge
    │   │   │   └── [Task] Wait
    │   │   └── Sequence (Block Response)
    │   │       ├── [Condition] IsBlocking → Invert
    │   │       ├── [Task] Block
    │   │       └── [Task] Wait
    │
    ├── Sequence (Offensive)
    │   ├── [Condition] IsTargetValid
    │   ├── [Condition] HasStamina
    │   ├── Selector (Attack Approach)
    │   │   ├── Sequence (Melee Attack)
    │   │   │   ├── [Condition] IsInRange
    │   │   │   ├── [Task] Attack
    │   │   │   └── [Task] Wait
    │   │   └── Sequence (Chase)
    │   │       ├── [Task] ChaseTarget
    │   │       └── [Task] Wait
    │
    └── Sequence (Idle / No Target)
        ├── [Task] FindTarget
        └── [Task] Idle
```

### How it reads

The tree runs top-to-bottom each frame. Priority order:
1. **Survival** — flee if low HP
2. **Defensive** — if target is attacking, consider blocking/parrying/dodging
3. **Offensive** — if not defensive, try to attack (or chase if too far)
4. **Idle** — if nothing else, find a target and idle

`Wait` tasks after actions prevent the tree from re-evaluating immediately and spamming actions. The `ReactionTime` parameter controls wait duration.

---

## 4. AI Parameters (per difficulty tier)

Added to `NPC_Info` dictionary and copied onto the Object table at init.

| Parameter | SmallFry | MiniBoss | Elite | SuperEnemy |
|-----------|----------|----------|-------|------------|
| `AggroRange` | 30 | 40 | 50 | 60 |
| `AttackRange` | 8 | 10 | 12 | 14 |
| `ReactionTime` | 0.8 | 0.5 | 0.3 | 0.2 |
| `LowHealthThreshold` | 0.25 | 0.3 | 0.35 | 0.4 |
| `RetreatDuration` | 2.0 | 1.5 | 1.0 | 0.5 |
| `BlockChance` | 0.1 | 0.3 | 0.5 | 0.6 |
| `ParryChance` | 0.05 | 0.15 | 0.3 | 0.4 |
| `DodgeChance` | 0.05 | 0.1 | 0.2 | 0.3 |
| `StaminaCost` | 2 | 2 | 2 | 2 |

---

## 5. Brain Script Updates

All brain scripts (`SmallFry`, `MiniBoss`, `Elite`, `SuperEnemy`) get updated to:
1. Require the ThreatTable module
2. Copy AI params from `NPCinfo` onto the Object table
3. Initialize `Object.Threats` via `ThreatTable.Init(Object)`
4. Register a `Humanoid.DamageTaken` connection that feeds `ThreatTable.RegisterDamage()`
5. Register hit landing via a connection or hook into HitService

---

## 6. HitService Hook

`HitService.Normal_Hitbox()` gets a small addition: when the attacker is an NPC, call `ThreatTable.RegisterHit(attackerNpcObject, defenderChar, damage)`. Two-line addition inside the existing damage path.

---

## Implementation Order

1. ThreatTable module — standalone, testable immediately
2. AI Task modules — all Condition + Action modules
3. NPC_Info expansion — add AI parameters to existing dictionary
4. Brain script updates — wire ThreatTable and AI params into Object
5. HitService hook — add the RegisterHit call
6. Studio work — build `RS.AI_Trees.BasicEnemy` tree in the BT editor, placing Task/Condition modules into tree nodes

---

## Key Files

- `src/ServerStorage/Modules/Objects/npc.lua` — NPC class with combat methods
- `src/ServerStorage/Brains/SmallFry.server.lua` — Base brain script
- `src/ServerStorage/Modules/Dictionaries/NPC_Info.lua` — NPC stat definitions
- `src/ServerStorage/Modules/HitService.lua` — Damage calculation
- `src/ServerStorage/Modules/Combat/CombatHelper.lua` — Attack/cancel/combo system
- `src/ReplicatedStorage/BehaviorTreeCreator/init.luau` — BT framework
- `src/ReplicatedStorage/SimplePath.luau` — Pathfinding (available but unused)
- `src/ServerStorage/NodePresets/` — BT node presets directory

## Hybrid Tree Architecture

- **SmallFry / MiniBoss** — share `BasicEnemy` tree, differentiated by AI parameter tuning
- **Elite / SuperEnemy** — share `AdvancedEnemy` tree with more complex patterns
- **Bosses** — each gets a completely custom tree with phases, special mechanics, and transformations
