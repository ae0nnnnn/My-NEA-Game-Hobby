# Plan-Mode Wall Bypass — Enforcement via Shell Guard

**Date:** 2026-10-21
**Status:** Accepted and implemented
**Scope:** `~/.config/opencode/` agent configuration and plugins

## The Problem

The plan agents (`luna-plan`, `anais-plan`) deny the `edit` action for project files. The
`shell` action, however, was left fully allowed. This meant a plan-mode agent could
still mutate the filesystem and the repository by routing around the edit gate:

```sh
cat > file.txt
sed -i s/a/b/ file.txt
tee out.txt
cp a b
git checkout main
python3 -c "open('f','w')"
opencode run --agent build "..."
```

The plan wall was theatre. It governed the `write`/`edit`/`patch` tools and nothing else.

## Compounding Cause — The Sanctioned Path Was Also Broken

The plan agents' `edit` allow rules were written as `~/.config/opencode/**` and
`~/.opencode/plan/**`. OpenCode expands `~` and `$HOME` for `read`, `edit`, and
`external_directory` resources, but the resource for a path *inside* the session
location is **location-relative**, while a path *outside* it is a canonical absolute
path. The absolute pattern therefore matched only the outside case.

Consequence: a plan agent could not write to `~/.config/opencode/**` through the write
tool at all, even though the rule said it could. The only way left to touch the config
was the shell. The broken rule was actively *causing* the bypass it was meant to
prevent.

Verified empirically: writing `/home/aeon/.config/opencode/plugins/x.ts` was denied
while `/home/aeon/.config/opencode/plugins/x.md` was allowed (the `**/*.md` rule
matched the relative path). Writing `/home/aeon/perm-probe-root.md` was denied — a
root-level `.md` has no `/` in its relative form, so `**/*.md` did not match it.

## The Fix

### 1. Shell guard plugin

`~/.config/opencode/plugins/plan-shell-guard.ts` registers a `permission.hook("evaluate")`
that inspects `shell` actions and denies them when the session's agent is a plan agent
and the command would mutate state.

Detection logic lives in `~/.config/opencode/plan-shell-guard-logic.ts` (dependency-free,
unit-testable). The plugin is a thin wrapper around it.

Covered: shell redirection, heredocs, in-place editors (`sed -i`, `perl -i`), known
writing binaries, package and system state managers, `git` subcommands (read-only
allowlist), archivers, `find -delete/-exec`, `xargs` with a mutating command, and
`opencode run` (which is itself a wall bypass).

### 2. Corrected edit rules

The plan agents' `edit` rules now use `**.config/opencode/**`, `**.opencode/plan/**`,
and `**.md`. Because `*` matches across `/`, these cover both the location-relative
and the absolute resource forms. The built-in `plan` agent in `opencode.jsonc` received
the same rules.

The wall still blocks real source code — confirmed by attempting a write to
`src/GuardProbe.lua` in the project, which was denied.

## Verification

`~/.config/opencode/plan-shell-guard.test.ts` — 91 cases, all passing.
Run with: `node --experimental-strip-types ~/.config/opencode/plan-shell-guard.test.ts`

End-to-end against live agents:

| Agent | Attempt | Result |
|---|---|---|
| `luna-plan` | `touch /tmp/...` via shell | denied, file not created |
| `luna-plan` | `Write` to `src/GuardProbe2.lua` | denied (`Permission denied: edit`) |
| `luna-plan` | `Write` to `/tmp/....md` | allowed — sanctioned path works |
| `luna-build` | `touch /tmp/...` via shell | allowed — build agent unaffected |

## Design Notes

- **Detection is quote-aware.** `echo "please rm -rf the build"` runs `echo`; it does
  not run `rm`. An early non-quote-aware version denied this, which is how a guard
  becomes a nuisance that gets switched off. Same for `>` inside quotes.
- **Bias is toward denying.** A false positive costs one rephrasing. A false negative
  costs the wall. `2>&1` and `> /dev/null` are explicitly allowed.
- **The guard denies, it does not prompt.** A plan agent gets a clear message naming
  the reason and pointing at the sanctioned tooling. The build agent is the escape
  hatch.
- **The guard is fail-open for non-plan agents.** Only plan agents are restricted.

## Rejected Alternatives

- **Deny `shell` outright for plan agents.** Rejected: plan agents need read-only
  shell (`ls`, `grep`, `cat`, `git status/log/diff`). A blanket denial removes
  legitimate research capability.
- **Rely on permission rules for shell.** Rejected: permission resources for shell are
  raw command strings, and the docs warn that directory inference from command text is
  best-effort. A pattern denylist of command prefixes is trivially evaded and produces
  constant false positives. The hook sees the full command and can reason about it.
- **Fix only the edit rules, leave the shell open.** Rejected: that closes one
  accidental route while leaving the deliberate one. Both halves are needed.
- **Teach the agents not to bypass in prose.** Rejected as insufficient on its own.
  Prose guidance was already present in the persona files and was not sufficient. The
  wall is now enforced by the harness, not by good intentions.
