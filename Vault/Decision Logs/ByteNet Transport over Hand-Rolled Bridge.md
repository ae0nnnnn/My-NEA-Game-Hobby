# Decision: ByteNet Transport over Hand-Rolled Bridge

## Date
2026-11-15

## Context
The Networking Bridge design doc (Vault/Documentation, drafted 2026-08-06) proposed a hand-rolled `Bridge.lua` wrapping `RS.Events` remotes with per-action schemas, plus a policy layer (range-filtered broadcast, inbound rate limiting, honeypots, an Anticheat violation table, deceptive kick codes). It was never implemented. The user asked to evaluate ByteNet (the buffer-based networking library) combined with that plan, plus a staleness check of the doc against the current codebase.

Audit findings fed the decision: the motivating silent-arg-drop bug (`Parrying.lua` HighlightBlink) has already been fixed; the event inventory drifted (`Events.Skill` and `SkillCast` added, `Dodge` gone, three client listeners now on `Events.VFX`); the old draft's validation code had three bugs (alphabetical-vs-positional schema check, `typeof(x) ~= "Instance"` never matching, shared module connecting both sides' events); and no library provides any of the policy layer.

## Decision
**Option B: ByteNet as the transport/protocol layer, with the entire policy layer hand-built on top of it.** Recorded in the rewritten design doc (same file, status line now DECIDED).

- ByteNet (vendored into `ReplicatedStorage/Modules/Packages/`) provides typed struct packets, wire-level arity/type failure instead of silent drops, managed remotes, and an unreliable channel option.
- The policy layer (semantic inbound validation, rate limits, raw-RemoteEvent honeypots, `Anticheat.lua`, deceptive kick codes, range-filtered `sendToAllInRange` wrapper) stays hand-built, largely verbatim from the 2026-09-15 draft.
- Migration is staged per remote: spike → VFX end-to-end → Skill/SkillCast → Movement → remaining remotes. `RS.Events` and ByteNet coexist during migration.

## Rationale
- The bug class the doc exists to fix is killed harder by ByteNet structs than by warn-and-fire validation: there is no positional layer to get wrong.
- ByteNet's bandwidth/unreliable-channel features are future-proofing the game needs for free; current traffic is bursty gameplay, so throughput was not the driver — correctness and wire-level failure were.
- Vendoring (the repo already hand-vendors Wally deps; there is no Packages mapping) pins a known-good copy, neutralizing ByteNet's soft maintenance (last release March 2024).
- Policy work is identical under any transport, so the decision only concerns the protocol layer.

## Alternatives Considered
- **A — Hand-rolled Bridge (original doc)**: zero deps, drop-in, but warn-level validation, ~500 lines of own event plumbing, and a broken-by-design positional validator. Rejected as the primary transport; its policy sections carried into the chosen design.
- **C — Ordered schemas with swappable transport**: deferred. The ByteNet-shaped schemas in Option B keep the door open to a per-remote transport swap anyway.
- **BridgeNet2**: rejected — no request/response, and its own author recommends ByteNet.
- **Zap**: rejected — Rust CLI codegen step conflicts with the Rojo/selene workflow.
- **Red / Knit**: rejected — both archived.

## Consequences
- Migration is not drop-in: ~47 `FireAllClients`, ~50 `FireServer`, 30 listener sites across stages; each remote migrates fully (defs + senders + listeners + policy) before the next, with a playtest gate.
- A spike must answer the exploit-facing unknowns first: malformed-buffer handling on the server, wrong-type send behavior, exact `dataTypes` API (Color3 unconfirmed), init order.
- Honeypot design changed: traps are raw server-created RemoteEvents with boring names, never shared ByteNet packets (shared definitions are client-readable).
- Two RemoteFunctions (`GetInventory`, `InfoRequest`) stay vanilla; ByteNet Max queries deferred until a real request/response need appears.
