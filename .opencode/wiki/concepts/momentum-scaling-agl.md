# Decision: Momentum Scaling with AGL

## Date
2026-08-14

## Context
`MaxMomentum` was hardcoded to `100` in two init sites (`Flow.lua` `VerifyFlowStructure` and `Movement/init.lua` `StartFlow`), with a standing TODO to make it a formula based on AGL/skills/talents. Momentum fills at 7/s (sprint) / 10/s (EX-sprint), spikes +10/+15 on mechanic chains, decays at 4.5/s, and its speed contribution was capped at `MaxMomentumBonus = 0.50` via a **pool-relative** multiplier:

```
1 + (Momentum / MaxMomentum) * MaxMomentumBonus   -- always +50% at full, pool size irrelevant
```

Naively applying `MaxMomentum = 100 * AGLMult(AGL)` would have been a **net nerf** for high-AGL builds: same +50% ceiling, but a slower fill (100·1.5/7 vs 100/7 seconds).

## Decision
1. **Formula:** `MaxMomentum = 100 * AGLMult(AGL)` via new `SpeedModule.GetMaxMomentum(char)` (nil-safe → 100). Replaces both hardcoded `100`s.
2. **Absolute-base multiplier:** the Heartbeat momentum multiplier becomes `1 + (Momentum / Config.BaseMomentum) * MaxMomentumBonus` with `Config.BaseMomentum = 100`, so the bigger pool raises the actual speed ceiling.

| AGL mult | MaxMomentum | Full-pool speed bonus |
|---|---|---|
| 1.0 (base AGL 10) | 100 | +50% (unchanged) |
| 1.5 | 150 | +75% |
| 2.5 (cap) | 250 | +125% |

## Rationale
- AGL's whole theme is "you invested points → you move faster." A pool that fills slower with the same cap inverts that — this design makes AGL raise the momentum ceiling, keeping the base-AGL feel byte-for-byte identical.
- The fill-time tradeoff (bigger pool = slightly longer to max at equal build rates) is accepted: faster characters cover more distance per unit momentum, so momentum effectively accrues over distance.
- The existing 1.5× speed clamp is already AGL-scaled through `TargetSpeed`, so no clamp change is needed and nothing double-scales.
- UI normalization (`StaminaBars`, `Utils.GetFlowModifiers`) divides by `MaxMomentum` → the bar still fills 0→1 regardless of pool size.

## Consequences
- All five momentum build sites already clamp against `flow.MaxMomentum` → the dynamic cap is honored with zero edits.
- High-AGL builds get a higher top-end while momentum is active; base-AGL builds are untouched.
- The `skills and talents` portion of the original TODO remains future work (stat-scaled momentum build rates / retention modifiers).
- Momentum ceiling scaling is invisible when `FlowBonus ≥ ~1.0` because the 1.5× clamp binds first — the bonus shines in the "flow drained" state, which is exactly where momentum is meant to matter.
