---
title: Networking Bridge plan + ByteNet options (staleness 2026-11-15)
tags: [networking, remote-events, bytenet, bridgenet, anticheat, design-options]
sourceRefs:
  - Vault/Documentation/Networking Bridge - Design Option.md
  - src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua
  - src/StarterPlayer/StarterCharacterScripts/VFXclient.client.lua
  - src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client.lua
  - https://github.com/ffrostfall/ByteNet
  - https://github.com/ffrostfall/BridgeNet2
lastReviewed: 2026-11-15
---

# Networking Bridge plan + ByteNet options

> **DECISION 2026-11-15: Option B — ByteNet transport + hand-built policy
> layer.** Authoritative record: Vault `Documentation/Networking Bridge -
> Design Option.md` (rewritten, status DECIDED) + Vault `Decision Logs/
> ByteNet Transport over Hand-Rolled Bridge.md`. This page preserves the
> analysis and options that produced the decision.

Synthesis of the user's long-standing Networking Bridge design doc
(Vault, drafted 2026-08-06, updated 2026-09-15, status: option / not
implemented / "user wants to do it by hand") against the ByteNet library
landscape, plus a staleness audit of the doc against the codebase as of
2026-11-15. Nothing here is implemented yet.

## The plan in one paragraph

Wrap each `RS.Events` RemoteEvent in a module with named methods +
per-action schemas (`Define`) that validate before firing and warn loudly
on mismatch — killing the silent-arg-drop class of bug (motivating
incident: `Parrying.lua` fired `HighlightBlink` with a stray extra arg
that the client's positional destructure silently swallowed). The doc's
later sections add policy layers on top: range-filtered broadcast
(VFX/SFX only), inbound rate limiting, server-only honeypots, an
`Anticheat.lua` violation/strikes table, and deceptive kick codes.

## Two layers — the key framing for any option

1. **Protocol/transport layer** — typed schemas, arity checking,
   serialization. This is what a networking library (ByteNet etc.) or
   the hand-rolled `Bridge.lua` provides. Kills silent arg drops.
2. **Policy layer** — range filtering, inbound rate limits, honeypots,
   violation table, kick codes, semantic validation (NaN, Instance
   sanity, origin trust). **No library provides this.** It must be
   hand-built whichever transport is chosen; the doc's sections 4-8
   survive any library decision unchanged.

## Library landscape (verified 2026-11-15)

| Library | State | Notes |
|---|---|---|
| **ByteNet** (ffrostfall) | last release v0.4.3 Mar 2024, 78 commits, not archived | buffer-based binary serialization, strict struct packets, `sendToAll/sendTo/listen`, reliable+unreliable channels, namespaces/structs/Optional/Map types. README claims perf win over BridgeNet2. MIT. |
| **ByteNet Max** (fork) | v0.2.1 Nov 2024 | adds `queries` (RemoteFunction equivalents) — relevant if the doc's `Request/OnRequest` half is wanted. Fork-maintenance risk. |
| **BridgeNet2** (same author) | v1.0.0 Oct 2023; v2.0.0-rc1 rewrite in changelog; repo pushed May 2025 | author's own README says "I strongly recommend you use ByteNet over BridgeNet2". No request/response. |
| **Zap** | maintained (rewrite) | needs a Rust CLI codegen step — poor fit for this Rojo/selene workflow. |
| **Red** | archived Dec 2025 | do not adopt. |
| **Knit** | archived Jul 2024 | do not adopt (and it was a framework, not just transport). |
| **Hand-rolled Bridge** (the doc) | never implemented | zero deps, drop-in over `RS.Events`, full control of policy integration; we own the code. |

## What ByteNet covers / does not cover vs the doc

Covers: schema-defined packets (arity+type errors instead of silent
drops), compact buffer serialization (bandwidth), single-remote
management (no manual `Events.X` find-or-create), unreliable channel for
cosmetic VFX, optional typed request/response via ByteNet Max queries.

Does NOT cover: drop-in compatibility (ByteNet owns its remotes — the
string protocol is replaced, both sides must define every packet), range
filtering, rate limiting, honeypots, anticheat/kicks, semantic inbound
validation (a malformed buffer fails parsing, but NaN/oversized-origin/
wrong-Instance still parse fine). Also: maintenance is soft (no release
since Mar 2024).

## Staleness audit of the Vault doc (2026-11-15)

- **Motivating bug already fixed**: `Parrying.lua:83` now fires exactly
  4 args (`..., 0.1, 0.1`) and `CombatVFXHandler:84-86` destructures 4 —
  the stray `2` from the doc's repro is gone. The bug *class* remains
  (zero validation anywhere), but the cited repro no longer reproduces.
- **Line refs drifted**: Parrying 59→83, CombatVFXHandler 52→84-86 and
  12→31 (file restructured by the 2026-11-14 skill-event refactor),
  StatusEffectsModule 96→103, VFXclient 15→17.
- **Event inventory drift**: new remotes `Skill` (skill-event wire,
  2026-11-14) and `SkillCast` (SkillCastServer) not in the list; `Dodge`
  is listed but has zero references anywhere (gone). `InfoRequest`
  RemoteFunction and `DialogueRemote` confirmed still live.
- **"2 client string-dispatch listeners" is now several**: Events.VFX
  alone has THREE `OnClientEvent` connections (CombatVFXHandler,
  VFXclient for `CustomShake`, ClientSkillManager for the `Skill`
  action), plus ClientSkillManager's own Events.Skill listener, plus
  non-VFX string dispatchers (InventoryClient, UI_Update/StaminaBars,
  Animate, velocity, DialogueHandler) and ~12 server listeners.
- **Draft code bugs (must fix even if hand-rolled)**:
  1. `_validate` sorts schema keys alphabetically then compares them
     positionally against varargs — callers pass args in *their* order,
     so validation checks the wrong positions. Schema must be an ordered
     array of `{name, type}` entries, not a dictionary.
  2. `TYPES` lookup `typeof(x) ~= "Instance"` never matches — `typeof`
     returns the concrete class (`"Model"`, `"Part"`). Instance-type
     checks need a special case.
  3. `Bridge.new` connects both `OnClientEvent` and `OnServerEvent` from
     a shared module — must be gated on `RunService:IsServer()`.
  4. Outbound validate warns but still fires (fine — but say so);
     inbound path must DROP, not warn.
- **Status fields still accurate**: no `Net/` folder, no `Anticheat.lua`
  exists; `MovementValidator` exists at
  `ServerStorage/Modules/Movement/MovementValidator.lua` as referenced.
- **Dependency mechanics**: `wally.toml` exists but there is no
  `Packages/` dir and no Packages mapping in `default.project.json` —
  existing Wally deps (sleitnick Signal/Timer) are hand-vendored under
  `ReplicatedStorage/Modules/Packages/_Index/`. A library would follow
  the same vendoring pattern (or Wally Packages would need wiring first).

## Migration cost inventory (current codebase)

~47 `FireAllClients` matches (13 files), 43 `FireClient`, ~50
`FireServer`, 18 server `OnServerEvent` listeners, 12 client
`OnClientEvent` listeners, 2 RemoteFunctions (`GetInventory`,
`InfoRequest`). A full ByteNet swap touches all of it; the hand-bridge
migration is staged per remote in the doc's step list.

## Options

- **A — Hand-rolled Bridge (doc as refreshed)**: drop-in over
  `RS.Events`, no deps, policy layers integrate directly. Validation is
  warn-level outbound / strict-drop inbound. No bandwidth change.
- **B — ByteNet transport + policy layer on top**: hard wire-level type
  safety + buffer serialization + unreliable channel; range/rate/
  honeypot/anticheat still hand-built wrapping `packet.sendToAll`. Not
  drop-in: replaces the string protocol; full migration or staged
  per-remote; soft maintenance.
- **C — Hand-ordered schemas first, transport swappable**: implement the
  doc's `Define/On/Fire` API (Option A) but keep each action's schema in
  a single ordered table shaped like a ByteNet struct, so a later
  ByteNet backend for hot remotes (high-frequency or unreliable VFX) is
  a mechanical per-remote swap instead of a big bang.

## Related

- [[concepts/skill-event-routing]] — newest remote (`Events.Skill`),
  one of the listeners a migration must cover.
- Vault: `Movement Speed Scaling, AGL and Anti-Cheat.md` §5 — the
  `MovementValidator.RATES` pattern the bridge rate limits mirror.
