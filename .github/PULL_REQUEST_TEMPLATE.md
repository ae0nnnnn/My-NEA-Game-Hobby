# What

One paragraph. What changed, in plain terms. If you can't summarize it in one
paragraph, the branch is doing too many things and should be split.

Closes #

## Why

The reasoning, not the description. "Because X was broken" or "to enable Y."

If this is a **labelled exception** (e.g. the baseline audit), say so here and
explain why the normal one-PR-one-change rule does not apply.

## Commits

A list of the commits and the single intent each one carries.

| Commit | Intent |
|---|---|
| | |

If any commit message does not name exactly one intent, stop and fix the
message with `git commit --amend` **before** requesting review. An accurate
history is the point of doing this at all.

## Self-review

Solo project — this is the review. Do it at the altitude the risk actually
sits. Reading thousands of lines cold is a performance, not a review.

- [ ] **Messages** — read every commit back; each names one singular intent
- [ ] **Risk** — identified the riskiest file(s) and read those diff hunks closely
- [ ] **Tree** — `git status` is clean; nothing stray rode along in this branch
- [ ] **Type sync** — no method added/renamed/removed without updating
      `export type ...Methods` in `ClientTypes.lua` / `ServerTypes.lua`
- [ ] **Manual test** — the change was exercised, not just committed

Note anything you deliberately did **not** review, and why. An honest gap is
worth more than a checked box.

## Test plan

- [ ]
