---
title: aeons_toolbox versioning scheme
tags: [blender, versioning, release, convention]
sourceRefs:
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/CHANGELOG.md
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/releases/
lastReviewed: 2026-12-05
---

# aeons_toolbox versioning scheme

Stated by the user, verbatim:

> 1 means that its version 1 / 3 means that there has been 3 feature addtions/updates
> / 2 means that there were 2 bug fix updates

## Decoded

| Segment | Meaning |
|---|---|
| **major** | The version itself (1 = version 1) |
| **minor** | Number of feature additions/updates since the major bump |
| **patch** | Number of fix/polish releases since the last feature release, **reset to 0** on a minor bump |

So `1.3.2` = version 1, third feature batch, two fixes since that feature batch.
`1.4.1` = version 1, fourth feature batch, one fix since that feature batch.
`1.5.0` = version 1, fifth feature batch, no fixes yet since that batch.
`1.6.0` = version 1, sixth feature batch, no fixes yet since that batch.

**The patch counter is not cumulative across minor bumps.** Evidence: `1.1.1` →
`1.2.1` kept the patch at 1 rather than climbing to 2.

## Caveat: "bug fix" means fixes + polish

The patch number is not strictly bug fixes. `1.2.1` → `1.2.2` was a patch bump
that added `decode_payload` / `summarize` / To-File to `export_anim.py` — new
capability, not a fix. The genuine bugfix in that same release was the
`ghosts.py` rework (multi-ghost `plan_ghosts` → single-ghost `plan_ghost`,
keyframes only). Read `patch` as "fixes and polish", not "defects only".

## Release archive

Eleven zips now exist, all under `releases/` in the repo (searched all of
`/home/aeon`, Trash, and the TuxBlox Wine prefix):

| zip | mtime | tool modules |
|---|---|---|
| 0.1.0 | Dec 3 14:48 | `weld_weapon` |
| 1.1.1 | Dec 3 20:34 | + `tail_bake`, `common.py` |
| 1.2.1 | Dec 3 21:03 | + `export_anim`, `ghosts`, `motion_paths` |
| 1.2.2 | Dec 3 21:14 | same set; `export_anim`/`ghosts` reworked |
| 1.3.2 | Dec 4 09:11 | + `unparent`, `icons`, `keymaps`, `ui` |
| 1.3.3 | Dec 4 19:55 | fix `Bone.select` in `unparent`; surface keybinds in panel |
| 1.3.4 | Dec 4 20:29 | fix ghosts written to disk; fix `clear_ghosts()` material leak |
| 1.3.5 | Dec 4 21:15 | fix action swap leaving bone detached; `sync_action_state()` |
| 1.4.0 | Dec 5 14:17 | + `create_rig`, `make_template.py`, `templates/rig1.blend`; `tail_bake` reworked |
| 1.4.1 | Dec 5 15:00 | fix ripple `r_tip_scale` 2.8 → 1.0; template back at rest pose; pose gates added |
| 1.5.0 | Dec 5 23:19 | ripple becomes a travelling pulse (`ripple_motions`, period 30, delay 5, stiff spring 0.25/0.5) |
| 1.6.0 | Dec 13 16:34 | ripple pulse becomes a **zero-mean packet** (kills the +31° DC hang); `_bake` no longer stacks on a previous bake |

Twelve zips total. **`1.1.0`, `1.2.0`, `1.3.0` and `1.3.1` do not exist.** A duplicate of 1.3.2
also sits at `~/.tuxblox/runtime/pfx/drive_c/users/aeon/files/aeons_toolbox-1.3.2.zip`.

1.4.0 is the first release to ship a **data file** (`templates/rig1.blend`,
232 KB) — the zip jumps from ~59 KB to 297 KB because a zstd-compressed `.blend`
does not compress further inside a zip. 1.4.1's copy is 240 KB: the user
re-saved it to clear a leftover pose, and the byte size moved with it while the
content stayed neutral.

Consequence: history for those four releases is **inferred from the scheme, not
observed**. The CHANGELOG entries for them are reconstruction, not evidence.
If the zips surface later, the CHANGELOG should be re-derived from diffs.

## The rule adopted at 1.3.4

The original wording described what the patch digit *had* meant but gave no
guidance for the next release, which is how `1.2.2` ended up shipping a feature
in a patch slot. Now stated in both README and CHANGELOG:

> Anything adding a **user-visible capability** bumps the minor. When in doubt,
> bump the minor — an over-eager minor costs nothing, while a misfiled patch
> makes the count lie.

The patch digit remains *fixes and polish*, not strictly bugs. See
[[concepts/blender-extension-packaging]] for how `build.sh --release` refuses to
overwrite an already-archived version, which is what forces the bump to actually
happen.

## Related

- [[entities/aeons-toolbox]]
- [[concepts/blender-extension-packaging]]
