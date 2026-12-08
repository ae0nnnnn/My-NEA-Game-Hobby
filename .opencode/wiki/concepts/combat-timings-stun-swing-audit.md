# Combat Timings — Stun and Swing Audit

**Date:** 2026-09-04
**Scope:** Stun / CC and swing speed only (movement excluded per decision). Balance-first, trades must remain possible for light/medium.
**Status:** Approved — Phase 1 doc, Phases 2-3 pending implementation.

## 1. Trade Rule (authoritative)

> Light Stun 0.25 = trade window, Medium 0.30 = tight trade, Heavy 0.40 = no trade unless parried. GotParried / GuardBreak must be > any SwingReset + ReactionTime. Hypr 0.8 walk2 is the trade enabler with 0.2 hitstop + 1.4 revenge.

Math reference: `SwingReset + ReactionTime` vs `StunTime`. If sum > stun, defender can trade if they pre-input. If sum < stun, attacker guarantees pressure.

## 2. Current vs Proposed Matrix

### Swing — `src/ServerStorage/Modules/Dictionaries/WeaponStats.lua`

| Weapon | Current SwingReset | Current SwingFade | Current StunTime | Proposed SwingReset | Rationale | File:Line |
|---|---|---|---|---|---|---|
| Fists | 0.08 (`was .25`) | 0.15 | 0.25 light | **0.14** | Was faster than stun and dodge; now 0.14+0.2215=0.36 > 0.25 so trade possible but not guaranteed | `WeaponStats.lua:16` |
| Fractured_Kunai | 0.15 | 0.15 | 0.25 | **0.16** | Slight nudge, keep light feel | `L31` |
| TwinSpears | 0.20 | 0.20 | 0.30 | 0.20 keep | Already 0.20+0.22=0.42 > 0.30 tight trade | `L76` |
| Katana | 0.225 | 0.20 | 0.30 | 0.225 keep | Good | `L46` |
| DrakeFang | 0.23 | 0.20 | 0.30 | 0.23 keep | Good | `L61` |
| ShootingStar | 0.25 | 0.25 | 0.40 heavy | **0.28** | Heavy should whiff punishable; 0.28+0.22=0.50 > 0.40 still trades if defender predicts, but slower | `L91` |

Combo: `CombatModule/init.lua:25` 2.0s chain window, `MaxCombo=4`, finisher `CombatHelper.lua:191 +0.7`.

### Stun — `src/ServerStorage/Modules/BlockModule.lua` + `HitService.lua`

| Effect | Current | Proposed | File | Notes |
|---|---|---|---|---|
| HyprParry attacker | 0.8 walk2 | 0.8 keep | `BlockModule.lua:270` | Trade enabler, walk not root |
| GotParried | 1.2 walk0 | 1.2 keep | `L317` | Root punish |
| GuardBreak | 1.05 walk0 | **1.35** | `L386` | Was shorter than GotParried — now strongest punish > 1.2 |
| M1 StunTime per weapon | 0.25-0.40 | keep | `WeaponStats.lua` -> `HitService.lua:93,195` | Heavy 0.40 only for Star |
| Hypr hitstop | 0.2 freeze + 0.2 anchored | keep | `BlockModule.lua:202,215` | `FreezeAnims 0.2` |
| CanRevenge | 0.2 delay + 1.2 =1.4 | keep | `L250-256` | After hitstop |
| Parry Stunned | until `anim.Ended` | keep | `Parrying.lua:52,90` | Marker-driven |
| DodgeDuration | 0.25 | keep (out of scope) | `Movement/Data.lua:117` | Parry 1.2 > 0.55 dodge CD still holds |

### NPC Cadence — `src/ServerStorage/Modules/Dictionaries/NPC_Info.lua:158-211`

| Difficulty | ReactionTime | AttackRange |
|---|---|---|
| SmallFry | 0.2215 | 10 |
| MiniBoss | 0.35 | 10 |
| Elite | 0.2 | 12 |
| SuperEnemy/Boss | 0.15 | 14 |

Gate: `SmallFry.server.lua:501 nextAttackTime = now + ReactionTime`, hardened by `L484` guard `Swing/Attacking/Parrying/HyprParry`.

### GlobalMults — `src/ServerStorage/Modules/Other/Helpful.lua:37,182` + `Speed.lua`

- swing 0.45 `CombatHelper.lua:78`, parry 0.4 `Parrying.lua:60`, block `6/walkBase` ~0.375 `BlockModule.lua:411`, astral 1.25 `Astral.lua:91`, IsLow 0.5 `Speed.lua:84`.
- Flow decay 0.92/s max 1.3 `Flow.lua:29-30`.

## 3. Bugs / Cleanup

- `RagdollTime` 1.2-1.5 defined in `WeaponStats.lua` but unused (`HitService.lua:92` commented). **Decision: delete** per approval 2026-09-04.
- Duplicate knockdown in `Helpful.lua:32` vs `PassiveManger.lua:16` with lowercase `iframes` typo `L42`. Keep `Helpful.lua:322` canonical, delete PassiveManger path.
- `Parrying.lua:46 stun=false` indirect via Stunned proxy — left for Option 2 follow-up, not in this phase.

## 4. AGL -> Swing Scaling

- New `Speed.lua:GetAttackSpeed(char)` = `1 + 0.25*(AGLMult-1)` capped `1.2`. `AGLMult` uses `Floor 1.0 Cap 2.5 K 0.06 Midpoint 40` at `Speed.lua:5-17`.
- Applied to `CombatHelper.lua:213 Play()` speed `AdjustSpeed` and `L191 wait(swingReset / speed)`.
- Nerf lever if broken: factor `0.25 -> 0.15` or cap `1.15` — no revert.

## 5. Invariants to Enforce

- `SwingReset / GetAttackSpeed` >= 0.08 warn.
- `GotParried 1.2` and `GuardBreak 1.35` must be > `max(SwingReset) + min(ReactionTime)` (0.28+0.15=0.43) — holds.
- Light trade check: `Fists 0.14+0.2215=0.36 > 0.25` => trade possible with pre-input.

## 6. References

- `BlockModule.lua:23 AP 0.30/0.18`, `Parrying.lua:38 Reg 1.2 Hypr 2.0`, `CombatHelper.lua:191 finisher +0.7`, `Flow.lua:173 finalSpeed = Current*Flow*GlobalMult`.
