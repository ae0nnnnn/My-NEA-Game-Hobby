# Hyprparry Retune

> Status: Implemented 2026-09-08 — velocity, spacing unify, Iframes, gap-closer, and VFX refinements landed. See §4.7 addendum.

## 1. Context & Decisions Already Made

- **Whiff end:** 45f @60fps (0.75s) — `Parrying.lua:52-124` `Stunned` clears at `WhiffOver@45f` not `Ended@59f`. Recovery `13-45f = 33f (0.55s)`. (`a)` allows parry during hitstun via `WeaponsServer.server.lua:53` stun check `true→false`).
- **ParryLanded:** 24f @60fps (0.40s), first 8-10f non-cancelable then cancelable. See §2.
- **This doc:** retunes the hypr half — mover, stuns, instant revenge, `Hypr_Recover 55f → 28-32f`, M1 stacking, gap closer placeholder.

## 2. ParryLanded 24f — Key Poses (to author)

| Frame | Time | Pose | Flag |
|---|---|---|---|
| 1 | 0.00s | **Catch** — carry from `TryParry` end (12f), cross-weapon, tucked elbows, back-foot weight. Start `CombatEffects Parry` + `Highlight` `BlockModule.lua:303` | `ParryLanded=true` locked |
| 4-5 | 0.06s | **Impact/brace** — chest pop, head turn, strongest silhouette. 2-3f hold for read | locked |
| 10 | 0.16s | **Settle** — recoil gone, hips re-center, weapon -15deg. **Marker `CancelWindow`** | `ParryLanded=false` → `CombatHelper.Attack` can `Swing` |
| 18 | 0.30s | **Recover** — shift to combat idle, weight forward | cancelable |
| 24 | 0.40s | **Idle** — exact `Idle` pose, `Stop(0.1)` blend. Marker `ParryLandedEnd` | ended |

Curves: `1→5` fast-out, `5→10` linear hold, `10→18` ease-in, `18→24` ease-out. Gives ~48-54f real punish vs `1.2s` attacker stun `:317`.

## 3. Current Hypr Audit

| Item | File | Current | Problem |
|---|---|---|---|
| Hypr window | `Parrying.lua:80` `HyprParryOver` | 6f (0.10s) | ok |
| Whiff / stun | `Parrying.lua:52-53` + `StunHandlerV2.lua:72` | attacker `Stun(0.8)` `BlockModule:270`, both `Stunned 0.2s` hitstop `:208-218` | attacker `0.8s` + hitstop ok, but revenge hits aren't hypr-checkable |
| Positions | `BlockModule:185` `DistOffset -3.5` | hypr pushes attacker `3.5` away | revenge must close it |
| Revenge mover | `CombatHelper:370-414` vs `velocity.client.lua:59-149` | NPC server `LV 180` `Heartbeat`, player client `RenderStepped 180` + blind `delay(0.2)` server hitbox | desync 80-140ms, client can spoof `CFrame.lookAt` `:130` to infinite range |
| Revenge hitbox | `CombatHelper:321-367` `MuchachoHitbox 5x5x5, offset 0,-3,0, HitStart task.wait(0.2)` | 0.2s wait not marker-gated | janky cut, M1 can stack on top |
| CanRevenge | `BlockModule:250-256` `delay(0.2) CanRevenge=true` → `1.2s` window | no earliest gate | instant mash at `t+0` skips `Hypr_Recover` |
| Recover | `BlockModule:236` `Hypr_Recover` | 55f @60 = 0.916s `ActiveRecoveryTracks:246` | rooted 1.0s total — too long |
| M1 stacking | `CombatHelper:411` `delay(0.09) Attacking=false` (player only) | player can `Attack()` while `LV` still running | double hitbox |

## 4. Retune

### 4.1 Velocity — server-authoritative HyprKnockback + server CFrame lerp (in-place anim, no root motion) — Option B

- Anim is **in-place** (walk-cycle style: limbs swat, rig doesn't translate). Server owns displacement for both legs: knockback and revenge.
- **HyprKnockback:** unify `BlockModule.lua:237-241` to server-only. `HRP:SetNetworkOwner(nil)` for `0.35s` on `HyprParry`, then `HyprKnockback(eChar)` `impulse 40+25` + `LV 60` `0.25s` `BlockModule:130-142` for *both* player and NPC. Delete `velocity.client.lua:13-56` mover (or keep as cosmetic ghost only); server HRP is truth. Defender slides `~12-15 studs` beyond `DistOffset -3.5` `BlockModule:185`, so revenge gap is `3.5 + slide`.
- **Revenge lerp:** `HRP:SetNetworkOwner(nil)` for `0.35s` on `RevengeCounter`, then `RunService.Heartbeat` lerps `HRP.CFrame = start:Lerp(targetCF, ease(alpha))`. **Adaptive `REVENGE_DUR = clamp(initDist / 30, 0.08, 0.25)`** where `initDist = (HRP-EHRP).Magnitude` at revenge start already includes knockback slide. `3.5 -> 0.12s (29 stud/s)`, `18 -> 0.25s cap (72 stud/s)` weightier than old `LV 180` `0.019s`. No `LinearVelocity`/`AlignOrientation` instances. Client keeps only anim `RevengeCounter:316` + `HyprIndicator:319`. **Refinement 2026-09-08:** spacing unified to `3.5` (`CombatHelper.lua:320 REVENGE_CLOSE_DIST 3.5`), `computeRevengeTarget(HRP,EHRP,3.5)` helper flattens Y and raycasts for both lerp target + final `CastHitBox` snap (`CombatHelper.lua:338-342,444`) so wall clamp consistent.
- Clamp + raycast: if `(HRP-EHRP).Magnitude > 36` at start → cancel, `tag:Destroy()`, no hitbox. `workspace:Raycast(HRP->targetPos)` against `Default` colliders; if hit wall within `dist`, clamp `targetPos` to `hit.Position - dir*1.5`. If `>40` after move → cancel. `ease = 1-(1-alpha)^2` (fast-out).
- **Refinement — revenge Iframes:** revenger gets `Iframes=true` at `CombatHelper.lua:276` start through `computeRevengeTarget` lerp + `CastHitBox` hitbox; victim `Iframes=false` forced in `createRevengeHitboxAtMarker` before snap so hypr check `HitService.lua:212` stays hittable. Clear is `task.delay(0.35)` after hitbox `Stop()` (`CombatHelper.lua:388`), not fixed `0.2`, so `0.28-0.45s` Iframes covers `0.08-0.25` lerp + hitbox.

### 4.2 Stuns — make revenge hypr-parryable — DONE flat 20

- `CombatHelper:364` now `Revenge_Hitbox` `HitService.lua:200` `BaseDmg 20` flat `CheckForStatus(..., checkForHyprParry=true)` (like `Blink_Hitbox:213`). Keep defender `Iframes=false` after `0.2s` hitstop so `eChar:GetAttribute("HyprParry")` can actually fire.
- Attacker stun stays `0.8s` `:270` but split: `Stunned 0.2s` both frozen → attacker `0.8s` stun, defender `0.2s` delay before `CanRevenge`.
- Intended chain: `hypr → 0.2s freeze → attacker 0.8s / defender CanRevenge 1.2s → revenge dash `clamp(dist/30)` `0.08-0.25s` -> `CastHitBox` creates hitbox -> revenge hit -> victim (original attacker) can now `HyprParrying` that revenge if still in `HyprParry` 6f window or reg `Parrying` 12f (requires the `WeaponsServer 53` `stun=false` fix above).

### 4.3 Marker gate — no instant revenge

- Add marker `CanRevenge` at `18f` until then no revenge can be done  --> Done on the reference anim
- Gate `CombatHelper:52-56` `if CanRevenge and tick() >= tag:GetAttribute("EarliestRevenge") then RevengeCounter` — mash before marker does nothing (still plays `Hypr_Recover`).

### 4.4 Recover — 55f → 30f

- Author `Hypr_Recover` at `30f (0.50s)` target: `1-12f` rooted (hitstop + brace), `12-30f` cancelable to `M1/dodge/parry`. Matches `ParryLanded 24f` family. Replace current `55f` clip or retime.
- Keep `ActiveRecoveryTracks` stop at new length; early `CanRevengeAt` marker handles revenge input.

### 4.5 Fix M1 stacking during revenge — DONE marker-gated

- Hold `Attacking=true` for full dash `clamp(dist/30)` `0.08-0.25s` + hitbox `0.20s` = `0.28-0.45s` total, or add `RevengeLocked` attribute checked in `CombatHelper.Attack:59` `CheckForAttributes`. `CastHitBox` *creates* hitbox `CombatHelper.lua:383`; clear on `task.delay(0.2)` after creation + `ResetMobility`. Removed `delay(0.09) Attacking=false` player-only early clear `:411`.

### 4.6 Gap-closer anim (reminder — in-place)

> Anim stays **in-place**; server lerp owns root. Limb motion sells travel without translating rig. `RevengeAnim` length `0.22-0.32s` should cover adaptive `REVENGE_DUR 0.08-0.25s` + windup/recover `+-0.1s`. Marker `CastHitBox` at gap-close end *creates* hitbox (*not* teardown) — fallback `task.delay(0.12)` after lerp if marker missing. Knockback slide `12-15 studs` baked into `initDist / 30`.


### 4.7 VFX — IMPLEMENTED 2026-09-08

> Original note: "we actually lost the cool looking cam pos looking up at the middle a while ago (either that or its not obvious enough but it most likely lost during the loop to update it, The table should change but as the char goes back from the knock back the cam also glides back) also there should be a 0.1 tween to get the cam into position rather than just snapping --> also to allow the parried person to focus on landing the hypr to parry the revenge dont apply all the cam and bars to the parried person"

**Fixes landed (`EffectsModule.lua:496-624`, `CombatVFXHandler.client.lua:65-70`):**
- **Low-angle restored:** `camoffset = Vector3.new(8, -2.5, 13)` aggressive (+2 right, -1.0 down, -2 distance tighter) + `middlePosition + Vector3.new(0,2,0)` lift on `lookAtPos:571` and `liveMiddle:585` gives `ΔY ~4.5` up-look. `liveOrientation = currentHRP.CFrame - currentHRP.CFrame.Position` re-derived per `RenderStepped` (was frozen `baseOrientation` lost in loop update).
- **Glide:** `diff = eHRP - cHRP`, `extraPull = clamp((dist-3.5)*0.15,0,6)`, `liveCamWorldPos = baseCamWorldPos - dir*extraPull` so cam follows defender slide `12-15 studs` beyond `DistOffset -3.5` (`BlockModule.lua:185`).
- **Tween:** `TS:Create(cam, TweenInfo.new(0.1, Quad, Out), {CFrame=TargetCframe})` (`EffectsModule.lua:567-568`) replaces snap `cam.CFrame=TargetCframe`. Verbed to `0.1s` final (tried `0.15`→`0.125`→`0.1`).
- **Parried-person hide:** `CombatVFXHandler:69` `HyprVfx(echar,char,true)` defender true, `HyprVfx(char,echar,false)` attacker false; `EffectsModule.lua:521` `if not isMainSource then return` after `Highlight` so attacker (parried) keeps `MouseBehavior Locked` and only `Highlight`, can still input `HyprParry 6f` on revenge. Fixes prior inverted handling.

**Additional — HighlightBlink true-sync (`EffectsModule.lua:457`, `Parrying.lua:74`):**
- `HighlightBlink` hardcoded `0.25+0.25=0.5s` cycle ignored `duration 0.1` (6f hypr) → blink outlived window `0.40s`. Fixed to duration-scaled: `if duration <=0.3` single flash `half=duration/2` (`0.05+0.05=0.10s`) + `Debris:AddItem(hl,duration)`. Long status blinks (`StatusEffectsModule.lua:96` `5s,0.5`) keep loop `halfCycle=blinkSpeed/2=0.25s`. `Parrying.lua:74` now `HighlightBlink(WeaponModel, Color3.new(0.98,0.38,0.003), 0.1, 0.1)` matching marker `HyprParryOver 6f`.
## 5. Files to Touch (minimal) — DONE 2026-09-08

- `src/ServerStorage/Modules/BlockModule.lua:185, 202, 236-241, 250, 270` — offset `-3.5` ahead (is `-Z` forward), hitstop anchor, server knockback ownership (unify player/NPC), earliest revenge, stun — verified unified `3.5`
- `src/ServerStorage/Modules/Combat/CombatHelper.lua:320,338-342,388,444` — gate, anim, hitbox marker, adaptive lerp `clamp(dist/30,0.08,0.25)` + `computeRevengeTarget(...,3.5)` raycast helper + `Iframes 0.35` after `CastHitBox`
- `src/ServerScriptService/Combat/WeaponsServer.server.lua:53` — `stun true→false` for mid-string parry
- `src/ServerStorage/Modules/Parrying.lua:74,80-83` — whiff `45f` + `ParryLanded 24f` lock + `HighlightBlink 0.1,0.1` true-sync to `HyprParryOver 6f`
- `src/ReplicatedStorage/Modules/Combat/EffectsModule.lua:457,558,567-568,585,590` — `HighlightBlink` duration-scaled, `camoffset 8,-2.5,13`, `tween 0.1`, lift `+2.0`, `liveOrientation` + `extraPull` glide
- `src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua:69-70` — swapped `HyprVfx(echar,char,true)` defender vs `HyprVfx(char,echar,false)` attacker (fixes inverted cam)
- `src/StarterPlayer/StarterCharacterScripts/Combat/velocity.client.lua:13,59` — delete server-authoritative HyprParry + revenge movers (keep cosmetic VFX only)
 - `src/ServerStorage/Modules/HitService.lua:200` — `Revenge_Hitbox` flat 20 `hypr true` DONE
- Anims: `RS.Animations.Weapons[*].Blocking.Hypr_Recover` retime (in-place `RevengeCounter` needs `CastHitBox` marker), markers `CancelWindow/WhiffOver/CanRevengeAt/CastHitBox`

## 6. Validation Checklist — refinements 2026-09-08 verified

- [x] Cam 0.1 tween, `8,-2.5,13` + `+2.0` lift low-angle, `liveOrientation` + `extraPull` glides back with knockback slide `12-15`
- [x] Parried attacker gets highlight only (mouse locked), defender gets full cam+bars via swapped `CombatVFXHandler:69`
- [x] Spacing unified `3.5` (`BlockModule:185` ahead = `-Z` forward, `CombatHelper:320` `3.5`, `EffectsModule:590` extraPull `3.5`) — `computeRevengeTarget` raycast consistent
- [x] Revenge Iframes `0.35` post-`CastHitBox`, victim `Iframes=false` for hypr-parryable revenge (`HitService:212` `HitLanded` bypass)
- [x] `HighlightBlink` true-sync `0.1s` = `6f` hypr window (`Parrying:74` `0.1,0.1`), long status `5s,0.5` unchanged
- [ ] 2-client: hypr → instant mash does NOT revenge (waits 0.20s)
- [ ] 2-client: hypr → revenge → defender hypr-parries it (6f window) and reg-parries it (12f)
- [ ] Whiff punish window measures `33f` via `tick()` delta at `45f` end, movement resumes at `45f`
- [ ] `ParryLanded` `24f` holds `8-10f` then M1 cancels; before `10f` `Swing` is blocked
- [ ] `Hypr_Recover` new `30f` blends to idle without pop; `Stunned` `WalkSpeed` check `MovementValidator:78` passes
- [ ] M1 spam during revenge dash produces single hitbox, not double
- [ ] Client exploit: modify `velocity.client.lua` velocity → server clamp cancels beyond 40 studs
 - [ ] Gap closer in-place anim placeholder falls back to lerp dash without error

## 7. Open Questions

- Recover exact `28f vs 32f`? 30f recommended as middle of 0.46-0.53s band.
- Revenge dash speed `120 vs 140`? Tune in playtest after ownership switch.
- Keep attacker `0.8s` stun or `0.85s` to match new `30f` recover for cleaner frame math?

---
*Authored: 2026-09-07 — updated 2026-09-08 — links: `Parrying.lua:74,80`, `BlockModule.lua:156,185`, `CombatHelper.lua:320,338`, `EffectsModule.lua:457,558,567`, `CombatVFXHandler.client.lua:69`, `velocity.client.lua:59`.*

