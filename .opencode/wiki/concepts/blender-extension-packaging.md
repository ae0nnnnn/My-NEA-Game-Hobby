---
title: Blender extension packaging — exclude patterns
tags: [blender, extension, packaging, build, gotcha]
sourceRefs:
  - /usr/share/blender/5.3/scripts/addons_core/bl_pkg/cli/blender_ext.py
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/blender_manifest.toml
  - /home/aeon/Documents/Work/Blender/aeons_toolbox/build.sh
lastReviewed: 2026-12-04
---

# Blender extension packaging — exclude patterns

## The trap

**Blender has no `.blenderignore`.** Creating one is silently ignored — the
first build of aeons_toolbox shipped `releases/`, `README.md`, `CHANGELOG.md`
and `build.sh` inside the zip.

Exclusion is declared in **`blender_manifest.toml`**:

```toml
[build]
paths_exclude_pattern = [...]
```

## Declaring `[build]` REPLACES the defaults

This is the second half of the trap. When a `[build]` section exists, Blender
uses *only* your list — it does not merge with its defaults. You must repeat any
default you still want:

| Default | Why it matters |
|---|---|
| `__pycache__/` | Python bytecode |
| `.*` | All dot-files (`.gitignore`, `.blenderignore`, `.git/`…) |
| `/*.zip` | Previously built packages in the source dir |
| `*.blend[1-9]` | `.blend1`/`.blend2` backups |

Full list used by aeons_toolbox:

```toml
[build]
paths_exclude_pattern = [
  "__pycache__/",
  ".*",
  "/*.zip",
  "*.blend[1-9]",
  # Repo-only material, never shipped.
  "releases/",
  "dist/",
  "*.md",
  "build.sh",
]
```

## Pattern semantics

Gitignore-style globs, matched by `PathPatternMatch`:

- Directories must end with `/` (e.g. `releases/`, not `releases`)
- `!` prefix negates a pattern
- `*` does not cross `/`
- Matching is order-independent; the last matching pattern wins on negation
- Matching does not require the path to exist on disk

Source: `/usr/share/blender/5.3/scripts/addons_core/bl_pkg/cli/blender_ext.py`
(~line 4890 for the defaults, `PathPatternMatch` ~line 1110).

## CLI

```
blender --command extension build --source-dir . --output-dir dist --valid-tags=""
blender --command extension validate <path>
blender --command extension install-file -r user_default -e <zip>
```

`--valid-tags=""` suppresses tag warnings for unlisted tags.

## Guarding the build

`build.sh` in the aeons_toolbox repo runs consistency gates **before** packaging,
so a broken zip can never be produced:

1. `blender_manifest.toml::version` vs `tools/common.py::VERSION`
2. `TOOLS` ↔ `PANELS` membership in both directions
3. every tool module defines `register` / `unregister` / `draw_panel`
4. every `PANELS` icon exists in `icons.NAMES` and `icons/<name>.png`

Flags: `--check` (gates only), `--validate` (gates + `extension validate`),
default (gates + build). All three gates were negative-tested and fire correctly.

Verification that packaging is faithful: a rebuilt 1.3.2 zip diffs against the
original release **only** in `blender_manifest.toml`, and only by the added
`[build]` block.

## Related

- [[entities/aeons-toolbox]]
- [[concepts/aeons-toolbox-versioning]]
