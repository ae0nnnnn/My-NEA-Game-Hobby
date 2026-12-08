# Movement Overhaul — Wallrun, Double Jump, Data Module

Date: 2026-08-11
Status: Implemented (pending playtest)
Scope: Wallrun jump rework, wallrun curvature following, new double jump mechanic, climb allowlist→denylist flip, and Data module becoming the single source of truth for movement magic numbers.

---

## 1. Wallrun Jump — Forward Launch

**File:** `src/ReplicatedStorage/Modules/Movement/Mechnanics/Wallrun.lua` (`Wallrun.Jump`)

**Problem:** Old launch was `(Normal*57) + (LookVector*82.5) + (up*82.5)` applied as a one-shot LinearVelocity. The strong always-on side push read as a "side hop", and replacing velocity killed the 60–85 studs/s wallrun speed.

**New behaviour (2 stages):**
1. **Input-driven lateral hop** — `away = inputDir·Normal`. Only when pushing *away* from the wall (e.g. A on a right-side run) apply `hop = Normal * WallJumpHop` and scale the forward power down (×0.8). S and D contribute nothing (S is counterintuitive, D flings back into the same wall).
2. **Camera-only launch with a wall-dir hint** — `launchDir = camFlat:Lerp(WallDir, WallJumpWallDirBlend).Unit` (camera dominant, `WallJumpWallDirBlend` 0.25) added on top of **preserved horizontal velocity** (momentum carry). Server/NPC fallback uses pure `WallDir` (no camera).

Vertical stays `up * WallJumpUp`. The burst holds `launchVect` for `WallJumpBoostDuration` (0.15s) then releases — no post-launch steering phase.

Decisions recorded:
- Forward launch direction = camera look blended with a touch of wall tangent (`WallJumpWallDirBlend`), NOT input chains or a separate steer phase.
- Momentum is preserved and added, not replaced.
- `WallJumpSteerDuration` removed — dead once the launch became camera-based.

---

## 2. Double Jump Mechanic (New)

**File:** `src/ReplicatedStorage/Modules/Movement/Mechnanics/DoubleJump.lua` (new)

- **Trigger:** Space while airborne — wired last in the Space handler (`Animate.client.lua`) so ledge-release / wall-climb / wallrun-jump keep priority.
- **Direction:** W held → flattened camera look `* DoubleJumpForward` + `up * DoubleJumpPower`. No input → pure vertical. Preserves horizontal velocity.
- **Pool:** `InfoTable.DoubleJump.Used` vs `Data.DoubleJumps` (1). Wallrun jump is a **separate resource** — no cross-consumption.
- **Reset:** `Used = 0` on ground landing and on wallrun start.
- **Flow bonus:** new `FlowManager.OnDoubleJump` → `OnMechanicJump("DoubleJump")` (chain +1, FlowBonus toward 1.5x max) + small Momentum bump. Mirrors the WallRunJump pattern.
- **Jump → air dodge bonus:** stamp `DoubleJump.LastTime`; in `Dodge.Dodge`, airborne within `AirDodgeBonusWindow` (1s) → `DodgeSpeed *= AirDodgeBonusMultiplier` (1.3x). Bonus consumed on use.
- **Server sync:** `ServerRequest("DoubleJump")` → handler in `MovementServer.server.lua` mirroring `"WallRunJump"` (flow chain + bonus window) so the dodge anti-cheat budget stays coherent.
- **Animation:** `pcall`-guarded — reuses an existing leap/air anim if present; a dedicated `DoubleJump` asset can be dropped into each weapon's `Movement` folder in Studio later.

Decisions recorded:
- Trigger: Space, direction via W held vs nothing (per design).
- Reset: ground landing + wallrun start only.
- Wallrun jump does NOT consume the air jump.
- Air dodge bonus = speed boost (1.3x) within a 1s window.
- Client-driven, server-synced (not full server-authoritative).

---

## 3. Wallrun Follows Wall Curvature

**File:** `src/ReplicatedStorage/Modules/Movement/Mechnanics/Wallrun.lua` (Heartbeat loop)

**Problem:** The per-frame contact ray re-checked the wall but the velocity kept using the stale entry `Normal`/`WallDir` — so curved walls shed the player.

**Fix:**
- Use the **fresh `check.Normal`** from the per-frame contact ray.
- **Smooth steering:** lerp `WallDir` toward the fresh wall dir (`alpha = 1 - exp(-WallRunCurveSteerRate * dt)`, ~18), feeding the smoothed dir into both velocity and the existing `algin.CFrame`.
- **Cutoff:** angle change > `WallRunCurveMaxAngle` (~35°) → clean `StopWallRun()`.
- `StopWallRun` push-off uses the **latest** normal, not the entry one.

Decisions recorded:
- Smooth steering (not snap) so curved walls track gracefully.
- Drop the run past ~35° wall-twist rather than snapping around corners.

---

## 4. Climb: Allowlist → Denylist

**File:** `src/StarterPlayer/StarterCharacterScripts/Animate.client.lua` (3 checks)

Flip from `GetAttribute("Climable") == true` (allowlist) to `GetAttribute("NonClimable") == true` (denylist). Everything is climbable by default; only parts marked `NonClimable` are rejected. Saves future-me from painting the attribute onto every prop.

| Old | New |
|-----|-----|
| `not wallHit.Instance:GetAttribute("Climable")` → return | `wallHit.Instance:GetAttribute("NonClimable")` → return |
| probe: `GetAttribute("Climable") ~= true` → GrabLedge | probe: `GetAttribute("NonClimable") == true` → GrabLedge |
| `GetAttribute("Climable") == true` → climbable | `GetAttribute("NonClimable") ~= true` → climbable |

Behaviour shift: existing `Climable = false` parts become climbable (re-mark as `NonClimable` in Studio). Existing `Climable = true` attributes become inert/harmless.

---

## 5. Data Module — Single Source of Truth

**File:** `src/ReplicatedStorage/Modules/Movement/Data.lua`

Was **completely dead** — nothing required it. Every mechanic hardcoded its own numbers. Rewritten so all live mechanics read from it, **values copied from current runtime behaviour** (no gameplay change on this pass). Template was stolen from elsewhere, so all dead fields are nilled.

### Live fields (kept + wired)

| Block | Fields |
|---|---|
| General | `WalkSpeed` (16), `JumpPower` (50, base stat), `BaseFov` (70), `DoubleJumps` (1) |
| WallRun | `WallRunSpeed` 50, `WallRunSprintSpeed` 80, `WallRunExSprintSpeed` 85, `WallRunDuration` 20, `WallRunCheckRange` 3, `WallRunContactRange` 5, `WallRunCooldown` 0.2, `WallRunGravityScale` 0.5, `WallRunCarry` 0.15, `WallRunEntryPush` 15, `WallJumpForward` 125, `WallJumpUp` 82.5, `WallJumpHop` 75, `WallJumpBoostDuration` 0.15, `WallJumpWallDirBlend` 0.25, `WallRunCurveSteerRate` 18, `WallRunCurveMaxAngle` 35 |
| Dodge (renamed from Dash*) | `DodgeSpeed` 75, `MaxDodgeSpeed` 120, `DodgeDuration` 0.25, `DodgeCooldown` 0.55, `DodgeCancelCooldown` 0.5, `AirDodgeMultiplier` 0.75, `AirDodgeBonusMultiplier` 1.3, `AirDodgeBonusWindow` 1.0 |
| DoubleJump | `DoubleJumpPower` 50, `DoubleJumpForward` 45 |
| Sprint | `SprintSpeed` 32, `SprintSpeedLow` 20, `ExSprintSpeed` 45, `ExSprintSpeedLow` 24, `ExSprintFallbackSpeed` 64, `ExSprintFallbackLow` 36, `SprintFov` 80, `ExSprintFov` 90 |
| Crouch | `CrouchSpeed` 11, `CrouchCooldown` 0.1, `CrouchFov` 65 |
| Climb | `ClimbSpeed`, `ClimbMaxHeight` 40, `ClimbDetectionRange` 5, `ClimbStaminaDrain` 1, `ClimbStaminaRegen` 1 |
| Vault | `VaultBoost` 35, `VaultUp` 25, `VaultDuration` 0.3, `LedgeDistance` 0.4 |

### Nilled (no backing mechanic)

`Dash*` x7, `Slide*` x5, `Crawl*` x3, `WallHold*` x3, `Swing*` x5, `MaxTilt`, `CrouchHipHeight`, `SprintJumpPower`.

### Wired into

`Wallrun.lua`, `DoubleJump.lua` (new), `Dodge.lua`, `Sprinting.lua`, `Crouch.lua`, `Animate.client.lua` (climb), `MovementServer.server.lua` (vault), `Movement/init.lua`, `Flow.lua` (base speed).

Camera-feel constants (breathing FOVs, tilt angles, camera offsets) and flow-engine tuning (`Flow.lua` `Config`) stay in their modules — they are not mechanic numbers.

---

## Files Touched

| File | Parts |
|---|---|
| `Movement/Data.lua` | 5 |
| `Movement/Mechnanics/Wallrun.lua` | 1, 3, 5 |
| `Movement/Mechnanics/DoubleJump.lua` | 2 (new) |
| `Movement/Mechnanics/Dodge.lua` | 2, 5 |
| `Movement/Mechnanics/Sprinting.lua` | 5 |
| `Movement/Mechnanics/Crouch.lua` | 5 |
| `Movement/Ultils/Flow.lua` | 2, 5 |
| `Movement/Objects/Movement/init.lua` | 2, 5 |
| `Movement/Objects/Movement/Types.lua` | 2, 5 |
| `Animate.client.lua` | 2, 4, 5 |
| `MovementServer.server.lua` | 2, 5 |

## Verification

- `selene` lint (repo's only automated check)
- Manual Studio playtest for feel (numbers are starting points)

## Open Items

- Double jump animation asset — confirm/add in Studio (`pcall`-guarded meanwhile).
- Re-mark `Climable = false` parts as `NonClimable` in the place.
