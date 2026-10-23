# Movement — Rig Rotation Authority

Date: 2026-10-19
Status: reference (shipped, pending playtest)
Source docs: Vault/Documentation/Plan - DMC Style Meter, Speed Rebalance and Stamina Economy.md

## Goal

When a movement state needs the rig to face a *direction* rather than the camera
(slide, wallrun, dodge, parry), the lever is **`Humanoid.AutoRotate = false`
plus an `AlignOrientation` with `MaxTorque = math.huge`**. It is **not**
`UserGameSettings.RotationType`.

## Why RotationType cannot do this job

Roblox's own `Humanoid.AutoRotate` documentation states the rule:

> When the AutoRotate property is set to **true**, the RotateType property has
> the following effects on the Humanoid's rotation: … **CameraRelative** —
> Character will rotate to face in the direction of the camera. (Player has
> their camera zoomed into first-person, or they are in shift-lock mode.)

Two consequences:

1. With `AutoRotate = false` the model "will remain fixated in its current
   rotation, unless a rotating force is applied" — `RotationType` is
   irrelevant. For a state that already disables `AutoRotate`, swapping
   `RotationType` does nothing at all.
2. With `AutoRotate = true`, `MovementRelative` means "face the *movement*
   direction" — and in the modern PlayerModule the movement vector is **always
   camera-relative**. `Keyboard` sets `moveVectorIsCameraRelative = true` and
   `ControlModule:calculateRawMoveVector` rotates the input by the camera
   CFrame. So while the player holds a movement key, the Humanoid yaws toward
   camera-forward under *either* `RotationType`.

A shiftlock-aware state therefore has to stop the Humanoid rotating at all.
`RotationType` is at best a belt-and-braces for the standing-still case.

## The align must be strong enough to win

`AlignOrientation` with its default `MaxTorque` is effectively powerless
against anything that also wants to steer the rig. `Dodge` and `HyprParry`
both set `MaxTorque = math.huge`; `Wallrun` did not, and its align could not
guarantee the facing it was supposed to dictate. When an align is the
authority for a state's facing it needs:

```lua
algin.Mode = Enum.OrientationAlignmentMode.OneAttachment
algin.MaxTorque = math.huge
algin.Responsiveness = 50   -- wallrun; dodge 18, parry 200
```

A slide that wants the rig to face the slide direction needs the same
treatment (align pinned to the flattened entry velocity), or it must accept
that the rig keeps its entry facing.

## Server writes replicate, and they will stomp a client-side lock

`Humanoid` state written on the server lands on the client. `MovementServer`
writes `Humanoid.AutoRotate = true` when a ledge-hold / vault / climb ends,
and the movement object's cancel path does the same. Those writes bypass any
client-side refcount and silently re-enable camera-tracking mid-action — the
symptom is "the lock works, then dies the moment I do another action".

The fix is not to avoid those actions but to re-assert the lock: while a lock
is held, listen to `Humanoid.Changed` and put `AutoRotate` straight back to
`false` if anything else flips it. A respawn also needs re-attaching, since
the new Humanoid starts with `AutoRotate` on.

## Do not read the torso to decide direction

The wallrun is the worked example of the failure mode. Its `WallDir`
disambiguation ("which way along the wall am I running?") and its corner-wrap
same-side guard both used `HRP.CFrame.LookVector` / `RightVector`:

- `WallDir:Dot(HRP.CFrame.LookVector) < 0` → flip the direction.
- `right = HRP.CFrame.RightVector` → decide which side the wall is on.

Under shiftlock both are camera-derived, so a corner wrap could pick the wrong
direction or be rejected by its own same-side guard — the run dies at exactly
the corner it was built to handle. The robust formulation derives the
reference frame from the *travel* direction instead:

- flip `WallDir` against the horizontal velocity (or the previous `WallDir`
  during a run, which can never disagree with itself), not the torso;
- derive `right` as `WallDir:Cross(Vector3.new(0, 1, 0)).Unit`, so "right" is
  defined by where the run is going.

Note the asymmetry: **entry** detection may legitimately stay facing-based —
aiming your body at a wall is a player intent, and the lock has not engaged
yet. Only the *ongoing* logic must be torso-independent.

## CameraLocks — the client bridge

`src/ReplicatedStorage/Modules/Movement/Ultils/CameraLocks.lua` is the single
client-side entry point for "this state owns the rig's facing". It does two
things:

1. **Camera side** — calls `PlayerModule:SetNonRotationalLock(state)` on the
   forked PlayerModule, which flips `UserGameSettings.RotationType` to
   `MovementRelative` while shiftlocked. Full shiftlock camera (locked mouse,
   cursor, camera offset), rig does not yaw to face it.
2. **Rig side** — owns `Humanoid.AutoRotate` for the local player's character
   behind a per-`UserId` refcount, and re-asserts it if anything else writes
   it.

It lives in ReplicatedStorage (not ServerStorage) because the movement
mechanics modules sit there and are also required on the server for NPC
characters — hence the `RunService:IsServer()` / `LocalPlayer` guards, since
the PlayerModule fork only exists under the LocalPlayer's PlayerScripts.

### API

```lua
CameraLocks.SetNonRotationalLock(true)   -- state entered
CameraLocks.SetNonRotationalLock(false)  -- state exited
```

No `plr` parameter: the module is client-only by construction.

| State | Enter | Exit |
|---|---|---|
| Slide | `Crouch.lua` — `StartSlide` | `Crouch.lua` — `InfoTable.Slide.Stop` |
| Wallrun | `Wallrun.lua` — `StartWallrun` | `Wallrun.lua` — `StopWallRun` |
| Dodge / dive | `Dodge.lua` — dash + dive | `Dodge.lua` — dash + dive end |
| HyprParry | `velocity.client.lua` | `velocity.client.lua` (0.25s delay) |

### Why the refcount

States overlap: a dodge can start during a slide, a parry can land mid
wallrun. If each module set `hum.AutoRotate` directly, the first module to
finish would re-enable it while another state still needed it off — the
symptom is "the lock works until I do another action". The refcount makes
enable/disable idempotent: the first caller turns it off, the last caller
turns it back on.

### Why the re-assertion

`Humanoid` state written on the server lands on the client, and several
systems write it: `MovementServer.server.lua` sets `AutoRotate = true` when a
ledge-hold / vault / climb ends, and `Movement/init.lua`'s cancel path does
the same on a ledge release. Those writes bypass the refcount entirely.

So while a lock is held, `CameraLocks` listens to `Humanoid.Changed` and puts
`AutoRotate` back to `false` if it was flipped by someone else. The write
happens under a `reasserting` guard so the resulting `Changed` event does not
recurse. A respawn re-attaches the guard, because the new Humanoid starts
with `AutoRotate` on.

### Caveats

- The refcount is per `UserId` and is never cleared on `PlayerRemoving`; it is
  client-side and single-player, so the leak is bounded to one entry.
- `applyAutoRotate` writes `AutoRotate = true` on release even if the player
  had it off for an unrelated reason (e.g. a block/knockback from
  `BlockModule`). Narrow in practice, but it is an assumption, not a fact.
- This module does **not** make the rig face anything. It only stops the
  Humanoid from steering it. Direction is owned by the state's own align.

## Related

- Vault/Decision Logs/Race Accessory Physics and Mass Policy.md
- Vault/Documentation/Plan - DMC Style Meter, Speed Rebalance and Stamina Economy.md
