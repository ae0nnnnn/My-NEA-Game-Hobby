---
title: aeons_toolbox (Blender extension)
tags: [blender, addon, tooling, external, pipeline]
sourceRefs:
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/blender_manifest.toml
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/__init__.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/tools/__init__.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/tools/ui.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/tools/common.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/tools/icons.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/tools/keymaps.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/tools/create_rig.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/make_template.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/templates/rig1.blend
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/build.sh
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/README.md
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/CHANGELOG.md
lastReviewed: 2026-12-05
---

# aeons_toolbox

A personal Blender extension — a toolbox of seven rigging/animation/export tools.
Not NEA project code; it lives in its own repo and is documented here because it
is maintained by the same agent.

- **Repo:** `/home/aeon/Documents/Work/Blender/aeons_toolbox/`
- **Manifest id:** `aeons_toolbox`, `type = "add-on"`, `blender_version_min = "4.2.0"`, GPL-3.0-or-later
- **Installed at:** `~/.config/blender/5.3/extensions/user_default/aeons_toolbox`
- **Version:** 1.6.0, ~2540 lines across 14 Python files (13 modules + `make_template.py`)

## Layout

```
blender_manifest.toml   manifest + [build] exclude list
__init__.py             (61)  AeonPreferences + register/unregister
make_template.py        (112) rebuilds templates/rig1.blend (run by hand)
templates/rig1.blend    (232K) stripped Rig1, appended by Create Rig
tools/
  __init__.py           (25)  TOOLS tuple (registration order)
  common.py             (98)  VERSION, prefs, mode/curve/target helpers
  ui.py                 (99)  PANELS tuple, panels, pie menu, footer
  icons.py              (47)  icon loading, NAMES
  keymaps.py            (31)  hotkeys (off by default)
  weld_weapon.py        (419)
  create_rig.py         (137)
  unparent.py           (395)
  tail_bake.py          (352)
  ghosts.py             (345)
  export_anim.py        (188)
  motion_paths.py       (102)
icons/*.png             7 icons
```

## Tools

| Module | Operator(s) | Purpose |
|---|---|---|
| `weld_weapon` | `aeon.weld_weapon` | Weld a weapon to the rig |
| `create_rig` | `aeon.create_rig` | Append `Rig1`, the armature Weld Weapon validates against |
| `unparent` | `aeon.unparent_toggle` | Toggle unparenting bones; likely supersedes the older `bone unparenter 2.py` add-on (unresolved) |
| `tail_bake` | `aeon.bake_tail` | Bake tail dynamics down a hierarchy-derived chain |
| `export_anim` | `aeon.export_clipboard`, `aeon.export_file` | Export an animation clip; **requires RBXMonkey** (Roblox Importer/Exporter) and delegates to its bake operator |
| `ghosts` | `aeon.ghosts_refresh`, `aeon.ghosts_clear` | Onion-skin ghost frames |
| `motion_paths` | `aeon.motion_paths_calculate`, `aeon.motion_paths_clear` | Calculate/clear motion paths |

## Tool contract

Every module in `TOOLS` must expose exactly three functions:

- `register()`
- `unregister()`
- `draw_panel(layout, context)`

All seven comply as of 1.4.0.

## Registration path

`__init__.register()` → `tools.register()` (driven by `TOOLS`) + `ui.register()`
(dynamic sub-panels from `PANELS`) + `keymaps.register()`.

`ui.py` builds the root panel `AEON_PT_toolbox` and one sub-panel per `PANELS`
entry via `_make_subpanel()`, plus the `AEON_MT_pie` menu and a terminal-style
footer (`aeon@blender ~ $ v1.6.0  (i use arch btw)`), which reads
`common.VERSION` and therefore tracks the bump automatically.

## Preferences (`AeonPreferences`)

| Property | Effect |
|---|---|
| `custom_icons` | Load `icons/*.png`; loading is wrapped so a missing PNG never breaks registration |
| `show_footer` | Show/hide the terminal footer |
| `button_scale` | Exposed through `common.button_scale()` / `common.button_row()` |
| `hotkeys` | Master toggle for the keymaps — **off by default**; `_hotkeys_changed` applies changes live |

`common.py` also owns the shared armature target: `AeonTargetSettings` writes
`Scene.aeon_target.armature`, consumed via `common.resolve_target()` and
`TARGET_LISTENERS`.

Keymaps (from `tools/keymaps.py`): **Alt+Shift+A** opens the pie menu,
**Alt+Shift+U** toggles unparent. Registration guards `kc is None` so it is safe
under `blender --background`.

## Ghost persistence (onion skins must never reach disk)

`tools/ghosts.py` builds ghosts as **real datablocks** — objects, meshes,
`AeonGhostMat.*` materials and an `Aeon Ghosts` collection. That means an
ordinary Ctrl+S would write them out frozen at whatever frame was showing, and
before 1.3.4 nothing cleared them on save or close (`clear_ghosts()` ran only
from `unregister()`).

Three `@persistent` handlers now own the boundary:

| Handler | Action |
|---|---|
| `save_pre` | `clear_ghosts()` — nothing is written |
| `save_post` | `rebuild(scene)` **synchronously** — save reads as a no-op |
| `load_post` | `clear_ghosts()` then `rebuild(scene)` — cleans files polluted before 1.3.4, and restores ghosts for files saved with the toggles on |

Two invariants worth not breaking:

- **`@persistent` is load-bearing.** A plain handler is wiped by the first
  `open_mainfile`, so the fix would appear to work and then silently stop after
  the user opened any file. Verified: non-persistent `save_pre` count went 1 → 0
  across one `open_mainfile`.
- **Synchronous on purpose.** The existing debounce timer exists to collapse
  frame *scrubbing*, where dozens of changes arrive per second. A save is one
  event the user is watching, so routing the restore through a 50 ms timer would
  make "save is a no-op" eventually true instead of immediately true.

`clear_ghosts()` also removes `AeonGhostMat.*` materials — it did not before
1.3.4, so they lingered in `bpy.data.materials` and in saved files. Removal is
gated on `users == 0` so a material a user assigned elsewhere is never unlinked.

## Action-safe unparent (each action owns its own windows)

`unparent` writes to **two different stores**, and an action swap only removes
one of them:

| What | Where it lives | Survives an action swap |
|---|---|---|
| `eb.parent` cleared + `Aeon Attach` Child Of added (`prepare()`) | armature / pose bone — structural | **Yes, permanently** |
| `con.influence` keys (1→0→1) | `arm.animation_data.action` | **No** |
| pose channel keys (`location`/rotation/`scale`) | same action | **No** |

The keys vanishing is correct and desired — it is what makes windows
action-specific. The bug was what remained: when the influence fcurve
disappears, the constraint **keeps its last evaluated value instead of
reverting to its default**. Swap while the bone is free and `influence` stays
`0.0`, so the new action is stuck detached with no keyframe anywhere that could
ever reattach it. Combined with the structural parent-clear, the weapon floats in
armature space for every frame of the incoming action.

Measured before the fix (fresh `ActionB`, no influence keys, frame 70):
`influence=0.0 state=FREE fcurve=ABSENT`.

`tools/unparent.py::sync_action_state()` restores `influence = 1.0` for any
prepared bone the current action does not key — which is exactly the behaviour
the bone had before `prepare()` ran. Actions that *do* key the influence are left
alone, so each action keeps independent windows. Swapping back to the original
action is unharmed: its keys are still there and read correctly.

### Why `depsgraph_update_post`

Blender 5.3 exposes **no `animation_action_*` handler at all**, and two other
candidates were ruled out empirically:

- `msgbus` on `animation_data` — **0 fires across 3 action swaps**; it does not
  fire when `.action` changes *within* `animation_data`.
- `frame_change_post` — 0 fires on a swap at a fixed frame; only tracks scrubbing.

`depsgraph_update_post` fires **exactly once per action swap** and **0 times
across 5 `frame_set`s**, so an action-identity guard (`_SYNCED`, keyed by
`as_pointer()`) costs one dict lookup while scrubbing and does real work only on
a genuine swap.

Two traps in the implementation:

- **The cache is written *before* the influence.** The write re-enters the
  handler; setting `_SYNCED[key] = ap` first is what stops it recursing.
- **Both handlers are `@persistent`,** and `load_post` clears `_SYNCED` because
  object and action pointers are not stable across a file load. Verified by
  saving and reopening a real `.blend`: handlers still at count 1, the window
  survived the load, and a subsequent swap still synced.

Note `@persistent` marks handlers with a `_bpy_persistent` key in `__dict__`
whose value is `None` — presence of the key is the signal, not its value.

## Create Rig (the missing prerequisite for Weld)

`weld_weapon.validate()` requires **both** a RawBones limb **and** its Layer 1
controller bone for the selected limb (see `LIMBS`). A plain Roblox import does
not have the controllers: `R6IK.blend` carries only the 7 raw bones —
`HumanoidRootPart`, `Torso` and the six limbs — and is missing `Body`,
`Head.001`, `Arm.R`, `Arm.L`, `Leg.R1`, `Leg.L1`, so welding one fails with
*"Roblox rig has no bone named 'Arm.R'"*. Create Rig exists because that
prerequisite is not otherwise satisfiable.

**`Rig1`** (object → armature data `__RigArm`): 37 bones, all 13 `LIMBS` entries
present, and it already has the `RawBones` / `Layer 1` bone collections that
`_weld()` moves bones into. Plus 27 pose constraints, 13 armature drivers, 15
bone collections, 4 widget shapes and 6 body-part mesh children.

### Why a template and not code

`templates/rig1.blend` (232 KB) holds only Rig1's dependency closure — **11
objects**, 37 bones, 0 actions — against 631 KB for the source
`SoftIKRIg.blend` with its 454 unrelated objects and 19 actions. Rebuilding the
rig procedurally was rejected: the SoftIK/Unparent driver graph is intricate
enough that a hand-written copy would drift from the real rig the moment it was
edited. The `.blend` is the single source of truth; the template is derived.

`make_template.py` extracts it and **refuses to write** unless bone, constraint
and driver counts survive the strip unchanged, so a bad extraction cannot
silently ship a gutted rig. It runs by hand (`blender --background --python
make_template.py`) — `bpy` does not exist outside Blender, so it is not a
plain script and has no shebang.

The panel reuses the `weld` icon rather than adding new art, which is why the
icon count stays at 7.

### The template must be at rest pose

`matrix_basis` has to be identity on all 37 bones. The template is the neutral
baseline `Create Rig` spawns and that `weld_weapon.validate()` checks against,
so a posed copy means every spawned rig is already twisted.

**1.4.0 shipped posed.** `SoftIKRIg.blend` had been saved mid-animation, giving
a non-identity `matrix_basis` on **6 of 37 bones** — `Arm.L` 2.67 rad (153°)
off rest, `Body` 2.37 rad, plus `Head.001`, `Arm.R`, `FKLeg.L`, `FKLeg.R`. The
1.4.0 gate could not catch it: `build.sh` only checked the file existed and was
≥50 KB, which a fully posed template passes.

**Trap: never read a pose through `rotation_euler`.** It is inert on
`QUATERNION`-mode bones — `Body` is one — so it reports a plausible number with
no bearing on the pose Blender applies. The first probe read 0.873 rad "still
present" while the pose was in fact perfect. Always measure via
`PoseBone.matrix_basis` (`.to_translation()` / `.to_euler()`), which is
rotation-mode independent.

**Two gates now, at 1.4.1:**

- `make_template.py::pose_is_neutral()` plus a reset — it writes
  `Matrix.Identity(4)` to every pose bone, calls `view_layer.update()`, and
  refuses to write if the pose is still non-neutral. The reset is not optional
  politeness: the rig carries **13 live armature drivers** that can hold a pose
  against a naive clear.
- `build.sh` check #5 opens the shipped blend and greps for `POSE_NEUTRAL`.
  Reading pose needs `bpy`, so it runs as a separate
  `blender --background --python-expr` spawn *after* the `python3 - <<'PY'`
  heredoc (checks 1–4) and *before* the `--check` early-exit, so `--check` runs
  it too. Verified both directions: the neutral template exits 0, the posed 1.4.0
  file exits 1.

`*.blend[1-9]` is in `.gitignore` — Blender writes `rig1.blend1` on every save
and none belong in git (the manifest's `paths_exclude_pattern` already keeps
them out of the zip).

## Tail Bake: hierarchy-driven chain, one shared model

### The chain comes from the hierarchy

`chain_from_root(arm_obj, root_name)` walks down from the selected root, so bake
order always matches real parenting. Before 1.4.0 `tail_bake.py` **never read
`.parent` at all** — `ripple_values()` derived arrival delay purely from list
index, and the comma-separated list was used in whatever order it was typed.
Typing the names alphabetically would have run the ripple backwards; the old
default string happened to match the real chain, which is why it went unnoticed.

- The selected root is baked as **index 0**.
- At a branch the **longest child path** wins, so a helper bone hanging off a
  mid-chain hook cannot truncate the tail.
- Missing bones are now impossible, which retires `parse_bone_names()` and
  `DEFAULT_BONES` and removes a latent bug where `_validate()` counted absent
  bones in `n` while `_bake()` skipped them, silently widening the phase spread.

### Ripple is a travelling packet, not a sway (1.5.0, corrected 1.6.0)

History in three steps: `ripple_values()` was a wholly separate model (Gaussian
envelope + cosine, index-derived arrival), deleted in 1.4.0 when Ripple was
unified onto `wag_motions()` — but that made Ripple *literally* a wag with
different constants (axis X, amplitude 0.15, phase delay 25), and the user
reported it still read as a wag. 1.5.0 gave Ripple its own generator again,
`ripple_motions()`, as a **one-sided Hann bump**: a window occupying 45% of the
period (`RIPPLE_WIDTH`), zero outside it, always positive.

**1.5.0's bump was wrong, and 1.6.0 fixes it.** The bump was designed under the
constraint "no up and down motion", which had been read as *the signal must
never go negative*. A one-sided window has a positive mean, so after the spring
every bone parked at a constant positive DC offset: the six hooks summed to
**+31° on every single frame** of the action. The ripple only moved *where* the
bend sat — the tail never straightened — so at frame 80 the bend sat at the root
and everything downstream swung as one rigid lever, dropping the tip from z 2.05
(rest) to **−0.15**. That was the "far too extreme" screenshot. The user then
withdrew the constraint verbatim: *"no up and down motion --> ignore that"*.

1.6.0 replaces the window with a **zero-mean packet** — `sin(π·x)` across the
Hann window, where `x = t/half` is the signed offset from the window centre.
The sine is odd in `t`, so each pass integrates to ~0 and the chain's net bend
stays at **±0.6°** instead of +31°. Amplitude did not change: `r_amplitude`
stays **0.4**, because the extremity was the DC offset, never the amplitude.
Measured across the three models (6-bone chain, frames 1–80, FK validated
against the live rig to 0.01):

| model | tip z | net bend | per-bone p2p |
|---|---|---|---|
| 1.5.0 bump amp 0.40 | −0.143..+1.905, mean **+0.963** | **+30.7..+31.2°** | 0.431 |
| **1.6.0 packet amp 0.40** | +1.775..+3.000, mean **+2.072** | **−0.6..+0.6°** | **0.430** |
| 1.4.1 sine amp 0.15 (the accepted one) | +1.363..+2.737, mean +2.050 | −5.7..+5.7° | 0.432 |

Rest tip z is 2.048, so the packet's mean sits **dead on rest** while matching
the accepted 1.4.1 amplitude almost exactly (0.430 vs 0.432) and swinging
*less* (range 1.225 vs 1.373).

Current shape of `ripple_motions`:

- Each bone's raw target is the **packet** for `RIPPLE_WIDTH = 0.45` of the
  period, centred mid-period, and **exactly 0 outside it**. The bone rests
  straight between passes, so the ripples themselves are the displacement —
  measured: each bone rests **≥53% of frames**; wag rests ≤7%.
- The packet is delayed `i * phase_delay` frames, so the **crest walks root→tip**
  at one bone per delay frames: each bone rises ~+8° then swings ~−6° as the
  packet passes. Defaults `r_period = 30`, `r_phase_delay = 5`, so 30 divides
  both the 30-frame run bake and the 60-frame walk bake.
- Both generators share the integrator, extracted as `_spring_follow()`; wag's
  output is unchanged.
- A KEEP comment above `r_axis` records the zero-mean requirement explicitly —
  do not "simplify" the packet back to a plain window.

`phase_delay / period` still reads as phase spread per bone: Wag at 10/80 =
0.125, Ripple at 5/30 ≈ 0.167 — but for Ripple delay now primarily means
**travel speed** (delay × (bones−1) should equal the period ⇒ exactly one
ripple on the chain).

#### Trap: `(n-1) * phase_delay` must stay *below* the period

Cancellation depends on the tip bone's phase not wrapping onto the root's. At
exactly `delay × (bones−1) == period` the two ends fire together and the odd
symmetry breaks: net bend is **±0.6° on a 6-bone chain but ±12.5° on 7**. For
even spacing use `phase_delay = period / n` (30/6 ≈ 5 works; 30/7 ≈ 4.3 would
be the safe choice for a 7-bone chain). Recorded as a KEEP comment.

#### Trap: re-baking stacked bend on the previous bake (fixed 1.6.0)

`_bake()` reads its base pose at `frame_set(0)` from the live pose bones. The
user's workflow is *"after each bake i copy the frame 80 pose and paste it on
frame 0 --> this makes it loop perfectly"*, which left a fully baked pose sitting
at frame 0 — so the next bake added its output **on top of the previous one**
(1.5.0's action came back at ~62°). 1.6.0 collects the existing
`rotation_euler` fcurves for the chosen axis first and forces `base = 0.0` for
any bone that already has one; a never-keyed chain still reads the live pose, so
"pose it first, bake on top" keeps working.

### Trap: the spring resonates near period 44 (Wag only, as of 1.5.0)

`wag_motions` integrates `vel = vel*drag + (target-pos)*stiffness; pos += vel`
with `drag=0.99, stiffness=0.02`. That is a discrete oscillator with a natural
period of ~44 frames, so input amplitude is **multiplied ~4.2×** near there.
Measured gain:

| period | 20 | 30 | 40 | 44 | 50 | 80 | 160 |
|---|---|---|---|---|---|---|---|
| gain | 0.26 | 2.28 | **4.20** | **4.26** | 3.48 | 1.44 | 0.78 |

The first 1.4.0 attempt set `r_period = 40` to get a faster ripple and produced
a **louder** one — the resonance overwhelmed the 2.5× amplitude cut. A
regression test caught it as ripple peak-to-peak 2.350 against wag's 2.016.
Ripple therefore kept wag's period of 80 until 1.5.0, buying its ripples with
phase delay; at 1.4.1, ripple 1.209 vs wag 2.016. Wag's property description
still warns about ~44.

**Ripple escaped the trap at 1.5.0** by stiffening its own follower to
stiffness 0.25 / drag 0.5 — damping ratio ζ = −ln(drag)/(2√k) ≈ 0.69 instead
of ≈0.04, so there is no resonance peak: measured gain across periods 10–120
is 0.61, 0.86, 0.90, **1.00**, 1.03, 1.02, 1.01, 1.01, and a pulse settles in
~1 frame. That is what finally allows `r_period = 30`. The KEEP comment above
`r_axis` records not to tune `r_drag`/`r_stiffness` back toward wag's values —
doing so re-arms the trap the moment someone shortens the period again. (The
approximation ζ ≈ `(1-drag)/(2√k)` is only close for drag near 1; the exact
form for this integrator is `−ln(drag)/(2√k)`.)

Also note `wag_motions` divides by `(n-1)`, so `n=1` raises `ZeroDivisionError`
— unreachable because `_validate` requires ≥2 bones, but do not call it
directly. `ripple_motions` inherits the same property.

### Trap: `tip_scale` is the only thing that differs at the tip

Amplitude, period, phase delay and the spring are all uniform down the chain,
so `tip_scale` is the *sole* lever on how the tip behaves relative to the rest
of the wave. At 1.4.0's `r_tip_scale = 2.8` the last bone swung **69.3°
peak-to-peak against the root's 24.7°** — 2.8× past the apex the chain was
tracing, which reads as the tip shooting off instead of reaching the crest of
each ripple. 1.4.1 sets it to **1.0**, giving tip 0.432 rad against root 0.431:
uniform amplitude, tip exactly on the apex. At 1.5.0's pulse model — and still
at 1.6.0's zero-mean packet — the same hold: every bone peaks at 0.43 rad
peak-to-peak, tip included.
The comment block above `r_axis`
records this so nobody re-widens it for "more tail flick".

Wag keeps 2.8 deliberately — a lashing idle reads as weight there; on a ripple
it reads as the tip flying off.

**Counter-intuitive side effect:** a high `tip_scale` curls the last segment
back on itself, so *lowering* it makes the tip sweep a **wider** arc through
space (radius 0.649 → 0.908 in the probe) even as the tip bone's own rotation
drops 69.3° → 24.7°. The two metrics move in opposite directions — the fix
targets the lashing, which is what was actually reported.

## Sync traps

Four places must stay in step when a tool is added, renamed or removed:

1. `tools/__init__.py::TOOLS` **and** `tools/ui.py::PANELS` — a module in one but
   not the other silently produces no panel (or a panel with no operator).
2. `tools/ui.py::PANELS` icon name **must** exist in `tools/icons.py::NAMES` and
   `icons/<name>.png`.
3. `tools/common.py::VERSION` **must** equal `blender_manifest.toml::version`.
4. `templates/rig1.blend` must exist and be ≥ 50 KB — Create Rig appends it at
   runtime, so shipping without it means the button errors on every click.

`build.sh` enforces all four — see [[concepts/blender-extension-packaging]].

## Release flow

See [[concepts/aeons-toolbox-versioning]] for what the numbers mean, and
`build.sh` for the packaging step. `--check` runs the consistency gates without
building; `--validate` additionally runs `blender --command extension validate`.

## Related

- [[concepts/aeons-toolbox-versioning]]
- [[concepts/blender-extension-packaging]]