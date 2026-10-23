<!-- BEGIN opencode-rag -->
## Code Navigation

ALWAYS use OpenCodeRAG tools before reading or editing:
- **Search first** — `search_semantic(query)` instead of grep/glob
- **Skeleton before read** — `get_file_skeleton(filePath)` then read specific lines
- **Usages before edit** — `find_usages(symbolName)` before modifying any symbol
- **Images via describe** — `describe_image(filePath, systemPrompt?)` — never read raw bytes
- **Recall quirks** — `recall_quirks(query)` when you hit a known pitfall
- **Add quirks** — `add_quirk(content)` when you discover a non-obvious fact
- **Fix quirks** — `update_quirk(id, ...)` / `delete_quirk(id)` when a stored quirk is outdated or wrong

If no results, run `opencode-rag index`.

### Decision tree — ALWAYS follow this order
1. User mentions code behavior/architecture → `search_semantic(query)`
2. User mentions a file path → `get_file_skeleton(filePath)` THEN `read` on specific lines
3. User mentions a function/class/variable to edit → `find_usages(symbolName)` THEN `search_semantic` THEN `edit`
4. User asks a code question → `search_semantic` to gather context before answering
5. User asks about an image or visual asset → `describe_image(filePath)` (optionally pass `systemPrompt` to focus on specific features) to retrieve its generated description, then optionally `search_semantic` for related code
6. You encounter an error or need to recall a known pitfall → `recall_quirks(query)`
7. You discover a non-obvious fact or workaround → `add_quirk(content)` to persist it for future sessions
8. A recalled quirk is outdated or wrong → `update_quirk(id, ...)` to fix it, or `delete_quirk(id)` if it no longer applies

### Proactive triggers — you MUST call these tools when
- User asks about code behavior, architecture, or implementation details
- User asks to edit, refactor, or fix code — call `find_usages` first
- User references files or functions you haven't read yet
- User says "find", "search", "look up", "where is", "how does"
- User refers to an image, screenshot, diagram, or visual asset
- Before answering ANY code-related question, retrieve context first
- Before reading ANY file, call `get_file_skeleton` to orient first

### Anti-patterns — NEVER do these
- Reading full files without calling `get_file_skeleton` first (wastes tokens)
- Editing a function without calling `find_usages` first (breaks call sites)
- Answering code questions without calling `search_semantic` first (you guess at behavior)
- Using `grep`/`glob` when `search_semantic` would find the answer faster
- Treating image files as text — use `describe_image` instead of reading raw bytes
- Using `npx opencode-rag quirk` shell commands instead of the built-in quirk tools (`add_quirk` / `recall_quirks` / `update_quirk` / `delete_quirk`) (the tools are faster, already loaded in-process, and go through the trust monitor)

### MANDATORY quirk capture rules — you MUST call `add_quirk` when
- A build, test, or type-check command fails and you resolve it
- You discover an undocumented library constraint, peer dep, or workaround
- You learn an environment-specific requirement (OS, tool version, etc.)
- You make a design decision that future sessions should remember
- You resolve a gotcha that cost more than one attempt

### MANDATORY quirk hygiene — you MUST call `update_quirk` or `delete_quirk` when
- A stored quirk is outdated, wrong, or has been fixed — update it or delete it instead of adding a contradicting duplicate
- NEVER finish a coding session without adding quirks for resolved errors.
<!-- END opencode-rag -->

## Code Style

- **Proper variable names, always.** No single-letter locals (`c`, `h`, `v`, `e`) and no repeated inline casts — name the thing once with its type (`local rootPart = ... :: BasePart?`) and use the name. Readability is correctness: if the next reader can't tell what it is, it's a bug waiting to happen.
- **One cast per value.** `x :: Type` at binding time, never `(x :: Type).Field` scattered across lines.

## Naming — the house abbreviations

Use the existing shorthands; do not invent new ones. Full reference:
`Vault/Documentation/Code Abbreviations and Module Headers.md`.

| Alias | Expands to |
|---|---|
| `RS` | `game:GetService("ReplicatedStorage")` |
| `SS` | `game:GetService("ServerStorage")` |
| `RSModules` | `RS.Modules` |
| `SSModules` | `SS.Modules` |
| `Dictionaries` | `SSModules.Dictionaries` |
| `Cast` | `RS.Modules.Cast` — **all raycasts go through `Cast.Ray`**, never raw `workspace:Raycast` |
| `NPCFolder` / `VFXFolder` / `CharactersFolder` | `workspace.NPC` / `workspace.VFX` / `workspace.Characters` |
| `char` / `hum` / `HRP` / `obj` / `sm` | character Model / Humanoid / HumanoidRootPart / brain blackboard / StateMachine |
| `ServerTypes` / `ClientTypes` | the type surfaces — **sync `export type ...Methods` here when you add a method to a game object** |

Standard header, server-only module:

```lua
local ModuleName = {}

local SS = game:GetService("ServerStorage")
local SSModules = SS.Modules

local ServerTypes = require(SSModules.ServerTypes)

return ModuleName
```

Standard header, shared module (client + server):

```lua
local ModuleName = {}

local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local ClientTypes = require(RSModules.ClientTypes)

return ModuleName
```

- Bind each container **once**, at the top, and require through the alias
  (`SSModules.X`, not `SS.Modules.X`).
- Never bind the same container twice under two names (`SS` *and*
  `ServerStorage` in one file is a bug).
- `SS` and `RS` are one letter apart and mean opposite sides of the
  replication boundary — read them aloud when pairing them.
- A module in `ReplicatedStorage` can never require a `ServerStorage`
  module; move the data instead (precedent: `StatFormulas`).

## Knowledge Notes — the Obsidian Vault, not `.opencode`

**Write knowledge notes into the Obsidian Vault. Never create a parallel wiki
under `.opencode/wiki/` (or any other folder) — the user has asked for this
explicitly, and a second tree is a second source of truth.**

The Vault is the single source of truth for knowledge in this project. It is
plain markdown on disk, so ordinary file tools (`read` / `edit` / `write`) are
all that is needed; the obsidian MCP is optional.

Where things go:

| Note | Where | Shape |
|---|---|---|
| Reference / how-does-X-work notes | `Vault/Documentation/` | `# Title` → `Date:` / `Status:` / `Source docs:` → `##` sections |
| A decision that was made and why | `Vault/Decision Logs/` | `# Decision: <Title>` → `## Date` → `## Context` → `## Decisions` → `### 1. …` |
| One-off notes, environment fixes | `Vault/Misc/` | free-form |
| Superseded designs | `Vault/Documentation/Completed/` | keep for the audit trail |
| Drafts | `Vault/Documentation/Stubs/` | |

- **Cross-link with Vault-relative paths**, e.g.
  `Vault/Documentation/Movement - Rig Rotation Authority.md` — not `[[wiki-links]]`.
- **Do not duplicate**: if a Vault note already covers the ground (e.g. the
  NPC render-distance decision), extend that one instead of writing a new file.
- **`Vault/Documentation/` holds one note per topic**, not one per micro-fact.
  Fold closely-related findings into the existing note rather than fragmenting
  the tree.
- Decisions belong in `Decision Logs/`, not in the reference note — record the
  options considered and why the losing ones lost, so the reasoning survives.

