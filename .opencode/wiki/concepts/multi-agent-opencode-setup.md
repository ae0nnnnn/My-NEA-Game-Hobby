# Multi-agent OpenCode setup

Cline overflow port (MCPs + shared Roblox Studio MCP service stay; persona layer and Harem dashboard meld retired 2026-10-29): see `Vault/Documentation/Cline Overflow Setup and Dashboard Meld.md`. (Luna + Anais + crosstalk)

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

Personas are system prompts injected by the `persona-router` plugin at `~/.config/opencode/plugins/persona-router/`:

- `personas/anais.md` / `personas/luna.md` — the persona bodies (Anaïs is persona-only; Luna also carries the WORKFLOW and the WHY SANDWICH)
- `src/index.ts` — server entry: a `context` hook unshifts the persona into `system` keyed off the session's **current** agent (so agent switches are respected), a `session.created` subscription records persona sessions into `~/.config/opencode/persona-registry.json`, an `execute.before` hook on `crosstalk_send` resolves persona names in `to` to a live session (find-or-create, never the sender itself), and the `pick` / `listPeers` RPC backs the picker
- `src/tui.ts` — the `/persona` picker (dialog: Anaïs, Luna, + New Anaïs session, + New Luna session), then focuses the chosen session's tab

The agent files under `~/.config/opencode/agents/` are bare frontmatter now — `description` plus `model: opencode/mimo-v2.6-flash-free`, no persona body:

- `anais.md` — Anaïs ("composed, precise, quietly formidable"), persona-only, no quiz gate
- `luna.md` — Luna ("direct, energetic, no-nonsense"), the default agent

The old `<name>-plan.md` / `<name>-build.md` pairs are gone. `personaKey()` still maps the legacy `luna-plan` / `luna-build` / `anais-plan` / `anais-build` agent IDs, so old sessions keep their persona and the dashboard's prefix-matched attribution (`LIKE '%"agent":"anais%'`) keeps working against historical rows.

Routing rules the plugin follows:

- registry candidates rank: sessions a human has opened (`time.viewed`) beat never-viewed headless `opencode run` sessions, unarchived beat archived, most recent activity wins
- `crosstalk_send to: "Luna"` / `"Anaïs"` resolves to the best live persona session, creating one (in the sender's directory) when none exists; the sender's own session is never a valid target
- calling `crosstalk_send` with no `to` / `role` / `all` fails with a message pointing at `/persona`

### Agent visibility

Built-in `plan` and `build` are visible again (`hidden: false` in `opencode.jsonc`; `plan` keeps its permission wall — allow `**.opencode/plan/**`, `**.config/opencode/**`, `**.md` — for power doc editing). `default_agent` is `luna`, and the global `model` is `opencode/mimo-v2.6-flash-free`. Tab cycles the visible primary set: anais / build / luna / plan.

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
- persona-router: `opencode plugin list` shows it; `opencode run --standalone --agent luna "who are you?"` answers in character (proves the context-hook injection on a fresh server); the picker RPC answers at `POST /api/rpc/persona-router/pick` with body `{"input":{"choice":"luna"}}` — plugin RPC bodies are always wrapped in an `input` key.
  - TUI entry gotchas: auto-discovered (directory) TUI plugins start **inactive** — enable with Enter in the plugins dialog (footer "enable enter"); the enable state is in-memory, so re-enable after a TUI restart unless it is also listed in config. The `/persona` keymap layer must set `mode: "global"` — layers default to `base` and slash completion filters on reachability, which hid the command ("No matching commands") until then. The plugins dialog has a "View plugin error" binding (see `dialog.plugins.error` in the `cli.json` schema) for load failures. The host intercepts `@opencode/plugin/*` imports with its **own bundled version**, so the plugin's `node_modules` types can drift from what runs — typecheck against the `@opencode/plugin` version matching `opencode --version`.
- `opencode debug agents` prints the agent and permission table.

## Gotchas worth their own heading

- **`opencode reload` dies on a deleted location.** It fails with `ServiceUnavailableError: FileSystem.DirectoryNotFoundError` if any location it tracks no longer exists — a scratch session directory under `/tmp/opencode` that got cleared is enough. Recreate the directory (or delete the stale session) and reload succeeds. The failure looks like a config problem and is not one.
- **A process-global location guard turns one test failure into six.** The plugin owns each location via `globalThis`. In tests, an assertion that throws *before* `cleanup()` leaves the location owned, so every later `setup()` in that process returns the inert cleanup and registers **zero** tools. The symptom is many identical `0 !== 6` failures that look like a broken registration; the cause is a single leaked owner. Fix the first failure; never loosen the assertions it exposed.
- **Session model ≠ agent model.** A session stores its own model, and selecting a primary agent by ID does **not** change it: `opencode run --agent luna` ignored the agent frontmatter `model:` pin entirely and ran the CLI default (`flint-40b-free`). The reliable lever is the global `model` key in `opencode.jsonc` (`opencode/mimo-v2.6-flash-free`) — it covers `run`, API-created sessions, and TUI sessions without a model yet. Frontmatter `model:` only reliably binds subagents. (Symptom before the fix: summoned/ran sessions answered on a different model than the TUI.)
- **The six `crosstalk_*` tools attach per session at start.** A session that predates the plugin's install will not see them even after a successful reload; start a fresh session.
- **`**/*.md` in a `*-plan` allow-list does cover the vault.** Verified by a real `luna-plan` spawn writing a note outside the config directory, not inferred from the permission table.
