# Multi-agent OpenCode setup (Luna + Anais + crosstalk)

Reference note for rebuilding this machine's agent setup from the note alone. It covers where personas live, how the crosstalk plugin is installed and configured, the coordination rules all agents follow, and how to verify everything works.

## Architecture

### Agent-neutral globals

`~/.config/opencode/AGENTS.md` holds agent-neutral global instructions only. Nothing personal or character-specific lives there. It covers:

- docs and plan-file rules — plan files live under `/home/aeon/.opencode/plan` and are only created or updated when the user explicitly asks; all `*.md` documentation and Obsidian vault notes are free to create or edit at any time
- the system/config execution exemption — Linux system changes, OS config, dotfiles, `~/.config/opencode/*`, `opencode.json`, and other non-codebase environment setup are exempt from teach-mode restrictions; explicit permission like "you do it", "just handle it", "go ahead and run it", or "if I say so" permits direct execution
- the Luau type-sync convention — when a method is added, renamed, or deleted on any game object (MovementObj, PLR, NPC, ElementBase, etc.), the corresponding `export type ...Methods` must be updated in `src/ReplicatedStorage/Modules/ClientTypes.lua` (and `src/ServerStorage/Modules/ServerTypes.lua` if it re-exports via ClientTypes), every `function Object:Method` must have a type entry, and no call may reference an untyped method
- the crosstalk coordination rules — see the Coordination Rules section below
- integrations — Obsidian vault at `/home/aeon/Documents/Work/Stuff/My-NEA-Game-Hobby/Vault/` as the single source of truth for personal knowledge; Graphify exclusively for codebase understanding

### Personas

Personas live in `~/.config/opencode/agents/*.md`, one pair per character:

- `<name>-plan.md` — the planning gate plus a real permission wall: `edit * deny`, then allow for `~/.opencode/plan/**`, `~/.config/opencode/**`, and `**/*.md`
- `<name>-build.md` — full tools, same persona body

Two characters exist:

- Luna (`#e87fd7`) — carries the WORKFLOW (plan -> build -> quiz, gated) and the WHY SANDWICH. This is the default agent.
- Anais (`#d4af37`) — persona-only, no quiz gate.

### Agent visibility

The built-in `plan` and `build` agents are `hidden: true`, and `default_agent` is `luna-plan`, so Tab cycles exactly the visible plan/build pair.

Verify with `opencode debug agents`, run from `/home/aeon` (it returns an empty list if run from inside `~/.config/opencode`).

## Crosstalk plugin

### Source and installation

Upstream: https://github.com/MrDoe/opencode-crosstalk (MIT, copyright 2026 Christoph Döllinger). The plugin is vendored to `/home/aeon/dev/opencode-crosstalk` and symlinked into `~/.config/opencode/plugins/crosstalk`.

Install with:

```
CROSSTALK_PLUGINS_DIR=/home/aeon/.config/opencode/plugins node scripts/setup.mjs
```

Link into exactly one plugin root, or the plugin double-loads.

### What was stripped

The TUI half was removed because a custom front end is planned later; the shipped sidebar renderer, the emoji session-title glyph, and the portrait artwork renderer were dead weight. Deleted:

- `tui.ts`
- `src/tui/index.tsx`
- `src/tui/avatar.ts`
- `test/tui-avatar.test.ts`
- the now-orphaned server-to-TUI plumbing `src/rpc.ts` and `src/core/directory.ts`
- the RPC registration and 500ms debounce timer in `src/index.ts`

Also removed: `@opentui/core`, `@opentui/solid`, and `solid-js` dev dependencies.

Portrait data stays server-side (`assets/avatars/manifest.json`, one portrait frozen per session on its first task) so a future UI has something to render.

### Result

- 13 files, 43 insertions, 2263 deletions
- `opencode plugin list` reports features `{server: true}` with no TUI half

## Coordination rules

- Declare once with `crosstalk_status`, and refresh `summary` when the task changes.
- Run `crosstalk_peers` before `crosstalk_send`; never message a peer marked "not addressable".
- Send and continue — `crosstalk_wait` blocks the turn for up to 120 seconds.
- Mail only reaches live sessions; a finished one-shot `opencode run` worker is dead and will never read it.
- Claim keys are exact paths, not globs.
- Never `cd` inside a spawn: `opencode run --agent <id>` must be started from the directory whose project you want, or the worker lands in the wrong project and becomes unaddressable.

## Verification

- `npm run check` in the checkout: typecheck plus 257 tests.
- `OPENCODE_E2E=1 npm run test:e2e`: two live sessions against a real server that discover each other, exchange a message, and block on a claimed file. About 60 seconds and costs model calls, so it is skipped by default.
- `opencode plugin list` and `opencode api GET /api/plugin` confirm the plugin loads and is server-only.
- `opencode debug agents` prints the agent and permission table.

## Gotchas worth their own heading

- **`opencode reload` dies on a deleted location.** It fails with `ServiceUnavailableError: FileSystem.DirectoryNotFoundError` if any location it tracks no longer exists — a scratch session directory under `/tmp/opencode` that got cleared is enough. Recreate the directory (or delete the stale session) and reload succeeds. The failure looks like a config problem and is not one.
- **A process-global location guard turns one test failure into six.** The plugin owns each location via `globalThis`. In tests, an assertion that throws *before* `cleanup()` leaves the location owned, so every later `setup()` in that process returns the inert cleanup and registers **zero** tools. The symptom is many identical `0 !== 6` failures that look like a broken registration; the cause is a single leaked owner. Fix the first failure; never loosen the assertions it exposed.
- **Spawned agents inherit the global default model, not the launcher's.** `opencode run --agent <character>` does not carry the calling session's model — a `luna-plan` spawn ran `nemotron-3.5-super-vl-free` while the launching session was on a different model entirely. Pin `model:` in the agent frontmatter if a character must stay consistent across spawns.
- **The six `crosstalk_*` tools attach per session at start.** A session that predates the plugin's install will not see them even after a successful reload; start a fresh session.
- **`**/*.md` in a `*-plan` allow-list does cover the vault.** Verified by a real `luna-plan` spawn writing a note outside the config directory, not inferred from the permission table.
