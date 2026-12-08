---
title: Cast
tags: [shared, raycast, utility, physics, client, server]
sourceRefs: [src/ReplicatedStorage/Modules/Cast.lua]
lastReviewed: 2026-12-06
---

# Cast

**Path:** `src/ReplicatedStorage/Modules/Cast.lua`

## Overview

Cast is a small **shared raycast helper** that normalises the project's two projectile-hit test styles behind one options table: a plain ray, and a swept box cast for radius/hitbox-style tests. It also provides an axis lookup helper so callers can express directions relative to a part's CFrame instead of hand-writing vectors.

It is pure geometry — no state, no events, no remote traffic. Both client and server may require it (it lives in `ReplicatedStorage`), which means the same query can be run for prediction on the client and confirmation on the server.

**Architectural note:** the returned value from `Cast.Ray` is a *plain table copy* of the Roblox `RaycastResult` fields (`Instance`, `Position`, `Normal`, `Distance`), not the result object itself. Callers that expect `RaycastResult` methods or `Material`/`Position`-only access must be written against this shape.

## Dependencies

| Dependency | Type | Path | Notes |
|---|---|---|---|
| `Debris` | Service | `game:GetService("Debris")` | Times out debug visuals only |
| `workspace` | Service | global | `Raycast` / `Blockcast` target |

No module requires — Cast is a leaf dependency.

## Function Reference

### Cast.Ray(data) → table?

**Purpose:** the module's core query. Runs either a single raycast or a swept blockcast from an origin along a direction (or a velocity over a time step), and optionally draws the query for debugging.

**Parameters** (`CastParams`, all fields typed in the export):

| Field | Type | Meaning | Default |
|---|---|---|---|
| `Origin` | `BasePart \| Vector3` | Start point. If a `BasePart`, its `CFrame + Offset` position is used. | required |
| `Direction` | `Vector3?` | Unit ray direction. Required unless `Velocity` is given. | — |
| `Range` | `number?` | Ray length in studs. | `10` |
| `Offset` | `Vector3?` | Added to the origin position (and to a part's `CFrame` before taking `.Position`). | `Vector3.zero` |
| `FilterType` | `Enum.RaycastFilterType?` | Raycast filter behaviour. | `Exclude` |
| `FilterList` | `{Instance}?` | Instances the filter applies to. | `{}` |
| `Visualize` | `boolean?` | Spawn a red neon debug bar along the query for 0.1s. | `false` |
| `Radius` | `number?` | Present → switches to `workspace:Blockcast` with a `2r × h × 2r` box. | — |
| `Height` | `number?` | Blockcast box height. | `2 * Radius` |
| `Velocity` | `Vector3?` | When set, the sweep vector is `Velocity * DeltaTime` instead of `Direction * Range`. | — |
| `DeltaTime` | `number?` | Time step for the velocity sweep. | `1/60` |

**Execution Flow:**
1. Early return `nil` if `data` is nil/absent, `Origin` is missing, or neither `Direction` nor `Velocity` is supplied.
2. Resolve `originPos`: `(part.CFrame + Offset).Position` for an `Instance` origin, else `Origin + Offset`.
3. Build `directionVector`:
   - `Velocity` path: `Velocity * (DeltaTime or 1/60)`; returns `nil` if the resulting magnitude is under `0.001` (a stationary projectile sweeps nowhere).
   - `Direction` path: `Direction.Unit * Range`.
4. Build `RaycastParams` with the caller's `FilterType` (default `Exclude`) and `FilterList` (default `{}`).
5. Query: `workspace:Blockcast(CFrame.lookAt(origin, origin + dir), Vector3.new(2r, h, 2r), dir, params)` when `Radius` is set, otherwise `workspace:Raycast(origin, dir, params)`.
6. If `Visualize`: parent an anchored, non-collidable neon red `Part` sized `thickness × thickness × travelLen` (thickness `0.1`, or `2 * Radius` for box casts), positioned at the query midpoint, then `Debris:AddItem(..., 0.1)`.
7. On a hit, return a **new table** `{Instance, Position, Normal, Distance}` copied from the result.

**Returns:** a plain table `{Instance: BasePart, Position: Vector3, Normal: Vector3, Distance: number}` on a hit, otherwise `nil`. Also `nil` for any of the early-exit validation failures above.

**Logic & Calculations:** the box cast is built with `CFrame.lookAt` so the block is oriented along the sweep direction; the debug visual is drawn from the query midpoint using `CFrame.new(0, 0, -travelLen / 2)`.

**Side Effects:** spawns and schedules destruction of a debug `Part` when `Visualize` is true; performs a physics query against `workspace` (read-only).

**Edge Cases:**
- `Direction` of zero length will throw on `.Unit` — callers must pass a real direction; only the `Velocity` path guards against near-zero sweeps.
- `Origin` as an `Instance` that is not a `BasePart` is assumed to have a `CFrame` (the cast asserts the type but does not validate at runtime).
- Filter defaults mean an *unfiltered* query excludes nothing only if the caller passes an explicit `FilterList`; the default `Exclude` + empty list effectively excludes nothing.

**Interactions:** callers are combat/hitbox code that needs a uniform hit query; grep `Cast.Ray` for the live set. No internal cross-links.

---

### Cast.FromPart(part, axis) → Vector3

**Purpose:** axis lookup — returns a unit direction vector for one of the six local axes of `part`, so callers can write `Cast.Ray{ Origin = HRP, Direction = Cast.FromPart(HRP, "Forward"), ... }`.

**Parameters:**
- `part: BasePart` — the part whose `CFrame` defines the frame.
- `axis: "Forward" | "Backward" | "Left" | "Right" | "Up" | "Down"` — the requested axis.

**Execution Flow:** maps `Forward → CFrame.LookVector`, `Backward → -LookVector`, `Left → -RightVector`, `Right → RightVector`, `Up → UpVector`, `Down → -UpVector`. Any other string hits the `else` branch and throws `error("Invalid axis. Use 'Forward', 'Backward', 'Left', 'Right', 'Up', or 'Down'.")`.

**Returns:** the requested unit `Vector3`. Never returns `nil` — an invalid axis errors instead (fail-fast, not fail-soft).

**Dependencies:** none beyond the passed part.

**Side Effects:** none.

**Edge Cases:** the type annotation restricts the parameter at compile time under Luau checking, but the runtime `error` branch is what actually catches bad strings from untyped callers.

## Internal State & Constants

- `CastParams` — the exported options-table type; the single contract for `Cast.Ray`.
- Effective defaults: `Range = 10`, `Offset = Vector3.zero`, `FilterType = Exclude`, `FilterList = {}`, `DeltaTime = 1/60`, `Height = 2 * Radius`, visual thickness `0.1`, visual lifetime `0.1s`.
- `Debris` is the only service handle held at module scope.

## Events & Lifecycle

None — the module registers no event connections and has no init/destroy lifecycle. It is `require`d on demand.

## Important Behaviour & Maintenance Notes

1. **Return shape is a copy, not a `RaycastResult`.** Anything written against Roblox's result object (`result.Position` works, but `result.Material`, `result.Instance.Parent` assumptions, etc.) must check this table's four fields only. The declared return type `RaycastResult?` in the signature is a lie — the runtime value is the constructed table.
2. **Two mutually exclusive sweep modes.** `Radius` switches to `Blockcast`; `Velocity` only changes how `directionVector` is computed and works in *both* modes — a `Radius` + `Velocity` call box-casts along the velocity sweep.
3. **Velocity sweeps default to one frame.** Forgetting `DeltaTime` silently uses `1/60`; a slow projectile over a long frame can tunnel.
4. **Debug visual is cosmetic.** The `CFrame.new(0, 0, -travelLen / 2)` midpoint shift only repositions the drawn bar; the geometry Roblox casts is a `2r × h × 2r` box positioned by the `CFrame.lookAt` CFrame — read the `Blockcast` semantics before assuming the box is corner-anchored at `Origin`.
5. **Zero-velocity guard returns `nil`, not an error** — a projectile that stopped this frame simply hits nothing.

## Related Pages

- [[codebase/src/ServerScriptService/Combat/SkillCastServer.server|SkillCastServer]] — skill cast entry point (query-style consumer)
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] — server-side hit resolution
- [[codebase/src/ReplicatedStorage/Modules/ClientTypes|ClientTypes]] — shared type contract style this module's export mirrors
