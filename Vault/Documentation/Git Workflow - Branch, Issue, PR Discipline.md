---
title: Git Workflow - Branch, Issue, PR Discipline
tags: [git, github, workflow, process]
status: active
created: 2026-12-08
---

# Git Workflow — Branch, Issue, PR Discipline

The loop, in order:

```
Issue (spec) → Branch (work) → Atomic commits → PR (diff) → Self-review → Merge → Close issue
```

Adopted 2026-12-08 after nine months of committing directly to `main`, which
produced a 90-file working tree and a month of unpushed work.

---

## The stages

### 1. Issue first — before the branch

Write the issue while the code does not exist yet.

**Why before:** filing the issue *after* the work turns it into a receipt — a
record of what already happened. It cannot prevent scope creep, because the
scope already crept. Writing it first forces a decision about what "done"
means while that decision is still cheap.

The `Done when` field in the feature form is the acceptance criteria. The PR
self-review is measured against it.

**Rejected:** post-hoc issue as changelog. It documents; it does not specify.

### 2. Branch per issue — `main` never touched directly

```bash
git checkout main && git pull
git checkout -b feat/<short-name>
```

**Why:** with only `main`, there is no *place* for a PR to exist. You cannot
review a diff you never isolated. Direct-to-main is precisely what produced
the 90-file tree.

**Rejected:** trunk-based development with direct commits to `main`. Legitimate
for many teams, but it depends on the discipline currently being built.

### 3. Atomic commits inside the branch

One commit = one reversible intent.

```bash
git commit -m "feat: movement rework - ground bounce, dodge, wallrun, sprint"
```

**Why:** a commit is a unit of revert. When GroundBounce breaks, you want to
revert one commit — not the whole branch. Atomic history is also what makes
`git bisect` usable, which is how you find the bug instead of guessing.

**Rejected:** one giant commit per branch. Tidier to look at, but it destroys
bisectability.

**Practice:** if a commit message needs "and" to describe itself, it is two
commits. Amend before pushing — `git commit --amend` is free on unpushed work
and expensive after.

### 4. Push and open a PR

```bash
git push -u origin <branch>
gh pr create --base main --head <branch>
```

**Why a PR when nobody else reads it:** the value was never the second person.
It is **distance**. A PR makes you read your own diff as if you did not write
it. You cannot do that mid-flow — you are too close. The PR is the ceremony
that creates the gap.

Before opening, check `git status`. If local `main` is ahead of `origin/main`,
push the sync first — otherwise the PR diff smears stale commits together with
the new work.

### 5. Self-review — at the right altitude

Reading thousands of lines cold is a performance, not a review. Review at
three altitudes:

| Altitude | What you check |
|---|---|
| **Messages** | Read every commit back. Each names one singular intent. |
| **Risk** | Identify the riskiest file(s) in the diff and read those hunks closely. |
| **Hygiene** | `git status` clean; nothing stray rode along; type exports updated. |

Record anything deliberately *not* reviewed. An honest gap is worth more than
a ticked box.

### 6. Merge — with a merge commit, not squash

```bash
gh pr merge <n> --merge --delete-branch
```

**Why merge commit:** squash flattens your careful atomic commits into one at
the finish line, erasing the exact skill being practised. A merge commit
preserves them *and* draws the branch in `git log --graph`, so the topology
itself records "one issue = one branch".

**Rejected:** squash-and-merge. Correct for teams whose PRs contain fifteen
WIP commits. Wrong while learning to write the first ten well.

### 7. Close the issue

The PR body's `Closes #N` does it automatically on merge.

---

## Branch protection

On `main`: **Require a pull request before merging**.

**Do not** require approvals. You cannot approve your own PR — that setting
deadlocks a solo project instantly. Requiring the PR *mechanism* is what stops
"I'll just commit to main this once."

**Rejected:** `git flow` (develop/release/hotfix). Four branch types for a
hobby game with no releases — pure ceremony.

---

## Known pitfalls

- **Deleted directories break `git add <path>`.** If a directory's last file
  was removed, git cannot match the path. Name the file explicitly:
  `git add src/.../WPN/SlashStorm.lua`, or stage the parent with `-A`.
- **Staging a whole directory silently swallows unrelated changes.**
  `git add -A src/ServerStorage/Modules/Combat` picked up a file relocation
  that then did not match its commit message. Check with `git diff --cached --name-status`
  before committing, and `git commit --amend` if the message drifted.
- **GitHub numbers issues and PRs from one sequence.** PR #9 was the first PR
  ever, despite eight pre-existing issues.
- **`sourcemap.json`** is a Rojo build artifact. It is tracked, so every build
  dirties the tree. Should be gitignored — open issue before changing.
- **`Vault/` lives in the game repo.** 63 files. Deliberate decision or
  inertia — worth settling either way.

---

## Related

- [[Git Workflow - Branch, Issue, PR Discipline]]
- Vault/Documentation/Plan - Level System and Stat Tuning
- Vault/Decision Logs/ByteNet Transport over Hand-Rolled Bridge
