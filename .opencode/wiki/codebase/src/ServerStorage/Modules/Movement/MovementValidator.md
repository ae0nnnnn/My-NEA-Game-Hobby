---
title: MovementValidator
tags: [server, movement, validation, anti-exploit]
sourceRefs: [src/ServerStorage/Modules/Movement/MovementValidator.lua]
lastReviewed: 2026-12-06
---

## Overview

MovementValidator is the server-side gate that approves or rejects every client-fired `MovementEvent` action before [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] executes its branch for that action. `HandleMovementEvent` in MovementServer calls `Validator.Validate(plr, action, ...)` first; only on `true, "ok"` does the per-action execution branch run.

The module does not replicate the client movement simulation. Instead it keeps a per-player *mirror* of the authoritative server Humanoid:

- an air/ground flag plus `lastAirborneAt` / `lastLandedAt` stamps fed by `Humanoid.StateChanged`,
- an honest pre-touchdown fall speed pressed every airborne `Heartbeat` frame (a server mirror of the sampler in `Animate.client.lua`),
- per-action spacing stamps (`lastAction`), jump/climb usage counters, and the Astral Mode2 dodge charge bank.

Every rejection carries a reason string; the reason decides escalation through [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]]'s `ShouldKick` check:

| Reason | Meaning | Escalation (`KICK_REASONS`) |
|---|---|---|
| `"ok"` | approved | n/a |
| `"blocked"` | real state conflict that can also be a harmless client/server timing race | never kick |
| `"rate"` | per-action spacing or dodge charge bank exhausted | never kick |
| `"untracked"` | no state for this player (not tracked / character gone / no MovementObj) | never kick |
| `"spoof"` | provable exploit or farming (jump/climb pool overrun in combat, out-of-range FlowUpdate, impossible mid-dodge re-entry) | **only reason where `KICK_REASONS == true`** |
| `"pending_landing"` | GroundBounce remote beat the server's own `Landed` StateChanged — timing race, deferred for re-validation | never kick, never whiff-stamped |

`ShouldKick(reason)` is the single escalation decision point. Its only caller, MovementServer, currently emits a `[ANTI-CHEAT] ... illegal movement action` `warn` — there is no `Player:Kick()` anywhere in the source, so "kick policy" is a log escalation today (see [[#ShouldKick|ShouldKick]]).

## Dependencies

### Required modules (top level, load order matters)

- `ReplicatedStorage` (`RS`) and `RunService` services — `RunService.Heartbeat` powers the fall-speed sampler inside [[#Track|Track]].
- `RS.Modules.Movement.Objects.Movement` — `Movement.GetMovementObj(player)` resolves the player's `MovementObj`; `Validate` returns `"untracked"` if it is missing. See [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement]].
- `RS.Modules.ClientTypes` — type annotations only (`ClientTypes.MovementObj`), no runtime behaviour.
- `RS.Modules.Movement.Data` — `MovementData.Data` holds every tunable: cooldowns, pools, landing window, fall threshold, miss cooldown, debug flags. See [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement Data]].
- `RS.Modules.Movement.Ultils.Flow` — `FlowManager.Config.MaxFlowBonus` (currently `1.3`) bounds the `FlowUpdate` action. See [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|Flow]].

### Lazy / conditional dependency

- `RS.Modules.Skills.Movesets.Astral` — required inside `pcall` by [[#AstralDodgeCharges|AstralDodgeCharges]] only when `char.Element == "Astral"` and `char.Mode2` is set. Exposes `Astral.DodgeCharges` (currently `2`, defined in `Astral/Ultils.lua` CONFIG). A missing or failed moveset never takes the validator down: it returns `nil` and the classic fixed `RATES.Dodge` path applies.

### Remotes

The module never touches a remote directly. Action names arrive through `Events.Movement` (`MovementEvent: RemoteEvent`), which MovementServer connects to `HandleMovementEvent` and passes straight into `Validate`. Payload varargs (`...`) are forwarded untouched to [[#CheckAction|CheckAction]] (only `FlowUpdate` consumes one: its numeric value).

### Character attributes read (never written)

`Stunned`, `IsRagdoll`, `IsBlocking`, `Attacking` (global gates), `Element` + `Mode2` (Astral detection), `InCombat` (hard jump/climb pool caps), `Dodging` (DodgeCancel fallback when `MovementObj.IsActing` is not yet set).

### Callers (verified via usage search)

- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] — `Validate`, `ShouldKick`, `Track`, `Untrack`, `IsAirborne`, `ResetJumps`, `GetJumpsUsed`, `GetClimbsUsed`.
- `src/ServerStorage/Modules/Combat/CombatHelper.lua` — `WasRecentlyLanded` (landing-window M1 buffer lock in `LandingWindowLocksQueue`).

## Function Reference

### WasRecentlyAirborne

Local helper defined at line 110.

**Purpose:** Decide whether an action that legally requires being airborne (or recently airborne) may proceed, tolerating client/server landing-state divergence.

**Parameters:**
- `state` — the per-player mirror table (see [[#Internal State & Constants|Internal State & Constants]]).
- `char` — the player's character model.

**Execution Flow:**
1. `char:FindFirstChildOfClass("Humanoid")` — if `FloorMaterial == Enum.Material.Air`, return `true` (live floor check).
2. If `state.air` (the StateChanged mirror says airborne), return `true`.
3. HRP `AssemblyLinearVelocity.Y > 5` — fresh upward velocity means "just jumped", covering the server-state lag window on rapid double-jumps (same secondary check the old dodge code used).
4. Otherwise fall back to the grace window: `state.lastAirborneAt` exists and `os.clock() - state.lastAirborneAt < AIR_GRACE` (0.15 s).

**Logic & Calculations:** Four independent signals OR'd together: floor material, mirrored state, upward velocity (> 5 studs/s), and a 0.15 s grace after the last airborne state entry.

**Returns:** `boolean` — `true` if the player may be treated as airborne/recently airborne.

**Dependencies:** `AIR_GRACE`.

**Side Effects:** none (pure read).

**Edge Cases:** missing Humanoid or HRP skips that signal rather than erroring; `state.lastAirborneAt == 0` (never airborne) yields `os.clock() - 0`, which is far larger than `AIR_GRACE`, so it correctly reads `false`.

**Interactions:** used by the `Climb`, `WallRunStart`, `WallRunJump`, `DoubleJump`, `Dive`, and `LedgeHold` branches of [[#CheckAction|CheckAction]].

---

### AstralDodgeCharges

Local helper defined at line 133.

**Purpose:** Server mirror of Astral Mode2's double-dodge charge bank (user spec 2026-11-12). Returns the bank size when the character is an Astral Mode2 dodger, `nil` otherwise.

**Parameters:**
- `char` — character model; reads attributes `Element` and `Mode2`.

**Execution Flow:**
1. If `char:GetAttribute("Element") ~= "Astral"` or `Mode2` is falsy → return `nil`.
2. `pcall(require, RS.Modules.Skills.Movesets.Astral)` — wrap so a missing/client-only moveset never errors.
3. If the require succeeded, the result is a table, `moveset.DodgeCharges` is a number `>= 1` → return `math.floor(moveset.DodgeCharges)`.
4. Any other outcome → `nil`.

**Logic & Calculations:** Bank size comes from the moveset's exposed `DodgeCharges` (`Ut.CONFIG.DodgeCharges = 2` in `Astral/Ultils.lua`); floored to an integer.

**Returns:** `number?` — charge count (e.g. `2`), or `nil` meaning "not Astral Mode2 / moveset failed to load" so the caller uses the classic fixed `RATES.Dodge` spacing.

**Dependencies:** lazy `pcall` require of `RS.Modules.Skills.Movesets.Astral`.

**Side Effects:** none besides the lazy module require.

**Edge Cases:** never throws — every failure path returns `nil`.

**Interactions:** called from the `Dodge` rate gate and the accept/refund blocks of [[#Validate|Validate]], and from the mid-dodge branch of [[#CheckAction|CheckAction]].

---

### CheckAction

Local function defined at line 146 — the per-action gate table. Called only by [[#Validate|Validate]] after the rate gate passes.

**Purpose:** Hold every per-action state gate. Decides whether an action's claimed state matches the server's mirror of the character.

**Parameters:**
- `state` — per-player mirror (needs `air`, `jumpsUsed`, `climbsUsed`, `lastLandedAt`, `lastFallSpeed`, `lastBounceMissAt`).
- `char` — character model (attribute reads).
- `MovementObj: ClientTypes.MovementObj` — reads `MovementObj.IsActing` (live acting flags) and `MovementObj.States` (crouch/slide flags) and `MovementObj.InfoTable` (per-character free pools).
- `action` — action name string from the remote.
- `...` — varargs forwarded from the remote; only `FlowUpdate` consumes one.

**Execution Flow — global gates (run before any per-action branch):**
1. `Stunned` → `false, "blocked"`.
2. `IsRagdoll` → `false, "blocked"`.
3. `IsBlocking` → `false, "blocked"`.
4. `Attacking` and `action ~= "GroundBounce"` → `false, "blocked"`. GroundBounce is the deliberate exception (2026-11-03): the hold-to-swing loop keeps `Attacking` true through the landing frame, and this gate runs *before* the GroundBounce branch, so an air-M1's bounce would be rejected silently while fall damage still landed.

Local alias used by most branches: `dodging = acting.Dodging or acting.Diving` — a dive owns the rig exactly like a dash; `DoubleJump` is the deliberate exception (it is how a dive is cancelled).

**Logic & Calculations — per-action gates** (`blocked` = state conflict/race, `spoof` = provable):

| Action | Rejection conditions → reason |
|---|---|
| `SprintStart` | already `IsSprinting`/`IsEXSprinting`; or `Climbing`/`WallRunning`/`dodging`; or `states.IsCrouching` → `blocked`. Deliberately **no grounded check** (airborne sprint-start buffering is legitimate). |
| `SprintEnd` | neither `IsSprinting` nor `IsEXSprinting` → `blocked`. |
| `Climb` | `WallRunning` or `dodging` → `blocked`; not [[#WasRecentlyAirborne|WasRecentlyAirborne]] → `blocked`. If `InCombat`: `state.climbsUsed >= freeClimbs` (from `MovementObj.InfoTable.Climb.FreeClimbs`, else `MovementData.Data.MaxClimbsPerSet` = **3**) → `spoof`. |
| `ExSprintStart` | not `IsSprinting` or already `IsEXSprinting` → `blocked`. |
| `ExSprintEnd` | not `IsEXSprinting` → `blocked`. |
| `WallRunStart` | `WallRunning`/`Climbing`/`dodging` → `blocked`; not recently airborne → `blocked` (airborne mismatch on low wall runs is a race, not proof of a cheat). |
| `WallRunEnd` | not `WallRunning` → `blocked`. |
| `WallRunJump` | not `WallRunning` → `blocked`; not recently airborne → `blocked` (client tears the wall run down before the jump remote arrives; consistency check only, never kick). |
| `WallBounce` | `dodging` or `WallRunning` → `blocked` (bounce is a client-side kick off a wall; server only has to not block it). |
| `DoubleJump` | `Climbing`/`WallRunning`/**`Dodging` only** (a `Diving` flag must NOT block — double jump cancels dives) → `blocked`; not recently airborne → `blocked` (jump count is the hard gate). If `InCombat`: `state.jumpsUsed >= freeJumps` (`MovementObj.InfoTable.DoubleJump.FreeJumps`, else `MovementData.Data.DoubleJumps` = **2**) → `spoof`. Out-of-combat over-pool jumps are stamina-paid in MovementServer; the validator only enforces the combat ceiling. |
| `Dodge` | while `dodging`: if [[#AstralDodgeCharges|AstralDodgeCharges]] returns non-nil → `rate` (an honest second charge must never kick due to a frame/RTT race); otherwise → `spoof` (fixed 0.55 s cooldown makes mid-dodge re-entry impossible legitimately). |
| `Dive` | `dodging` → `blocked`; not recently airborne → `blocked`. |
| `GroundBounce` | see below — sequential, first hit wins. |
| `DodgeCancel` | not `dodging` and no `Dodging` attribute → `blocked` (attribute fallback for pre-flag-set frames). |
| `CrouchStart` | `states.IsCrouching` → `blocked`; `dodging`/`Climbing`/`WallRunning` → `blocked`. |
| `CrouchEnd` | not `states.IsCrouching` → `blocked`. |
| `SlideStart` | `states.ISSliding` → `blocked`; `dodging`/`Climbing`/`WallRunning` → `blocked`; not sprinting → `blocked`. |
| `SlideEnd` | not `states.ISSliding` → `blocked`. |
| `LedgeHold` | `Climbing` → `blocked`; not recently airborne → `blocked`. |
| `ReleaseLedge` | **always returns `true, "ok"` immediately** — harmless either way; only the 0.5 s rate limit applies. |
| `FlowUpdate` | `value = ...`; rejected as `spoof` unless it is a `number` with `1.0 <= value <= MAX_FLOW_BONUS + 0.01` (i.e. **1.0 – 1.31**). |
| anything else | **falls through every branch → `true, "ok"` (unvalidated)** — see [[#Important Behaviour & Maintenance Notes|Important Behaviour & Maintenance Notes]]. |

**GroundBounce branch — ordered checks (first match wins):**
1. **Miss cooldown:** `sinceMiss = os.clock() - state.lastBounceMissAt`; if `< MovementData.Data.GroundBounceMissCooldown` (**0.2 s**) → `blocked` with `"cooldown after miss (X.XXs left)"`. Retries inside the lockout never refresh the stamp.
2. **State conflict:** `acting.GroundBouncing` or `dodging` or `Climbing` or `WallRunning` → `blocked` (`"state conflict"`).
3. **Landing window:** rejected when there is no usable stamp, i.e. `not state.lastLandedAt` or `os.clock() - state.lastLandedAt > MovementData.Data.GroundBounceLandingWindow` (**0.3 s**):
   - if `state.air` → the remote beat the server's own `Landed` StateChanged (same millisecond, but after the network phase of the frame). Sets `pendingLanding = true`, reason string `"landing in flight (server still airborne) -- retrying"`. This branch never accepts anything itself — it only defers; a genuine mid-air spoof stays airborne on every retry and stays rejected.
   - else → `blocked`, `"outside server window (landed X.XXs ago)"` (prints `-1` when `lastLandedAt == 0`, i.e. never landed).
4. **Fall speed:** `state.lastFallSpeed < MovementData.Data.GroundBounceFallThreshold` (**60**) → `blocked`, `"server fall N < threshold 60"`.

If any `blockReason` was set: when `MovementData.Data.GroundBounceDebug` (currently `true`) it `warn`s `"[GroundBounce] server blocked <name>: <reason>"` (client said "fired", server disagreed — without this the block is invisible). Then returns `false, "pending_landing"` when the landing-race flag was set, otherwise `false, "blocked"`.

**Returns:** `boolean, string` — `true, "ok"` to approve; `false, <reason>` otherwise (see the reason table in [[#Overview|Overview]]).

**Dependencies:** [[#WasRecentlyAirborne|WasRecentlyAirborne]], [[#AstralDodgeCharges|AstralDodgeCharges]], `MovementData.Data`, `FlowManager.Config.MaxFlowBonus`.

**Side Effects:** none directly — it only reads; the whiff stamp and counters are applied by [[#Validate|Validate]] using its returned reason. The `GroundBounceDebug` `warn` is the only output.

**Edge Cases:**
- Unknown action names fall through to `true, "ok"` — no gate exists for them.
- `ReleaseLedge` short-circuits before any state check.
- `FlowUpdate` type-confusion (`nil`, string, boolean) is a `spoof`, not an error.
- GroundBounce on a never-landed player (`lastLandedAt == 0`) reads as "outside window"; if also airborne it becomes `pending_landing` instead.
- The `Attacking` exception means GroundBounce is the *only* action executable mid-attack at this layer; MovementServer's own GroundBounce branch re-checks hard disables (stun/ragdoll/blocking).

**Interactions:** called only from [[#Validate|Validate]]; mirrors client gates in `GroundBounce.lua` / `Dodge.lua` / `Keybinds`, and mirrors `MovementObj` flags that [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] writes after approval.

---

### Validate

Public entry point, line 328 — called by MovementServer's `HandleMovementEvent` for **every** incoming action before execution.

**Purpose:** Run the full gate pipeline: tracking check → rate/charge gate → [[#CheckAction|CheckAction]] state gates → bookkeeping (stamps, charge spend/refund, jump/climb counters).

**Parameters:**
- `player: Player` — the firing player.
- `action: string` — action name from the remote.
- `...` — varargs forwarded to `CheckAction` (only `FlowUpdate`'s numeric value is consumed).

**Execution Flow:**
1. `States[player]` missing → `false, "untracked"`.
2. `state.char` nil or not parented (respawn in progress) → `false, "untracked"`.
3. **Rate gate** (only if `RATES[action]` exists): `last = state.lastAction[action] or 0`.
   - `Dodge` special path: `astralMax = AstralDodgeCharges(char)`; sets `state._astralDodgeCharge = true/nil` (marks the accept block to spend). If astral: lazily init `state.dodgeCharges = astralMax`; if `dodgeCharges < astralMax` **and** `os.clock() - last >= DodgeCooldown` (**0.55 s**) → refill the bank to `astralMax` ("expiry of the last accepted dodge refills it"); if `dodgeCharges <= 0` → `false, "rate"`; otherwise a charge exists and the fixed spacing is bypassed entirely. Non-astral: `now - last < 0.55` → `false, "rate"`.
   - Every other action: `now - last < rate` → `false, "rate"` (values in [[#Internal State & Constants|Internal State & Constants]]).
4. `Movement.GetMovementObj(player)` nil → `false, "untracked"`.
5. `CheckAction(state, char, MovementObj, action, ...)` → `ok, reason`.
6. **On rejection:** GroundBounce whiff stamp — if `action == "GroundBounce"` and `reason ~= "pending_landing"` and not already inside the 0.2 s lockout, set `state.lastBounceMissAt = os.clock()` (anti-mash through the landing window; matches the client's stamp rule in `GroundBounce.Start`). `pending_landing` is deliberately *not* stamped — stamping it would poison MovementServer's deferred re-validation with the lockout so the retry could never pass. Returns `false, reason`.
7. **On approval:** `state.lastAction[action] = os.clock()`. Then:
   - `Dodge` on the astral path: spend exactly one charge (`max(0, dodgeCharges - 1)`), clear `_astralDodgeCharge`. Rejected attempts never reach this line, so they never consume.
   - `DodgeCancel`: if astral, refund **exactly one** charge clamped to the bank (`min(+1, astralMax)`); the refill window always stands (server never had the client's stamp-zeroing).
   - `DoubleJump`: `state.jumpsUsed += 1`.
   - `Climb`: `state.climbsUsed += 1`.

**Logic & Calculations:** spacing = per-action `RATES` minimum; Dodge = 2-charge bank with 0.55 s lazy refill; GroundBounce miss lockout 0.2 s; counters increment only on acceptance and reset to 0 on landing (see [[#Track|Track]]).

**Returns:** `true, "ok"` = the action is **valid and may execute**. `false, <reason>` = rejected; the reason string is what MovementServer logs/re-escalates. `"valid"` means only that this layer approved — MovementServer still runs its own stamina/attribute checks afterwards.

**Dependencies:** `States`, `RATES`, [[#CheckAction|CheckAction]], [[#AstralDodgeCharges|AstralDodgeCharges]], `Movement.GetMovementObj`, `MovementData.Data`.

**Side Effects:** mutates `state.lastAction`, `state.lastBounceMissAt`, `state.dodgeCharges`, `state._astralDodgeCharge`, `state.jumpsUsed`, `state.climbsUsed`. Indirectly triggers a `warn` when a GroundBounce rejection occurs while `GroundBounceDebug` is on (inside `CheckAction`).

**Edge Cases:**
- First-ever attempt of an action: `last = 0`, so `now - 0 >= rate` passes.
- Rate gate runs *before* the MovementObj lookup, so spacing stamps update only on paths that reach the accept block.
- Unknown actions have no `RATES` entry and no `CheckAction` branch: they skip both gates and are always approved.
- A character without `MovementObj` yields `"untracked"` — never a kick.

**Interactions:** sole caller is `HandleMovementEvent` in [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] (which then runs the per-action branch, or schedules a 0.05 s retry for `pending_landing`).

---

### ShouldKick

Public, line 423.

**Purpose:** The single escalation decision: which rejection reasons warrant anti-cheat escalation.

**Parameters:** `reason: string` — a reason returned by [[#Validate|Validate]].

**Execution Flow:** table lookup `KICK_REASONS[reason] == true`.

**Logic & Calculations:** `KICK_REASONS = { untracked = false, rate = false, blocked = false, spoof = true }`. `"pending_landing"` is not in the table at all → `nil == true` → `false`.

**Returns:** `boolean` — `true` only for `"spoof"`.

**Dependencies:** local `KICK_REASONS` constant.

**Side Effects:** none.

**Edge Cases:** unknown/nil reasons return `false` (fail-safe: no escalation).

**Interactions:** called in `HandleMovementEvent` of [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] immediately after a failed `Validate`. Despite the name, the current call site only `warn`s `"[ANTI-CHEAT] <name> illegal movement action: <action>"` — **no `Player:Kick()` exists in the source**, so today a `spoof` is logged, not acted upon.

---

### Track

Public, line 427 — creates the per-player mirror.

**Purpose:** Attach the Humanoid `StateChanged` mirror and the `Heartbeat` fall-speed sampler for a player's current character.

**Parameters:** `player: Player` — reads `player.Character` at call time.

**Execution Flow:**
1. Idempotent: if `States[player]` already exists → return.
2. No `player.Character` → return (no state created; every later `Validate` answers `"untracked"`).
3. No `Humanoid` in the character → return.
4. Build the state table (fields listed in [[#Internal State & Constants|Internal State & Constants]]).
5. Connect `hum.StateChanged` (see callback below) and `RunService.Heartbeat` (see callback below); store both connections on the state.
6. `States[player] = state`.

**Returns:** nothing. Absence of a state is itself the "untracked" signal.

**Side Effects:** creates two `RBXScriptConnection`s; populates `States`.

**Edge Cases:** silent no-op when character/Humanoid is missing (e.g. `PlayerAdded` firing mid-respawn) — MovementServer re-tracks on `CharacterAdded`.

**Interactions:** called by `OnPlayerAdded` and the `CharacterAdded` re-track in [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] (after an `Untrack`).

#### Track — StateChanged callback

Anonymous callback connected inside [[#Track|Track]].

**Purpose:** Mirror the authoritative Humanoid state into `state`.

**Execution Flow:**
- New state is `Freefall`, `Jumping`, or `Climbing` → `state.air = true`, `state.lastAirborneAt = os.clock()`.
- New state is `Landed` or `Running` → `state.air = false`; **reset `jumpsUsed = 0` and `climbsUsed = 0`** (each landing ends the jump/climb set); record `prevLandedAt`, set `state.lastLandedAt = os.clock()`.
- Fall speed capture: `fresh = state._lastAirborneDownSpeed > 0 and _lastAirborneDownSpeed or max(0, -HRP.AssemblyLinearVelocity.Y)`.
  - `fresh > 0` → `state.lastFallSpeed = fresh`.
  - `fresh == 0` and `(os.clock() - prevLandedAt) > GroundBounceLandingWindow` (0.3 s) → `state.lastFallSpeed = 0` (stale speed must not survive GettingUp/ragdoll re-entries).
  - `fresh == 0` *inside* the window → keep the previous value: `Landed -> Running` fires a frame or two after touchdown, by which time the sampler has reset and HRP velocity reads ~0 — zeroing there failed the threshold check for legal bounces.

**Logic & Calculations:** landing-window zero-clobber guard compares against the *previous* `lastLandedAt`, not the one just written.

**Side Effects:** writes `air`, `lastAirborneAt`, `lastLandedAt`, `jumpsUsed`, `climbsUsed`, `lastFallSpeed`.

**Edge Cases:** states other than the five listed (Ragdoll, GettingUp, ...) leave `air` untouched; the first-ever landing compares against `prevLandedAt = 0`, which always exceeds the window, so a zero `fresh` correctly clears `lastFallSpeed`.

#### Track — Heartbeat sampler callback

Anonymous callback connected inside [[#Track|Track]].

**Purpose:** Press the honest pre-touchdown fall speed every frame while airborne (server mirror of the `Animate.client.lua` detector).

**Execution Flow:** each `Heartbeat`, if `state.air` and an HRP exists → `state._lastAirborneDownSpeed = max(0, -HRP.AssemblyLinearVelocity.Y)`; otherwise set it to `0`.

**Logic & Calculations:** only downward velocity counts (negated Y clamped at 0); reset while grounded so the StateChanged handler can tell "fresh sample" from "no sample".

**Side Effects:** writes `state._lastAirborneDownSpeed` every frame per tracked player.

**Interactions:** consumed exclusively by the Landed branch of the StateChanged callback above.

---

### Untrack

Public, line 493.

**Purpose:** Tear down the mirror for a player.

**Parameters:** `player: Player`.

**Execution Flow:** look up `States[player]`; if present, disconnect `state.connection` and `state.samplerConn`, then `States[player] = nil`.

**Returns:** nothing; nil-safe (no state = no-op).

**Side Effects:** disconnects two connections; drops all per-player state (counters, stamps, charges).

**Interactions:** called on `CharacterAdded` (immediately before re-[[#Track|Track]]) and on `PlayerRemoving` in [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]].

---

### IsAirborne

Public, line 502.

**Purpose:** Expose the mirrored air flag to server branches that need authoritative air state.

**Parameters:** `player: Player`.

**Execution Flow:** `States[player]` and its `air` flag.

**Returns:** `boolean` — `true` when the mirror says airborne; `false` for untracked players (`state and state.air or false`).

**Side Effects:** none.

**Interactions:** MovementServer uses it for the **Dodge** air-vs-ground budget (line 378), **Dive** entry (line 605), and the dive landing-watch poll (line 644).

---

### ResetJumps

Public, line 507.

**Purpose:** Zero the double-jump counter without a landing (a new jump set starts).

**Parameters:** `player: Player`.

**Execution Flow:** if state exists → `state.jumpsUsed = 0`.

**Returns:** nothing; no-op when untracked.

**Side Effects:** mutates `state.jumpsUsed`.

**Interactions:** called by MovementServer's `WallRunStart` branch (wall runs restart the jump set).

---

### GetJumpsUsed

Public, line 514.

**Purpose:** Report how many double jumps the current set has consumed.

**Parameters:** `player: Player`.

**Returns:** `number` — `state.jumpsUsed`, or `0` when untracked.

**Interactions:** MovementServer's `DoubleJump` branch compares it against the free pool to decide whether a stamina charge is due (and warns `"[ANTI-CHEAT] ... Stamina Spoofing for DoubleJump"` if stamina is insufficient). The hard combat cap itself lives in [[#CheckAction|CheckAction]].

---

### GetClimbsUsed

Public, line 519.

**Purpose:** Report how many climbs the current set has consumed.

**Parameters:** `player: Player`.

**Returns:** `number` — `state.climbsUsed`, or `0` when untracked.

**Interactions:** MovementServer's `Climb` branch uses it for the same stamina-vs-free-pool decision (`"... Stamina Spoofing for Climb"`).

---

### WasRecentlyLanded

Public, line 524.

**Purpose:** Query the canonical landing stamp + recorded fall speed — feeds external landing-window gates.

**Parameters:** `player: Player`.

**Execution Flow:** no state or `state.lastLandedAt == 0` (never landed) → `false, 0`. Otherwise `inWindow = (os.clock() - state.lastLandedAt) <= GroundBounceLandingWindow` (**0.3 s**).

**Returns:** `(boolean, number)` — `inWindow` and `state.lastFallSpeed`. Note the fall speed is returned even when outside the window; only the boolean gates callers.

**Side Effects:** none.

**Edge Cases:** `lastLandedAt == 0` is explicitly treated as "never landed" (unlike the GroundBounce branch of `CheckAction`, where `0` is truthy and falls into the "outside window" branch).

**Interactions:** called by `LandingWindowLocksQueue` in `src/ServerStorage/Modules/Combat/CombatHelper.lua` — a player inside the window whose fall speed `>= GroundBounceFallThreshold` (60) must not buffer or drain M1s (the bounce owns that window).

---

### GetLastFallSpeed

Public, line 533.

**Purpose:** Expose the last recorded pre-touchdown fall speed.

**Parameters:** `player: Player`.

**Returns:** `number` — `state.lastFallSpeed`, or `0` when untracked.

**Side Effects:** none.

**Interactions:** exported, but a usage search found **no live call sites** — only comments in `GroundBounce.lua`'s header reference it (the actual bounce gate reads the value through [[#WasRecentlyLanded|WasRecentlyLanded]] and `CheckAction`'s internal `state.lastFallSpeed` read). Treat as an API reserved for the GroundBounce stamina-price/gate work described in those comments.

## Internal State & Constants

### `States` (module-level)

`setmetatable({}, { __mode = "k" })` — weak-keyed on Player objects, so a player object garbage-collected without `Untrack` cannot leak state. Normal lifecycle still goes through [[#Untrack|Untrack]].

### Per-player state table (created in [[#Track|Track]])

| Field | Meaning |
|---|---|
| `char` | character snapshot at Track time (respawns re-Track) |
| `lastAction` | `{ [actionName]: os.clock() }` accept stamps for rate gating |
| `air` | mirrored airborne flag |
| `jumpsUsed` / `climbsUsed` | current-set counters; reset to 0 on `Landed`/`Running` |
| `lastAirborneAt` | last transition into an air state (feeds the 0.15 s grace) |
| `lastLandedAt` | canonical landing stamp (`0` = never landed) |
| `lastFallSpeed` | last honest pre-touchdown fall speed (GroundBounce threshold gate) |
| `_lastAirborneDownSpeed` | per-frame sampler buffer (private) |
| `connection` / `samplerConn` | the two `RBXScriptConnection`s |
| `lastBounceMissAt` | **lazily created** — stamped by [[#Validate|Validate]] on a GroundBounce rejection (not for `pending_landing`) |
| `dodgeCharges` | **lazily created** — Astral Mode2 bank current count |
| `_astralDodgeCharge` | transient marker set during the rate gate, consumed on accept |

### Thresholds and timing windows

| Constant / Data key | Value | Role |
|---|---|---|
| `AIR_GRACE` | `0.15` s | landing-race grace after the last airborne state |
| `RATES.SprintStart` / `SprintEnd` | `0.1` s | spacing |
| `RATES.ExSprintStart` / `ExSprintEnd` | `0.4` s | spacing |
| `RATES.WallRunStart` | `0.2` s | spacing |
| `RATES.WallRunEnd` | `0.1` s | spacing |
| `RATES.WallRunJump` | `0.2` s | spacing |
| `RATES.WallBounce` | `Data.WallBounceCooldown` = `0.5` s | spacing |
| `RATES.DoubleJump` | `0.05` s | spacing |
| `RATES.Climb` | `0.3` s | spacing |
| `RATES.Dodge` | `Data.DodgeCooldown` = `0.55` s | fixed spacing (non-Astral); also the Astral bank refill window |
| `RATES.Dive` | `Data.DiveCooldown` = `0.55` s | spacing |
| `RATES.DodgeCancel` | `Data.DodgeCancelCooldown` = `0.5` s | spacing |
| `RATES.GroundBounce` | `0.4` s | spacing |
| `RATES.CrouchStart` / `CrouchEnd` / `SlideStart` / `SlideEnd` | `0.1` s each | spacing |
| `RATES.LedgeHold` / `ReleaseLedge` | `0.5` s each | spacing |
| `RATES.FlowUpdate` | `0.1` s | spacing |
| `KICK_REASONS` | `spoof = true`, all else `false` | escalation table for [[#ShouldKick|ShouldKick]] |
| `MAX_FLOW_BONUS` | `FlowManager.Config.MaxFlowBonus` = `1.3` | `FlowUpdate` upper bound (`+0.01` tolerance → 1.31) |
| `Data.GroundBounceLandingWindow` | `0.3` s | how long a landing stamp stays valid for a bounce |
| `Data.GroundBounceFallThreshold` | `60` | minimum mirrored fall speed to accept a bounce |
| `Data.GroundBounceMissCooldown` | `0.2` s | whiff lockout stamped on rejected bounces |
| `Data.GroundBounceDebug` | `true` | warns on every GroundBounce block |
| `Data.DoubleJumps` | `2` | default free double-jump pool |
| `Data.MaxClimbsPerSet` | `3` | default free climb pool |
| `Astral.DodgeCharges` | `2` | Astral Mode2 dodge charge bank size |

## Events & Lifecycle

- **Player join** — MovementServer's `OnPlayerAdded` calls `Validator.Track(plr)` immediately and connects `CharacterAdded`.
- **Respawn** — `CharacterAdded` runs `Validator.Untrack(plr)` then `Validator.Track(plr)`, so the mirror always points at the live character/Humanoid.
- **Player leave** — `Players.PlayerRemoving` calls `Validator.Untrack(plr)`, disconnecting both connections.
- **StateChanged connection** (per tracked player) — mirrors air/ground, landing stamp, jump/climb resets, fall-speed capture; see [[#Track — StateChanged callback|Track — StateChanged callback]].
- **Heartbeat sampler connection** (per tracked player) — presses the pre-touchdown fall speed every airborne frame; see [[#Track — Heartbeat sampler callback|Track — Heartbeat sampler callback]].
- **Remote dispatch** — `MovementEvent.OnServerEvent` → `HandleMovementEvent(plr, action, retriesLeft = 2, ...)`. On `pending_landing` with `retriesLeft > 0`, MovementServer does `task.delay(0.05, HandleMovementEvent, plr, action, retriesLeft - 1, ...)` — up to **2 retries, 0.05 s apart**, each re-running the *full* validation gate against the then-current landing stamp. A genuine mid-air spoof is still airborne on every retry and stays rejected.
- **GC** — the weak-keyed `States` table backstops `Untrack` for players whose Player object is collected.

## Important Behaviour & Maintenance Notes

- **Unknown actions run unvalidated.** `CheckAction` has no default rejection: an action name with no branch falls through to `true, "ok"`, and with no `RATES` entry it also skips the spacing gate. Adding an action requires **three** edits: a `RATES` entry (if it needs spam spacing), a `CheckAction` branch (gate on *server-mirrored* state; use `"blocked"` for landing/state races, `"spoof"` only for provable farming), and the MovementServer branch that executes it. Removing an action means dropping the branch + `RATES` entry + MovementServer branch and grepping the action name across the client remotes.
- **Spoof logging vs. KICK escalation.** `KICK_REASONS` decides what escalates, but the only consumer (`MovementServer` line 179) currently emits an `[ANTI-CHEAT] warn` — no `Player:Kick()` exists anywhere in the source. If real kicks are ever wanted, that call site is the single place to change; the reason taxonomy (`blocked`/`rate`/`untracked` never escalate) is designed so a kick addition only affects `spoof`.
- **`pending_landing` is a deferral, not an approval or a whiff.** It is never stamped into `lastBounceMissAt` (that would poison the 0.05 s retry with the 0.2 s lockout) and never kicks. The branch that produces it *accepts nothing itself* — acceptance on the retry still requires a real fresh landing stamp plus the 60 fall-speed threshold.
- **The `Attacking` gate skips GroundBounce.** The hold-to-swing loop keeps `Attacking` true through the landing frame; because that gate runs before the GroundBounce branch and `"blocked"` is silent, rejecting there used to leave the client bounced, the server unarmed, and fall damage landing anyway. The bounce re-checks real state conflicts (stun/ragdoll/block) in its own branch — attack/swing deliberately do not.
- **Whiff stamp semantics.** A rejected GroundBounce (any reason except `pending_landing`) stamps `lastBounceMissAt` *unless already inside* the 0.2 s lockout — rejections during cooling never refresh it, matching the client stamp in `GroundBounce.Start`.
- **The sampler and stamp MIRROR `Animate.client.lua`.** Change the client detector and this file must change too, or the two sides diverge and legitimate actions get blocked. Same for the GroundBounce window/threshold values, which live in `Movement/Data.lua`.
- **`GroundBounceDebug` (currently `true`) is the only visibility for non-spoof rejections** — `blocked`/`rate`/`untracked` are otherwise silent by design. The validator warns inside the GroundBounce branch; MovementServer additionally traces a GroundBounce rejection that happened *before* the branch (gate-level).
- **Astral Mode2 Dodge replaces spacing with a charge bank.** Bank refill is lazy on the last *accepted* dodge (server stamps at accept, client at Stop — the server can refill up to a stop earlier; the client gate binds honest play, the server bound stops chargeless iframe chaining). A mid-dodge second-charge race degrades to `"rate"` (never kick) only when the moveset is Astral; for every other element it stays a provable `"spoof"`. `DodgeCancel` refunds exactly one charge, clamped.
- **In-combat pools are hard caps (`spoof`); out-of-combat over-pool jumps/climbs are stamina-paid in MovementServer** — the validator only counts (`GetJumpsUsed`/`GetClimbsUsed`) and enforces the combat ceiling.
- **Deliberate non-checks:** `SprintStart` has no grounded check (airborne double-tap-W buffering is legitimate); `WallRunJump`/`WallBounce` are consistency-only, never kick; `ReleaseLedge` is rate-limited only.
- **`lastFallSpeed` zero-clobber guard:** inside the 0.3 s landing window a zero fresh sample is ignored so the `Landed -> Running` frame delay cannot erase a legal bounce's recorded fall speed; outside the window zeroing is required so stale speeds do not survive ragdoll/GettingUp re-entries.
- **`GetLastFallSpeed` has no live callers** (usage search found only header comments in `GroundBounce.lua`); `WasRecentlyLanded` is the live external accessor (CombatHelper's landing-window M1 lock).
- **Positional varargs are forwarded untouched** from the remote through `Validate` into `CheckAction`; only `FlowUpdate` reads one. MovementServer's `retriesLeft` is server-side only and never derived from client args.

## Related Pages

- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer]] — the only `Validate`/`ShouldKick` caller; executes approved actions and owns Track/Untrack lifecycle plus the `pending_landing` retry.
- `src/ServerStorage/Modules/Combat/CombatHelper.lua` — consumes `WasRecentlyLanded` for the landing-window M1 buffer lock.
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce|GroundBounce]] — client mechanic whose server gate, miss stamp, and window/threshold tuning this module mirrors.
- `src/StarterPlayer/StarterCharacterScripts/Animate.client.lua` — hosts the client fall-speed sampler this module mirrors; change both together.
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|Movement]] — `GetMovementObj` source of `IsActing`/`States`/`InfoTable` cross-checks.
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement Data]] — all tunable constants (cooldowns, pools, window/threshold, debug flags).
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|Flow]] — `MaxFlowBonus` bound for `FlowUpdate`.
- `src/ReplicatedStorage/Modules/Skills/Movesets/Astral/` — `DodgeCharges` bank size and the `pcall`-guarded lazy dependency.
