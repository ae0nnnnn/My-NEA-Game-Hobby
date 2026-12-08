# Movement Plan — Crouch Flow-Kill & Momentum Slide

Date: 2026-08-20
Status: Approved (needs to be audited)
Scope: A QoL+balance pass on the flow/momentum system. Crouch becomes a genuine flow-killer (momentum retainer + hard drain), Sprint-crouch becomes a terrain-aware **momentum slide**, plus two combat fixes: ragdoll impact sounds off, and a ragdoll gate on mode transformations.

Already shipped (context): `9653661` (local, un-pushed) — ragdoll lag spike (15→3 sound scripts) + shift-lock HRP rotation lock during ragdoll.

---

## 0. Git housekeeping first

Push `9653661` to `origin/main`.

## 1. Fix the slide nuance — Slide as a first-class action (build order: FIRST)

**Files:** `Crouch.lua`, `Movement/init.lua` (`ServerRequest`), `MovementServer.server.lua`, `MovementValidator.lua`, `Animate.client.lua`, `Data.lua`, `Flow.lua`

- **`ServerRequest`:** add `SlideStart` / `SlideEnd` fire cases (mirror `CrouchStart` at `Movement/init.lua:396`).
- **Routing (`Crouch.Start`):** `IsCrouching → Stop` · `ISSliding → Slide.Stop` · sprinting/EX-sprinting → `StartSlide` + `return` (never falls into `StartCrouch`).
- **`StartSlide`:** `ISSliding = true`, `ServerRequest("SlideStart")`, `FlowManager.OnSlideStart` (**entry momentum gain 15 → 2**), capture `StoredVelocity` → spawn Climb-style glide `BodyVelocity`, nil-guarded load of `Weapons[currentWeapon].Movement.Slide` (anim later, existing folder convention).
- **During (Heartbeat while `ISSliding`):** down-ray for `groundNormal`; slope sign `dot(normal, slideDir)`.
  - uphill/flat (`dot ≤ 0`): velocity −`SlideSpeedDrain`/s, momentum −`SlideMomentumDrain`/s
  - downhill: velocity +`SlideSpeedGain · slope`/s, momentum +`SlideMomentumGain`/s
  - clamped `[0, SlideMaxSpeed]`, momentum `[0, MaxMomentum]`
- **Exit (any):** second crouch-press · W-release/sprint-loss (`Animate` `InputEnded` + `CrouchStatesChecker` humanoid-state stops) · velocity < `SlideEndSpeed`. `Stop`: destroy BV, `ISSliding = false`, `ServerRequest("SlideEnd")`, `FlowManager.OnSlideEnd` (no-op sprint restore — sprint stays live), `IsTransitioning = false`.
- **Server:** `SlideStart` → `ISSliding = true` + `OnSlideStart` (**never touches IsCrouching — the nuance fix**); `SlideEnd` → clear + `OnSlideEnd`. **Validator:** rates `SlideStart/SlideEnd = 0.1`; `SlideStart` blocked unless sprint/EX-sprint or if `ISSliding`/Dodging/Climbing/WallRunning; `SlideEnd` blocked unless `ISSliding`.

**Open knob:** slide velocity is client-authoritative this pass (state mirrored server-side). A dodge-style speed/distance budget on slide = future hardening (flagged, not built).

## 2. Crouch flow-kill + missing CrouchEnd (build order: SECOND)

**Files:** `Flow.lua`, `Crouch.lua`, `MovementServer.server.lua`

- **`Flow.lua` config:** `MomentumRetainOnCrouch = 0.25` (25–30% retained), `CrouchMomentumDrainMultiplier = 2.5`.
- **`FlowManager.OnCrouchStart(obj, crouchSpeed, retain?)`:** `TargetSpeed/BaseSpeed = crouchSpeed`, `Momentum *= retain or 0.25`, `FlowBonus = 1.0`, `ChainCount = 0`, `LastMechanic = "Crouch"`, `IsTransitioning = true` (pins WalkSpeed — the heartbeat write is locked out).
- **`FlowManager.OnCrouchEnd(obj, walkSpeed)`:** restore target/base to walk, `IsTransitioning = false`.
- **Heartbeat momentum block:** `IsCrouching`-first branch → drain at `MomentumDecayRate × 2.5` (kills the stale-sprint refill path).
- **`Crouch.lua`:** `StartCrouch(obj, retain?)` → walk-speed set + `OnCrouchStart`; `CrouchStop` → `OnCrouchEnd`.
- **`MovementServer`:** `CrouchStart` — strip debug `print`s, add `OnCrouchStart`. **New `CrouchEnd` handler** → clear `IsCrouching` + `OnCrouchEnd` (fixes the permanently-stuck server gate after first crouch).

## 3. Combat fixes

- **Ragdoll sounds off:** `R6RagdollServer/init.server.lua:28` `RagdollSounds = true → false` + comment (flag-gated; `ImpactSound.server.lua` stays for re-enable).
- **Mode_Module ragdoll gate:** `Mode_Module/init.lua` `Mode1` + `Mode2` — after the `EquipDebounce` check, before any debounce/animation: `if HelpfulModule.CheckForAttributes(char, false, false, false, true, nil, false, false, false) then return end`. Stops the transform starting while ragdolled (existing mid-marker gates are too late and can strand `EquipDebounce`).

---

## Config (`MovementData.Data`)

```
SlideEntryMomentumGain = 2 (entry)   SlideSpeedDrain = 18/s   SlideSpeedGain = 28/s
SlideMomentumDrain = 6/s             SlideMomentumGain = 10/s
SlideMaxSpeed = 60                   SlideEndSpeed = 2
Flow: MomentumRetainOnCrouch = 0.25  CrouchMomentumDrainMultiplier = 2.5
```

## Files Touched

`Data.lua` · `Flow.lua` · `Crouch.lua` · `Movement/init.lua` · `MovementValidator.lua` · `MovementServer.server.lua` · `Animate.client.lua` · `R6RagdollServer/init.server.lua` · `Mode_Module/init.lua`

## Commit Plan

1. `feat: momentum slide` (§1)
2. `feat: crouch drains flow and momentum` (§2)
3. `fix: ragdoll gate on mode transforms` + `chore: ragdoll impact sounds off` (§3)

---

## Decisions Recorded

- Slide is its own validated action pair (`SlideStart`/`SlideEnd`), never routed through `CrouchStart`.
- Slide entry momentum gain trimmed 15 → 2.
- Plain crouch retains 25% of momentum; slide retains 100% (+2 entry).
- Slide exits on: second crouch-press, W-release/sprint-loss, or speed floor (2 studs/s).
- Slide velocity + slope math are client-authoritative; server mirrors state only (hardening future).
- Crouch flow-kill: `FlowBonus = 1.0`, `ChainCount = 0`, momentum × 0.25, 2.5× drain while crouching.
- Mode transforms now gate on `IsRagdoll` before any debounce/animation starts.
- Ragdoll impact sounds disabled via existing `RagdollSounds` flag.

## Open Knobs / Flags

- Slide slope numbers (drain/gain rates, max speed) are borrowed guesses — playtest before tuning.
- Server-side slide speed budget — not built this pass.
- `Movement.Slide` animation slot referenced nil-guarded; anim itself deferred.