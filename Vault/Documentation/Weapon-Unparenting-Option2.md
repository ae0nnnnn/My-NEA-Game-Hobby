---
title: Weapon Unparenting — Option 2 Implementation Guide
tags: [blender, rigging, plugin, unparenting, weapon-system]
sourceRefs: [Rig1 (SoftIKRIg.blend), Blender 5.3.0, Blender MCP research]
lastReviewed: 2026-12-03
---

# Weapon Unparenting — Option 2 (Plugin Keyframe System)

## Overview

Option 2 is a **plugin-driven, keyframe-based unparenting system** for weapon/prop bones in the Rig1 armature. Press a button at a scrubber frame → the bone is parented up to that frame and free afterward. Press again → it re-parents from that frame onward. Same bone throughout, no extra bones created.

This document contains everything needed to implement it: the current rig state, the design, working `bpy` patterns, and the gotchas that will bite you.

---

## Current Rig State (Rig1)

### Bone Hierarchy — Weapon Chains

Two parallel chains exist: the **raw chain** (deforms, lives in `RawBones` collection) and the **IK chain** (controls, lives in `Layer 1`).

**Raw chain** (deform/output bones):

```
Right Arm
└─ ShootingStar          (head: 1.584, 0.906, 2.057)
   └─ ScytheHead         (head: 1.586, 4.924, 1.198)
      ├─ Lantern         (head: 1.582, 3.719, 3.623)
      └─ Lantern.001     (head: 1.582, 3.719, 3.623)  ← same head as Lantern
```

**IK chain** (controller bones, parented under `Arm.R`):

```
Arm.R
└─ ShootingStar.IK       (head: 1.584, 0.906, 2.057)
   └─ ScytheHead.IK      (head: 1.586, 4.924, 1.198)
      ├─ Lantern.IK      (head: 1.582, 3.719, 3.623)
      └─ Lantern.001.IK  (head: 1.582, 3.719, 3.623)
```

Both chains mirror each other in rest pose. The `.IK` suffix is the naming convention — map raw → IK by appending `.IK`.

### Constraint Setup on Raw Weapon Bones

Each raw weapon bone has exactly two constraints, both always `enabled=True`, `influence=1.0`:

| Constraint | Type | Target | Subtarget | Space |
|---|---|---|---|---|
| `Weld Child Of` | CHILD_OF | `Rig1` | `<bone>.IK` | — |
| `Weld Copy Location` | COPY_LOCATION | `Rig1` | `<bone>.IK` | World |

These force the raw bone to match its `.IK` counterpart. **This is the "parented" state.** Disabling them (influence → 0) is the "unparented" state.

`Weld Copy Location` has a non-zero `inverse_matrix` on prop meshes — see Gotchas.

### Prop Meshes

Three mesh objects in the `Props` collection, each with a `Child Of` constraint targeting a raw weapon bone in the armature:

| Mesh | Child Of target | Notes |
|---|---|---|
| `ShootingStar` | `Rig1:ShootingStar` | inverse_matrix encodes offset |
| `ScytheHead` | `Rig1:ScytheHead` | inverse_matrix encodes offset |
| `Lantern` | `Rig1:Lantern` | inverse_matrix encodes offset |

These **auto-follow** the raw bones. No per-prop work needed — handle the raw bone and the mesh comes along. **Never reset their `inverse_matrix`.**

### Collections

| Collection | Contains |
|---|---|
| `RawBones` | ShootingStar, ScytheHead, Lantern, Lantern.001 (+ body raw bones) |
| `Layer 1` | ShootingStar.IK, ScytheHead.IK, Lantern.IK, Lantern.001.IK (+ body controllers) |
| `Props` | ShootingStar, ScytheHead, Lantern (meshes) |
| `WGTS` | Widget meshes/empties (Circle, Cube.440, Empty.002, etc.) |

### Custom Shape Widgets

`ShootingStar.IK` etc. use custom shapes for viewport control. The `.IK` bones are what the animator grabs in the viewport.

---

## Option 2 Design

### Core Concept

The state of each weapon bone is defined by **keyframed constraint influence**, not by drivers or control bones. The plugin writes keys at the current scrubber frame to toggle between parented and unparented.

### State Machine

```
PARENTED state:
  Weld Child Of.influence     = 1
  Weld Copy Location.influence = 1
  World Anchor.influence       = 0   (new constraint, see below)

        │  [button press at frame N]
        ▼

UNPARENTED state:
  Weld Child Of.influence     = 0
  Weld Copy Location.influence = 0
  World Anchor.influence       = 1
  Bone local channels keyed to captured pose
```

Reversing the button press at frame M returns to PARENTED.

### The World-Anchor Channel (critical)

When `Weld` influence drops to 0, the bone falls back to its **local channels relative to its bone-parent** (`Right Arm`, `ScytheHead`, …). Two problems:

1. Local channels are `(0,0,0)` at rest → bone snaps to rest pose, not the captured pose.
2. Even with keyed local channels, the bone-parent still moves → bone does **not hold world position** as the arm swings away.

**Solution:** Add a third constraint to each raw weapon bone — a `Child Of` targeting the **armature object itself with empty subtarget**. This makes the bone follow armature space (world, assuming armature is at origin) instead of its bone-parent.

| Constraint | Type | Target | Subtarget | Role |
|---|---|---|---|---|
| `Weld Child Of` | CHILD_OF | `Rig1` | `<bone>.IK` | Parented → follow IK bone |
| `Weld Copy Location` | COPY_LOCATION | `Rig1` | `<bone>.IK` | Parented → match IK position (world) |
| `World Anchor` *(new)* | CHILD_OF | `Rig1` | *(empty)* | Unparented → hold world position |

Key `World Anchor.influence`: `0` when parented, `1` when unparented. Opposite of the Weld pair.

### Baking the Pose (required at every transition)

At the unparent frame N, **before** disabling Weld:

1. Evaluate the raw bone's current **world** matrix (Weld active).
2. Convert to local space relative to its bone-parent.
3. Write `location` and `rotation_quaternion` as keyframes at frame N.

Without this, the bone snaps to rest when Weld disables.

At the re-parent frame M, **before** enabling Weld:

1. Copy the raw bone's current world transform onto its `.IK` bone.
2. Key the `.IK` bone's `location` and `rotation_quaternion` at frame M.

This makes the Weld target match where the bone already is → no snap on re-parent.

---

## Implementation — bpy Code Patterns

### Blender 5.3 Slotted Actions (MANDATORY)

`Action.fcurves` was removed in Blender 4.4+. Always iterate via layers/strips/channelbags:

```python
def iter_fcurves(action):
    for layer in action.layers:
        for strip in layer.strips:
            for cb in strip.channelbags:
                yield from cb.fcurves
```

### Evaluating a Bone's World Matrix

```python
import bpy
from mathutils import Matrix

obj = bpy.data.objects["Rig1"]  # the armature
dg = bpy.context.evaluated_depsgraph_get()
eval_obj = obj.evaluated_get(dg)
pb = eval_obj.pose.bones["ShootingStar"]

# World matrix of the pose bone (includes constraint results)
world_mat = obj.matrix_world @ pb.matrix
```

### Converting World → Local (for baking)

```python
def bake_pose_at_frame(arm_obj, bone_name, frame):
    """Capture current world pose into local channels at `frame`."""
    dg = bpy.context.evaluated_depsgraph_get()
    eval_obj = arm_obj.evaluated_get(dg)
    pb = eval_obj.pose.bones[bone_name]
    world_mat = arm_obj.matrix_world @ pb.matrix

    # Parent's world matrix (bone-parent)
    bone = arm_obj.data.bones[bone_name]
    if bone.parent:
        parent_pb = eval_obj.pose.bones[bone.parent.name]
        parent_world = arm_obj.matrix_world @ parent_pb.matrix
        local_mat = parent_world.inverted() @ world_mat
    else:
        local_mat = world_mat

    # Write to the NON-evaluated pose bone
    target_pb = arm_obj.pose.bones[bone_name]
    target_pb.location = local_mat.to_translation()
    target_pb.rotation_quaternion = local_mat.to_quaternion()

    # Key them
    target_pb.keyframe_insert("location", frame=frame)
    target_pb.keyframe_insert("rotation_quaternion", frame=frame)
```

**Always key `rotation_quaternion`, never `rotation_euler`** — all pose bones in Rig1 use `QUATERNION` rotation mode. Euler keys are inert.

### Keyframing Constraint Influence (stepwise)

```python
def key_constraint_influence(arm_obj, bone_name, constraint_name, value, frame):
    pb = arm_obj.pose.bones[bone_name]
    con = pb.constraints[constraint_name]
    con.influence = value
    con.keyframe_insert("influence", frame=frame)

    # Force CONSTANT interpolation on the fcurve
    ad = arm_obj.animation_data
    if ad and ad.action:
        for fc in iter_fcurves(ad.action):
            if (f'pose.bones["{bone_name}"].constraints["{constraint_name}"].influence'
                    in fc.data_path):
                for kp in fc.keyframe_points:
                    kp.interpolation = 'CONSTANT'
```

Alternatively, key `constraint.enabled` (boolean) — inherently stepwise, no interpolation needed:

```python
con.enabled = False
con.keyframe_insert("enabled", frame=frame)
```

### Full Unparent Function

```python
def unparent_weapon(arm_obj, bone_name, frame):
    """
    At `frame`: capture pose, disable Weld, enable World Anchor.
    Bone is parented before `frame`, free from `frame` onward.
    """
    # 1. Bake current pose into local channels
    bake_pose_at_frame(arm_obj, bone_name, frame)

    # 2. Key Weld pair OFF at this frame
    pb = arm_obj.pose.bones[bone_name]
    for con_name in ("Weld Child Of", "Weld Copy Location"):
        key_constraint_influence(arm_obj, bone_name, con_name, 0.0, frame)
        # Also key the previous frame as 1.0 for clean step
        key_constraint_influence(arm_obj, bone_name, con_name, 1.0, frame - 1)

    # 3. Key World Anchor ON at this frame
    key_constraint_influence(arm_obj, bone_name, "World Anchor", 1.0, frame)
    key_constraint_influence(arm_obj, bone_name, "World Anchor", 0.0, frame - 1)
```

### Full Reparent Function

```python
def reparent_weapon(arm_obj, bone_name, frame):
    """
    At `frame`: disable World Anchor, enable Weld.
    Optionally snap .IK bone to current pose first (seam-smooth).
    """
    ik_name = bone_name + ".IK"

    # 1. Snap .IK bone to current world pose (seam-smooth re-parent)
    dg = bpy.context.evaluated_depsgraph_get()
    eval_obj = arm_obj.evaluated_get(dg)
    pb = eval_obj.pose.bones[bone_name]
    world_mat = arm_obj.matrix_world @ pb.matrix

    ik_pb = arm_obj.pose.bones[ik_name]
    # .IK bone's parent is Arm.R (or chain) — convert world to its local
    ik_bone = arm_obj.data.bones[ik_name]
    if ik_bone.parent:
        parent_pb = eval_obj.pose.bones[ik_bone.parent.name]
        parent_world = arm_obj.matrix_world @ parent_pb.matrix
        local_mat = parent_world.inverted() @ world_mat
    else:
        local_mat = world_mat

    ik_pb.location = local_mat.to_translation()
    ik_pb.rotation_quaternion = local_mat.to_quaternion()
    ik_pb.keyframe_insert("location", frame=frame)
    ik_pb.keyframe_insert("rotation_quaternion", frame=frame)

    # 2. Key World Anchor OFF
    key_constraint_influence(arm_obj, bone_name, "World Anchor", 0.0, frame)
    key_constraint_influence(arm_obj, bone_name, "World Anchor", 1.0, frame - 1)

    # 3. Key Weld pair ON
    for con_name in ("Weld Child Of", "Weld Copy Location"):
        key_constraint_influence(arm_obj, bone_name, con_name, 1.0, frame)
        key_constraint_influence(arm_obj, bone_name, con_name, 0.0, frame - 1)
```

### Detecting Current State

```python
def is_unparented(arm_obj, bone_name, frame):
    """Check if bone is unparented at `frame` by sampling influence."""
    pb = arm_obj.pose.bones[bone_name]
    con = pb.constraints["Weld Child Of"]
    # Save current, jump, sample, restore
    old_frame = bpy.context.scene.frame_current
    bpy.context.scene.frame_current = frame
    result = con.influence < 0.5
    bpy.context.scene.frame_current = old_frame
    return result
```

---

## Gotchas

### 1. Rotation mode — QUATERNION only

All pose bones in Rig1 use `rotation_mode = 'QUATERNION'`. When baking or keying, **always use `rotation_quaternion`**. Keys on `rotation_euler` are silently ignored during evaluation.

> Historical note: older actions (Dash, ParryAttempt, etc.) key `rotation_euler` on weapon bones — these are from the old rig and are inert. Don't migrate them; re-bake with quaternions if needed.

### 2. Duplicate bone names — map by suffix, not uniqueness

`Lantern` and `Lantern.001` share the same head position. Both have `.IK` counterparts. When iterating weapon bones, match by the `.IK` suffix pattern, not by assuming unique names.

### 3. Prop inverse matrices are sacred

The `Child Of` constraints on `ShootingStar`, `ScytheHead`, `Lantern` meshes have non-zero `inverse_matrix` values that encode their positional offsets relative to the armature bone. **Never reset these** — they will break the mesh alignment.

### 4. Two Lantern bones, one prop mesh

Only `Lantern` has a corresponding mesh in Props. `Lantern.001` has no mesh — it's likely a secondary/duplicate control. When implementing, handle both bones but be aware only one drives visible geometry.

### 5. Constraint name exactness

The constraints are named `Weld Child Of` and `Weld Copy Location` (with spaces, capital W and C/L). Access them by exact name — `pb.constraints["Weld Child Of"]`, not a type-based lookup.

### 6. World Anchor target

The `World Anchor` constraint must target the **armature object** (`Rig1`) with **empty subtarget** (`""`). This makes it follow armature space. If you target a bone, it defeats the purpose.

### 7. Frame-1 keys for clean steps

When keying influence transitions, always key the **previous frame** with the old value. Without this, the interpolation between the last existing key and your new key may not be stepwise, causing a gradual blend instead of a hard switch.

### 8. CONSTANT interpolation

After inserting influence keys, force `kp.interpolation = 'CONSTANT'` on the fcurve. Default interpolation is BEZIER, which will ease between 0 and 1 — you want a hard cut.

### 9. Existing actions are untouched

Option 2 only adds new keys to `Weld`/`World Anchor` influence fcurves and bakes pose keys at transition frames. Existing animation keys on `location`/`rotation_quaternion`/`scale` of weapon bones remain valid — they're what the bone falls back to when unparented (before the bake overwrites them at the transition frame).

### 10. Reset action is legacy

`Reser (USe to parent and unparent).001` is a reset-to-zero pose action from the old rig. It keys all controllers to identity. Option 2 supersedes it for weapons — leave it alone for the leg system.

---

## Summary Checklist for Implementers

- [ ] Add `World Anchor` constraint (CHILD_OF → `Rig1`, empty subtarget) to each raw weapon bone
- [ ] Implement `bake_pose_at_frame()` using `rotation_quaternion`
- [ ] Implement `key_constraint_influence()` with CONSTANT interpolation
- [ ] Implement `unparent_weapon(arm_obj, bone_name, frame)`
- [ ] Implement `reparent_weapon(arm_obj, bone_name, frame)` with `.IK` snap
- [ ] Implement `is_unparented()` state detection
- [ ] Wire to plugin button — reads current scrubber frame, toggles state
- [ ] Test: unparent at frame 10, move arm, verify weapon holds world position
- [ ] Test: reparent at frame 40, verify no snap (`.IK` snap works)
- [ ] Test: scrub across transition frames, verify stepwise (no ease)

---

## Related

- [[Weapon-Unparenting-Option1-Comparison]] — why driver-gated approach was rejected
- Rig1 armature in `SoftIKRIg.blend`
- Blender 5.3.0 slotted action API (breaking change from 4.x)
