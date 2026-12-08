---
title: Movement Data
tags: [movement, shared, module, constants, configuration, tuning]
sourceRefs: [src/ReplicatedStorage/Modules/Movement/Data.lua]
lastReviewed: 2026-11-23
---

# Movement Data

**Path:** `src/ReplicatedStorage/Modules/Movement/Data.lua`

## Overview

Movement Data is the **single source of truth for all movement constants and tuning parameters**. It defines a typed `DataSet` with 100+ fields covering every movement mechanic: walk/sprint/dodge/dive/double-jump/vault/crouch/slide/climb/wall-run/wall-jump/fall/ground-bounce. Used by both server (validation, physics) and client (movers, prediction, UI). Centralizing here prevents silent drift from place-file properties (e.g., `StarterPlayer.CharacterWalkSpeed` was 22 vs assumed 16 — now explicit literal).

**Role:** Configuration constants. Pure data — no logic. Imported as `local MovementData = require(RS.Modules.Movement.Data)` → `MovementData.Data.FieldName`.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `StarterPlayer` | Service | `game:GetService("StarterPlayer")` | Only for `CharacterJumpHeight` fallback (JumpHeight). |

---

## DataSet Type Definition (Exported)

All fields are `number` except `GroundBounceDebug` (`boolean`). Categories:

### General
| Field | Default | Description |
|-------|---------|-------------|
| `WalkSpeed` | 16 | Base walk speed. **Literal** (not `StarterPlayer.CharacterWalkSpeed`) — prevents silent drift from unversioned place property. |
| `JumpHeight` | `StarterPlayer.CharacterJumpHeight` | Base jump height. |
| `JumpPower` | 50 | Base jump power. |
| `BaseFov` | 70 | Base camera FOV. |
| `DoubleJumps` | 2 | Max double jumps per air stint. |

### Sprint
| Field | Default | Description |
|-------|---------|-------------|
| `SprintSpeed` | 32 | Normal sprint speed. |
| `ExSprintSpeed` | 45 | Extended sprint speed (shift+key?). |
| `ExSprintFallbackSpeed` | 64 | Fallback when ExSprint conditions not met. |
| `SprintFov` | 80 | FOV during sprint. |
| `ExSprintFov` | 95 | FOV during ExSprint. |

### Dodge (Retuned 2026-09-30, 2026-10-18, 2026-10-23)
| Field | Default | Description |
|-------|---------|-------------|
| `DodgeSpeed` | 40 | Base dodge peak speed. |
| `MaxDodgeSpeed` | 65 | Hard cap on dodge speed. |
| `SpotDodgeDuration` | 0.40 | **Stop duration only** (no mover). Parity with parry window (24f @60fps). No separate ground state window — state follows mover via `budgetWindow = totalDur`. |
| `DodgeCooldown` | 0.55 | Cooldown between dodges. |
| `DodgeCancelCooldown` | 0.5 | Cooldown after dodge cancel? |
| `AirDodgeMultiplier` | 1.15 | Peak speed multiplier for air dodge (keeps reach ~= ground). |
| `AirDodgeDuration` | 0.30 | Air dodge stopDur = this + 0.04 = 0.34s (~20f) vs ground 0.40s (24f). Shorter commitment, same reach via multiplier. |
| `AirDodgeBonusMultiplier` | 1.5 | Bonus dodge (directional?) multiplier. |
| `AirDodgeBonusWindow` | 1.0 | Bonus window duration. |
| `AirDodgeCamPitchAngle` | 90 | Camera pitch for air dodge. |
| `DodgeMomentumRetention` | 0.20 | Momentum carried from pre-dodge velocity. |
| `DodgeAccelTime` | 0.04 | Acceleration phase duration. |
| `DodgeDecayTime` | 0.25 | Decay phase duration. Full window = `CruiseEnd + DecayTime`. |
| `DodgePeakScale` | 1.18 | Peak velocity scale factor. |
| `DodgeMinCarry` | 0.32 | Minimum momentum carry. |
| `DodgeCruiseEnd` | 0.15 | Cruise phase end (accel -> cruise -> cubic decay). |
| `DodgeGlideDuration` | 0.35 | Post-air-dodge glide keeper (physics drift handoff, no iframes). |

**Key Design Notes (from comments):**
- `SpotDodgeDuration = 0.40` = parry-window parity, matches 24f spot anim.
- `DodgeDuration` deleted 2026-10-23 — state follows mover (`budgetWindow = totalDur`).
- Air dodge: `AirDodgeDuration = 0.30` → stopDur 0.34s. `AirDodgeMultiplier = 1.15` keeps reach ~= ground (0.34 × 1.15 = 0.39 vs 0.40).
- Don't shorten reach via multiplier — that makes air both shorter AND weaker.
- One shared expression re-times client mover, client stopDur, server DashDur/DodgeExpire/validator budget.

### Dive (E + IsInAir stance: accelerating forward-then-down arc, no time limit, killed by Landed/DoubleJump only)
| Field | Default | Description |
|-------|---------|-------------|
| `DiveSpeedBoost` | 1.25 | Speed multiplier during dive. |
| `DiveCooldown` | 0.55 | Cooldown. |
| `DiveAccel` | 170 | Acceleration rate. |
| `DiveMaxSpeed` | 180 | Max speed cap. |
| `DiveArcTime` | 0.65 | Arc duration. |
| `DiveEntryBias` | 0.15 | Entry bias. |
| `DiveEndBias` | 0.60 | End bias. |
| `DiveDoubleJumpConversion` | 0.6 | Fraction of dive's fall speed converted to horizontal speed on DJ cancel (capped at DiveMaxSpeed). |
| `DivePosePitch` | -90 | Extra local-X pitch (dive pose authored face-up +90°, root pitches -90 for headfirst). |

### Double Jump
| Field | Default | Description |
|-------|---------|-------------|
| `DoubleJumpPower` | 50 | Vertical power. |
| `DoubleJumpForward` | 45 | Forward boost. |
| `DoubleJumpStaminaCost` | 15 | Stamina cost per double jump. |

### Vault
| Field | Default | Description |
|-------|---------|-------------|
| `VaultBoost` | 35 | Forward boost. |
| `VaultUp` | 25 | Vertical boost. |
| `VaultDuration` | 0.3 | Duration. |
| `LedgeDistance` | 0.4 | Detection distance. |

### Crouch
| Field | Default | Description |
|-------|---------|-------------|
| `CrouchSpeed` | 9 | Crouch walk speed. |
| `CrouchCooldown` | 0.1 | Cooldown. |
| `CrouchFov` | 65 | FOV while crouched. |

### Slide
| Field | Default | Description |
|-------|---------|-------------|
| `SlideEntryMomentumGain` | 2 | Momentum gain on entry. |
| `SlideSpeedDrain` | 18 | Speed drain rate. |
| `SlideSpeedGain` | 28 | Speed gain. |
| `SlideMomentumDrain` | 6 | Momentum drain. |
| `SlideMomentumGain` | 10 | Momentum gain. |
| `SlideMaxSpeed` | 60 | Max slide speed. |
| `SlideEndSpeed` | 2 | Speed at slide end. |

### Climb
| Field | Default | Description |
|-------|---------|-------------|
| `ClimbSpeed` | 20 | Climb speed. |
| `ClimbMaxHeight` | 40 | Max climb height. |
| `ClimbDetectionRange` | 5 | Detection range. |
| `ClimbStaminaDrain` | 1 | Stamina drain/sec. |
| `ClimbStaminaRegen` | 1 | Stamina regen/sec. |
| `MaxClimbsPerSet` | 3 | Max climbs per set. |
| `ClimbStaminaCost` | 10 | Stamina cost per climb. |

### Wall Run
| Field | Default | Description |
|-------|---------|-------------|
| `WallRunSpeed` | 50 | Base wall run speed. |
| `WallRunSprintSpeed` | 80 | Sprint wall run speed. |
| `WallRunExSprintSpeed` | 85 | ExSprint wall run speed. |
| `WallRunCheckRange` | 6.5 | Wall detection range. |
| `WallRunFacingLeniency` | 0.4 | Facing dot product leniency. |
| `WallRunFacingMax` | 0.6 | Max facing dot. |
| `WallRunCamLean` | 8 | Camera lean degrees. |
| `WallRunContactRange` | 7.5 | Contact maintenance range. |
| `WallRunCooldown` | 0.2 | Cooldown between runs. |
| `WallRunGravityScale` | 0.5 | Gravity multiplier during run. |
| `WallRunCarry` | 0.15 | Momentum carry factor. |
| `WallRunEntryPush` | 15 | Entry push force. |

### Wall Jump
| Field | Default | Description |
|-------|---------|-------------|
| `WallJumpForward` | 125 | Forward boost. |
| `WallJumpUp` | 82.5 | Vertical boost. |
| `WallJumpHop` | 75 | Hop boost. |
| `WallJumpBoostDuration` | 0.15 | Boost duration. |
| `WallJumpDecayTime` | 0.15 | Decay time. |
| `WallJumpWallDirBlend` | 0.25 | Wall direction blend. |
| `WallJumpRetainFactor` | 0.6 | Momentum retain factor. |

### Wall Bounce (holding Space approaching wall → kicks off in camera direction, no run attach required)
| Field | Default | Description |
|-------|---------|-------------|
| `WallBounceRange` | 5.5 | Detection range. |
| `WallBounceCooldown` | 0.3 | Cooldown. |
| `WallBouncePush` | 55 | Push force. |

### Wall Run Curvature
| Field | Default | Description |
|-------|---------|-------------|
| `WallRunCurveSteerRate` | 18 | Steer rate (deg/s?). |
| `WallRunCurveMaxAngle` | 35 | Max curve angle. |

### Wall Run Corner Wrap
| Field | Default | Description |
|-------|---------|-------------|
| `WallRunCornerMinAngle` | 40 | Min corner angle. |
| `WallRunCornerMaxAngle` | 140 | **Was 100** — ceiling was reason obtuse corner never found (required turn outside sampled range). |
| `WallRunCornerProbeRange` | 8 | Probe range. |
| `WallRunCornerTolerance` | 4 | Wall plane meeting tolerance (corner detected by forward scan). |
| `WallRunCornerFanSteps` | 24 | Sweep resolution (steps over 360°, ×2 for both sides). Coarse sweep can miss thin corners. |
| `WallRunCornerSteerRate` | 20 | Corner pivot rotation rate. Coupled with speed: path radius = speed/omega. |
| `WallRunCornerSpeedFactor` | 0.85 | Speed through corner as fraction of own speed. Turn rate follows geometry. |
| `WallRunCornerSpeedRamp` | 12 | Ease into/out of corner speed. |
| `WallRunCornerWrapWindow` | 0.45 | **Was 0.3** — 120° pivot needs longer to converge before re-lock. |
| `WallRunCornerCarry` | 0.9 | Momentum carry through corner. |
| `WallRunInsideCornerLookAhead` | 3.5 | Studs ahead to probe for blocking wall (inside corner never loses contact). |
| `WallRunHugGain` | 6 | Velocity correction gain (pull back onto wall when drifted). |
| `WallRunHugMaxSpeed` | 45 | Max correction speed (can't dominate run's own speed). |

### Fall
| Field | Default | Description |
|-------|---------|-------------|
| `SafeFallDistance` | 35 | No damage below this. |
| `FallDamagePerStud` | 3 | Damage per stud beyond safe. |
| `FallReductionEndMax` | 0.5 | Max reduction at end? |
| `FallReductionCap` | 1.0 | Reduction cap. |
| `FallEndStatMax` | 99 | Stat max for fall reduction? |

### Ground Bounce
| Field | Default | Description |
|-------|---------|-------------|
| `GroundBounceLandingWindow` | 0.3 | Secs window to trigger bounce after landing. |
| `GroundBounceInputWindow` | 0.2 | Pre-landing M1 window (matches TryGroundBounce wind-up). |
| `GroundBounceFallThreshold` | 60 | Min fall speed to bounce (jump-spam lands ~50). |
| `GroundBounceBaseSpeed` | 60 | Base forward speed floor (added before fall×ForwardFactor). |
| `GroundBounceBaseLift` | 45 | Base vertical lift floor (added before fall×UpFactor). |
| `GroundBounceUpFactor` | 0.65 | Vertical boost factor. |
| `GroundBounceForwardFactor` | 0.70 | Horizontal boost factor. |
| `GroundBounceSpeedCap` | 160 | Max boost magnitude. |
| `GroundBounceMomentumFactor` | 0.55 | Boost multiplier at full momentum (1 + Momentum/MaxMomentum × factor). |
| `GroundBounceDuration` | 0.5 | LinearVelocity lifetime. |
| `GroundBounceMissCooldown` | 0.2 | Lockout stamped by whiffed attempt (anti-mash). |
| `GroundBounceDebug` | true | DEBUG: prints bounce state info. |

---

## Exports

| Export | Type | Description |
|--------|------|-------------|
| `DataSet` | `type` | Type definition for the data structure. |
| `Data` | `DataSet` | The actual constants table (`Data.Data.FieldName`). |

---

## Important Behaviour & Maintenance Notes

1. **Single Source of Truth:** All movement tuning lives here. No magic numbers in mover/validator code — import `MovementData.Data.FieldName`.

2. **WalkSpeed Literal:** `WalkSpeed = 16` explicit literal. Was `StarterPlayer.CharacterWalkSpeed` — unversioned place property silently drifted (was 22 at audit vs 16 assumed). **Tune it HERE.**

3. **Dodge State = Mover:** `DodgeDuration` deleted 2026-10-23. State follows mover via `budgetWindow = totalDur`. One shared expression re-times client mover, client stopDur, server DashDur/DodgeExpire/validator budget.

4. **Air Dodge Parity:** `AirDodgeDuration = 0.30` → stopDur 0.34s. `AirDodgeMultiplier = 1.15` keeps reach ~= ground (0.34 × 1.15 = 0.39 vs 0.40). Don't shorten reach via multiplier — makes air both shorter AND weaker.

5. **Corner Wrap Tuning:** `WallRunCornerMaxAngle = 140` (was 100) — obtuse corners now detectable. `WallRunCornerWrapWindow = 0.45` (was 0.3) — wider pivots need more time to converge.

6. **Ground Bounce Anti-Mash:** `GroundBounceMissCooldown = 0.2` lockout per whiffed attempt. `GroundBounceInputWindow = 0.2` pre-landing M1 window.

7. **Shared Module:** In `ReplicatedStorage` so client/server share identical constants. Client movers, server validator, CombatHelper all import same Data.

8. **Debug Flag:** `GroundBounceDebug = true` enables verbose logging in `CombatHelper`, `MovementValidator`, etc.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|Speed]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]