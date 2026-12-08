# Plan — Cast Swept Projectiles (anti-tunnel)

Date: 2026-09-25
Status: Implemented 2026-10-13 — moved to Completed/
Scope: Give `Cast.Ray` velocity-aware swept casts so fast projectile Parts stop tunneling past thin targets. NOT a stub — active work, own doc (stubs are for rejected/moved-on things).

## As Built (2026-10-13)

`Cast.lua`: `CastParams` gained `Radius?`, `Height?` (defaults to `2*Radius` cube), `Velocity:?`, `DeltaTime:?` (defaults `1/60`). `Velocity` present overrides `Direction`/`Range` with segment `Velocity * DeltaTime` (zero-length returns nil); `Radius` present selects `workspace:Blockcast` with a `CFrame.lookAt`-oriented box, else thin `workspace:Raycast` unchanged. Same normalized `{Instance, Position, Normal, Distance}` return either way. Visualize draws swept width when `Radius` present. `Cast.lua:46` nil-`visual` bug fixed.
Deviations from plan: added `Height` (chars need tall boxes, not cubes); velocity segment is exactly `Velocity*dt` without the planned `+Radius` padding; first caller is Blink (Direction+Range+Radius segment mode), not a projectile — no projectile spawners exist yet.
Also: `EffectsModule.AfterImage` gained optional 4th param `overrideCF` (clone placement override); `CombatHelper.Blink` resolves landing via swept cast (Radius 2, Height 5, Exclude self, 2-stud pullback) and stamps 1–6 unstaggered AfterImage clones along the travelled segment, facing travel direction; point-blank keeps the old teleport.

## Problem

`src/ReplicatedStorage/Modules/Cast.lua:5-13` `CastParams` is `{Origin, Direction, Range, Offset, FilterType, FilterList, Visualize}` → `Direction.Unit * range` at `:33` → single thin `workspace:Raycast` at `:39`. No `Velocity`, no swept shape, no substeps.

Fast projectile Parts with `Touched` / `MuchachoHitbox` (`CombatHelper.lua:136 Size/Offset`, `:167 Touched`) step past thin limbs between frames at high speed (>~80 studs/s) — the event never fires. This is the tunneling bug, separate from the movement edge-probe usage of `Cast.Ray` (which stays thin and leads at the call site).

## Decision — Optional swept params, backwards compatible

- Add to `CastParams` (strict type + runtime):
  - `Velocity: Vector3?` — per-step part velocity (`part.AssemblyLinearVelocity` from the projectile Heartbeat).
  - `Radius: number?` — swept thickness (half the projectile's smallest axis, or hitbox extent).
  - `DeltaTime: number?` — step time, defaults to `1/60` when the caller doesn't pass `dt`.
- Inside `Cast.Ray`, when `Velocity` present: `sweptDir = Velocity.Unit`, `sweptLen = Velocity.Magnitude * dt + (Radius or 0)`, then `workspace:Blockcast` (capsule/sphere cast) instead of thin `Raycast`. When absent: current behavior unchanged (all movement callers unaffected).
- Projectile Heartbeat pattern: each step passes `Velocity = part.AssemblyLinearVelocity`, `Origin = part.Position`, `Radius = hitbox half-size`. One cast per step kills tunneling without global physics-fidelity changes.

## Why Not Alternatives

- **Global physics fidelity bump / smaller `dt`** — costs every system for one mechanic's benefit. Rejected.
- **`Touched`-only with bigger hitboxes** — inflates melee ranges and still misses at extreme speeds. Rejected.
- **Chained thin substep rays** — viable fallback if `Blockcast` shape reads wrong on elongated projectiles, but more casts per step for the same coverage. Keep as fallback, default `Blockcast`.
- **Touching `MuchachoHitbox` internals** — out of scope; swept `Cast.Ray` sits alongside it, callers opt in per projectile.

## Also While In There

- `Cast.lua:46` `visual.CFrame` references nil `visual` (means `RayVisual`) — latent error whenever `Visualize = true`. Fix the name when adding swept params.

## Data / Config

No `Data.lua` knobs. Per-projectile `Radius` comes from the weapon/skill def (`WeaponStats HitboxSize` family), `DeltaTime` from the caller's Heartbeat `dt`.

## Files Touched

`Cast.lua` (params + swept branch + Visualize name fix), projectile spawners (pass `Velocity`/`Radius`), `ClientTypes.lua` (`CastParams` type lives in `Cast.lua` itself — no `MovementObj` churn).

## Build Order

1. `Cast.lua` type + swept branch + Visualize fix
2. One projectile caller migrated as proof (melee hitboxes untouched)
3. Verify no movement caller passes `Velocity` (thin-ray behavior preserved)

## Quiz Focus (Gated, 80%)

- Why `Velocity.Magnitude * dt + Radius` is the swept length (motion + thickness)
- Why `Blockcast` over thin `Raycast` for volumes, thin rays kept for probes
- Why optional params keep all existing callers compiling under strict Luau
- Luau: `Vector3?` optional fields, `typeof(Origin) == "Instance"` branch, `RaycastParams` reuse
