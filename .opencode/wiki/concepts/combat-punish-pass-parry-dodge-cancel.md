# TODO — Combat punish pass (parry / dodge / cancel)

Status: partially planned, not implemented. Un-staled 2026-09-30 — all numbers re-measured from code. Evasive pass locked 2026-10-10 (§Evasive below); build pending.
Teach-mode walkthrough pending (one step per message, user makes code edits).

## Targets (unchanged)

- Dodge: 10 studs @ AGL10 → 14.5 @ AGL99 standing, +2-3 with momentum.
- AP parry: 0.5s stun + GotParried every trigger; uninterruptible skills continue.
- Spot dodge: success cancels recovery, punish swing enabled.
- Cancel punish: single next swing, whiff consumes, Spot/Manual split, 1.0s window.

## Baseline (re-measured 2026-09-30 from code)

- Dodge now: ~18.2 @ AGL10 → ~23.1 @ AGL99 standing in the 0.25s server window (20.1 → 26.0 over the full 0.40s LV tail; ratio ~1.27-1.30, target 1.45); sprint ~24.6 → ~31.2; momentum adds +3.3–8.6. Absolute ~2x over target — hunks 1-2 are nerfs.
- Key constants (live `Movement/Data.lua`, post-nerf shipped): `DodgeSpeed 40`, `MaxDodgeSpeed 65`, `Retention 0.20`, `DodgeAGLStrength 0.43`, `DodgeDuration 0.25` (evade/budget, see §Evasive for 0.40 mover truth), `DodgeDecayTime 0.29` (LV tail to 0.40s; `Dodging` flag clears at 0.25 pre-evasive, 0.40 post), `AirDodgeMultiplier 1.15`, `AirDodgeDuration 0.45`, `AirDodgeBonus 1.5` (1.0s window), cooldowns `0.55`/`0.5`, stamina 20.
- AGL curve: logistic, `AGLMult` 10→1.0 / 99→2.0441. `GetAttackSpeed` AGL factor is **0.20** (cap 1.2) — doc math assuming 0.25 is stale.
- Swing recoveries at cap (`swingReset/attackSpeed`, +0.7s on combo-4 finisher): Fists 0.117 / Kunai 0.133 / TwinSpears 0.167 / Katana 0.188 / DrakeFang 0.192 / ShootingStar 0.233. Impact is marker-driven — no frame constants exist; the old "frame 15" baseline was always an estimate, retired.
- Regular parry: attacker 1.2s stun (`BlockModule.Parrying`), parrier ~0. Hypr: attacker 0.8s, parrier free + 1.2s CanRevenge.
- AP parry today stuns nobody — attacker combos through it.
- Spot dodge: 0.25s full melee evade, zero displacement, 20 stamina, 0.55s CD, no reward hook (`PassiveManger.DodgeLanded` is an empty stub).
- M1 hitboxes are 6-9 deep, NPC AttackRange 10-14 (tier table; live brains hardcode their own).
- Stale code comments flagged for cleanup: `Dodge.lua` tail-timing comments (claim shorter tails than the `0.29` decay produces).

## Changes

1. `src/ReplicatedStorage/Modules/Movement/Data.lua` — DodgeSpeed 75 → 40, MaxDodgeSpeed 120 → 65, DodgeMomentumRetention 0.5 → 0.20 (fallback 0.18 if top-end overshoots). Keep DodgeDuration 0.25.
2. `src/ReplicatedStorage/Modules/Movement/Ultils/Speed.lua` — DodgeAGLStrength 0.25 → 0.43 (ratio 14.5/10 = 1.45 needs strength 0.431; verified `1+0.43×1.0441=1.449`).
3. `src/ServerStorage/Modules/BlockModule.lua` `APParrying` — attacker intent check (`ParryInterupt` spelling as-is): `stopAnims` only if interruptible, `GotParried` overlay always, `StunHandler.Stun(0.5)`, attacker `CustomShake 2, 4, 0, 0.5`. Keep chain-window + defender `ParryLanded` logic untouched. Pierce decision: pass pierce on the 0.5s stun (earned punish, consistent with the §8 punish-pierces rule) unless user says otherwise.
4. `src/ServerStorage/Modules/BlockModule.lua` `Dodging` — spot branch: `AfterImage` `char` → `eChar` fix, early-release `Dodging` + `OnDodgeEnd`, `FireClient("DodgeSuccessCancel")`, set `PostDodgeMark="Spot"` + ver + 1.0s guarded clear.
5. `src/ServerScriptService/Combat/MovementServer.server.lua` `DodgeCancel` — gate on was-actually-dodging, set `PostDodgeMark="Manual"` + ver + 1.0s guarded clear. Folded bugfix: clear the `Dodging` char attribute too (currently only `IsActing.Dodging`; expiry path clears both).
6. `src/StarterPlayer/StarterCharacterScripts/Animate.client.lua` `OnClientEvent` — `DodgeSuccessCancel` branch calls `InfoTable.Dodge.Stop()` (NOT `DodgeCancel()`).
7. `src/ServerStorage/Modules/Combat/CombatHelper.lua` `Attack` — post-gates: Mark → Swing copy, clear Mark, bump ver.
8. `src/ServerStorage/Modules/Other/StunHandlerV2.lua` `Stun()` — clear `PostDodgeMark` (banked punish dies on stun/parry).
9. `src/ServerStorage/Modules/Combat/PassiveManger.lua` — talent series reads `PostDodgeSwing` (Spot/Manual/nil); `Swing` cleared in `cleanupSwing`.

## Marker contract (talent series)

- `PostDodgeMark`: `"Spot"` | `"Manual"` | nil. Live 1.0s. Consumed at next swing start (whiff wastes it).
- `PostDodgeSwing`: per-swing copy for on-land talent procs.
- `PostDodgeVer`: version counter so stale timeouts can't clear newer windows.
- Server-authoritative only. Attributes replicate to client for UI. No `ClientTypes`/`ServerTypes` changes (no new methods).

## Accepted behaviors

- Dodge-cancel into parry keeps the mark (feint-to-parry rewarded).
- Being stunned/parried with a live mark deletes it (no banking through a punish).
- Directional dodges keep full recovery; only spot gets success-cancel.

## Open decisions

- Retention 0.20 vs 0.18 (default 0.20, measure top-end post-nerf).
- Astral Mode2 dodge ×2 keep vs ×1.5 (default ×1.5; ×2 = 20→29 studs standing).
- Attribute names (`PostDodgeMark`/`Swing`/`Ver`) — rename now, talents will reference them.
- AP 0.5s stun: pierce armour (recommended) vs respect.

## Verify matrix

- Travel logs post-nerf: ~10 / ~14.5 standing, +2-3 moving. No validator warnings on clean dodges.
- M1 into AP window: attacker `GotParried` + 0.5s `Stunned`, combo halted.
- SlashStorm (`ParryInterupt=false`) into AP: hitbox keeps ticking, attacker rooted 0.5s with overlay.
- Spot evade: punish immediately available; whiff wastes mark; 1.0s expiry.
- Stun/parry wipes banked mark. `MovementValidator` needs no changes (markers only).

---

## Fighting Momentum (locked 2026-09-29 Q&A)

Spot-dodge gimmick: while in combat, the combat system hijacks `MovementObj` Flow momentum — **momentum-boost efficiency drops 50%**, but swing speed + swing reset improve. The bar turns red via **tweened** UIGradient tint (no image work). Server-authoritative; players + NPCs.

Decisions: trigger = `InCombat` enter/exit (not spot-success, not a toggle). Scope = players + NPCs (shared `Flow.lua` formula covers both). Enforcement = server attribute truth + validator cross-check (exploiter `FlowBonus` spoofing gains nothing).

### Formula (NOT a GlobalMult — base speed untouched)

`Flow.lua` heartbeat (`~:172-174`):

```lua
-- before
momentumMult = 1 + (Momentum / 100) * 0.30
-- after (fighting reads server-set FightingMomentum attr)
momentumMult = 1 + (Momentum / 100) * 0.30 * (fighting and 0.5 or 1)
```

Full pool: ~`1.30x` → ~`1.15x`. `FlowBonus` chain/trick bonus (wallrun chains, mechanic jumps) keeps full value — only the momentum-pool term is halved.

### Swing side (`Speed.lua`)

New fighting term in `GetAttackSpeed` behind the `FightingMomentum` attr (opening bid `×1.25`). `CombatHelper` derives anim speed AND `swingReset/attackSpeed` recovery from that one value — single knob, zero `CombatHelper` changes. Do NOT reuse the `AttackSpeedMultiplier` attr (gear/talent territory). Watch the `swingReset/attackSpeed < 0.08` warn. Stacking note: AGL part caps `1.2`, fighting multiplies after → up to ~`1.5x` at high AGL.

### State + UI

- `FightingMomentum` bool attribute, server-set on combat enter, cleared on exit. Default `false` via `Helpful.EnsureCombatStates` (same home as the §8 states).
- `StaminaBars.client.lua`: `GetAttributeChangedSignal("FightingMomentum")` → **tween** momentum `Grad` to red while active, tween back after.
- Enter/exit hook: centralize on a `SetInCombat(char, bool)` choke in `Helpful` if the `InCombat` clear path is scattered (build Hunk 0).

### Spoof control

Attribute replicates down for honest clients; the validator ceilings speed from the **server's** attribute truth, never the client's copy. If `MovementValidator` hand-rolls the speed formula instead of calling the getters, it gains the fighting term (build Hunk 0b).

### Open decisions

- Constants `0.5` / `1.25` are opening bids — playtest feel decides.
- `InCombat` flicker: short-timeout clear could strobe the mult/tween; consider exit hysteresis (few seconds).
- Spot-dodge tie-in: keep `PostDodgeMark` system fully separate for now (one variable at a time).

---

## Air dodge buff (locked 2026-09-30: mult 1.15, air-only length 0.45)

`Data.lua`: `AirDodgeMultiplier 1.08→1.15` (flips the air penalty into a small bonus, still below the `1.5` double-jump bonus so jump→dodge keeps meaning), new `AirDodgeDuration = 0.45`. Ground `DodgeDuration 0.25` untouched.

`Dodge.lua` air path — every ground-budget hardcoded spot goes per-type:
- Gravity counter (`DodgeDuration*0.75`) → air uses `AirDodgeDuration*0.75` (longer flight needs proportional lift or the extra 0.2s is just falling).
- Curve: stretch air decay to `0.45 − accel − 0.07 = 0.34` (vs ground `0.29`). Accel/cruise/snappy start untouched — longer glide, same snap.
- Flag clear + `stopDur` go per-type (air `0.45`). The longer `Dodging` evade window IS the buff surface.

`MovementServer`: carry dodge type in `ServerRequest("Dodge", ...)` (client sets `Type="AirDodge"` before requesting) so the travel window picks 0.25/0.45 — else warn-spam on every clean air dodge. Expected distance follows from the window; gravity term already exists for air.

Cooldowns unchanged (`0.55`). Eyes-open: 0.45s air evade shifts meta toward air defense (intent); anims authored for 0.25 may end early (anim-speed fix if so, not code).

### Verify additions

- Travel logs: air distances measured fresh post-change; ground punish-pass behavior unchanged.
- Combat enter: momentum bar tweens red, flow efficiency halved at full pool, swing/reset up; exit restores + tweens back. Spoof test: faked `FlowBonus` gains nothing.

---

## Evasive pass (locked 2026-10-10 Q&A)

Philosophy: dodging is **easy but profitless** — pure defense, never a punish enabler by itself. A mistimed dodge **is** punishable (action-locked for the dash, 20 stam poorer). Anims retuned against the mover times below, not the old 0.25-only read.

### E1. Timing truth (measured from `Dodge.lua` + `Data.lua`, live)

Side dodge (A/D grounded) is `Type="Normal"`. It has two times — anims must pick the mover one:

| Variant | Evade (`Dodging=true`, pre-evasive) | Mover lives (`Stop()`) | Curve | CD / cost |
|---|---|---|---|---|
| Ground directional (W/A/S/D, incl. side) | 0.25s (`DodgeDuration`) | **0.40s** (`0.04 accel quad + 0.07 cruise + 0.29 decay cubic`, `Dodge.lua:273-274,432-436`) | `peak = min(MaxDodge, DodgeSpeed*1.18*speedFactor + retained)`, `speedFactor` 0.85-1.6, retention 0.20 | 0.55 CD, 20 stam |
| Spot (`HeldKey None`, no LV) | 0.25s | none (`stopDur = 0.25`) | — | same |
| Air | 0.45s (`AirDodgeDuration`) | 0.45s (decay stretched `0.45-0.04-0.07 = 0.34`) | `x1.15` mult, gravity `Gravity*0.45*0.75` curve-scaled | same |
| Air bonus (double-jump → dodge) | same 0.45 | same | `x1.5`, 1.0s window, consumed on use | — |
| Dive (E air stance) | open-ended | no timer (Landed / DoubleJump / death only) | `cur += 170*dt` cap 180, arc 0.65s, bias 0.15→0.60 | 0.55 CD, 20 stam |
| DodgeCancel (RMB) | kills evade early | kills LV early | — | 0.5 CD, refunds stam, banks `Manual` 1.0s |

Flow extras: `OnDodgeStart` locks `IsTransitioning` + pins `WalkSpeed=BaseSpeed`; `OnDodgeEnd` + `SprintRestoreDelay 0.05` + `IntentMemory 0.35`. Validator cushion `Buffer_distance 10`.

Anim guidance: author side-dodge at **0.40s** for full displacement, or **0.25s + 0.15s recovery tail** to read i-frames honestly. Old 0.25-only anims end early over the tail.

### E2. Flag lives to movement end (locked)

Delete the early `task.delay(budgetWindow)` flag-clear (`Dodge.lua:375-382`). `Stop()` (`:437-439`) becomes the single clear: 0.40 ground / 0.45 air / 0.25 spot. `MovementServer DashDur` goes per-type (same three numbers) so server `Dodging=false` matches client `Stop()` — else cross-boundary mispredicts.

Free effects (zero extra code): stamina-regen stall + `WalkSpeed` pin + swing/parry lock all extend to 0.40. That lock IS the combat recovery — no new lock system. `CancelConflictingActions` + validator `blocked while Dodging` already prevent mover stacking, so chaining movement after is free but attacking out of the dash is not.

Tradeoff owned: ground evade goes 0.25 → 0.40 (+60%). Lights (0.25) / mediums (0.30) become reaction-dodgeable; heavy 0.40 goes from tight trade to free escape; SmallFry (ReactionTime 0.35) can never catch a directional, only bosses (0.15) re-face. Accepted per philosophy.

### E3. Lingering frames — AGL-scaled, evade-only, cap 0.45 (locked)

No linger exists today (evasion is binary on the bool). New knobs in `Data.lua`: `LingeringBase 0.05`, `LingeringAGLStrength 0.10` (opening bids). Formula in `Speed.lua` next to `GetDodgeSpeed`:

`linger = LingeringBase + LingeringAGLStrength * (AGLMult(AGL) - 1)`, combined `flag + linger <= 0.45`.

At AGL99 (`AGLMult ~2.04`): `0.40 + 0.05 = 0.45`. At AGL10: `0.40 + 0.00 = 0.40`. AGL buys at most one extra swing-frame, never a full dodge. Talent flat `+0.02-0.05` (`PassiveManger.GetLingerBonus`) adds to the same stamp, additive after curve, same cap.

Implementation split (load-bearing): linger extends **evade only** via `DodgeLingerExpire = tick() + linger` stamped at `Stop()`, checked in `Helpful.CheckForStatus` as `Dodging OR tick() < LingerExpire`. **Action lock still ends at `Stop()`** — linger must never delay your own punish or it feels awful. Server owns the stamp (same `task.delay(DashDur)` site). Does NOT go in the SubStats/MF doc — design lives here; optional one-line `EvasionLinger` in `BuildSubStats` later.

### E4. Directional talent triggers (locked — separate channel)

Directional branch today mints nothing (`BlockModule.Dodging:533-535` is a VFX comment). Future talents reading only `PostDodgeSwing` would leave directionals invisible forever. Fix: **two channels, not one.**

- Punish channel (unchanged): `PostDodgeMark Spot/Manual`, directional never touches it. Directional can't enable a punish swing — philosophy holds.
- Talent channel (new): `DodgeTalentMark = "Spot" | "Ground" | "Air"`, `DodgeTalentDir = CurrentMoveKey` (W/A/S/D/None), `DodgeTalentVer/Expire` — stamped on EVERY successful evade (spot, directional, air, linger-window) in the shared tail next to `DodgeLanded`. Same 1.0s ver-guarded lifecycle, cleared on stun alongside punish marks. Reader `PassiveManger.GetDodgeTalent` mirrors `GetPostDodgeSwing`. Directional success still does NOT early-release, does NOT fire `DodgeSuccessCancel`, keeps full 0.40 lock + 20 cost. The mark is information, not advantage.

Build order: `BlockModule` stamp → `PassiveManger.GetDodgeTalent` → `StunHandlerV2` clear → `StatesViewer` debug mirror. `CombatHelper` untouched (talents own their consume logic; punish keeps whiff-wastes-it).

### E5. t=0 flow table, combat dodge (ground directional)

No vault copy existed — built from code 2026-10-10:

| t | Client | Server | Combat read |
|---|---|---|---|
| 0.00 | Q → gates: `IsActing.Dodging?`, CD 0.55, `CheckForAttributes`, `CheckStamina` 20 | — | attacker mid-swing |
| 0.00+ | `OnDodgeStart` (transition lock), `Dodging=true`, `SetIntent("Dodge")`, anim `Dodging[HeldKey]` Play, LV `peak*0.75` instant, `ServerRequest("Dodge")` | `Validate` → `ManageStamina` 20 → `Dodging=true`, `DodgeExpire=tick+0.40` (post-E2), budget start | `CheckForStatus` sees `Dodging` → `BlockModule.Dodging` → evade + `DodgeLanded` tag + talent stamp |
| 0.04 | accel ends, peak | — | M1s (`SwingReset` 0.117-0.233) still in startup — dodge wins clean |
| 0.15 | cruise ends, cubic decay | — | NPC Reaction 0.15-0.35: boss re-faces, small-fry can't |
| 0.40 | `Stop()`: LV dead, anim stopped, `OnDodgeEnd`, sprint restore +0.05 | `Dodging=false`, travel check (`speed*time + 10`) | evade ends (+linger to 0.45 max). Spot already banked `Spot` 1.0s; directional banked talent only |
| 0.40-0.45 | linger evade-only window (no action lock) | same stamp read | late-tail evades still proc talents |
| 0.55 | CD clears | — | vs `GotParried 1.2` / `GuardBreak 1.35`: dodge CD fits inside, parry still stronger |

Viability read: dodge beats every light/medium on reaction (evade 0.40 + displacement 10-14.5 vs M1 range 6-9), loses to reads (full 0.40 action lock + 20 stam vs swing 2 → ~5 dodges then broke; finisher `+0.7s` swings catch linger). Air 0.45 is the meta outlier by intent. Linger cap 0.45 keeps heavies functional as punish tools.

### E6. Verify (evasive)

- Side dodge: `DodgeExpire = tick()+0.40`, evade at t=0.30 passes, swing locked till 0.40, regen stalled till 0.40, CD 0.55 from `Stop()`. No validator warn-spam.
- AGL99 + talent: expire never exceeds `Stop()+0.05`.
- Directional evade → `DodgeTalentMark="Ground" Dir=A/D`, `PostDodgeMark=nil`. Spot → both. Stun ≤1.0s clears both.
- Whiffed directional at 0.40 into Katana recovery (0.188): attacker punishes first.
