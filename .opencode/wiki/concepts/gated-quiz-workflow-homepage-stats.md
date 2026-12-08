Status: Implemented — 2026-09-22
> Build completed in build mode. AGENTS.md workflow replaced, Home.qml quizView added with tween, local JSON created at both `~/.config/zzz-mods/quiz-stats.json` and `Vault/Misc/quiz-stats.json`, quickshell reloaded successfully (Configuration Loaded, no Home.qml errors).
Tags: #workflow #teaching #qml #homepage #quiz

# Plan — Gated Quiz Workflow and Homepage Stats Tab

## Context

Old `TEACHING OVER DIRECT EXECUTION` in `~/.config/opencode/AGENTS.md:22-31` was one-step-per-message, verify-every-typo. Efficiently dropped to ~0 since planning + coding both have to be walked through verbally.

Goal: keep deep learning but regain speed. Replace typing-walkthrough with **Plan -> Build (batched) -> Review/Quiz (hard-gated)**.

Discussed 2026-09-22. Decisions locked below.

---

## Decisions Log

| Decision | Choice | Rationale |
|----------|--------|-----------|
| **Storage** | Local JSON | No DataStore, no remote. Simple, git-ignorable, inspectable. |
| **Build authorship** | Default: Luna does it directly. User can override per-task with "I want to type this one" | Speed by default, ownership not via keystrokes but via explanation. |
| **Quiz gate** | Hard gate until ~80% correct / Luna is satisfied (fed-up threshold). Code hostage: next step/plan does not start until passed | Forces real understanding, not "yeah I get it". |
| **Homepage tween** | Replace homepage content entirely (not overlay) via arrow, no obnoxious header buttons | Matches existing `Home.qml` polish. Whole new view sliding in from right. |

---

## New Workflow — `PLAN -> BUILD -> QUIZ (GATED)` (replaces AGENTS.md block)

This will replace `~/.config/opencode/AGENTS.md:22-31` when implemented:

### 1. Planning — Contains ALL the Whys
- Every plan doc in `Vault/Documentation/` must explicitly answer: why this pattern over alternatives, tradeoffs, strict Luau typing reason, performance implication.
- **QML / arch / configs:** Luna covers basics (user is newborn there).
- **Luau:** depth only — advanced syntax, generics, intersection types, `set: Set<string>` vs `Array`, `pcall` placement, `ClientTypes` sync (`src/ReplicatedStorage/Modules/ClientTypes.lua:1`), etc.
- Not "why did we add to ServerTypes" — but logic/depth/syntax behind it.

### 2. Build — Batched, Efficient
- No `One step per message` anymore.
- Plan + Build done in batch. Luna executes directly via tools unless user claims task.
- Verification still happens (read back + lint) but not per keystroke.

### 3. Review + Quiz — NON-NEGOTIABLE Hard Gate
- After build wraps, dedicated review: walk through *how and why* of what was just built.
- Luna quizzes on logic, depth, advanced syntax. Score required ~80% or retry.
- Until satisfied, Luna **refuses to continue to next step** / holds code hostage. This is intentional.
- `*.md` docs remain freely writable by Luna. Code ownership = ability to explain, not ability to have typed.

> `AGENTS.md` `EXECUTION MODE EXCEPTIONS — SYSTEM / CONFIG` and `PROJECT CONVENTION — TYPE SYNC` stay untouched.

---

## Homepage Quiz Stats Tab — Spec

### Location
Primary target: `~/.config/quickshell/caelestia/modules/zzzmods/Home.qml:11` (`Item { id: root }`, `mainCol:277`).
Fallback if meant in-game: port same design to Rojo `StarterGui` ScreenGui.

Current homepage reference: `Home.qml:270-923` — outer `StyledRect` + `mainCol` ColumnLayout + header RowLayout `284` + body.

### Interaction — Arrow Tween
- No tab header. Single arrow button (`>` when closed, `<` when open) placed top-right of header `RowLayout:284` next to Refresh pill `299-306`.
- Click: `mainCol` tweens left (`x: -width`, `NumberAnimation 280ms Easing.InOutCubic`) and `quizView` slides in from right (`x: width -> 0`). Same `Anim` tokens as homepage opacity `381`.
- State: `property bool quizOpen: false`, `property var quizStats: ({})`.
- Reverse on second click. Content is **replaced**, not overlaid — `quizView` is a full-page `ColumnLayout` like `mainCol`, hidden header buttons.
- `implicitHeight: 95` must switch to `quizOpen ? quizView.implicitHeight : mainCol.implicitHeight + 32`.

### Content — Stats (customise freely, like homepage pills `326-339`)
- Accuracy: `correct / totalQuizzed` big number
- Areas covered: `Repeater` over `quizStats.areas` -> chips: `luau_types`, `qml_bindings`, `arch`, `config` with `covered` vs `wrong`
- Places for improvement: derived `improvement: []` — weakest areas sorted by `wrong/covered`
- History: `history: []` — last 10 entries: `date`, `topic`, `score (e.g. 3/4)`, `weak: []`
- Streak, wrong answers list, total quizzed

Keep visual language identical to homepage: `StyledRect` `radius: Tokens.rounding.large`, `color: Colours.palette.m3surfaceContainerHigh`, `StyledText` tokens.

### Storage — Local JSON
Proposed path: `~/.config/zzz-mods/quiz-stats.json` (alt: `Vault/Misc/quiz-stats.json` if want git-visible/Obsidian-tracked — decide on implementation).

Schema:
```json
{
  "totalQuizzed": 12,
  "correct": 9,
  "wrong": 3,
  "streak": 2,
  "areas": {
    "luau_types": { "covered": 4, "wrong": 1 },
    "qml_bindings": { "covered": 2, "wrong": 0 },
    "arch": { "covered": 3, "wrong": 1 },
    "config": { "covered": 3, "wrong": 1 }
  },
  "history": [
    { "date": "2026-09-22", "topic": "MovementObj:CancelConflictingActions types", "score": "3/4", "weak": ["intersection types"] }
  ],
  "improvement": ["Luau strict generics", "QML property alias"]
}
```

IO: `Quickshell.Io Process` + `FileView` or `bash cat/write` — same pattern as `statusProc:99`, `uidLoadProc:130`, `cookieCheckProc:148`.

---

## Implementation Steps (Pending — do when ready to build)

1. **AGENTS.md:** replace block `22-31`, verify with `read` after edit.
2. **Home.qml:** backup, add `quizOpen` + `quizStats` + `FileView`, arrow button, `quizView` container, tweens. Test with `qs -r`.
3. **JSON bootstrap:** create file if missing, handle empty/malformed parse (try/catch like `statusProc:104`).
4. **Quiz entry point:** after every build, auto-prompt quiz and append result to JSON + update `improvement`.
5. **Verification:** lint QML, visual check via screenshot, reload shell.

---

## Open Before Build

- Confirm homepage target: QML `Home.qml` vs Roblox `StarterGui`?
- Confirm JSON path: `~/.config/zzz-mods/` vs `Vault/Misc/`?
- Quiz question bank: generated per-build by Luna, or pre-authored list?

---

## References

- Vaulted from plan-mode discussion 2026-09-22
- Replaces old teach efficiency complaint + new proposal
- Related: `~/.config/opencode/AGENTS.md`, `~/.config/quickshell/caelestia/modules/zzzmods/Home.qml:579`, `Vault/Documentation/`
