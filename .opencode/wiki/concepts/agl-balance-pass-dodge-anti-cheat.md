# Decision: AGL Balance Pass + Dodge Anti-Cheat Budget

## Date
2026-08-14

## Context
Playtesting at AGL 99 revealed two problems:
1. **AGL bonuses felt too strong** across the board — the reduced curve still delivered 2.39× speed at AGL 99.
2. **Dodge had zero AGL scaling** (`CalculateDodgeSpeed` read `Data.DodgeSpeed` raw; the `Dodge → DodgeSpeedMultiplier` attribute mapping in `Speed.lua` was dead code).
3. **Dodge anti-cheat false positive:** `MovementServer` budgeted dodge travel at the static dodge speed × window (28.75 studs). The server's measurement window starts at remote receipt, but the client's `LinearVelocity` runs on its own clock, so under latency the window outlasts the burst. A mid-combo dodge at AGL 99 coasts the tail of the window at AGL-scaled flow speed (up to `TargetSpeed × 1.5`) and blew the budget → false "Dodge Speed Validation Failure" kick.

## Decisions

### 1. Reduce all AGL bonuses by 15%
`AGLMult(AGL) = 1 + CONFIG.BonusReduction × (Curve(AGL) − Curve(BASE_AGL))`, `BonusReduction = 0.85`. Single choke point — every scaling site (speeds, jumps, vault, crouch, climb height, M1 swing, momentum pool) is covered. Base AGL 10 remains exactly 1.0. AGL 99 drops from 2.392× to 2.183×.

### 2. Dodge scales with AGL, but softly
`GetDodgeSpeed`/`GetMaxDodgeSpeed` = `Data value × (1 + CONFIG.DodgeAGLStrength × (AGLMult − 1)) × GetSpeedMult(char, "Dodge")`, `DodgeAGLStrength = 0.25`. Dodge is a burst tool, not a stat-scaled cruise — quarter strength keeps it useful without runaway scaling. AGL 99: 75 → 97.2 (air 87.5), cap 120 never binds. `CalculateDodgeSpeed` (shared by client and server mirror) reads these, which also makes the `DodgeSpeedMultiplier` attribute live.

### 3. Dodge anti-cheat budget is AGL/flow-aware
`expectedSpeed = max(dodgeSpeed, ExSprintFallbackSpeed × AGLMult × 1.5)`, where 1.5 is `Flow Config.MaxFlowBonus` (the hard speed clamp). This is the fastest speed the character can legitimately sustain, so it cannot false-positive while still catching real dodge-speed hacks.

## Rationale
- The 15% reduction applies where the user actually feels it (all scaling sites), not per-mechanic special cases — one knob, uniform result.
- Dodge quarter-strength is deliberate: dodge already dominates sprint at base (75 vs 32); a full-strength AGL dodge would make dodge-spam the optimal traversal forever.
- The budget bound is exact (`clampedSpeed ≤ TargetSpeed × MaxFlowBonus`), so generosity is principled rather than arbitrary buffer inflation.

## Consequences
- AGL 99: walk 34.9, sprint 69.9, EX-fallback 139.7, dodge 97.2 — dodge no longer outruns sprint-tier movement to the old degree.
- Momentum pool at AGL 99 is 218 (was 239 pre-reduction), full-pool bonus +109%.
- The dodge budget at AGL 99 is ~52.4 studs/window + gravity + 10 buffer — a genuine dodge-speed hack (e.g. 500 studs/s) still trips it.
- `CONFIG.BonusReduction` and `CONFIG.DodgeAGLStrength` are the two knobs for future balance passes.

## Open Knobs
- `Speed.lua` `CONFIG.DodgeAGLStrength` (0.25) — tune if dodge still feels too strong/weak at high AGL.
- `MovementServer` dodge budget multiplier `1.5` mirrors `Flow Config.MaxFlowBonus` — keep in sync if the flow clamp changes.
