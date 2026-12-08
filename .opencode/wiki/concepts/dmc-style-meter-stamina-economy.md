# Plan — DMC Style Meter, Speed Rebalance & Stamina Economy

Status: planned, not implemented (except StatesViewer stamps + viewer shell, built 2026-10-02). Break-time design dump — full detail.

## 0. Context & goals

1. The AGL 10→99 gap (~2.04x) feels insane. Target: noticeable, not insane — **1.5x at 99**, with a base-speed buff so the early game feels faster for everyone.
2. Aggression should sustain itself: landing M1 hits refunds stamina/mana (+ slight MF), percent-based so END/SPT builds aren't punished.
3. Movement should fund movement: parkour tricks pay stamina back, with a **DMC-style combo meter** as the exchange rate (higher rank = bigger kickbacks). Stam costs nerfed across the board so the loop closes.
4. Dive ↔ double-jump interaction finished: DJ cancels dive cleanly (flag cleared both sides) with a small height bonus.
5. Fall distance converts to momentum **only on dive landings** (committed arc, unfarmable).
6. Double jumps stop being infinite: **1 base**, AGL time-gate regen, talents write `ExtraJumps`.
7. Weapon stamina costs by weight class (Light/Med/Heavy) via a new dictionary field.

## 1. Speed rebalance (gap 2.04x → 1.5x, walk 16 → 18)

### How (single knob)

- `Speed.lua` `CONFIG.BonusReduction`: **0.75 → 0.36**. Raw curve bonus at 99 is (2.0441−1)/0.75 = 1.3921; target mult 1.5 needs 0.5/1.3921 ≈ **0.359**.
- Every scaling site flows through `AGLMult`, so speeds, jumps, vault, crouch, climb, M1 swing walk, momentum pool all narrow uniformly. Base AGL 10 stays exactly 1.0.
- Drive-by: fix the stale `Speed.lua:58` comment ("85%").

### Knock-on numbers (all favorable, no extra edits)

| System | Before (99) | After (99) |
|---|---|---|
| AGLMult | 2.0441 | **1.5** |
| Walk (base 18) | ~32.7 | **27** |
| Sprint (base 36) | ~65.4 | **54** |
| Dodge ratio (0.43 strength) | ~1.45x | **1.215x** (burst stays burst) |
| Momentum pool | ~204 | **150** |
| Attack speed (0.20 factor) | ~1.21 (capped 1.2) | **1.1** (cap untouched) |

### Base buffs (`Movement/Data.lua`, ×1.125 ground tier)

Walk **16→18** — as a **literal**, replacing the `StarterPlayer.CharacterWalkSpeed` read (place-file property, unversioned by Rojo; a literal is reviewable). Sprint **32→36**, EX 45→50, Fallback 64→72, WallRun 50/80/85→56/90/95, Crouch 9→10, Climb 20→22. Dodge/air/jump powers untouched (own curves).

## 2. M1-hit resources (+10% / +9% / −5% MF decay)

- Hook: `HitService.lua` `Normal_Hitbox`, right after `M1LandedPassive` (~:117-119). Gate on `damageAlreadydealt == false` + not friendly-fire/miss.
- Attacker `char`: `Stamina = min(MaxStam, +10% MaxStam)`, `Mana = min(MaxMana, +9% MaxMana)`, `MF = max(0, −5% MaxMF)` with a normal `BumpMFTimer` (touch must not trigger overflow punish). **Corrected 2026-10-07:** MF *decays* on landed hits (aggression vents fatigue), all-percent — no flat numbers.
- Maxes from attributes with Data fallback. **Normal_Hitbox only** — Revenge/Blink (fixed-20 specials) excluded. NPC attackers no-op (no pools).
- Why percent: scales with END/SPT builds instead of punishing them.

## 3. Trick stamina + DMC style meter (theft, executed properly)

### 3a. Trick paydays (server-side only)

Why server: client Flow fns are spoofable; the `MovementServer` mirrors are already validated. Flat stamina, no mana, **no regen-timer bump** (grants mustn't delay regen). Dodge/dive excluded (refund loop).

| Event (server mirror) | Grant |
|---|---|
| WallRunJump accept | +4 |
| DoubleJump mechanic | +3 |
| SlideEnd | +3 |
| Vault accept (`MovementServer:134-146`, no Flow call today — grant lives there) | +4 |

### 3b. DMC meter core

Lives in `Flow.lua` next to `ChainCount`/`FlowBonus` (parallel to it, not inside it — FlowBonus moves the character and the anti-cheat watches it; style moves numbers and UI only). One shared function, both heartbeats run it (client = display, server mirror = payback; same split as `FightingMomentum`).

- **Earn:** wallrun entry, wall-jump, double jump, slide start/end, vault accept, dive entry, air dodge. Base **12 pts** each.
- **Variety rule (the actual DMC bit):** first use of a trick type in the window ×1.0, immediate repeat ×0.5, third+ ×0.25. Mashing one move stalls your rank.
- **Ranks (word for word, censored for Roblox):**

| Rank | Name                | Threshold                            |
| ---- | ------------------- | ------------------------------------ |
| D    | Dismal              | 15 (one trick — you're on the board) |
| C    | Crazy               | 35                                   |
| B    | Bada$$              | 60                                   |
| A    | Apocalyptic         | 90                                   |
| S    | Savage              | 120                                  |
| SS   | Sick Skills!!       | 160                                  |
| SSS  | Smokin' S*xy Style! | 200                                  |

- **Decay:** 3.5s grace after last trick, then −25 pts/s. Any damage taken **halves** the meter (confirmed; not reset).
- **Payback multiplier on §3a grants:** D ×0.5 / C ×0.75 / B ×1.0 / A ×1.5 / S ×2.0 / SS ×2.5 / SSS ×3.0. At Badass the base plan holds; at Smokin' a two-trick chain (~+24 at ×3) covers two dodges at the nerfed 12. D-rank poverty is intentional.
- Thresholds are opening bids from the chain math (12 pts × ~7 trick types ≈ 84 variety-complete ≈ Apocalyptic; S+ needs repeats under decay pressure). Playtest moves them.

### 3c. Chain buff (Flow, speed-safe)

Constraint: `MaxFlowBonus = 1.3` is the anti-cheat anchor (dodge budget keys off it). The buff buys **leniency and length, not ceiling**:

- `OnMechanicJump` window **1.5s → 2.5s**, `ChainCount` cap **7 → 12**.
- Wallrun entry window **1.0s → 1.5s**. Per-chain +0.08/+0.05 unchanged (cap already reachable at ~4 chains; headroom feeds *rank*, not speed).
- Net: chains survive a vault or a wide wall gap — what a 7-rank ladder needs to be climbable. Speed ceiling, validator, budget untouched.

### 3d. UI contract (frames built by Aeon, code drives attrs)

Three attributes on the character — the whole interface:

- `StyleRank` (string `"D"`…`"SSS"`) — letter swap. On change, UI swaps the image label + pops scale.
- `StyleFill` (0–1) — progress *within* the current rank → gradient fill. Hits 1.0 exactly as rank flips (same write, no tearing).
- Border letter + fill + image-label text per DMC: fill reaches max → next letter replaces. Colors/fills/gradients are UI-side; code never touches UI instances.
- Server writes both attrs on discrete chain/style events (replication stays quiet). Client UI listens via `GetAttributeChangedSignal` (same as the FightingMomentum bar tween). SSS fill pins at 1.0 (no next letter). Rank-down on decay re-computes fill within the lower rank (slide-down, not snap).
- StatesViewer gets a `StyleRank + fill` line free.

### 3e. Stam cost nerfs (unlocked by the meter)

Dodge **20→12**, DoubleJump **15→10** (`Data`), Climb **10→8** (`Data`), ExSprint tick **5→4** — both `Helpful.lua` and `ClientHelpfull.lua` (hardcoded twins). At A-rank+ the meter covers the difference; at D-rank you're supposed to feel poor. Skill costs (SlashStorm 15) untouched. Dead knobs `ClimbStaminaDrain/Regen` (unreferenced anywhere) get deleted.

## 4. Dive-cancel double jump (finish work)

Already working: client `CancelConflictingActions → InfoTable.Dodge.Stop` (mover/align/anim/flag/Type→None), server nils `ActiveDives` + mirrors flags (`MovementServer:467-475`). Gaps to close:

1. Server never runs the `Stop` closure — add `OnDodgeEnd` + sprint-restore + `DiveCooldown` set server-side for parity (server holds no LV, so today it's flags-only; still do it).
2. Height bonus: capture `wasDive = (Type == "Dive")` *before* the cancel in `DoubleJump.Start` (after `Stop()` the Type is already `"None"`), then `up += 10` (~+20% on power 50) for that jump only.

## 5. Dive-only fall momentum (revised E)

Fires only when a **dive stance ends via landing**, ∝ vertical drop during the dive. No new tracking: `ActiveDives[plr].StartPos` exists, the landing watch already polls. At landing: `drop = max(0, StartPos.Y − landY)`, `Flow.Momentum += min(30, drop × 0.5)`. High dive → ~+20–30 pool; skimming low → trickle. Normal landings/slides/plain falls unchanged (×0.9 retention only). Why dive-only: committed arc (15s failsafe, token-guarded, stamina-paid) — can't be farmed by hopping.

## 6. Jumps: 1 + AGL regen + ExtraJumps

- `Data.DoubleJumps` **2→1** (pool default follows everywhere — validator, server, client all read `FreeJumps or Data`).
- Regen: lazy refill in `DoubleJump.Start` — `refills = floor((now − LastSpend) / T)`, `T(AGL) = 6 − 4×(AGLMult−1)/0.5` → **6s @AGL10 → 2s @99**. Ticks in and out of combat (in-combat hard cap at pool unchanged — regen refills spent ones).
- `ExtraJumps`: new talent-writable in `InfoTable.DoubleJump` (default 0); pool = `1 + ExtraJumps`, computed into the **existing** `FreeJumps` at init so the 6 files reading `FreeJumps` don't change. **Type sync required:** add `ExtraJumps: number` to the `ClientTypes` DoubleJump table (AGENTS.md rule).
- Kills the infinite-out-of-combat path (was 15/jump vs ~8/2ticks regen forever).

## 7. Weapon stamCosts by weight

`WeaponStats.lua`: new `Weight` field — Light: Fists, Kunai → **2**; Med: Katana, TwinSpears, DrakeFang → **3**; Heavy: ShootingStar → **5**. `ManageStamina("Swing")` + client `CheckStamina` look up `Weight` via the char's `CurrentWeapon` (set at spawn). Rate the mapping: DrakeFang at Med is the judgment call (18 dmg like spears — revisit if it feels light).

## 8. Already built (2026-10-02, reference)

StatesViewer stamps + `StatesViewer.client.lua` (CONFIG on, billboard debug). Stamp roster: parry 12f / hypr 6f constants; stun kinds + max-wins extension; swing/attack extracted ÷ attackSpeed; dodge/climb/revenge/postdodge/AP/down/ragdoll/status mirrors — all `tick()` base. Parry/hypr gameplay still marker-driven (markers confirmed at 12f/6f positions); viewer displays `Nf (s.sss)` via `ceil()` countdowns, nominal-60 frames.

## 9. Open knobs & verify matrix

- Knobs: `BonusReduction` 0.36 · trick grants 4/3/3/4 · rank thresholds/multipliers · `T(AGL)` 6→2s · dive bonus +10 · fall rate 0.5/cap 30 · decay 25/s after 3.5s · hit-halve.
- Verify (play-solo): AGL10 walk 18 / AGL99 walk 27 · 3× M1 → +30% stam · wallrun-jump-DJ-slide ≈ +10 at B · dive→DJ pops higher, `Dodge` line dies (StatesViewer) · 40-stud dive → ~+20 momentum · 2nd air jump denied, recharges ~6s @10 · Fists 2 / Star 5 per swing · dodge costs 12 · S-rank chain funds dodges · validator clean on legit play, 500-stud hack still trips.
- Files: `Speed.lua`, `Data.lua`, `WeaponStats.lua`, `HitService.lua`, `Helpful.lua`, `ClientHelpfull.lua`, `MovementServer`, `DoubleJump.lua`, `FallDamage.lua`, `Movement/init.lua`, `ClientTypes.lua`, `MovementValidator.lua`, `Animate.client.lua`, `Flow.lua`, `StatusEffectsModule.lua` (untouched — mirrors exist), `Template.lua` (SlashStorm slotted Slot1, done).

## 10. Decisions log (micro)

- Gap 1.5x + walk 18 (user locked) over 1.3x/20 or keep-2x.
- Regain 10%/9%/+5 (user custom blend).
- AGL time-gate regen over stamina-overflow or pool-only.
- Light 2 / Med 3 / Heavy 5 (user locked).
- Fall momentum dive-only (user correction — general version would be hoppable).
- Ranks + censored SSS + halve-on-hit (user locked, word for word).
- UI: Aeon builds frames/image-labels/gradients; code exposes 3 attrs.
- Quiz + alias sweep + Trove pilot remain queued behind this batch.

## 11. Implementation addendum — 2026-10-18 speed rebalance (shipped)

Section 1's targets landed, with corrections against this doc's stale premises:

- **Walk base is 16, not 18.** The "Walk 16→18" buff was written against the wrong base (22). `Data.lua` now literalizes `WalkSpeed = 16` (was a `StarterPlayer.CharacterWalkSpeed` read that silently drifted). Base-AGL walk is 16; AGL 99 walk is 24 (×1.5), not 27.
- **AGL curve** is a saturating exponential, `mult(a) = 1 + 0.668·(1 − exp(−0.0155·(a−10)))`: 1.0 @10, **1.5 @99**, 1.652 under mode2 (StatMult ×2.5), hard asymptote 1.668. Replaces the logistic + unbounded linear tail (2.04x @99). `BonusReduction 0.75` is gone; tuning now lives in `CONFIG.AGL.Gain/K`.
- **mode2 boosts movement** for the first time: `Speed.GetAGL` pipes through `StatFormulas.GetStat`, so StatMult applies to speed like HP/mana/stamina. `StatFormulas` moved to `ReplicatedStorage/Modules/Other/` (Speed.lua is client+server and cannot require ServerStorage); all 7 requires rewired.
- **Momentum pays the nerf back**: Flow clamp is now `MaxFlowBonus × (BasePayback + MomentumCompensation × (poolScale − 1))` with `BasePayback 1.10`, `MomentumCompensation 0.9`, `MaxMomentumBonus 0.30→0.45`. Base-AGL cap 1.43x, AGL99 ~2.0x, mode2 ~2.2x. EX Sprint dry @99 full chain ≈ 136 (was 119.6).
- **InCombat mobility debuff (new)**: `Speed.GetMobilityFactor` — ×0.75 while tagged, **×0.45 total** when also IsLow (absolute, not stacked). Lives in the movement/jump getters (walk/sprint/ex/wallrun/crouch/climb/vault/double-jump/wall-jump); dodge burst + attack speed untouched; `FightingMomentumEfficiency` stays 0.5 → combat top speed ≈ 59% of out-of-combat. Flow's heartbeat re-snapshots `TargetSpeed`/`MaxMomentum` on flip, so it lands mid-sprint and the pool is finally live (AGL/StatMult/IsLow/InCombat) — fixing the spawn-snapshot liveness trap. `MobilityFactor` typed in `ClientTypes.MovementObjData.Flow`.
- **Anti-cheat mirrors**: MovementServer dodge budget now computes the real ceiling (was hardcoded ×1.5 vs MaxFlowBonus 1.3). MovementValidator untouched (FlowUpdate gate bounds FlowBonus only).
- Known escape hatches (not implemented, by decision): slide velocity hardcoded 75 (`velocity.client.lua`) and dive bypass AGL/flow/clamp entirely.
- Corrected verify numbers: AGL10 walk 16 / sprint 32; AGL99 walk 24 / sprint 48 / ex 67.5; InCombat −25%: 12/24/36; InCombat+IsLow −55%: 7.2/14.4/21.6.
