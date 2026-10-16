# Movement Plan — Ground Bounce (M1) and Roll (Q)

Date: 2026-08-19
Status: Planned — approved, build not started
Scope: Two new landing-based movement mechanics: an M1 "floor bounce" (weapon out, angled down, bounce on landing for speed + momentum, stamina cost, entry-velocity based) and a Q "roll" (contextual off the dodge, absorbs most fall damage, always refunds stamina, chains with Space into a medium-arc jump).

---

## Shared — Landing Window Capture

**File:** `src/StarterPlayer/StarterCharacterScripts/Animate.client.lua:538` (existing `Landed` handler)

The just-landed frames are available via `Humanoid.StateChanged → Enum.HumanoidStateType.Landed`, already wired on both client (`Animate.client.lua`) and server (`FallDamage.lua`). Extend the client `Landed` handler to record onto `MovementObj.States`:

- `JustLandedAt = os.clock()` — window ~`0.12s`
- `LastFallSpeed` — downward entry velocity magnitude at that Landed
- `WasDiving` — camera was pitched down while falling

**Key decision (confirmed):** the landing window opens on the exact `Landed` frame. Both mechanics MUST be hit inside the window (tight timing) — no buffering during the fall.

---

## Mechanic 1 — M1 Ground Bounce

**Files:** `Keybinds.client.lua:366` (M1), new `src/ReplicatedStorage/Modules/Movement/Mechnanics/GroundBounce.lua`, `MovementServer.server.lua`, `MovementValidator.lua`, `Helpful.lua` + `ClientHelpfull.lua`, `Data.lua`

- **Trigger:** M1 pressed inside the just-landed window with:
  - weapon `Equipped`,
  - `LastFallSpeed` above threshold (significant fall),
  - `WasDiving` (approached angled to the floor).
- **Routing:** M1 in this state diverts to `GroundBounce.Start` instead of the normal Swing path (`combatEvent:FireServer("Swing")`).
- **Boost:** `up(lastFallSpeed × UpFactor) + forward(camFlat × ForwardFactor)`, applied as ~0.5s `LinearVelocity`; capped to the validator's global speed budget.
- **Cost:** stamina, magnitude based on entry velocity, capped. New `MovementEvent` action `"GroundBounce"`.
- **Flow:** feeds `flow.Momentum` + `FlowManager.OnMechanicJump` (matches existing jump mechanics).

---

## Mechanic 2 — Q Roll

**Files:** `Keybinds.client.lua:178-187` (Q), new `Movement/Mechnanics/Roll.lua`, `MovementServer.server.lua`, `MovementValidator.lua`, `FallDamage.lua`, `Animate.client.lua:460` (Space), `Data.lua`

- **Input resolver (confirmed):** still Q. Context-split via the landing window:
  - Q inside `JustLandedWindow` + not already `Rolling` → **roll**.
  - Q anywhere else → **dodge**, 100% unchanged.
  - While `Rolling`, Q is ignored (cooldown covers re-trigger).
- **Behaviour:** brief ground speed burst + roll anim, `IsActing.Rolling = true` for `RollDuration`, then standard stop/restore (parallels `Dodge.lua`, does not replace it).
- **Fall damage absorb:** `FallDamage.lua` at its existing `Landed` hook — if `Rolling`/`RecentlyRolled` grace, `damage = ceil(damage × RollDamageReduction)` (e.g. 0.2).
- **Stamina:** server always refunds `Stamina += RollRestore` (capped at `MaxStamina`), not only on absorbed falls. Flagged tradeoff: roll is a free stamina-recovery tool on cooldown.
- **Space chain:** Space during `RecentlyRolled` → `Roll.JumpCarry` (medium fwd+up impulse, slight arc) instead of the double jump.

---

## Mechanic 3 — Slide-Boosted Normal Jump (New — 2026-09-21)

**Files:** `Data.lua` (new `SlideJump*` keys), `Movement/Ultils/Flow.lua` (store + query), `Movement/Mechnanics/Crouch.lua` (exit stamp), `StarterCharacterScripts/Animate.client.lua:475` (Space handler), `MovementServer.server.lua` (mirror), `ClientTypes.lua` (types)

- **Trigger:** grounded `Space` pressed while `MovementObj.States.ISSliding == true` **or** within `SlideJumpWindow = 0.20s` after `OnSlideEnd`. **Normal jumps only** — double-jumps (`IsInAir` + `DoubleJump.lua`) are untouched by this buff (user decision 2026-09-21).
- **Buff:** both axes, start high then taper with slide speed:
  - `speedBonus = SlideJumpSpeedBonus (25) * clamp(exitSpeed / SlideMaxSpeed, 0.2, 1)` — forward along flattened camera `LookVector` (fallback `HRP.LookVector`).
  - `heightBonus = SlideJumpHeightBonus (25) * clamp(exitSpeed / SlideMaxSpeed, 0.2, 1)` — vertical `up`. Values are AGL-aware via `SpeedMods.GetJumpSpeed` / `GetMovementSpeed` so `IsLow` and `DodgeSpeedMultiplier` still apply. Effective range: dying slide (~5 studs) -> ~5 bonus, full 60 studs downhill -> full 25. Downhill multiplier optional future knob.
  - Applied as a short `LinearVelocity` (0.20s, `RelativeTo=World`, `MaxForce=inf`) additive to the native `Humanoid.JumpPower` — so we don't fight `Humanoid.JumpPower/JumpHeight` directly. Equivalent to `VaultBoost/VaultUp` pattern (`MovementServer.server.lua:138`).
- **Flow storage:** `Flow.lua` adds `LastSlideEndTime = os.clock()` + `SlideExitSpeed = StoredVelocity.Magnitude` on `OnSlideEnd`. `FlowManager.GetSlideJumpBuff(MovementObj) -> (speedBonus, heightBonus, valid)` checks `os.clock() - LastSlideEndTime < SlideJumpWindow` or `ISSliding`. Consumers (client + server) call the same helper so budget stays coherent.
- **Server mirror:** `MovementServer.server.lua` `SlideEnd` stamps the same fields server-side. No new kick — slide-jump is `blocked` if window expired, not `spoof`. Anti-cheat distance budget for dodge still uses `DodgeDuration (0.25)`; slide-jump tail stays below `ExSprintFallback*1.5` so `ActiveDodges` budget unchanged.
- **Why normal-only:** keeps double-jump pool (`FreeJumps`) and `AirDodgeBonusWindow` orthogonal; slide->double jump stacking would overshoot `MaxDodgeSpeed` and double-count AGL. Ground hop fantasy only.

## Mechanic 4 — Floaty Dash Curve (Built — 2026-09-24, merged from Dodge Floaty Curve doc)

**Files:** `Data.lua` (`DodgeAccelTime/DodgeDecayTime/DodgePeakScale/DodgeMinCarry/AirDodgeCamUpAngle`), `Movement/Mechnanics/Dodge.lua` (heartbeat curve), `Movement/Ultils/Flow.lua` (handoff), `MovementServer.server.lua` (budget window note), `Movement/Mechnanics/Wallrun.lua` + `Movement/Objects/Movement/init.lua` (Wallrun guard), `Data.lua` validator

- **Problem (from Dodge Floaty Curve 2026-09-22):** `Dodge.lua:194` did `lv.VectorVelocity = dashDir*DodgeSpeed + retained` then `task.delay(0.25, Stop)` — rectangle (0 -> 75 -> 0 instant). Feels stiff: zero accel, zero decay, `AlignOrientation` snap, `WalkSpeed` locked, `gravityCounter = Gravity*DodgeDuration*0.75` constant hover then flat drop, anti-cheat budget 0.25s but perception wants 0.35s.
- **Fix (heartbeat 3 phases, built):** drive `LinearVelocity.VectorVelocity` every `Heartbeat` for `totalDur = Accel 0.04 + 0.07 cruise + Decay`:
  - Phase 1 — **Sharp accel** `0 -> peak` over `DodgeAccelTime = 0.04s` with `easeOutQuad` and `startPeakFraction 0.75` (peak = `CalculateDodgeSpeed()+retained` capped `MaxDodgeSpeed * DodgePeakScale 1.18 * speedFactor 0.85-1.6`). Quad chosen for faster initial rise vs Cubic mush.
  - Phase 2 — **Cruise** `0.04 -> 0.15s` `lerp(peak*0.95, peak)` — holds momentum.
  - Phase 3 — **Slow decay** `0.15 -> totalDur` with `easeOutCubic` down to `walkSpeed * DodgeMinCarry 0.32` then handoff to `Flow.CurrentSpeed` lerp (`GroundedLerpAlpha 0.22`). Perceived `0.40s` (0.04+0.07+0.29), budget stays `0.25s` for anti-cheat — tail decays below `ExSprintFallback*1.5` so no validator change. Air `gravityCounter = Gravity*DodgeDuration*0.75` now scaled by `curve(t)` (`ratio = cur/peak`) so hover fades.
- **Built Data (current, not planned):** `DodgeAccelTime 0.04, DodgeDecayTime 0.29, DodgePeakScale 1.18, DodgeMinCarry 0.32, AirDodgeCamUpAngle 90` (was 45 -> 48 -> 90 for true vertical when looking straight up), `AirDodgeMultiplier 1.08, Bonus 1.5`. All strict-typed in `export type DataSet`.
- **Align + AutoRotate (built 2026-09-24):** gated to `W-only` (`shouldAlign = HeldKey=="W" and Type~="SpotDodge"` — includes no-input air `None->W` at `Dodge:170`, excludes `A/S/D` and `SpotDodge` at `Dodge:177`). `shouldAlign` creates `AlignOrientation DashRotation` with `Responsiveness 18` (~0.14s 90% eased, not snap 50) and `Hum.AutoRotate false` (restored `if algin then true` at `Stop`), ground `W` yaw `dashdir.XZ`, air `W` full 3D `launchDir` (`lookAlong(launchDir)` where `launchDir = (flat + Vector3.new(0,tan(pitch),0)).Unit, pitch = 90*clamp(LookY,0,1)`). `A/S/D` keep LV but no align.
- **Wallrun murder fix (built 2026-09-24):** `Wallrun.lua:363 or Dodging` + `Movement/init.lua:93 if Dodging then blocked` — `Heartbeat:442 Wallrun.Start` every frame no longer `CancelConflictingActions("WallRunStart") -> tryStop("Dodge")` 13ms into air dodge (diag `15:18:29.453` `lv gone!`). Mirrors `MovementValidator.lua:106 blocked if Dodging` for `WallRunStart`.
- **Air dodge animation (2026-09-21 addendum, still valid):** when `isAir && HeldKey=="W"` (or no-input → `W`) play `InAir.W` (or `FwdSpin` if present) else `InAir[HeldKey]` with fallback `InAir.W or Dodging[HeldKey] or Dodging.W` via `pcall` then guarded `Play` (lean restored to `if DodgeAnim then Play` after diag strip). No gameplay stat change, pure swap. Spin rate via `DodgeDuration+DodgeDecayTime`.
- **Speed-over-t (built, base AGL 10 ground no retained):**

| t | old (rect) | new (curve) |
|---|-------------|-------------|
| 0.00 | 0->75 | 0->~30 |
| 0.04 | 75 | ~68 (accel) |
| 0.08 | 75 | 75 peak |
| 0.12 | 75 | ~70 cruise |
| 0.20 | 75 | ~45 decay |
| 0.25 | 75->0 snap | ~25 still rolling |
| 0.35 | walk lerp | -> walk lerp (smooth) |
| 0.40 | - | walk lerp end |

## Anti-Cheat

Both mechanics must survive `MovementValidator`:
- New validated actions `"GroundBounce"` and `"Roll"` — rate entries + gates (`RATES` table in `MovementValidator.lua`).
- Server gates both on its **own** canonical `Landed` timestamp (MovementServer sees `StateChanged`), so a spoofed "I just landed" cannot pass.
- Bounce speed capped within the speed-budget cap to avoid the dodge spoof-kick category.
- `Rolling` is a server-authoritative attribute (set + cleared by server via `task.delay`) so fall-damage absorption has no client-spoof surface.

---

## Config (`MovementData.Data` — built values)

```
GroundBounce = { FallSpeedThreshold, LandingWindow, UpFactor, ForwardFactor, SpeedCap, StaminaCost }
Roll        = { Duration, Speed, StaminaRestore, DamageReduction, Cooldown,
                JumpCarryForward, JumpCarryUp, ChainWindow }
SlideJump  = { SlideJumpSpeedBonus = 25, SlideJumpHeightBonus = 25, SlideJumpWindow = 0.20,
               SlideJumpMinScale = 0.2, SlideMaxSpeed = 60 (existing) } -- normal-only, speed/height scale with exitSpeed/SlideMaxSpeed
DodgeCurve = { DodgeSpeed = 75, MaxDodgeSpeed = 120, DodgeDuration = 0.25 (budget, not perception),
               DodgeAccelTime = 0.04, DodgeDecayTime = 0.29, DodgePeakScale = 1.18, DodgeMinCarry = 0.32,
               AirDodgeMultiplier = 1.08, AirDodgeBonusMultiplier = 1.5, AirDodgeBonusWindow = 1.0, AirDodgeCamPitchAngle = 90 (renamed from CamUpAngle, now full +- pitch),
               W-only align Responsiveness 18,Wallrun guard Dodge->blocked }
WallJump   = { WallJumpForward = 125, WallJumpUp = 82.5, WallJumpHop = 75, WallJumpBoostDuration = 0.15 (flat),
               WallJumpDecayTime = 0.15 (built 2026-09-24, XZ decays / Y cut, total 0.30) }
Dive (built 2026-09-25, finale) = { key E gated on States.IsInAir (any airborne, no IsFalling velocity gate); DiveSpeedBoost 1.12, DiveCooldown 0.55, DiveAccel 140, DiveMaxSpeed 180, DiveArcTime 0.40, DiveEntryBias 0.15, DiveEndBias 0.85, DivePosePitch -90 (face-up authored pose -> headfirst) }
WallBounce (vault stub 2026-09-25) = { contact + held Space >= BounceHoldTime ~0.12; scales WallBounceForwardScale/UpScale ~0.55 (unwired) }
```

## Files Touched

`Data.lua` · `Keybinds.client.lua` (E resolver) · `Animate.client.lua` · new `GroundBounce.lua` + `Roll.lua` + future `Dodge.Dive` / `Wallrun.Bounce` · `Movement/Mechnanics/Dodge.lua` · `Movement/Mechnanics/Wallrun.lua` · `Movement/Mechnanics/Crouch.lua` · `Movement/Ultils/Flow.lua` · `MovementServer.server.lua` · `MovementValidator.lua` · `Helpful.lua` + `ClientHelpfull.lua` · `FallDamage.lua` · `ClientTypes.lua` (`States.IsFalling`, `InfoTable` tails) · `Speed.lua` · `WeaponsServer.server.lua` (Mode/Equip `IsFalling` block)

---

## Decisions Recorded

- Roll input stays Q; resolver = landing-window context-split (Q in window = roll, else dodge). Dodge untouched outside the window.
- M1 bounce timing = must hit the `Landed` window, NOT buffered during fall.
- Bounce condition includes the approach state: significant `LastFallSpeed` + camera/cam `WasDiving` + weapon equipped.
- Roll always refunds stamina, not only on absorbed falls.
- Bounce costs stamina, scaled by entry velocity, capped.
- Both actions server-synced and validator-gated; roll state server-authoritative.
- **2026-09-21 — Slide-boosted jump:** normal (grounded) jumps only, not double jumps. Buff 25 speed + 25 height at full slide (60 studs), scaled `clamp(exitSpeed/60, 0.2, 1)`, window 0.20s after slide end (or while sliding). Applied via 0.20s additive LV so `IsLow`/`AGL` via `Speed.lua` still honored. High-then-decay intent.
- **2026-09-21 — Floaty dash:** sharp accel (easeOutQuad 0.08s -> peak) then slow cubic decay tail to `walk*0.3` over 0.35s total; anti-cheat budget window stays 0.25s, tail below `ExSprintFallback*1.5` so no new kick surface. Gravity counter now curve-scaled.
- **2026-09-21 — Air dash anim:** forward air dash (W) is a tuck-in spin; other air directions keep existing `Dodging.InAir` anims. Spin asset fallback-safe.
- **2026-09-24 — Built dash:** Accel 0.04 Quad + Decay 0.29 Cubic, Peak 1.18, MinCarry 0.32, Air 90deg true vertical, W-only align 18 + AutoRotate toggle, Wallrun no longer murders air dodge (13ms `lv gone!` diag fixed).
- **2026-09-24 — Built walljump tail:** flat `0.15` + decay `0.15` (`WallJumpDecayTime`, total `0.30`), XZ `easeOutCubic` to walk, Y cut so gravity wins; `_JumpConn/_JumpLV` typed (casts dropped).
- **2026-09-25 — Dive finale (BUILT):** `E + IsInAir` (any airborne, `IsFalling` velocity gate rejected — short hops dive, accepted). Dive is an accelerating stance, not a timed dash: `cur += DiveAccel*dt` capped `DiveMaxSpeed`, no `task.delay(Stop)`, killed by `Landed` (`Animate.client.lua`) + `DoubleJump.Start` (via `CancelConflictingActions -> InfoTable.Dodge.Stop`) + death failsafe only. Arc = forward-then-tips-down: `dir(t) = flat*(1-k)+down*k`, `k = lerp(0.15->0.85, easeInQuad(u))`, `u = t/0.40`. Reuses `IsActing.Dodging` + `InfoTable.Dodge.Type="Dive"` so wallrun/climb/Q guards hold; `FlowManager.OnDive` (not `OnDodgeStart`, double-jump bonus never consumed); `DodgeCancel` gated out for `Type=="Dive"`; server entry-gated (`ActiveDives` token-guarded landing watch, no distance budget) + `RATES.Dive`; single anim source `Movement.Objects.Movement.Animations.Dive` (no fallback chain). Anim moved per-weapon: `RS.Animations.Weapons.<Weapon>.Movement.Dive` (id 98262978311334), central raw kept as fallback only.
- **2026-09-25 — Q nose-dive (BUILT):** air-dash pitch unclamped (`math.max(0,LookY)` -> raw `LookY`), `AirDodgeCamUpAngle` renamed `AirDodgeCamPitchAngle`. Nose-down Q = regular directional dash along look, dive never lived on Q.
- **2026-09-25 — Wall bounce stub (vault only):** contact + held `Space >= ~0.12s` → weak `W` jump (`~0.55x` fwd/up, same flat+decay tail, no hop). Tap-`Space` while running stays full `Jump`.

## Mechanic 5 — Diving — Own Mechanic, E key + Falling gate (2026-09-25 update, merged from Dodge Floaty doc)

> NOTE (2026-09-25): BUILT as the dive finale — `E + IsInAir`, accelerating stance, forward-then-tips-down arc, kills on Landed/DoubleJump only. `IsFalling` velocity gate was rejected (short hops dive, accepted). Teaching-mode walkthrough skipped per user ("I build it batched"). Quiz gate still applies.

Diving is its own mechanic, not a cam-nose fuse on dodge and not a `Q` double-tap variant. We buffed `AirDodgeCamUpAngle 45 -> 90` for true vertical facing (`launchDir` full 3D) and gated dodge align to `W-only` (`shouldAlign`), plus fixed `Wallrun` murdering air dodge.

- **Keybind: `E` (confirmed 2026-09-25).** `E` today is Equip/Unequip + Mode1-Revert (`Keybinds.client.lua:448-468`). New resolver: `E` while `States.IsFalling` → **dive** (`Dodge.Dive()`); `E` otherwise → equip logic 100% unchanged. While `IsFalling`, equip path is skipped (no weapon swap mid-dive).
- **New `MovementObj.States.IsFalling` gate (to be added, codebase untouched this pass).** Distinct from `IsInAir` (which is any airborne frame): `IsFalling = IsInAir + sustained downward velocity` (e.g. `HRP.AssemblyLinearVelocity.Y < FallThreshold` for `FallConfirmTime`, cleared on `Landed`/`WallRunning`/`IsOnWall`). Consumers:
  - blocks `Mode1`/`Mode2`/`Revert` (`WeaponsServer TransformEvent`) and `Equip/UnEquip` (`WeaponsEvent`) — no form/weapon swaps while falling,
  - gates dive: `E` only dives when `IsFalling` true (tapping `E` during a short hop does nothing dive-wise, falls through to equip),
  - future: shared with Ground Bounce `WasDiving`/`LastFallSpeed` capture (Mechanic 1) instead of camera-only heuristics.
- **Dive shape (stub spec):** `launchDir = flat*0.35 + (0,-1,0)*0.65`, `peak*1.12`, own `Data.lua DivePitch/DiveSpeedBoost`, `MovementValidator RATES Dive`, `MovementServer` anti-cheat branch, `FlowManager.OnDive` (not `OnDodgeStart`, so no `DoubleJump` air-bonus consumption). Server gates on its own `IsFalling` mirror so a spoofed fall can't dive.
- Dive fuse ideas explored and **rejected:** nose-down `Y<0` instant (hair-trigger at `-0.05`), hold `Threshold -0.50 / Hold 0.20` (false-positives on strafes), `LeftControl+Q` (crouch chord), double `Q` window `0.30-0.35` (collides with `DodgeCancel` mash). Pause here — diving stays a vault stub until the `IsFalling` state + `Dodge.Dive` mover land.

## Mechanic 6 — Wall Bounce — Weak W WallJump on contact + held Space (2026-09-25, new)

Weaker sibling of the `W` wallrun jump, for walls you merely touch rather than run along.

- **Trigger:** wall contact (same `WallChecker` ray as `Wallrun.Start`, or `Touched`-style contact — to be confirmed in build) + `Space` **held** (not tapped). Tap-`Space` while `WallRunning` stays `Wallrun.Jump`; hold-`Space` on contact (even with `WallRunning == false`) → `Wallrun.Bounce`.
- **Behaviour:** `Wallrun.Jump` shape with scaled power — e.g. `WallJumpForward * BounceForwardScale (~0.55)` + `WallJumpUp * BounceUpScale (~0.55)`, same `launchDir = camFlat:Lerp(WallDir, WallJumpWallDirBlend)` + `flat+decay 0.15+0.15 Heartbeat` tail (XZ decays, Y cut — mirrors the built jump tail). No `hop` branch (no second-wall targeting; input ignored except held-`Space` confirmation). Same `WallhopR/L` anim, lower `AdjustSpeed`.
- **Gates:** requires `IsInAir` + wall contact + `Space` held `>= BounceHoldTime (~0.12s)`; blocked while `Dodging`/`Climbing`/`IsOnWall`/`IsFalling`-diving (dive wins). `WallRunning == true` takes the normal `Jump` path instead — bounce never fires mid-run.
- **Config (to be added):** `Data.lua WallBounceForwardScale, WallBounceUpScale, WallBounceHoldTime` next to `WallJump*`. Validator `RATES WallBounce`, server mirror stamps `FlowManager.OnMechanicJump("WallBounce")` (chain, no momentum bump). No new kick surface — speed strictly below `WallRunJump` budget.
- **Why separate from Jump:** Jump assumes `WallRunning` entry velocity (`flatVel ~50-85` + `Carry`) and full `125/82.5` power; bounce from a dead touch has `flatVel ~0-20` so full power would feel teleporty. Scaling keeps the read (push off, not launch) and the hold-vs-tap split avoids stealing the existing tap-jump muscle memory.

## Mechanic 7 — Edge Springs — Takeoff + Landing pops on lips (2026-09-25, banked)

Spring forward when leaving or landing on an edge lip. Tighter probe per user (`*1.5` body lengths, not `*3`), landing fires on **any** edge landing (no `WasDiving`/fall-speed gate).

- **Probe (new, `Animate.client.lua` Heartbeat):** `Origin = HRP.Position + HRP.CFrame.LookVector*1.5 + Up*2`, `Direction = Down`, `Range 6` via existing `Cast.Ray` (no `Cast.lua` change — lead math lives at the call site). Feet probe (straight down from `HRP`) solid + ahead probe miss → `IsNearEdge = true`, stamp `EdgeAt = os.clock()`. While `IsFalling`, invert for landing: feet-miss + ahead-hit arms the landing spring.
- **Takeoff spring:** grounded + `IsNearEdge` + `Space` inside `EdgeCoyoteTime ~0.12s` → normal jump + additive `camFlat * EdgeSpringForward` LV `0.12s` (same additive pattern as slide-jump Mechanic 3, so `IsLow`/AGL via `Speed.lua` still honored).
- **Landing spring:** `Landed` from `IsFalling` where the lip was armed → `camFlat*EdgeSpringForward + up*EdgeSpringUp` LV `0.15s` with the built walljump tail shape (`0.15 flat + 0.15 XZ-decay/Y-cut Heartbeat`). Any lip counts — short hop off a crate lip still pops.
- **Gates:** blocked while `Dodging`/`Climbing`/`IsOnWall`/`WallRunning` (those movers own the frame); dive (`E` while `IsFalling`) wins over landing spring if both armed. Server mirrors on its own `Landed` stamp → `blocked`-not-`spoof`, speed capped inside the `WallRunJump` budget so no new kick surface.
- **Config (to be added):** `Data.lua EdgeCoyoteTime, EdgeSpringForward, EdgeSpringUp` next to `SlideJump*`. Validator `RATES EdgeSpring`, server mirror `FlowManager.OnMechanicJump("EdgeSpring")` (chain, no momentum bump).
- **Why separate from Bounce (Mech 1):** bounce needs significant `LastFallSpeed` + `WasDiving` + weapon out; springs fire on any lip regardless of fall size or weapon state. Teaching-mode covers this with the `IsFalling` pass.

## Mechanic 8 — InAir Hold Loop (locked 2026-10-10 Q&A — build pending, players-only)

Gap found during anim retune: after `DoubleJump` (`DoubleJump.lua:79-82` one-shot, no Stop handle, no `Ended` chain, LV dead at 0.2s) and `Wallrun.Jump` (`Wallrun.lua:503-507` `WallhopR/L` one-shot, "finishes naturally", ~0.30s tail) there is NO hold pose — no `Movement.Fall/InAir/Idle` asset exists anywhere in `src/`, and the custom `Animate.client.lua` squats the `Animate` slot so Roblox default fall loops never run. Result: 0.3-1.0s+ of frozen last frame / rig-default on every double jump and wall hop. Dodge-air (0.45 mover) and Dive (stance till `Landed`) are unaffected — out of scope.

Decisions: **ease-in loop, not baked tails** (baking = N anim edits per air action + desyncs with AGL-scaled hang times, same disease as the 0.25 dodge anims over the 0.40 tail). **Per-weapon looped asset** `RS.Animations.Weapons.<Weapon>.Movement.InAir`, fallback `InAir or DoubleJump`. **Central poll, no `Ended` chains** (`Ended`-wiring every air action reintroduces the N-edit + cancel-race disease). **Dive excluded** (stance owns the fall). **Players only** — `Brains/Animate.server.lua` NPC mirror deferred until someone complains.

Build shape: throttled (~0.1s) Heartbeat poll in `Animate.client.lua` next to `StateChanged:565-588` — if `IsInAir` and no air-action track live (`Dodging` mover, Dive, WallRunning, Climbing all false) and loop not playing → `Play(0.15)`; if grounded or any action live → `Stop(0.1)`. Action one-shots always win; the loop is the floor, never the ceiling. `Landed` handler stops the loop with the existing Dive teardown. Pure client visual, zero anticheat surface (same class as the air-dodge anim swap).

Verify: DoubleJump → one-shot → loop eases in → holds till `Landed` (test AGL10 vs 99, hang differs); Wallhop → loop, no double-play on spam; air dodge/Dive never show the loop mid-mover; missing-weapon fallback silent. Intent: this chunk (bounce, roll, dive, InAir floor) ships before any new mechanics.

## Open Knobs / Flags

- Roll stamina refund is unconditional → roll becomes reliable stamina regen on cooldown; one knob (`RollStaminaRestore`) if it needs gating later.
- Roll key context-split could get confusing mid-flow; if it feels bad, the resolution is simply routing grounded-Q-always → roll (would functionally replace the ground dodge).
- Bounce `SpeedCap` must stay inside the validator budget or it trips the speed-validation family.
- Edge spring `*1.5` reach vs `*2.0` if lips feel missed at sprint speed; landing spring `Up` must stay below `WallJumpUp` or lips become trampolines.