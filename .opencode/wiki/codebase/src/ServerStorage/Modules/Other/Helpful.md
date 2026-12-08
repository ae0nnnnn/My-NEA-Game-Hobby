---
title: Helpful
tags: [server, combat, movement, stamina, utility]
sourceRefs: [src/ServerStorage/Modules/Other/Helpful.lua]
lastReviewed: 2026-11-23
---

# Helpful

Server-side combat and movement helper module. Central utility bag for stamina/cost management, combat-state gates, damage/crit calculations, weapon swapping, global speed multipliers, ragdoll handling, and the flow-bonus store.

## Overview

`Helpful` is the primary server-side utility module that bridges combat and movement systems. It owns:

- **Stamina/cost management** — `ManageStamina`, `ManageCosts`, `RefundStamina`, `ManageMana`; charges flat costs from `MovementData.Data` and restarts the regen clock on every successful spend via `BumpStamTimer`.
- **Combat-state gates** — `CheckForAttributes` (positional boolean list gating actions on combat attributes), `CheckForStatus` (defensive resolution: block/parry/dodge/hypr-armour/super-armour with `PassiveManger.DefensivePassive` hook), `EnsureCombatStates` (initializes combat attribute defaults).
- **Damage & crit** — `DamageDealer` (applies damage or knocks down with END-scaled downtime), `CalculateCrit` (DEX-scaling crit chance formula).
- **Weapon swap** — `ChangeWeapon` (handles model cloning, welding, animation cleanup; `preserveState` flag for mid-combat utility swaps).
- **Global speed multipliers** — multiplicative mod store (`GlobalMultMods`) with `ApplyGlobalMult`/`RemoveGlobalMult`/`ClearGlobalMults`, synced to NPC `Flow` objects.
- **Flow bonuses** — per-character `FlowBonuses` table for movement speed bonuses.
- **Positional checks** — `CheckInFront` / `CheckBehind` for directional defence logic.

Key architectural role: MovementServer, CombatHelper, HitService, BlockModule, and PassiveManger all depend on Helpful for core gating and state logic. The client mirrors stamina pre-checks in `ClientHelpfull.CheckStamina`.

## Dependencies

### Required Modules
- `ReplicatedStorage.Modules.Movement.Data` — Movement data tables (stamina costs, jump height, etc.)
- `ServerStorage.Modules.ServerTypes` — `StatusCheckOptions` type definition
- `ServerStorage.Modules.Combat.Data.CombatData` — Combat data tables (Welds, anim tracks, AP frames, etc.)
- `ServerStorage.Modules.Dictionaries.SkillInfo` — Skill definitions for stamina costs
- `ServerStorage.Modules.Combat.IntentService` — Attacker intent for defensive passive hook
- `ServerStorage.Modules.Other.BlockModule` — Lazy-required (breaks Helpful ↔ BlockModule ↔ PassiveManger cycle)
- `ServerStorage.Modules.Combat.PassiveManger` — Lazy-required (defensive passive resolution hook)
- `ServerStorage.Modules.Objects.npc` — Lazy-required (NPC Flow object sync for global speed mult)
- `ReplicatedStorage.Modules.Movement.Ultils.Speed` — Mobility calculations for `ResetMobility`

### Roblox Services
- `Players`
- `ReplicatedStorage`
- `ServerStorage`

### Remotes
- `ReplicatedStorage.Events.Stamina` — `FireClient` on insufficient stamina (client warning only; server charge still runs)

### Assets
- `ReplicatedStorage.Models.Weapons` — Weapon models for cloning during swap
- `ReplicatedStorage.Welds.Weapons` — Weld templates for weapon attachment

### Lazy Dependencies (Cycle Breakers)
- **BlockModule** — Top-level require would load half-initialized BlockModule because BlockModule top-level requires PassiveManger which top-level requires Helpful.
- **PassiveManger** — Top-level require would create hard cycle (BlockModule → PassiveManger → Helpful).
- **npc** — Only used for NPC Flow object sync in `SetGlobalSpeedMult`; `pcall` guarded.

## Function Reference

### DamageDealer
```lua
function module.DamageDealer(char: Model, damage: number)
```

**Purpose:** Applies damage to a character's humanoid. If damage would kill, instead sets health to 1, triggers knockdown ragdoll with END-scaled downtime, and sets `Downed`/`DownExpire` attributes.

**Parameters:**
- `char` (Model) — Target character
- `damage` (number) — Damage amount to apply

**Execution Flow:**
1. Find Humanoid in character; early return if missing
2. If `hum.Health > damage`: call `hum:TakeDamage(damage)` and return
3. Otherwise (lethal damage):
   - Set `hum.Health = 1`
   - Read `END` attribute (default 1)
   - Calculate `downtime = MaxdownTime - (Reduction_Range * (END / (END + K_Time)))`
   - Call `module.Ragdoll(char, downtime)`
   - Set `Downed = true`, `DownExpire = tick() + downtime`
   - Schedule `task.delay(downtime, ...)` to clear `Downed`

**Logic & Calculations:**
- Downtime formula: `MaxdownTime (22) - Reduction_Range (2) * (END / (END + K_Time (15)))`
- Higher END = shorter downtime, asymptotically approaching `MaxdownTime - Reduction_Range = 20s`

**Returns:** None

**Dependencies:** `module.Ragdoll`

**Side Effects:**
- Modifies `Humanoid.Health`
- Sets attributes: `Downed`, `DownExpire`, `IsRagdoll`, `RagdollExpire`, `Iframes`
- Spawns async task for ragdoll duration + iframe window

**Edge Cases:**
- Missing Humanoid → early return
- `END` attribute missing → defaults to 1
- Already ragdolled → `Ragdoll` early-returns (guard in `Ragdoll`)

---

### ChangeWeapon
```lua
function module.ChangeWeapon(plr: Player, char: Model, torso: BasePart, preserveState: boolean?): boolean
```

**Purpose:** Swaps the character's equipped weapon model. Handles welding, animation cleanup, and combat state reset. The `preserveState` flag (used by Time Mode1 R) allows mid-combat utility swaps without resetting swing/stun/mode attributes.

**Parameters:**
- `plr` (Player) — Player instance (for weld table key)
- `char` (Model) — Character
- `torso` (BasePart) — Torso for weld Part0
- `preserveState` (boolean?) — If true, skips attack/swing/stun/Mode1/Mode2/Combo reset; only clears ragdoll/blocking/dodging/sprinting

**Execution Flow:**
1. Gate via `CheckForAttributes`:
   - When `preserveState=true`: skips attack/swing/stun checks (caller owns them)
   - Always gates: ragdoll, blocking, dodging, sprinting, EXSprint
   - Returns `false` if gate fails
2. On gate pass:
   - Set `Equipped = false`
   - If not `preserveState`: reset `Combo=1`, `Stunned=false`, `Swing=false`, `Attacking=false`, `Mode1=false`, `Mode2=false`
   - Always clear: `IsBlocking`, `HoldingBlock`, `Parrying`, `Sprinting`
3. Clone weapon model from `WeaponsModels[currentWeapon]`
4. Parent to character; handle `SecondWeapon` weld if present
5. Create idle weld from `WeaponsWeld[currentWeapon].IdleWeaponWeld`; store in `Combat_Data.Welds[plr]`
6. Stop all equip/idle/unequip/blocking animation tracks
7. Set `EquipDebounce[plr] = false`
8. Return `true`

**Logic & Calculations:**
- `CheckForAttributes` call with positional booleans mirrors gate semantics
- `preserveState` alters which combat attributes are reset vs preserved

**Returns:** `boolean` — `true` on successful swap, `false` if gated

**Dependencies:** `module.CheckForAttributes`, `Combat_Data` tables (Welds, anim tracks, EquipDebounce), `ReplicatedStorage.Models.Weapons`, `ReplicatedStorage.Welds.Weapons`

**Side Effects:**
- Creates/destroys weapon model instances
- Modifies welds in `Combat_Data.Welds`
- Stops animation tracks
- Modifies character attributes (Equipped, Combo, Stunned, Swing, Attacking, Mode1, Mode2, IsBlocking, HoldingBlock, Parrying, Sprinting)

**Edge Cases:**
- `preserveState=true` → caller must handle anim stops, EquipDebounce, Equipped restore
- Missing `SecondWeapon` child → weld block skipped
- Weapon model not found in `WeaponsModels` → would error on `:clone()`

---

### CheckInFront
```lua
function module.CheckInFront(char: Model, enemyChar: Model): boolean
```

**Purpose:** Returns true if `char` is in front of `enemyChar` (within 90° cone of enemy's look vector).

**Parameters:**
- `char` (Model) — Attacker character
- `enemyChar` (Model) — Defender character

**Execution Flow:**
1. Get both HumanoidRootParts
2. Compute `attackDirection = (char.HRP.Position - enemyHRP.Position).Unit`
3. Get `frontDirection = enemyHRP.CFrame.LookVector`
4. Return `math.acos(attackDirection:Dot(frontDirection)) < math.rad(90)`

**Returns:** `boolean` — true if attacker is in front 90° cone

**Dependencies:** None

**Side Effects:** Prints "infront"/"Not infront" to output

---

### CheckBehind
```lua
function module.CheckBehind(char: Model, enemyChar: Model): boolean
```

**Purpose:** Returns true if `char` is behind `enemyChar` (within 90° cone of enemy's negative look vector).

**Parameters:**
- `char` (Model) — Attacker character
- `enemyChar` (Model) — Defender character

**Execution Flow:**
1. Get both HumanoidRootParts
2. Compute `attackDirection = (char.HRP.Position - enemyHRP.Position).Unit`
3. Get `backDirection = -enemyHRP.CFrame.LookVector`
4. Return `math.acos(attackDirection:Dot(backDirection)) < math.rad(90)`

**Returns:** `boolean` — true if attacker is behind 90° cone

**Dependencies:** None

**Side Effects:** Prints "behind"/"Not behind" to output

---

### ResetMobility
```lua
function module.ResetMobility(char: Model)
```

**Purpose:** Recalculates and reapplies WalkSpeed based on AGL, per-action multiplier, flow bonus, and global speed mult. Also restores JumpHeight to default. Centralizes mobility after combat/block/parry/stun state changes.

**Parameters:**
- `char` (Model) — Character to reset

**Execution Flow:**
1. Require `Speed` utility module
2. Get `flowBonus = module.GetCharFlowBonus(char)`
3. Get `globalMult = SpeedMods.GetGlobalSpeedMult(char)`
4. Read `Sprinting` attribute to choose `sprintKey` ("SprintSpeed" vs "WalkSpeed") and `sprintAction` ("Sprint" vs "Walk")
5. Compute `hum.WalkSpeed = SpeedMods.GetMovementSpeed(char, sprintKey, sprintAction) * flowBonus * globalMult`
6. Set `hum.JumpHeight = MovementData.Data.JumpHeight` (default, no AGL/flow/globalMult on jump)

**Logic & Calculations:**
- WalkSpeed = base movement speed × flow bonus × global mult
- Combat/low penalties applied centrally in `SpeedMods.GetMobilityFactor` (-25% InCombat, -55% InCombat+IsLow); ResetMobility does NOT apply local penalty to avoid double-stack
- JumpHeight explicitly set to default (restore path after block/parry/combat set JumpHeight=0)

**Returns:** None

**Dependencies:** `module.GetCharFlowBonus`, `ReplicatedStorage.Modules.Movement.Ultils.Speed`, `ReplicatedStorage.Modules.Movement.Data`

**Side Effects:**
- Modifies `Humanoid.WalkSpeed`
- Modifies `Humanoid.JumpHeight`

**Edge Cases:**
- Missing Humanoid → early return
- Missing attributes → defaults used

---

### GetGlobalSpeedMult
```lua
function module.GetGlobalSpeedMult(char: Model): number
```

**Purpose:** Returns the current effective global speed multiplier for a character.

**Parameters:**
- `char` (Model)

**Returns:** `number` — Effective multiplier (product of all active mods)

**Dependencies:** `ReplicatedStorage.Modules.Movement.Ultils.Speed.GetGlobalSpeedMult`

---

### SetGlobalSpeedMult
```lua
function module.SetGlobalSpeedMult(char: Model, mult: number)
```

**Purpose:** Sets the character's `GlobalSpeedMult` attribute and mirrors to NPC Flow object for immediate heartbeat lerp.

**Parameters:**
- `char` (Model)
- `mult` (number) — New effective multiplier

**Execution Flow:**
1. Set `char:SetAttribute("GlobalSpeedMult", mult)`
2. Try require `ServerStorage.Modules.Objects.npc`
3. If NPC object exists with `MovementObj.Flow`, set `Flow.GlobalSpeedMult = mult`

**Side Effects:**
- Sets `GlobalSpeedMult` attribute
- Modifies NPC Flow object if applicable

---

### ApplyGlobalMult
```lua
function module.ApplyGlobalMult(char: Model, key: string, mult: number)
```

**Purpose:** Adds/updates a named multiplicative modifier in the character's mod store and recalculates effective multiplier.

**Parameters:**
- `char` (Model)
- `key` (string) — Modifier name (e.g., "astral", "swing", "parry", "block")
- `mult` (number) — Multiplier value

**Execution Flow:**
1. Initialize `GlobalMultMods[char]` if nil
2. Set `GlobalMultMods[char][key] = mult`
3. Compute product of all values in table
4. Call `SetGlobalSpeedMult(char, eff)`

**Returns:** None

**Dependencies:** `module.SetGlobalSpeedMult`

**Side Effects:** Modifies `GlobalMultMods` table, calls `SetGlobalSpeedMult`

---

### RemoveGlobalMult
```lua
function module.RemoveGlobalMult(char: Model, key: string)
```

**Purpose:** Removes a named modifier and recalculates effective multiplier. Includes diagnostic logging for "astral" key removal.

**Parameters:**
- `char` (Model)
- `key` (string) — Modifier name to remove

**Execution Flow:**
1. Early return if no mods table
2. If `key == "astral"`: print diagnostic with traceback, Mode1/Mode2/MF attributes
3. Set `mods[key] = nil`
4. Recompute product, call `SetGlobalSpeedMult(char, eff)`
5. Clean up empty table

**Returns:** None

**Dependencies:** `module.SetGlobalSpeedMult`

**Side Effects:** Modifies `GlobalMultMods`, calls `SetGlobalSpeedMult`, diagnostic print for "astral"

---

### ClearGlobalMults
```lua
function module.ClearGlobalMults(char: Model)
```

**Purpose:** Clears all global multipliers for a character, resetting to 1.

**Parameters:**
- `char` (Model)

**Returns:** None

**Dependencies:** `module.SetGlobalSpeedMult`

**Side Effects:** Clears `GlobalMultMods[char]`, calls `SetGlobalSpeedMult(char, 1)`

---

### EnsureCombatStates
```lua
function module.EnsureCombatStates(char: Model)
```

**Purpose:** Initializes combat-state attributes to default `false` if nil. Safe to call multiple times (only-if-nil writes). Called from player setup and `npc.new`.

**Parameters:**
- `char` (Model)

**Execution Flow:** For each of `HyprArmour`, `SuperArmour`, `Casting`, `TrueStun`, `TrueRagdoll`, `FightingMomentum`: if attribute is nil, set to `false`.

**Returns:** None

**Side Effects:** Sets attributes on character

**Edge Cases:** Nil character → early return

---

### CheckForStatus
```lua
function module.CheckForStatus(
    eChar: Model,      -- defender
    char: Model,       -- attacker
    npc: any?,         -- attacker NPC identifier (or Player)
    blockingDamage: number,
    hitPos: Vector3,
    opts: StatusCheckOptions?
): (boolean, string)
```

**Purpose:** Resolves defensive layers on a hit (HyprParry → Parry → APParry → Block → Dodge → HyprArmour → SuperArmour). Returns `(stop, Result)` where `stop=true` means a defence triggered. Fires `PassiveManger.DefensivePassive` hook on defence resolution.

**Parameters:**
- `eChar` (Model) — Defender character
- `char` (Model) — Attacker character
- `npc` (any?) — Attacker NPC identifier or Player
- `blockingDamage` (number) — Damage amount for block calculation
- `hitPos` (Vector3) — Hit position for directional checks
- `opts` (StatusCheckOptions?) — Optional table to enable/disable specific defences (defaults all true)

**StatusCheckOptions fields (all default true):**
- `CheckBlocking`
- `CheckParrying`
- `CheckDodging`
- `CheckHyprParry`
- `CheckHyprArmour`
- `CheckSuperArmour`

**Execution Flow:**
1. Normalize `opts` (legacy positional-bool callers tolerated)
2. Early return `(true, "HitLanded")` if defender dead or has `Iframes`
3. Evaluate defences in priority order (stop on first match):
   - **HyprParry** → `BlockingModule().HyprParrying`
   - **Parry** → `BlockingModule().Parrying`
   - **APParry** (auto-parry window) → `BlockingModule().APParrying` if `Combat_Data.APFrames[defender]` active
   - **Block** (requires `IsBlocking` + `CheckInFront`) → `BlockingModule().Blocking`
   - **Dodge** → `BlockingModule().Dodging` or "Dodged"
4. On any defence (`stop=true`): fire `Passive().DefensivePassive(attacker, defender, Result, blockingDamage, IntentService.GetIntent(attacker, npc))`
5. **Armour** (evaluated last so harder reads win):
   - HyprArmour → returns `(true, "HyprArmoured")` (persists, doesn't consume)
   - SuperArmour → consumes (`SuperArmour=false`), returns `(true, "SuperArmoured")`
6. Return `(stop, Result)` — caller applies DamageDealer on these results, skips Stun call

**Logic & Calculations:**
- Defence priority: HyprParry > Parry > APParry > Block > Dodge > HyprArmour > SuperArmour
- `CheckForParrying` gate covers both manual Parry and APParry
- `CheckHyprArmour=false` pierces both armours (cascade)
- SuperArmour is single-charge (consumed); HyprArmour persists until window clears

**Returns:** `(boolean, string)` — `(stop, Result)` where Result ∈ {"HitLanded", "HyprParry", "Parry", "APParry", "Blocked", "Dodged", "HyprArmoured", "SuperArmoured"}

**Dependencies:** `BlockingModule()`, `Passive()`, `IntentService`, `Combat_Data.APFrames`, `module.CheckInFront`

**Side Effects:** Fires `PassiveManger.DefensivePassive` hook; may consume `SuperArmour` attribute

**Interactions:** Called by HitService, CombatHelper, skill hit handlers. Defence results determine whether DamageDealer/Stun apply.

---

### CheckForAttributes
```lua
function module.CheckForAttributes(
    char: Model,
    attack: boolean,
    swing: boolean,
    stun: boolean,
    ragdoll: boolean,
    equipped: boolean,
    blocking: boolean,
    Dodging: boolean,
    Sprinting: boolean,
    EXSprint: boolean,
    casting: boolean
): boolean
```

**Purpose:** Central combat-state gate. Returns `true` (stop/block action) if any gated attribute is truthy and its corresponding flag is true. **NEVER reorder the 11 params** — all callers pass positionally.

**Parameters:** 11 booleans (positional), each enabling a check:
1. `attack` — gates on `Attacking`
2. `swing` — gates on `Swing`
3. `stun` — gates on `Stunned`
4. `ragdoll` — gates on `IsRagdoll`
5. `equipped` — gates on `Equipped` (stops if NOT equipped)
6. `blocking` — gates on `IsBlocking`
7. `Dodging` — gates on `Dodging`
8. `Sprinting` — gates on `Sprinting`
9. `EXSprint` — gates on `IsEXSprinting`
10. `casting` — gates on `Casting` (append-only #11 for SlashStorm held-skill window)

**Execution Flow:** Reads all 10+1 attributes once, then evaluates each flag in sequence. Any match sets `stop=true`. Returns `stop`.

**Returns:** `boolean` — `true` = action blocked, `false` = action allowed

**Dependencies:** Character attributes

**Side Effects:** None (pure read)

**Edge Cases:**
- **FALL-THROUGH TRAP:** Unknown action name in `ManageStamina` falls through returning `Fail=false` (success = free action). Every costing action needs explicit branch.
- `casting` is append-only; existing callers pass 10 args (Luau allows missing trailing args = nil/false)

**Interactions:** Called by MovementServer, CombatHelper, weapon swap, skill casts. Client mirrors in `ClientHelpfull.CheckStamina`.

---

### CalculateCrit
```lua
function module.CalculateCrit(DEX_Points: number): boolean
```

**Purpose:** Rolls crit chance based on DEX points using exponential scaling formula.

**Parameters:**
- `DEX_Points` (number) — Character's DEX stat

**Logic & Calculations:**
- `CritChance = BaseCritRate + (MaxCritRate - BaseCritRate) * (1 - exp(-k * DEX_Points))`
- `BaseCritRate = 0.15` (15%), `MaxCritRate = 0.45` (45%), `k = 0.02`
- Result multiplied by 100 for percentage roll
- `math.random(1, 100) <= CritChance`

**Returns:** `boolean` — `true` on crit

**Dependencies:** None

**Side Effects:** `math.random` call

---

### Ragdoll
```lua
function module.Ragdoll(char: Model, ragdollTime: number)
```

**Purpose:** Applies timed ragdoll with iframe window. Synchronous guard prevents double-ragdoll in same frame.

**Parameters:**
- `char` (Model)
- `ragdollTime` (number) — Duration in seconds

**Execution Flow:**
1. If `IsRagdoll` already true → return
2. Set `IsRagdoll = true` (synchronous guard)
3. Spawn task:
   - Set `RagdollExpire = tick() + ragdollTime`
   - `task.wait(ragdollTime)`
   - Set `IsRagdoll = false`
   - Set `Iframes = true`
   - `task.wait(0.6)`
   - Set `Iframes = false`

**Returns:** None

**Dependencies:** None

**Side Effects:**
- Sets `IsRagdoll`, `RagdollExpire`, `Iframes` attributes
- Spawns async task

---

### BumpStamTimer (Local)
```lua
local function BumpStamTimer(char: Model)
```

**Purpose:** Delay-on-spend regen clock. Every successful stamina spend restarts the regen delay by setting `StopTime_Stam = os.clock()`. Failures (insufficient stamina) do NOT bump — rejected inputs cost nothing.

**Parameters:** `char` (Model)

**Side Effects:** Sets `StopTime_Stam` attribute (pcall guarded)

---

### ManageStamina
```lua
function module.ManageStamina(char: Model, action: string, skillName: string?): boolean
```

**Purpose:** Charges stamina cost for an action. Returns `Fail` (true = insufficient stamina). NPCs (no Player) pay no stamina costs — MF is their only resource.

**Parameters:**
- `char` (Model)
- `action` (string) — Action name: "Dodge", "Swing", "Skill", "Sprint", "EXSprint", "Block", "Parry", "DodgeRoll", "WallRun", "DoubleJump", "GroundBounce", "Dive"
- `skillName` (string?) — Required for "Skill" action

**Execution Flow:**
1. Get `Stamina` attribute
2. If no Player from character → return `false` (NPC free)
3. Match `action` to branch:
   - **Dodge** — cost 20
   - **Swing** — cost 2
   - **Skill** — cost from `SkillInfo.getSkill(skillName).StaminaCost` (default 0)
   - **Sprint** — cost from `MovementData.Data.SprintStaminaCost` per tick
   - **EXSprint** — cost from `MovementData.Data.EXSprintStaminaCost` per tick
   - **Block** — cost from `MovementData.Data.BlockStaminaCost` per tick
   - **Parry** — cost from `MovementData.Data.ParryStaminaCost` (one-time)
   - **DodgeRoll** — cost from `MovementData.Data.DodgeRollStaminaCost`
   - **WallRun** — cost from `MovementData.Data.WallRunStaminaCost` per tick
   - **DoubleJump** — cost from `MovementData.Data.DoubleJumpStaminaCost`
   - **GroundBounce** — cost from `MovementData.Data.GroundBounceStaminaCost`
   - **Dive** — cost from `MovementData.Data.DiveStaminaCost`
4. On success: deduct, `BumpStamTimer(char)`, print remaining stamina, return `false`
5. On fail: print warning, `StaminaEvent:FireClient(plr, 10)` if player, return `true`

**Logic & Calculations:** All costs are flat Data keys (old `explicitCost` param for variable-price actions removed 2026-11-01 with GroundBounce stamina cost).

**Returns:** `boolean` — `true` = failed (insufficient stamina), `false` = success

**Dependencies:** `MovementData.Data`, `SkillInfo`, `StaminaEvent`, `BumpStamTimer`

**Side Effects:**
- Modifies `Stamina` attribute
- Calls `BumpStamTimer` on success
- Fires `StaminaEvent` to client on failure

**Edge Cases:**
- **FALL-THROUGH TRAP:** Unknown action falls through returning `Fail=false` = FREE ACTION. Every costing action MUST have explicit branch.
- NPC path returns `false` immediately (no cost)

**Interactions:** Client pre-check mirror in `ClientHelpfull.CheckStamina`. Adding a stamina-costing action requires branch here AND client mirror.

---

### ManageCosts
```lua
function module.ManageCosts(char: Model, action: string, skillName: string?): boolean
```

**Purpose:** Unified cost gate for stamina + mana. Returns `true` if ANY cost fails (short-circuits: mana checked first, then stamina).

**Parameters:** Same as `ManageStamina`

**Execution Flow:**
1. If `action == "Skill"` and `skillName`:
   - Get skill data, check `ManaCost` via `ManageMana`
   - If mana fails → return `true`
2. Call `ManageStamina(char, action, skillName)`
3. Return stamina result

**Returns:** `boolean` — `true` = any cost failed, `false` = all costs paid

**Dependencies:** `module.ManageMana`, `module.ManageStamina`, `SkillInfo`

---

### ManageMana
```lua
function module.ManageMana(char: Model, cost: number): boolean
```

**Purpose:** Charges mana cost. Returns `true` on failure (insufficient mana). NPCs pay no mana.

**Parameters:**
- `char` (Model)
- `cost` (number) — Mana to deduct

**Execution Flow:**
1. If no Player → return `false` (NPC free)
2. Get `Mana` attribute
3. If `Mana >= cost`: deduct, return `false`
4. Else: return `true`

**Returns:** `boolean` — `true` = failed, `false` = success

**Dependencies:** Character attributes

---

### RefundStamina
```lua
function module.RefundStamina(char: Model, action: string, skillName: string?)
```

**Purpose:** Refunds stamina for an action (mirrors `ManageStamina` charges). Must match the charge exactly.

**Parameters:** Same as `ManageStamina`

**Execution Flow:** Matches action branches, adds cost back to `Stamina` attribute. No `BumpStamTimer` call (refund doesn't restart regen clock).

**Returns:** None

**Dependencies:** `MovementData.Data`, `SkillInfo`

**Side Effects:** Modifies `Stamina` attribute

**Edge Cases:** Must mirror `ManageStamina` branches exactly; mismatch = desync

---

### GetCharFlowBonus
```lua
function module.GetCharFlowBonus(char: Model): number
```

**Purpose:** Returns the character's current flow bonus multiplier (1.0 base + bonus).

**Parameters:** `char` (Model)

**Returns:** `number` — Flow bonus multiplier

**Dependencies:** `FlowBonuses` table

---

### SetCharFlowBonus
```lua
function module.SetCharFlowBonus(char: Model, bonus: number)
```

**Purpose:** Sets the character's flow bonus multiplier.

**Parameters:**
- `char` (Model)
- `bonus` (number) — Multiplier (e.g., 1.25)

**Returns:** None

**Side Effects:** Modifies `FlowBonuses[char]`

---

## Internal State & Constants

### Constants
- `k = 0.02` — DEX crit rate scaling drop-off rate
- `BaseCritRate = 0.15` — Base crit rate (15%)
- `MaxCritRate = 0.45` — Max crit rate from DEX (45%)
- `MaxdownTime = 22` — Base knockdown duration (seconds)
- `Reduction_Range = 2` — END scaling range for downtime reduction
- `K_Time = 15` — Half-life constant for END downtime formula

### Tables
- `FlowBonuses = {}` — `[char] = number` flow bonus multiplier
- `GlobalMultMods = {}` — `[char] = { [key] = mult }` multiplicative speed mods
- `Welds` — `Combat_Data.Welds` (player → weapon idle weld)
- `EquipAnims`, `UnEquipAnims`, `IdleAnims`, `BlockingAnims` — Animation track tables from `Combat_Data`
- `EquipDebounce` — `Combat_Data.EquipDebounce` (player → bool)
- `WeaponsWeld` — `ReplicatedStorage.Welds.Weapons` (weapon name → weld templates)

### Character Attributes (Read/Write)
**Read:**
- `Stamina`, `Mana` — Resource pools
- `END` — Endurance stat for downtime
- `Attacking`, `Swing`, `Stunned`, `Equipped`, `IsRagdoll`, `IsBlocking`, `Dodging`, `Sprinting`, `IsEXSprinting`, `Casting` — Combat state gates
- `HyprParry`, `Parrying`, `IsBlocking`, `Dodging`, `HyprArmour`, `SuperArmour` — Defence states
- `Iframes` — Invincibility frames
- `GlobalSpeedMult` — Effective speed multiplier
- `Downed`, `DownExpire`, `RagdollExpire` — Knockdown display
- `CurrentWeapon` — Equipped weapon name
- `Mode1`, `Mode2`, `Combo` — Combat mode/combo state
- `HoldingBlock`, `Parrying`, `IsEXSprinting` — Additional states

**Write:**
- `Stamina`, `Mana` — Modified by cost management
- `Equipped`, `Combo`, `Stunned`, `Swing`, `Attacking`, `Mode1`, `Mode2`, `IsBlocking`, `HoldingBlock`, `Parrying`, `Sprinting` — Modified by `ChangeWeapon`
- `IsRagdoll`, `Iframes`, `RagdollExpire`, `Downed`, `DownExpire` — Modified by `Ragdoll`/`DamageDealer`
- `GlobalSpeedMult` — Modified by `SetGlobalSpeedMult`
- `HyprArmour`, `SuperArmour`, `Casting`, `TrueStun`, `TrueRagdoll`, `FightingMomentum` — Initialized by `EnsureCombatStates`
- `SuperArmour` — Consumed by `CheckForStatus`
- `StopTime_Stam` — Set by `BumpStamTimer`

---

## Events & Lifecycle

### Async Tasks Spawned
- `Ragdoll` → `task.spawn` with `task.wait(ragdollTime)` + 0.6s iframe window
- `DamageDealer` (lethal) → `task.delay(downtime, ...)` to clear `Downed`
- `ManageStamina` → synchronous attribute writes; `BumpStamTimer` is synchronous pcall

### Attribute Replication
- `GlobalSpeedMult` set on character (replicates to client async); also mirrored to NPC Flow object immediately for server heartbeat lerp
- Combat state attributes replicate to clients for prediction/gating

---

## Important Behaviour & Maintenance Notes

### Positional Argument Dependency (CRITICAL)
**`CheckForAttributes` 11 params are positional.** Every caller passes booleans by position. **NEVER reorder.** The `casting` param (#11) is append-only for SlashStorm held-skill window; existing callers pass 10 args (missing = nil/false).

### Fall-Through Trap in ManageStamina
Unknown action name falls through returning `Fail=false` = **action is FREE**. Every stamina-costing action MUST have an explicit branch. When adding actions: add branch here AND client mirror in `ClientHelpfull.CheckStamina`.

### RefundStamina Must Mirror ManageStamina
Refund branches must exactly match charge branches. Mismatch = stamina desync. Refund does NOT call `BumpStamTimer` (doesn't restart regen clock).

### Lazy Require Cycle
Helpful ↔ BlockModule ↔ PassiveManger form a require triangle. Broken by lazy `BlockingModule()` and `Passive()` functions. Top-level requires would load half-initialized modules.

### Combat/low Speed Penalties Centralized
`ResetMobility` does NOT apply combat/low penalties locally. They are applied in `SpeedMods.GetMobilityFactor` (-25% InCombat, -55% InCombat+IsLow). Adding local penalty here would double-stack.

### JumpHeight Convention
`hum.JumpHeight = MovementData.Data.JumpHeight` is explicit restore path after block/parry/combat set `JumpHeight = 0`. Same convention as `StunHandlerV2`. Custom impulses (double jump, wall jump, etc.) scale through `GetJumpSpeed` separately.

### NPC Free Costs
NPCs (no Player from character) pay **zero** stamina/mana. MF is their only resource. `ManageStamina`/`ManageMana` early-return `false` for NPCs.

### Astral Mode2 Diagnostic
`RemoveGlobalMult` has diagnostic logging for `key == "astral"` (traceback, Mode1/Mode2/MF attributes) because the buff is applied by `Astral:Mode2Init` but removed from multiple places, any of which can fire while mode2 is still live.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Combat/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/Combat/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]]
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ServerStorage/Modules/Movement/MovementServer|MovementServer]]
- [[codebase/src/ReplicatedStorage/Modules/ClientHelpfull|ClientHelpfull]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|npc]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]]
- [[codebase/src/ReplicatedStorage/Events/Remotes#Stamina|Stamina (RemoteEvent)]]
- [[codebase/src/ServerStorage/Modules/Combat/Data/CombatData|CombatData]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]