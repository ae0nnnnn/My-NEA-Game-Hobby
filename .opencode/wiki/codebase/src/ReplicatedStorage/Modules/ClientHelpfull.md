---
title: ClientHelpfull
tags: [client, movement, stamina, prediction, replicatedstorage]
sourceRefs: [src/ReplicatedStorage/Modules/ClientHelpfull.lua]
lastReviewed: 2026-11-23
---

# ClientHelpfull

Client-side prediction mirror of `Helpful`'s pre-checks. Provides cheap local validation before firing remotes: `CheckStamina` (reserve-then-gate), `CheckCosts` (signed-delta pool validation), `CheckForAttributes`, `CheckInFront`. Returns `Fail` — `true` means "don't fire the remote".

## Overview

`ClientHelpfull` solves the replication latency problem: the server's real stamina/mana deductions replicate back to the client with a round-trip delay. A rapid input burst (e.g., jump chains) can outrun replication and cause the client to false-trip the server's cost gate. This module tracks `lastSeen` pool values and reserves `inFlight` pending spends so the client never requests an action the server can't afford.

Key invariant: `available = lastSeen - inFlight` is **always ≤ server's true pool**, so prediction is conservative.

Mirrors server logic in `Helpful`:
- `ManageStamina` ↔ `CheckStamina`
- `ManageCosts` ↔ `CheckCosts`
- `CheckForAttributes` (identical signature, append-only `casting` param)
- `CheckInFront` (identical)

## Dependencies

### Required Modules
- `ReplicatedStorage.Modules.Movement.Data` — Movement data tables (stamina costs)

### Roblox Services
- None (pure client-side attribute reads)

### Referenced By
- `src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client.lua` — Calls `CheckStamina` before firing skill remotes
- `src/StarterPlayer/StarterCharacterScripts/Animate.client.lua` — Calls `CheckStamina` for movement actions

### Mirrors
- `src/ServerStorage/Modules/Other/Helpful` — Server authority (stamina/mana costs, combat gates)

## Function Reference

### CheckInFront
```lua
function module.CheckInFront(char: Model, enemyChar: Model): boolean
```

**Purpose:** Returns true if `char` is in front of `enemyChar` (within 90° cone of enemy's look vector). Identical to `Helpful.CheckInFront`.

**Parameters:**
- `char` (Model) — Attacker character (local player)
- `enemyChar` (Model) — Target character

**Execution Flow:**
1. Get both HumanoidRootParts
2. Compute `attackDirection = (char.HRP.Position - enemyHRP.Position).Unit`
3. Get `frontDirection = enemyHRP.CFrame.LookVector`
4. Return `math.acos(attackDirection:Dot(frontDirection)) < math.rad(90)`

**Returns:** `boolean` — true if attacker is in front 90° cone

**Dependencies:** None

**Side Effects:** Prints "infront"/"Not infront" to output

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

**Purpose:** Client mirror of `Helpful.CheckForAttributes`. Gates actions on combat-state attributes. **Append-only #11 (`casting`)** — mirrors server's 11th param for SlashStorm held-skill window. **NEVER reorder the 10 existing params** — callers pass positionally.

**Parameters:** 11 booleans (positional), each enabling a check:
1. `attack` → `Attacking`
2. `swing` → `Swing`
3. `stun` → `Stunned`
4. `ragdoll` → `IsRagdoll`
5. `equipped` → `Equipped` (stops if NOT equipped)
6. `blocking` → `IsBlocking`
7. `Dodging` → `Dodging`
8. `Sprinting` → `Sprinting`
9. `EXSprint` → `IsEXSprinting`
10. `casting` → `Casting` (append-only for SlashStorm)

**Execution Flow:** Reads all 10+1 attributes once, evaluates each flag in sequence. Any match sets `stop=true`. Returns `stop`.

**Returns:** `boolean` — `true` = action blocked, `false` = action allowed

**Dependencies:** Character attributes (replicated from server)

**Side Effects:** None (pure read)

**Edge Cases:**
- Missing `casting` arg from older callers = `nil`/`false` (Luau trailing args)
- `casting` is append-only for Time Mode1 R / SlashStorm held-skill window

---

### CheckStamina
```lua
function module.CheckStamina(char: Model, action: string): boolean
```

**Purpose:** Validates stamina for an action using reserve-then-gate prediction. Returns `Fail` — `true` = insufficient predicted stamina (don't fire remote), `false` = OK to proceed.

**Parameters:**
- `char` (Model) — Local player's character
- `action` (string) — Action name: "ExSprint", "Dodge", "Swing", "DoubleJump", "Climb"

**Execution Flow:**
1. Read replicated `Stamina` attribute
2. If `lastSeenStamina[char] ~= Stamina` (replication landed): update `lastSeen`, reset `inFlightStamina[char] = 0`
3. Match `action` to branch:
   - **ExSprint** — drain = 5 (per-tick). Returns `false` if `Stamina >= 5`, else `true`. **No reservation** (continuous drain handled server-side).
   - **Dodge** — cost 20. Checks `available = lastSeen - inFlight`. If sufficient: reserve `inFlight += 20`, return `false`. Else return `true`.
   - **Swing** — cost 2. Same reserve logic.
   - **DoubleJump** — cost from `MovementData.Data.DoubleJumpStaminaCost` (15). Same reserve logic.
   - **Climb** — cost from `MovementData.Data.ClimbStaminaCost` (10). Same reserve logic.
4. Unknown action → falls through returning `false` (FREE). **FALL-THROUGH TRAP** — same as server.

**Logic & Calculations:**
- `available = lastSeenStamina[char] - (inFlightStamina[char] or 0)`
- Reserve on success: `inFlightStamina[char] = (inFlightStamina[char] or 0) + cost`
- On replication update (`lastSeen` changes): `inFlight` resets to 0

**Returns:** `boolean` — `true` = fail (don't fire), `false` = success (fire remote)

**Dependencies:** `MovementData.Data`, `lastSeenStamina`/`inFlightStamina` tables

**Side Effects:**
- Modifies `lastSeenStamina[char]` and `inFlightStamina[char]` weak tables
- Prints warning on dodge/climb failure

**Edge Cases:**
- **FALL-THROUGH TRAP:** Unknown action returns `false` = FREE. Every costing action MUST have explicit branch.
- Reservation amount MUST exactly match server's `Helpful.ManageStamina` charge, or `inFlight` drifts.
- `ExSprint` has no reservation (continuous per-tick drain; server validates each tick).

**Interactions:** Called by `Keybinds.client.lua` / `Animate.client.lua` before firing remotes. Server re-validates in `Helpful.ManageStamina`.

---

### CheckCosts
```lua
function module.CheckCosts(char: Model, skillData: table?): boolean
```

**Purpose:** Client prediction mirror of server `ManageCosts`. Validates signed deltas (stamina/mana/MF) against predicted pools and reserves on pass. Returns `true` on failure (don't fire), `false` on success.

**Parameters:**
- `char` (Model) — Local player's character
- `skillData` (table?) — Skill definition with `Costs` table: `{ Stamina?, Mana?, MF? }`

**Execution Flow:**
1. Early return `false` if no `skillData.Costs`
2. Read replicated `Stamina` and `Mana` attributes
3. Sync `lastSeen`/`inFlight` for both pools (reset `inFlight` on replication change)
4. Extract signed deltas:
   - `dStam = costs.Stamina or 0` → if > 0, negate (cost = negative delta)
   - `dMana = costs.Mana or 0` → if > 0, negate
   - `dMF = costs.MF or 0` → ignored for prediction (server clamps to max, punishes decay timer)
5. Validate: if `dStam < 0` and `availableStamina < -dStam` → return `true` (fail)
6. Validate: if `dMana < 0` and `availableMana < -dMana` → return `true` (fail)
7. Reserve: `inFlightStamina += -dStam`, `inFlightMana += -dMana`
8. Return `false` (success)

**Logic & Calculations:**
- Costs stored as positive numbers in `skillData.Costs`; converted to negative deltas for uniform validation
- MF gains never block prediction (server-side clamp + decay punishment)
- `available = lastSeen - inFlight` for each pool

**Returns:** `boolean` — `true` = any cost fails, `false` = all costs pass

**Dependencies:** `MovementData.Data` (for cost keys), `lastSeenStamina`/`inFlightStamina`/`lastSeenMana`/`inFlightMana`

**Side Effects:**
- Modifies `inFlightStamina[char]` and `inFlightMana[char]`

**Edge Cases:**
- Missing `Costs` table → free (no validation)
- MF cost/gaign ignored for prediction

---

## Internal State

### Weak Tables (GC-Safe)
```lua
local lastSeenStamina = setmetatable({}, { __mode = "k" })  -- [char] = last replicated Stamina
local inFlightStamina = setmetatable({}, { __mode = "k" })  -- [char] = reserved stamina not yet replicated
local lastSeenMana = setmetatable({}, { __mode = "k" })     -- [char] = last replicated Mana
local inFlightMana = setmetatable({}, { __mode = "k" })     -- [char] = reserved mana not yet replicated
```

- `__mode = "k"` allows character keys to be garbage-collected when character dies/despawns
- `lastSeen` updates on attribute replication; `inFlight` resets to 0 on sync
- `available = lastSeen - inFlight` is the predicted pool the client gates on

### Character Attributes (Read-Only, Replicated)
- `Stamina` — Current stamina pool
- `Mana` — Current mana pool
- `Attacking`, `Swing`, `Stunned`, `Equipped`, `IsRagdoll`, `IsBlocking`, `Dodging`, `Sprinting`, `IsEXSprinting`, `Casting` — Combat state gates

---

## Important Behaviour & Maintenance Notes

### Reserve Must Match Server Charge (CRITICAL)
`CheckStamina` reservation amounts **must exactly equal** `Helpful.ManageStamina` charges:
- Dodge: 20
- Swing: 2
- DoubleJump: `MovementData.Data.DoubleJumpStaminaCost` (15)
- Climb: `MovementData.Data.ClimbStaminaCost` (10)
- Skill: `SkillInfo.getSkill(skillName).StaminaCost`

Mismatch → `inFlight` drifts → prediction either double-charges (blocks valid actions) or under-charges (lets invalid actions through to server reject).

### FALL-THROUGH TRAP (Same as Server)
Unknown action in `CheckStamina` falls through returning `false` = **action reads as FREE**. Every costing action MUST have an explicit branch. When adding actions: add branch here AND server mirror in `Helpful.ManageStamina`.

### ExSprint Has No Reservation
`ExSprint` checks raw `Stamina >= 5` with no `inFlight` reserve. Continuous per-tick drain; server validates each tick in `ManageStamina`. This is intentional — reservation would over-reserve for a sustained action.

### CheckCosts Signed-Delta Convention
`skillData.Costs` stores positive costs; `CheckCosts` negates them for validation (`dStam = -cost`). This mirrors server `ManageCosts` which applies negative deltas to pools. MF gains (`dMF > 0`) are ignored for prediction — server clamps to max and punishes the decay timer instead.

### Weak Table Cleanup
`__mode = "k"` ensures tables don't leak memory when characters despawn. No manual cleanup needed.

### Positional Argument Parity
`CheckForAttributes` 11 params **must stay in sync** with `Helpful.CheckForAttributes`. The `casting` param (#11) is append-only for SlashStorm. Existing callers pass 10 args (missing = nil/false).

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful (Server)]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|MovementData]]
- [[codebase/src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client|Keybinds.client]]
- [[codebase/src/StarterPlayer/StarterCharacterScripts/Animate.client|Animate.client]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]