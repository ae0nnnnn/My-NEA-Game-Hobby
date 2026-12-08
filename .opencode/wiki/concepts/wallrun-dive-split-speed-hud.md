# Plan — Wallrun Corner Wrap, Dive Split, Speed HUD

Date: 2026-10-19
Status: **working** - corner wrap rounds corners and the run survives it
Source docs: Vault/Documentation/Movement - Rig Rotation Authority.md

## TL;DR - what actually fixed the corner wrap

Four fixes, in the order they mattered:

1. **The probe stopped predicting the wall and started measuring it.** It used
   to *guess* the candidate wall's normal (and which way it extended) and fire
   a ray perpendicular to that guess; the guess was wrong in both respects, so
   every one of the 28 probes missed. It now sweeps a circle of rays, takes
   the wall from the **hit**, and accepts it only if that wall's plane
   *intersects the current wall's plane at the corner* - a geometric test, not
   a guess.
2. **The hug became a velocity, not a position.** The run had no hug
   constraint, so it drifted 4.9 studs off the wall and the contact died. A
   CFrame nudge is fought by the solver; an `AlignPosition` constraint fights
   the velocity mover (the player stops moving). Commanding the pull as part
   of the mover's velocity works, because the body's own collision holds it at
   the surface. The target is a constant (the rig's half-width), not the
   distance it happened to attach from.
3. **The coyote timer was killing the run** - re-armed every frame so it never
   expired, then firing mid-pivot, then aiming at the stale normal and killing
   a run that had just re-locked onto a new wall.
4. **The stop plumbing**: `InfoTable.Wallrun.Stop` was initialised as the
   string `""`, so the cancel path skipped the teardown and left a ghost
   wallrun; the real stop was registered inside the heartbeat, too late.

The thing that cracked it open was one diagnostic line - `corner probe: 0
hits` - because "0 hits out of 28" is a broken premise rather than a tuning
problem. The sections below hold the full record, including the two wrong
turns (the aim-sign fix, and the position-constraint attempt).

## Goal

Three workstreams, ordered so each one is measurable by the next.

1. **Wallrun corner wrap** — handle obtuse corners (the user confirmed the
   failing case is a corner over 90°), and fix the stop-plumbing bug that
   makes a failed wrap look like a camera failure.
2. **Dive out of `Dodge.lua`** — two unrelated mechanics currently share one
   state table and one flag; split them, and give the double jump a reason to
   exist against a dive.
3. **Speed HUD** — a runtime debug readout so the above can be measured
   instead of guessed at.

Plus: **fix the MCP config**, which still points one entry at a deleted
vinegar install.

---

## Workstream 3 — MCP (trivial, verified 2026-10-19)

`~/.config/opencode/opencode.jsonc` has two roblox-studio entries, both
`enabled: true`:

| Entry | Target | State |
|---|---|---|
| `roblox-studio` | `…/vinegar/kombucha/bin/wine …/StudioMCP.exe` | **dead** — `/home/aeon/.local/share/vinegar` does not exist |
| `roblox-studio-full` | `node …/roblox-studio-mcp/server/dist/index.js` | **healthy** — v4.0.0, `dist/` built, auto-generates its own tokens in `~/.roblox-studio-mcp/`, bridge port 3668 set, Studio plugin `dist/` built |

**Action: delete the `roblox-studio` entry.** The v4 server is a different
architecture (it launches Studio over a local HTTP bridge rather than running
a plugin inside wine) and needs no token wiring.

---

## Workstream 2 — Dive out of `Dodge.lua`

### The entanglement, verified

- `Dodge.Dive` (`Dodge.lua:513+`) writes `InfoTable.Dodge.Type = "Dive"` and
  `IsActing.Dodging = true` — the same slots the dash uses (`"Airdodge"` /
  `"SpotDodge"`).
- **The double jump cancelling the dive is load-bearing on that shared
  state:** `DoubleJump.Start` → `CancelConflictingActions("DoubleJump")` →
  `IsActing.Dodging` → `tryStop("Dodge")` → the dive's `Stop`. Split the
  state carelessly and the double jump stops killing the dive.
- The dive's vertical investment is currently **discarded**: `DoubleJump`
  sets `lv.VectorVelocity = flatVel + forward + up`, discarding the fall
  speed the player just paid for.

### Steps

1. **New `Mechnanics/Dive.lua`** — `Dive.Start` / `Dive.Stop`, its own
   `InfoTable.Dive` (Dir, Speed, Stop, conn) and its own `IsActing.Diving`.
   Move the code verbatim first, then clean.
2. **Type sync** (project convention, non-negotiable): `ClientTypes.lua`
   gains `InfoTable.Dive`, `IsActing.Diving`, `DiveMethods`.
3. **`CancelConflictingActions`** gets a `Dive` branch; dash and dive become
   mutually exclusive without sharing a flag.
4. **One helper for the shared gates.** Seven sites read `IsActing.Dodging`
   and should also cover a dive: `Crouch.lua:73`, `Wallrun.lua:538`,
   `Flow.lua:207,287`, `Movement/init.lua:482,498,516,562`,
   `Keybinds.client.lua:312`, `Animate.client.lua:355,591`. Add
   `MovementObj:IsDodgeLike()` rather than eight `or IsActing.Diving`s.
5. **Server side:** `MovementServer.server.lua`'s `ActiveDives` and
   `InfoTable.Dodge.Type = "Dive"` → `InfoTable.Dive`.
   `MovementValidator.lua:134` already keys on the `"Dive"` action — no
   change.
6. **The double-jump boost** (decided: **partial conversion, 0.6**). With the
   state split, `DoubleJump.Start` detects "I am cancelling a dive", reads the
   fall speed and flat direction *before* teardown, and converts:

   ```lua
   local boost = diveFlatDir * (fallSpeed * MovementData.Data.DiveDoubleJumpConversion)
   -- clamped so the resulting flat speed stays within DiveMaxSpeed
   lv.VectorVelocity = flatVel + boost + forward + up
   ```

   New knob `DiveDoubleJumpConversion` (default 0.6).

---

## Workstream 1 — Wallrun corner wrap

### Two independent faults; the second masks the first.

**Fault A — the probe was aimed at the wall's INWARD side.** *(Corrected
2026-10-19: the original diagnosis blamed the angle cap. The cap was a real
limit, but it was not why even 90° corners failed.)*

The fan built the candidate wall's normal with

```lua
local candNormal = rotateY(Normal, turnSign * angle)
```

but the travel direction and the wall normal are related by
`travel = Normal × up`, so rotating the travel one way forces the normal to
rotate the **other** way. The sign was flipped, so `candNormal` was the
*inward* normal of the candidate wall and the probe ray
(`Direction = -candNormal`) flew into open space. Modelled against a true
90° corner, the code's candidate normal had a dot of **−1.000** with the real
wall normal — the probe was aimed exactly backwards, for both turn
directions. No candidate could ever be found, at any angle.

The fix: `rotateY(Normal, -turnSign * angle)`.

**Fault A2 — the same-side guard rejected obtuse turns.** The guard compared
the hit against the *old* wall's normal, whose dot crosses zero at 90°; at
120° the sign flips and the guard rejects a perfectly good hit. It is now
`hitNormal:Dot(candNormal) > CORNER_NORMAL_ALIGN_MIN` — the hit must face
the way we *predicted*, which still rejects a wall on the far side of the
player (a wall-hop, not a wrap), because that wall faces the opposite way.

**Fault A3 — the angle cap.** `WallRunCornerMaxAngle = 100` with 6 samples
over a 100° span (12° of resolution) meant a 120° corner was outside the
sampled range anyway. Now 140° with 14 samples (~7.7°), plus a probe lead
that scales with the turn (a fixed 2.5 probes *short* of the wall at large
turns, because the corner edge sits further along the candidate direction).

**Fault B — the stop plumbing makes a failed wrap look catastrophic.**

- `Movement/init.lua:144` initialises `InfoTable.Wallrun.Stop = ""` — a
  *string* — while the real `StopWallRun` is only assigned at
  `Wallrun.lua:510`, **inside the Heartbeat**. For the first frame(s),
  `tryStop("Wallrun")` finds a non-function, skips teardown, and clears
  `IsActing.WallRunning`.
- `StopWallRun`'s guard `if not MovementObj.IsActing.WallRunning then return
  end` sits **before** the `BarTweenStop` call, so the later heartbeat stop
  bails out early → **movers never destroyed, camera offset / lean / FOV
  never reset** → ghost wallrun + stuck camera.
- `conn:Disconnect()` also runs before the guard, so a second call is not
  nil-safe.

A failed corner wrap is precisely the event that trips this. The wrap may be
*looking* far worse than it is — a stuck camera rather than a failed pivot.

### Steps

1. **Fix the stop plumbing first.**
   - `InfoTable.Wallrun.Stop` init → a real no-op function (ClientTypes
     already types it as `(reason: string) -> ()`).
   - Assign the real `StopWallRun` **before** the Heartbeat connects.
   - `StopWallRun`: make teardown idempotent and unconditional; move the
     `IsActing.WallRunning` guard so `BarTweenStop` always runs; nil-guard
     the connection.
2. **Extend and densify the fan** (the actual obtuse fix):

   | Knob | Now | Proposed | Why |
   |---|---|---|---|
   | `WallRunCornerMaxAngle` | 100 | **140** | the cap that makes obtuse corners unfindable |
   | `WallRunCornerFanSteps` | 6 | **14** | 40°–140° at ~7.7° resolution (was 12°) |
   | `WallRunCornerProbeLead` | 2.5 fixed | **angle-scaled** `2.5 × (1 + turn/90)` | at 140° the corner edge is far further along the candidate direction, so a fixed lead probes short |
   | `WallRunCornerWrapWindow` | 0.3 | **0.45** | a 120° pivot needs longer than a 40° one to converge before the re-lock |

3. **Replace the torso-based side guard** with the travel frame:
   `right = WallDir:Cross(Vector3.new(0, 1, 0)).Unit`, so the guard and
   `sideSign` live in one stable frame derived from the run's direction
   rather than from a rig that is yawing *because* the corner is going
   badly. This is the change that was previously bundled with the WallDir
   flip and reverted with it — re-proposed **alone**, with the speed HUD
   live, so it can be observed in isolation.
4. **Knob type sync** in `Movement/Data.lua` (type block + values).

### Known issue left open (not part of this plan)

The **regular** accessory path (`EquipAccessory`) assigns the `Accessory`
*instance* to `Part1`, which the engine rejects. Unreachable until a player
wears a hat; `ReturnAccessory` couples to the old `Part1` semantics, so the
unequip path needs reworking alongside it.

---

## Workstream 2c — Speed HUD

`src/StarterPlayer/StarterPlayerScripts/SpeedViewer.client.lua`, modelled on
`StatesViewer.client.lua` (debug-only, `CONFIG.Enabled` master toggle, plain
`TextLabel`s with instant refresh, 10 Hz Heartbeat accumulator, and
deliberately **not** the per-letter typewriter text module).

Reads: horizontal / vertical / total speed, current state (Dodge · Dive ·
Wallrun · Slide), AGL, flow momentum, and the mobility factor — the last is
what the combat-debuff tuning needs to be visible.

---

## Sequencing

`#3` MCP → `#2c` speed HUD → `#2a/b` dive split → `#1` wrap rework.

The HUD makes every later step measurable, and the dive split lands before
the wallrun work because both touch the cancel/cleanup plumbing — unifying
the state model first means the wallrun's stop path is fixed once, on a
clean base, rather than twice.

## Open questions

- None blocking. The corner case (obtuse) and the dive conversion (0.6) were
  both answered by the user on 2026-10-19.

---

## What shipped (2026-10-19)

### MCP

Deleted the `roblox-studio` entry from `~/.config/opencode/opencode.jsonc`
(vinegar path, long deleted). `roblox-studio-full` survives and is healthy.

### Speed HUD

New `src/StarterPlayer/StarterPlayerScripts/SpeedViewer.client.lua` — a
debug-only readout (flat/vertical/total speed, state, AGL, flow, combat
multipliers) modelled on `StatesViewer.client.lua`. Lives under
StarterPlayerScripts so it is a developer tool, never shipped UI.

### Dive split

- New `Mechnanics/Dive.lua` — `Dive.Start` / its own `Stop`, own
  `InfoTable.Dive` (Dir / Speed / Stop / _CurveConn) and own
  `IsActing.Diving`. The speed *basis* is still shared
  (`Dodge.CalculateDodgeSpeed`); the *state* is not.
- `Dodge.lua` is now dash-only: the dive block, `DiveCoolDowns` and the
  dive-specific `DodgeCancel` guard are gone.
- `ClientTypes`: `IsActing.Diving`, `InfoTable.Dive`, and
  `MovementObjMethods.IsDodgeLike`.
- `Movement:IsDodgeLike()` — the single helper every shared gate now reads
  (Crouch, Wallrun, Flow x2, StateChecker x2, CancelConflictingActions).
- `CancelConflictingActions` gained a Dive branch: a dive is torn down by
  anything that needs the rig (a dodge, a slide, a wallrun, a double jump).
- `BarTween`/`BarTweenStop` gained a `"Dive"` action, so the dive keeps its
  own cam effect — and now with the dive's *actual* speed, where before it
  read a stale `InfoTable.Dodge.Speed`.
- Server: `MovementServer` uses `IsActing.Diving` and the Dive info table;
  `MovementValidator` treats a dive as dodge-like for every gate **except
  the double jump**, which must not block (it is how a dive is cancelled).

### Double-jump boost

`DoubleJump.Start` captures the dive's fall speed and committed line *before*
the cancel tears it down, then converts `DiveDoubleJumpConversion` (0.6) of
it into horizontal speed along the dive line, capped so the resulting flat
speed stays within `DiveMaxSpeed`. New knob in `Data.lua`.

### Wallrun wrap

- **Stop plumbing.** `InfoTable.Wallrun.Stop` now initialises to a real no-op
  function (it was the string `""`, which made the cancel path skip the
  teardown and leave a ghost wallrun). The real `StopWallRun` is registered
  *before* the heartbeat connects, not inside it. `StopWallRun` is now
  idempotent and its teardown — mover, align, camera offset, lean, FOV — runs
  unconditionally; only the one-shot side effects are gated on the run
  having been live.
- **Fan extension.** `WallRunCornerMaxAngle` 100 → **140**, `WallRunCornerFanSteps` 6 → **14**,
  `WallRunCornerWrapWindow` 0.3 → **0.45**.
- **Corner locator.** `CORNER_SCAN_STEPS` densified from `{2,4,6}` to
  `{1,2,3,4,5,6,8,10}` (death-path only, so the cost is irrelevant), and the
  last surface touched is kept as the corner estimate.

### The probe was rebuilt around plane intersection (2026-10-19, second playtest)

The probe does **not** predict a wall's normal any more. It sweeps a full
circle of rays from the player and, for every wall-like surface it hits,
**intersects that surface's plane with the current wall's plane**:

- a hit on the *current* wall is parallel to it → no intersection → rejected;
- a hit on some *far* wall meets the current wall's plane far away → rejected
  by `WallRunCornerTolerance` (4 studs) against the corner estimate from the
  forward scan;
- a hit on the *new* wall meets the current wall's plane exactly at the
  corner → **accepted**.

The travel direction along the new wall is then the axis that points *away
from the corner* — a wall's normal gives the travel axis but not the
direction along it, and the corner resolves that ambiguity. The turn is
validated against `WallRunCornerMinAngle`/`MaxAngle`.

Why the previous approach could not work: it had to guess two things — which
way the candidate wall faces, and which way it extends — and used both to
place the probe origin. The candidate normal was the wall's *inward* normal
(dot −1.000 against the true normal), so the probe ray ran parallel to the
candidate wall, and the `lead` offset put the predicted hit 6 studs on the
wrong side of the corner. Every one of the 28 probes missed. The lesson:
**do not place a probe by predicting the surface; take the surface from the
hit and validate it geometrically.**

Model-verified against an idealised 90° corner: the genuine wall → corner at
the origin, turn +90°, direction +X, accepted; a far wall → corner 40 studs
away, rejected; the current wall → parallel, rejected.

### The pivot was rebuilt (2026-10-19, third playtest)

The wrap fired but the run died ~0.8 s later. Two independent faults:

1. **The re-lock fired immediately.** The re-lock ray was cast along the
   *lerping* `Normal`, which at the start of the pivot is still the **old**
   wall's normal — and the player is still beside the old wall, so the ray
   hit it, the wrap ended before it had happened, and the run drove off the
   corner and died a moment later. The re-lock now tests along
   `-targetNormal` and requires the hit to actually *be* that wall
   (`relock.Normal:Dot(targetNormal) > 0.5`).
2. **The pivot arced off the wall.** The path's radius is `speed / omega`.
   At 88 st/s with the lerp's rotation rate that is a 6–9 stud arc, while
   the wall is ~2 studs away — so the player swung away from the wall and
   lost it. The rotation is now a **constant** rate (the lerp's decaying rate
   made the radius grow as the turn completed) and the speed through the
   corner is `omega * radius`, so the arc *is* the corner's arc. The speed
   eases in and out (`WallRunCornerSpeedRamp`) so the drop does not read as
   hitting a wall. `WallRunCornerSteerRate` now controls both the turn rate
   and, through the coupling, the corner speed.

The corner point from the plane intersection is what makes the radius
knowable — the same geometry that finds the wall also says where the pivot
happens.

### Third playtest: the pivot ran away, and the entry detection was aim-blind

Logs: `WRAP OK turn=+90 deg corner=(...)` — the probe works — but then
`wrap pivot: radius=3.49 → 6.26 → 8.91 → … → 27.24` and the run died.

1. **The speed coupling was a runaway.** The corner speed was derived from
   the *live* radius (`speed = omega * radius`), so the further the player
   got from the corner the faster they went: the radius grew 3.5 → 27 studs
   in 0.4 s. The radius is now **frozen at the start of the pivot**.
2. **The pivot has to place the player, not aim at the wall.** The run has
   no wall-hug constraint — it moves along a direction and raycasts for
   contact — so a pivot that only rotated the direction left the player
   stranded 8.9 studs off the new wall, outside the contact ray's 5-stud
   range, and the re-lock could never fire. The player is now guided onto
   the new wall's **hug line** (the line parallel to the new wall, one hug
   distance out from it) — which is the path round a corner, and puts them
   where the contact ray can see the new wall.
3. **The entry detection was aim-blind.** `WallChecker` built its rays from
   the *rig's* facing. Under the non-rotational shiftlock the rig no longer
   yaws with the camera, so the detection frame silently changed and no
   longer matched where the player was aiming — the log showed all four
   rays missing, eight times in 0.4 s. The detection frame now follows the
   **camera** (with the rig's facing as a fallback), because "stick to the
   wall I am running at" is an aim, not a torso direction.

### Fourth playtest: 6/10 wraps, occasionally the wrong way round

- **The max wallrun duration was removed** at the user's request
  (`WallRunDuration` knob and the `elapsed` check both deleted) — the run now
  ends only when the wall ends, you jump, you get ragdolled, or you land.
- **The sweep now keeps the CLOSEST valid candidate** instead of the first
  one it reaches. The sweep goes all the way round, and a wall further away
  whose plane still passes near the corner can satisfy the same geometric
  test.
- **Sweep resolution** 14 → 24 steps (48 rays over 360° instead of 28): a
  coarse sweep can step over a thin wall corner entirely.
- **Two guards against wrapping the wrong way round:**
  1. the hit surface must FACE the ray (`hitNormal:Dot(-sweepDir) > 0.3`) — a
     thick wall's *side* face is still vertical and used to pass the normal
     test, but its plane meets the current wall's plane somewhere else;
  2. the hit must be far enough from the corner to decide the direction
     (`|(hit - corner)·axis| > 0.35`) — a hit right at the corner is a 50/50
     coin flip on which way the wall extends, and taking the wrong one sends
     the run off in the opposite direction to the corner. Such a candidate is
     now skipped rather than guessed.
- The `wall check MISS` diagnostic was removed once the entry detection was
  confirmed fixed (it fired on every failed attach attempt).

### What the camera does and does not affect

- **Detection** — the frame the wallrun looks for a wall in follows the
  **camera**, so aiming the camera at a wall is what makes the run look for
  it. The left/right side is also camera-relative, matching the bars.
- **Wall-jump launch** blends the camera with the wall direction
  (`WallJumpWallDirBlend`).
- It does **not** steer the run: the travel direction always comes from the
  wall's normal. That decoupling is the point of the non-rotational
  shiftlock, and it is what lets the corner wrap work at all.

### Applied from the user's own research (`wallrun-corners.md`)

The user wrote a corner/cylinder research note; the following was applied
verbatim in spirit and is the most likely fix for the "kicked off after the
wrap" symptom.

1. **Hard-snap on relock (the missing piece).** `Normal`/`WallDir` were left
   at the lerp's stopping point when the wrap re-locked, so the next frame's
   angle check saw the residual delta, exceeded `WallRunCurveMaxAngle` and
   ejected the run — a frame after every corner, and it broke wrapping round
   a pillar. The relock now snaps `Normal` to `relock.Normal.Unit` and
   `WallDir` to the axis aligned with `targetDir`.
   (An earlier attempt fixed the player's *position* onto the new wall but not
   this residual, which is why the symptom survived.)
2. **Entry flip no longer uses the velocity.** The run's velocity is
   `WallDir * speed + entryvel * 0.9`, and on the jump arc the carried entry
   momentum dominates the blend — so the dot product could pick the wrong way
   along the wall. The reference is now the player's **aim** (camera, falling
   back to the rig).
3. **Mid-heartbeat flip no longer uses the velocity** either: `freshWallDir`
   now keeps agreeing with the **current travel** (`WallDir`).
4. **The wall jump had the same bug** (a third velocity-based flip) and now
   uses the aim as its reference too.
5. **Inside-corner look-ahead** (new): an inside corner never loses contact,
   so the outside-corner probe never fires for it. A forward probe
   (`WallRunInsideCornerLookAhead = 3.5`) starts the wrap early, reusing the
   same `intersectPlanesXZ` corner solve.
6. **Cylinder look-ahead tangent** (new): the surface normal is pre-read one
   step ahead so the steer corrects for curvature before the fact rather
   than after. `steerAlpha` moved above the angle check so the lead factor
   (`steerAlpha * 0.3`) has what it needs.

### The cylinder case needed a wall-hug, not a corner probe

Logs from a cylinder: `hug=4.83` (the entry hug is ~1.7) and the sweep
finding the cylinder's faces perfectly — normals rotating smoothly from
`(0.97,0,-0.26)` to `(1.00,0,0.12)` — with every candidate correctly
rejected, because **a cylinder has no corner**: each face's plane meets the
current wall's plane far away.

The real failure was upstream of the probe. The run has **no hug constraint
of its own** — it moves along a direction and raycasts for contact — so on a
curve the straight path drifts *off* the surface (a tangent path lies outside
a circle) and the contact dies even though the wall never ended. The
direction tracking the research lists as "✅ exists" is real, but it cannot
hold the player on a curve.

**Fix:** capture the entry distance as `hugTarget`, and each frame while
there is contact, if the contact distance has grown past it, nudge the player
back toward the wall (`HRP.CFrame + Normal * pull`, horizontal so it never
fights the ground). New knob `WallRunHugPullSpeed = 40`.

### The run was wallrunning at arm's length

Both remaining logs showed the same thing: `hug=4.81` and `hug=4.36`. The
run was **4.4–4.8 studs off the wall** the whole time.

The detection ray reaches `WallRunCheckRange` (4.5), so attaching to a
*distant* wall was always possible — and nothing closed the gap. The run then
wallran at arm's length until any geometry change pushed it past the 5-stud
contact range, and the contact was lost → `cause=LostContact` → dead. The
cylinder showed the same signature (`hug=4.36`, and the sweep finding only
the current wall's face, correctly rejecting every candidate because a
cylinder has no corner).

**Fix:** the hug target is now a **constant derived from the rig**
(`HRP.Size.X / 2 + 0.3` ≈ 1.3 studs) rather than the distance the run
happened to attach from, and the run is pulled back toward the wall whenever
the contact distance exceeds it (`WallRunHugPullSpeed = 20`). The pivot's
hug-line correction uses the same target.

This is the change that makes the run *hug* rather than merely *point at* a
wall, and it is the prerequisite for cylinders: the curve path can only work
if the contact is maintained while the direction tracks the curve.

### The hug has to be a velocity, not a constraint

`hug` was pinned at 4.86–4.99 across every sample and never moved, and the
run had clearly never been touching the wall it was tracking: the sweep found
only the current wall's face (correctly rejecting every candidate, because a
flat wall has no corner), and the run died with `cause=LostContact`.

Three mechanisms were tried, in order, and the first two were wrong:

1. **A CFrame nudge** (`HRP.CFrame = HRP.CFrame + Normal * pull`) — the solver
   pushes a simulated character straight back out of the wall, and a
   positional write on a physics-driven character is at the mercy of the next
   step.
2. **An `AlignPosition` constraint** — a position constraint and the run's
   velocity mover fight each other, and the constraint wins: the player
   stopped moving entirely. (Two extra traps: `AlignPosition.Position` is a
   **Vector3**, not a CFrame like `AlignOrientation.CFrame`; and an enabled
   constraint with an unset target holds the character at the world origin,
   which looks exactly like "the player stopped moving".)
3. **A velocity correction** — what works. The run commands a pull *toward*
   the wall as part of its own velocity; the character's own collision with
   the surface does the rest (it cannot penetrate, so the run slides along
   the wall at the rig's stand-off). No constraint, no CFrame write, nothing
   to fight the mover.

Knobs: `WallRunHugGain = 6` (correction per stud of excess distance) and
`WallRunHugMaxSpeed = 45` (the correction cannot dominate the run's speed).
The hug target is the rig's own half-width plus a small gap
(`HRP.Size.X / 2 + 0.3`).

The corner pivot's placement is now a velocity correction for the same reason:
it guides the player onto the new wall's hug line — the path round a corner —
without writing the CFrame.

**No `HRP.CFrame =` write remains anywhere in the wallrun.**

### The coyote drop was ending every wrap mid-pivot

With the hug fixed (`hug` settled at 1.16–1.19, the run finally *on* the
wall), the remaining failure was pure timing:

```
WRAP OK  turn=-90 deg ...
   wrap pivot: radius=2.45 remaining=1.41     ← t+10ms
   wrap pivot: radius=3.36 remaining=1.28     ← t+27ms
   wrap pivot: radius=4.00 remaining=1.02     ← t+44ms
STOP reason=- cause=LostContact               ← t+78ms
```

The wrap window is 450 ms, so the run was not running out of wrap time — the
**coyote window** (5 frames ≈ 85 ms) was firing in the middle of the pivot.
A wrap is *deliberately* contact-free while it turns, and the coyote's delayed
check sees no contact and ends the run.

**Fix:** the coyote drop is skipped while `wrapUntil > 0`; the wrap's own
window governs the outcome (and a failed re-lock still ends the run cleanly
via the window expiry).

### The coyote was then killing the run *after* a successful wrap

The next log showed the wrap completing — `speed 35.9 → 32.3` is the
`WallRunCornerCarry` multiply, which happens on the re-lock — and the run
dying 20 ms later with `cause=LostContact`.

The coyote's delayed callback casts along the **frozen** normal: the one
recorded when the coyote was armed, which is the wall the run was leaving. By
the time the callback fired, the run had re-locked onto a **new** wall, so
the check aimed at the old one missed and executed a run that had just
successfully rounded a corner.

**Fix:** the coyote now tests the **current** wall (`-Normal`), so a run that
has re-locked is not killed by a check aimed at the wall it left. The wrap
guard still covers the mid-pivot case.

### The corner speed is a design value, not a side effect of the turn rate

The run was slowing to `omega × radius` — 44 st/s against a run speed of 75 —
because the corner speed was derived from the turn rate and the corner's
radius. That made "how fast is a corner" a consequence of two other dials
rather than a dial of its own.

Now `WallRunCornerSpeedFactor = 0.85` sets the corner speed directly, and the
turn rate follows from the geometry (`speed / radius` is the rate at which the
path curves), capped by `WallRunCornerSteerRate`. The run still traces the
corner's arc — it just does so at a speed you chose, and the slowdown is now
a tunable corner cost rather than an accident.

### The coyote window was re-armed every frame

With the contact lost, the corner probe ran every frame, and each failed
attempt scheduled a *new* five-frame coyote delay — so the timer never
expired. The run probed forever, drifting along a wall it was not touching,
and only died when the geometry changed underneath it. The window is now
armed **once** per loss of contact (`coyotePending`).

### Tolerances raised

`WallRunCheckRange` 4.5 → **6.5** (how far the run may attach to a wall) and
`WallRunContactRange` 5 → **7.5** (how far the contact ray reaches before
the run is considered off the wall).

### FPS counter

The speed HUD now shows the frame rate. At 100+ studs/s a frame is over a
stud of travel, so the frame rate is part of the movement's behaviour rather
than a cosmetic stat — and it was needed to read the corner logs.

### Every wallrun exit now reports itself

Several paths end a run with no reason — landing, a contact that hit a
non-wall, the coyote drop — and they are very different bugs. `StopWallRun`
now prints `reason` and a `cause` (`Landed` / `NotWall` / `LostContact`), so
the next failure names its own killer instead of vanishing.

The user's note that the run is "killed off after the corner" with **no log
after the pivot** is what motivated this: the kill was one of the silent
paths, and which one is exactly the difference between very different fixes.

### Correction to the record

The earlier "Option A" (revert the WallDir flip to `LookVector` and the right
vector to the torso) was approved by the user but **never actually executed** —
the round's edits were the AutoRotate removals, and the summary claimed
Option A was done. It turns out to be moot: the plan above *wants* the
velocity-based flip and the travel-frame guard, and both were already in the
code. The obtuse failure was the angle cap, which is what the fan extension
fixes.

### Second playtest: still no wrap → instrumented

After the aim-sign fix and the guard fix, a 90° corner still did not wrap.
Two independent bugs had been found and fixed by then, both verified against a
geometric model of the corner (the candidate normal's dot with the true wall
normal was **−1.000** — the probe aimed exactly backwards). Since it still
failed, the *model* of the geometry must be right while the model of the
*flow* is wrong, or the map differs from the assumed idealised corner.

Rather than reason further, the probe is now instrumented (`DEBUG_CORNER` in
`Wallrun.lua`): per attempt it prints the corner distance, hug distance,
position, wall direction, wall normal and speed; one line per candidate that
hit (angle, hit normal, dot against the candidate normal, distance, instance
name); a summary (hit count, best dot); and the lifecycle lines
`contact lost -> probing`, `WRAP OK turn=…`, `wrap window expired with no
relock`. The output distinguishes the three possible failures:
probe-never-runs / probe-finds-nothing / pivot-fails-after-a-good-probe.

### Research: the standard approach differs from ours

Roblox wallrun/wallclimb implementations that handle corners (devforum
"Wall Climb Corners/Edges", "Rotating around Wall Corners while Climbing")
do **not** predict the next wall's normal and probe perpendicular to it. They
cast **forward** and take the new wall from the *hit*:

- "cast the rays from your detector cubes slightly inwards… the reason is I
  don't want to detect the edge, **I want to detect the wall that I need to
  grab onto next**"
- "cast two rays: one based on the move direction of your character from your
  position, and then another one from a distance 'x' or the distance the move
  direction ray hit, with an offset in front of your character's
  position/direction. This way, you can determine which corner is approaching
  first"
- the Unity answer models each wall as a *plane* (a point + a normal),
  intersects the two planes plus the horizontal plane to get the exact corner
  line, and pivots around that line, switching the attached wall at the
  halfway point of the rotation.

Advantage of the forward-cast form: the new wall's normal comes from the
**hit**, so it is exact regardless of the sweep angle — the sweep only has to
be coarse enough to land on the wall. The candidate's turn sense then has to
be resolved separately (which side of the corner the new wall extends to),
since a wall's normal gives the travel *axis* but not the direction along it.

Also confirmed by the research: raycasts are the standard tool for this
(spot-checking `GetPartsBoundInBox` first to avoid a burst of rays is the
suggested optimisation, not a replacement).
