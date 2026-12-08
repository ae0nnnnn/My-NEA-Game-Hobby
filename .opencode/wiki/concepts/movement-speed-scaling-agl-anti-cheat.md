# Movement Speed Scaling, AGL and Anti-Cheat

Date: 2026-08-14
Status: Implemented 
Scope: AGL-driven speed scaling across all movement + jump actions, per-action speed multiplier attributes, flow-bonus server sync, rest mobility rework, M1 attack swing speed, server-side movement validator + false-kick hardening.

---

## 1. AGL → Speed Scaling (new module)

**File:** `src/ReplicatedStorage/Modules/Movement/Ultils/Speed.lua` (new)

AGL scales **movement + jump heights**, not combat/animation speed directly.

- **Diminishing sigmoid curve** (`CONFIG.AGL`): `Floor=1.0`, `Cap=2.5`, `K=0.06`, `Midpoint=40`, `TailStart=70`. Past `TailStart` the curve becomes a mild linear tail instead of flattening.
- **Normalized at base stat:** `AGLMult(AGL) = 1 + CONFIG.BonusReduction * (Curve(AGL) - Curve(BASE_AGL))`, `BASE_AGL = 10`, `BonusReduction = 0.85` (the raw curve bonus is applied at 85% — see §8a). So `Data.lua` speeds stay **byte-for-byte intact** at base stats, and every scaling site multiplies `Data.lua` values by `AGLMult * per-action mult`.
- **Per-action multipliers** read character attributes (`GetSpeedMult`):

| Action | Attribute |
|---|---|
| Walk / Sprint / ExSprint / WallRun / Crouch / Climb / Vault | `SpeedMultiplier` |
| Jump | `JumpSpeedMultiplier` |
| Dodge | `DodgeSpeedMultiplier` |
| Attack | `AttackSpeedMultiplier` |

Nothing sets these attributes yet — they are reserved hooks. Per-action combines **additively** with the global: `global + perAction - 1` (currently both default to 1, so the formula is inert until buffs exist).

- `GetMovementSpeed(char, dataKey, action)` → `Data.lua value * AGLMult * GetSpeedMult`.
- `GetJumpSpeed(char, dataKey)` → same but always uses the `Jump` multiplier.

### Wired into (Task 3)

Every site that used to read a raw `Data.lua` speed now goes through `SpeedMods`:

- `Flow.lua` `VerifyFlowStructure` / `StartSpeedLerp` — base walk speed is AGL/action-scaled.
- `Movement/init.lua` `StartFlow` — `BaseSpeed`/`CurrentSpeed`/`TargetSpeed` from `BaseWalkSpeed(MovementObj)`.
- `Sprinting.lua` — walk + all sprint/ExSprint/low-combat tiers.
- `Crouch.lua` — `CrouchSpeed` + stop-reset walk speed.
- `Wallrun.lua` — wall run speeds + wall jump powers (`WallJumpUp`/`Forward`/`Hop`).
- `DoubleJump.lua` — `DoubleJumpPower`/`Forward`.
- `MovementServer.server.lua` — vault boost (`VaultBoost`/`VaultUp`).
- `Animate.client.lua` — walk-anim `baseSpeed` and `ClimbMaxHeight`.

---

## 2. ResetMobility Rework (Task 1)

**File:** `src/ServerStorage/Modules/Other/Helpful.lua` (`ResetMobility`)

Now computes walk speed as `GetMovementSpeed(char, "WalkSpeed", "Walk") * flowBonus`, with a `0.5` penalty while in low-combat state. Sprint tier (when EX-sprinting) uses the sprint key instead. `BlockModule.lua`'s local copy was deleted and now delegates to `Helpful.ResetMobility` (lazy `require` to avoid the require cycle).

---

## 3. M1 Attack Swing Speed (Task 2)

**File:** `src/ServerStorage/Modules/Combat/CombatHelper.lua` (`Attack`)

During an M1 swing the humanoid is locked to a slow, stat-scaled "swing walk":

```
hum.WalkSpeed = 8 * AGLMult(AGL) * GetSpeedMult(char, "Attack") * flowBonus
hum.JumpHeight = 0
```

Rest mobility is restored by the existing `ResetMobility` calls in the attack cleanup/cancel paths.

---

## 4. Flow Bonus Server Sync

Flow state (`FlowBonus`) is **not replicated**; the client pushes it:

- `Flow.lua` Heartbeat loop fires `MovementEvent:FireServer("FlowUpdate", value)` — throttled to a rounded change `>= 0.01` or at least every `0.25s`. Guarded by `RunService:IsClient()` so the server never fires back.
- `Helpful.lua` stores it in `FlowBonuses[player]` (cleared on `PlayerRemoving`); `GetCharFlowBonus(char)` resolves players from the synced table, NPCs by lazy-requiring `npc` and reading `npcObj.MovementObj.Flow.FlowBonus` (default 1).
- `MovementServer.server.lua` handles `"FlowUpdate"` → `Helpful.SetFlowBonus`.
- Attributes replicate **server → client only**; the client flow value never hits attributes.

---

## 5. MovementValidator (server anti-cheat mirror)

**File:** `src/ServerStorage/Modules/Movement/MovementValidator.lua` (new)

Server-authoritative sanity checks for client-fired `MovementEvent` actions, without replicating the client's whole movement simulation:

- **State mirror:** tracks each player's airborne/grounded state + jump usage via `Humanoid.StateChanged` (`Freefall`/`Jumping`/`Climbing` → air; `Landed`/`Running` → ground + jump reset). Re-hooked on `PlayerAdded`/`CharacterAdded` (MovementServer).
- **Action rules** in `CheckAction` (see file for the current table): state-conflict prerequisites, `WasRecentlyAirborne` heuristics, hard constraints.
- **Rate limits** (`RATES`) per action — anything under the interval is silently dropped.
- **Track/Untrack/Validate/IsAirborne/ResetJumps/ShouldKick** API. `ResetJumps` is also called on `WallRunStart` (server mirror of the client's wall-run double-jump reset).

### Kick policy (see Decision Log: "Movement Anti-Cheat Kick Policy")

Only **provable** failures kick (`KICK_REASONS.spoof = true`):

- `DoubleJump` usage exceeds `Data.DoubleJumps` (hard count — server resets ≥ client resets, so legit play can't trip it).
- `FlowUpdate` value out of `[1.0, MaxFlowBonus + 0.01]`.
- `Dodge` while the dodge mirror is still active (unreachable legitimately: 0.55s client cooldown vs 0.25s mirror window; the rate limiter drops fast spam first).

Everything else — airborne/grounded heuristic mismatches, mirror conflicts, client/server races — is `blocked` (silently dropped, no kick).

### Server wiring

`MovementServer.server.lua` validates **first** (`Validate` → kick if `ShouldKick`), then handles each action: SprintStart/End + WallRunStart/End server mirrors (`IsActing` flags + attributes; wall-run start resets jumps), LedgeHold/ReleaseLedge preserved, CrouchStart sound + state, Dodge via shared `DodgeModule.CalculateDodgeSpeed` + server double-jump-bonus window + distance budget, `DoubleJump` stamps `LastTime = os.clock()` (matches client timebase), ExSprint stamina-managed, `FlowUpdate` stored. `ActiveDodges` tracked per player with a travel-distance budget (`DodgeDuration` window, `Buffer_distance = 10` cushion).

---

## 6. This Session's Fixes

### 6a. WallRunJump false kick (ordering bug)

**Root cause:** `Wallrun.Jump` fired `WallRunEnd` (via `InfoTable.Wallrun.Stop("Jump")`) **before** `ServerRequest("WallRunJump")`. Remotes deliver in order, so the server cleared its `WallRunning` mirror first, then `WallRunJump` hit `not acting.WallRunning` → `spoof` → **kick on every legitimate wall run jump** (deterministic, not Astral-specific).

**Fix:** reorder — `ServerRequest("WallRunJump")` fires before `Stop("Jump")`. Server now sees jump (mirror true) then teardown (mirror cleared). Jump physics still work — `InfoTable.Wallrun.Side`/`.Normal` aren't cleared by `StopWallRun`.

### 6b. WallRunJump vs DoubleJump clash (priority)

**Root cause:** `Animate.client.lua` space handler ran two independent `if`s. `Wallrun.Jump` clears `IsActing.WallRunning` **synchronously**, so the *second* `if` (`not WallRunning and IsInAir`) also fired `DoubleJump.Start` on the **same keypress** → competing `LinearVelocity`s + double-jump animation stacked on the wall hop. (`DoubleJump.Start`'s own `WallRunning` guard is ineffective because the flag is already cleared.)

**Fix:** second `if` → `elseif`. Wall run jump now owns the spacebar press.

### 6c. SprintStart false kick

**Root cause:** validator required `WasRecentlyGrounded` for `SprintStart`. The client legitimately starts sprinting **airborne** — `Sprinting.CanSprint` has no grounded gate, and the W double-tap fires in air (e.g. buffering a landing, or client/server landing divergence). The check was "provable exploit" by design but could never be provable → false `spoof` kick.

**Fix:** removed the grounded check entirely.

### 6d. NPC spawn mobility

**Root cause:** `npc.new` built the flow (`Movement.new`) at line 155, but `STAT_POINTS` (incl. AGL) were applied at line 179 — *after* the flow captured its base speed. NPCs were permanently locked to base walk speed.

**Fix:** after stats are applied, call `Helpful.ResetMobility(character)` and rebase `Flow.BaseSpeed/CurrentSpeed/TargetSpeed` to the AGL-scaled walk speed.

### 6e. Airborne-mismatch hardening

Downgraded the remaining airborne/grounded heuristic failures from `spoof` → `blocked`: `WallRunStart`, `WallRunJump` (mirror + airborne), `DoubleJump` (airborne), `LedgeHold`, `DodgeCancel`. The `WALLRUN_JUMP_GRACE`/`lastWallRunEndAt` scaffolding from an earlier iteration was removed as moot, along with the now-dead `WasRecentlyGrounded`/`GROUND_GRACE`/`lastGroundedAt`.

---

## 7. Movement Tweaks (Wall Run, Air Dodge, Momentum)

### 7a. Wall run check range 3 → 4.5 studs

`Data.lua` `WallRunCheckRange`. Wider trigger zone — easier wall-run picks from greater distance. Watch for catching unwanted walls while climbing near ledges.

### 7b. Wall run facing leniency (gentle fan)

New `Data.lua` `WallRunFacingLeniency = 0.4`. `WallChecker` now casts **4 rays**: the two original perpendicular side rays (exact facing, priority) plus one forward-leaning diagonal per side — `(sideDir + LookVector * 0.4).Unit` from an origin pushed forward `LookVector * (range * 0.5)`. At 0.4 the diagonal sits ~21.8° off perpendicular, so the player can stick slightly before fully facing the wall. Perpendicular rays win tie-breaks; the `abs(Normal.Y) < 0.2` gate and side tagging (−1/1) are unchanged.

### 7c. Air dodge camera pitch (up-only)

`Data.lua` `AirDodgeCamUpAngle` (degrees). The air-dodge launch direction tilts **up to this angle**, scaled by `math.max(0, -cam.CFrame.LookVector.Y)` — smooth 0→angle as the camera pitches up, never vertical; horizontal/down stays flat. Server/NPC air dodges have no camera (`workspace.CurrentCamera` is nil on server, and `Get3DMovement` returns `Vector3.zero` there) so they stay flat. The existing `gravityCounter` (≈37 up over the dodge window) already steepens the net arc, so the angle reads stronger in-game — tune via `AirDodgeCamUpAngle`/`DodgeDuration`. Dodging with a **downward** camera prints `[Dodge] ... -- dive mechanic fuse` — reserved hook for the planned dive mechanic.

**Later hardened (batch: 45° + diagnostics):** bumped `AirDodgeCamUpAngle` **25 → 45** (`math.tan(45°)=1`; at full pitch horizontal speed ≈ cos45 ≈ 71%). Camera is now read **fresh at dodge time** via `GetCamera()` = `workspace.CurrentCamera or workspace:FindFirstChildWhichIsA("Camera")` — the old require-time `cam` capture (`Dodge.lua:9`) was a stale-reference footgun. `Get3DMovement` is nil-guarded (returns `Vector3.zero` if no camera). A **diagnostic print fires on every air dodge** (client only): `[Dodge] AIR DODGE | isAir | cam | LookY | pitch deg` — if you see no prints, check Studio **Output** bottom-left filter → "All Messages" (it defaults to Errors/Warnings, which hides `print()`).

### 7d. AGL-scaled MaxMomentum (ceiling scales)

**Decision logged separately.** `Speed.lua` gains `GetMaxMomentum(char)` → `100 * AGLMult(AGL)` (nil-safe → 100; after the 15% reduction this reaches ~218 at AGL 99). Replaces the hardcoded `flow.MaxMomentum = 100` in `Flow.lua` `VerifyFlowStructure` and `Movement/init.lua` `StartFlow` (kills the `--- create the forumla based on AGL and skills and talents` TODO). The Heartbeat momentum multiplier is now **absolute-base** (`flow.Momentum / Config.BaseMomentum`, `BaseMomentum = 100`) instead of pool-relative, so the AGL-scaled pool actually raises the speed ceiling rather than just slowing the fill:

| AGL mult (reduced) | MaxMomentum | Full-pool speed bonus |
|---|---|---|
| 1.0 (base AGL 10) | 100 | +50% (unchanged) |
| 1.5 | 150 | +75% |
| 2.18 (AGL 99) | 218 | +109% |

All five momentum build sites (`Flow.lua` :140/:142/:302/:337/:433) already clamp against `flow.MaxMomentum` → honor the dynamic cap with no edits. Momentum bar UI (`StaminaBars`) and `Utils.GetFlowModifiers` normalize by `MaxMomentum` → unaffected.

---

## 8. Balance Pass — 15% Reduction, Soft Dodge AGL, Dodge AC Budget

### 8a. All AGL bonuses reduced 15%

`Speed.lua` `AGLMult` now applies `CONFIG.BonusReduction = 0.85` of the raw curve bonus. Since every scaling site goes through `AGLMult`, this uniformly reduces speeds, jumps, vault, crouch, climb height, M1 swing walk, and the momentum pool. Base AGL 10 still = 1.0 exactly (untouched).

**AGL 99 after reduction** (`AGLMult = 2.183`, was 2.392): Walk 34.9 · Sprint 69.9 · EX-Sprint 98.3 · EX-fallback 139.7 · WallRun 109.2 / EX 185.6 · WallJump up 180.1 / fwd 272.9 · DoubleJump 109.2 · Vault 76.4 · JumpHeight 15.7 · momentum pool 218 · M1 swing walk 17.5.

### 8b. Dodge AGL scaling (soft, quarter strength)

`Speed.lua` gains `GetDodgeSpeed`/`GetMaxDodgeSpeed` = `Data value × (1 + CONFIG.DodgeAGLStrength × (AGLMult(AGL) − 1)) × GetSpeedMult(char, "Dodge")` with `DodgeAGLStrength = 0.25`. `Dodge.lua` `CalculateDodgeSpeed` now reads them — which also activates the previously-dead `Dodge → DodgeSpeedMultiplier` attribute mapping. Client and `MovementServer` share this function, so the validation budget stays in lockstep with the actual dodge speed.

**AGL 99:** dodge 75 → **97.2** (air 87.5), cap 120 → 155.5 (never binds). Intentionally the weakest AGL scaling — dodge is a burst tool, not a stat-scaled cruise.

### 8c. Dodge anti-cheat budget is now AGL/flow-aware

**Bug:** `MovementServer` expected dodge travel = static dodge speed × window (28.75-stud budget at base). The server's 0.25s measurement window starts at remote receipt, but the client's `LinearVelocity` runs on its own clock — under latency the window outlasts the burst, so at high AGL mid-combo the character coasts the tail of the window at `clampedSpeed ≤ TargetSpeed × 1.5` (AGL-scaled). AGL 99 + combo blew past the budget → false **"Dodge Speed Validation Failure"** kick.

**Fix:** the budget now uses `expectedSpeed = max(dodgeSpeed, ExSprintFallbackSpeed × AGLMult × 1.5)` — the fastest speed the character can legitimately sustain (the flow clamp is `Config.MaxFlowBonus = 1.5`). At AGL 99 that's a ~52.4-stud window + gravity + 10 buffer. Cannot false-positive on legit play; still catches real dodge-speed hacks.

---

## 9. Batch: 45° Dodge Pitch, Declarable Free Jumps, IsLow Centralization

### 9a. Free double-jump pool is now declarable

`MovementObj.InfoTable.DoubleJump` gains `FreeJumps = Data.DoubleJumps` (talents write this to grant extra free air jumps). `DoubleJump.Start` gates on `info.FreeJumps`. The server mirror (`MovementValidator`) reads the **per-character** pool from the MovementObj instead of the old module-level `DOUBLE_JUMPS` constant, so talent-granted pools are enforced identically client and server.

### 9b. Jumps past the free pool cost stamina (out of combat)

- `Data.lua` `DoubleJumpStaminaCost = 15`.
- Client pre-check in `Animate.client.lua` (spacebar): past the free pool → `ClientHelpfull.CheckStamina(char, "DoubleJump")` blocks the jump visual if stamina is short.
- Server authority in `MovementServer`'s `DoubleJump` case: `Validator.GetJumpsUsed(plr) >= freeJumps` → `Helpful.ManageStamina(char, "DoubleJump")`; fail → kick **"Stamina Spoofing for DoubleJump"** (same pattern as Dodge).
- `ManageStamina`/`CheckStamina` both read `Data.DoubleJumpStaminaCost` (single source of truth, unlike the hardcoded dodge costs).

### 9c. In combat: hard cap at the free pool

`MovementValidator` DoubleJump case: when `char:GetAttribute("InCombat")`, `jumpsUsed >= freeJumps` → **spoof kick**. No stamina-purchased jumps in combat. (Combat flag set by `BlockModule`; free pool still resets on landing.)

### 9d. IsLow + InCombat penalty centralized (×0.65, all actions)

**Decision:** reduce **to** 65% (×0.65), triggered by `IsLow` **and** `InCombat` (the old gate). `Speed.lua` gains `GetIsLowFactor(char)` → `0.65` when both, else `1`, multiplied into **every** speed getter: `GetMovementSpeed` (walk/sprint/EX-sprint/EX-fallback/wallrun/climb/crouch/vault), `GetJumpSpeed` (jumps), `GetDodgeSpeed`/`GetMaxDodgeSpeed`, and `GetMaxMomentum`.

**Double-stack guard:** the old scattered penalties are gone — `ResetMobility`'s `lowPenalty = 0.5` and the `SprintSpeedLow`/`ExSprintSpeedLow`/`ExSprintFallbackLow` key swaps (Helpful.lua **and** Sprinting.lua :126/:213/:238). The low keys were deleted from `Data.lua`; `ResetMobility` now just calls the getters (which carry the factor) and still sets `hum.JumpHeight` through `GetJumpSpeed`. Dodge AC budget uses the **unreduced** `ExSprintFallbackSpeed × 1.5` bound → unaffected and still safe.

| Speed (base AGL, normal vs IsLow+InCombat) | Normal | IsLow |
|---|---|---|
| Walk 16 | 16 | 10.4 |
| Sprint 32 | 32 | 20.8 |
| EX-sprint 45 | 45 | 29.25 |
| Dodge 75 | 75 | 48.75 |
| Momentum pool | 100 | 65 |

---

## Files Touched

| File | Parts |
|---|---|
| `Movement/Ultils/Speed.lua` | 1 (new) |
| `Movement/Ultils/Flow.lua` | 1, 4 |
| `Movement/Data.lua` | 1 (`JumpHeight` key) |
| `Movement/Objects/Movement/init.lua` | 1, `ServerRequest` whitelist |
| `Movement/Mechnanics/{Sprinting,Crouch,Dodge,Wallrun,DoubleJump}.lua` | 1, 6a |
| `MovementValidator.lua` (ServerStorage, new) | 5, 6 |
| `MovementServer.server.lua` | 4, 5 |
| `Helpful.lua` | 2, 4 |
| `BlockModule.lua` | 2 |
| `CombatHelper.lua` | 3 |
| `plr.lua` / `npc.lua` | 2, 6d |
| `Animate.client.lua` | 1, 6b |
| `Movement/Data.lua` | 7a, 7b, 7c (`WallRunFacingLeniency`, `AirDodgeCamUpAngle` keys) |
| `Movement/Mechnanics/Wallrun.lua` | 7b |
| `Movement/Mechnanics/Dodge.lua` | 7c |
| `Movement/Ultils/Speed.lua` | 7d (`GetMaxMomentum`) |
| `Movement/Ultils/Flow.lua` | 7d (`Config.BaseMomentum`, absolute-base multiplier) |
| `Movement/Objects/Movement/init.lua` | 7d (`rawFlow.MaxMomentum`) |
| `Movement/Ultils/Speed.lua` | 8a (`BonusReduction`), 8b (`GetDodgeSpeed`/`GetMaxDodgeSpeed`) |
| `Movement/Mechnanics/Dodge.lua` | 8b (`CalculateDodgeSpeed` via `SpeedMods`) |
| `MovementServer.server.lua` | 8c (AGL/flow-aware dodge budget) |
| `Movement/Data.lua` | 9 (`AirDodgeCamUpAngle` 45, `DoubleJumpStaminaCost`, low keys removed) |
| `Movement/Mechnanics/Dodge.lua` | 9 (fresh `GetCamera`, nil-guard, air-dodge diagnostic print) |
| `Movement/Objects/Movement/init.lua` | 9 (`InfoTable.DoubleJump.FreeJumps`) |
| `Movement/Mechnanics/DoubleJump.lua` | 9 (gate uses `info.FreeJumps`) |
| `MovementValidator.lua` | 9 (per-char pool, combat hard cap, `GetJumpsUsed`) |
| `MovementServer.server.lua` | 9 (DoubleJump stamina kick) |
| `Helpful.lua` | 9 (`ManageStamina` "DoubleJump", `ResetMobility` centralization) |
| `ClientHelpfull.lua` | 9 (`CheckStamina` "DoubleJump") |
| `Animate.client.lua` | 9 (spacebar free/stamina/combat logic) |
| `Sprinting.lua` | 9 (low-key speed branches removed) |

## Verification

- `selene` lint on all touched files — 0 errors, 0 new warnings (baseline pre-existing only).
- Manual Studio playtest pending: air-dodge pitch at 45°, diagnostic print visibility (Output filter → "All Messages"), stamina-paid double jumps out of combat, hard cap in combat, IsLow ×0.65 on all movement.

## Open Items

- `Fit` cast in `Hitbox.lua` kill-floor formula — remove after playtest (before final submit).
- NPC lunge casts (type `"Lunge"`, fallback `"LegSweep"`) — unimplemented.
- Per-action multiplier attributes are hooks only — no buff system writes them yet.
