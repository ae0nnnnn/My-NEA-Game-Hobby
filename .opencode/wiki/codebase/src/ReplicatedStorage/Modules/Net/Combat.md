---
title: Net/Combat (ByteNet)
tags: [networking, module, bytenet, combat, skills, packets]
sourceRefs: [src/ReplicatedStorage/Modules/Net/Combat.lua]
lastReviewed: 2026-11-26
---

# Net/Combat (ByteNet)

**Path:** `src/ReplicatedStorage/Modules/Net/Combat.lua`

## Overview

Net/Combat is the **ByteNet namespace definition for skill/caster packets**. It defines the wire schemas for the skill-event refactor's dedicated skill channel, replacing the legacy `Events.Skill` RemoteEvent (its dead creation block was removed from PassiveManger on 2026-11-26) and sitting alongside the Stage-1 VFX migration in [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]].

**Role:** Single source of truth for the `"Combat"` ByteNet namespace — packet schemas only; no send or listen logic lives here (that is done by callers).

**Systems interacted with:**
- `RS.Modules.Packages.ByteNet` (vendored 0.4.6) — networking library that compiles these schemas into send/listen endpoints (see [[concepts/bytenet-046-api-pin|ByteNet 0.4.6 API pin]])
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — the only current sender (`InformClientSkill.sendToAll`)
- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] — the only current listener

Architectural consideration: this module is **load-order sensitive on the client** (see [Events & Lifecycle](#events--lifecycle)); it is required from ReplicatedStorage so both server and client share one schema definition.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | `RS.Modules.Packages`, `BytenetStorage` |
| `RunService` | Service | `game:GetService("RunService")` | Client-only init guard |
| `ByteNet` | Module | `RS.Modules.Packages.ByteNet` | Vendored ByteNet 0.4.6 — see [[concepts/bytenet-046-api-pin\|ByteNet 0.4.6 API pin]] (no ByteNet module page exists yet in the wiki) |

Related concept: [[concepts/bytenet-transport-vs-handrolled|ByteNet transport decision]].

---

## Function Reference

The module defines no named functions. The top-level module body and the anonymous namespace-builder callback are the only executable code; both are documented below.

### Namespace builder callback (anonymous function passed to `ByteNet.defineNamespace`)

**Purpose:** Returns the table of packet definitions that register under the `"Combat"` namespace. This is the only function literal in the file.

**Parameters:** None.

**Execution Flow:**
1. Constructs and returns a table with two entries, `InformClientSkill` and `RequestSkill`, each created via `ByteNet.definePacket({ value = <struct schema> })`.

**Logic & Calculations:** Pure data construction — no branching, no state. Field schemas are declarative: `ByteNet.struct` for nested objects, `ByteNet.optional(...)` for nullable members, `ByteNet.inst` for Instance references, `ByteNet.map(keyType, valueType)` for dictionaries.

**Returns:** A table `{ InformClientSkill = <packet>, RequestSkill = <packet> }`, consumed by `ByteNet.defineNamespace` to register the packets.

**Dependencies:** `ByteNet` (see table above).

**Side Effects:** Registers two packet schemas under namespace `"Combat"`; on the client this materialises a `Combat` folder under `ReplicatedStorage.BytenetStorage`.

**Edge Cases:** None — the callback runs exactly once at module load.

**Interactions:** Called by `ByteNet.defineNamespace` during module require; every sender/receiver of `InformClientSkill` / `RequestSkill` depends on the schemas this callback returns.

### Top-level module body (load-time code)

**Purpose:** Requires ByteNet, performs the client init-order guard, then registers the namespace.

**Parameters:** None (module scope).

**Execution Flow:**
1. Resolves `RS`, `RunService`, `Packages`, and `ByteNet = require(Packages.ByteNet)`.
2. **Client guard:** `if RunService:IsClient() then RS:WaitForChild("BytenetStorage"):WaitForChild("Combat") end` — yields until ByteNet's storage and the `Combat` namespace folder exist on the client *before* `defineNamespace` runs.
3. `return ByteNet.defineNamespace("Combat", <builder callback>)` — the module's return value is the namespace table.

**Logic & Calculations:** N/A.

**Returns:** The `"Combat"` namespace table (with `InformClientSkill`, `RequestSkill` packets).

**Side Effects:** On the client, yields on `WaitForChild` (blocking this thread until ByteNet storage is present); registers the namespace with ByteNet.

**Edge Cases:** If `BytenetStorage` or `Combat` never appears, the client thread waits indefinitely. This is the init-order hazard the guard exists to manage: ByteNet's client `values.access()` resolves namespaces with `FindFirstChild`, which returns nil instead of yielding, so an unguarded early require can miss the namespace rather than wait for it.

**Interactions:** Required by [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] (server, sender) and [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] (client, listener).

---

## Packets (ByteNet Namespace: "Combat")

### InformClientSkill

**Purpose:** Tell all clients that a caster fired a skill (moveset function or skill phase).

**Wire shape (append-only):**
```lua
struct {
    Caster      = ByteNet.inst,                        -- required
    MovesetName = ByteNet.optional(ByteNet.string),    -- optional
    SkillName   = ByteNet.string,                      -- required
    Info = ByteNet.struct({                            -- REQUIRED struct field
        Phase     = ByteNet.optional(ByteNet.string),
        EnemyChar = ByteNet.optional(ByteNet.inst),
        Kind      = ByteNet.optional(ByteNet.string),
        Extras    = ByteNet.optional(ByteNet.map(ByteNet.string, ByteNet.unknown)),
    })
}
```

**Send API (payload-first):**
- Server: `Combat.InformClientSkill.sendToAll(data)` — the only call shape in use.
- Client: `Combat.InformClientSkill.listen(function(data) ... end)`.

**Known senders / receivers (established from source):**
- Sender: `PassiveManger.OnDodgeCast` → `sendToAll{ Caster, MovesetName = "Astral", SkillName = "Dodge", Info = { Kind = dodgeKind } }` (Astral Mode2 boost-dodge VFX; gated on `Element == "Astral"`, `Mode2`, and `isBoost`).
- Receiver: [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] → routes to `SkillMaster.DispatchMoveset` / `SkillMaster.Dispatch`.

**Gotcha — `Info` is required:** ByteNet struct fields without `optional()` are mandatory on the wire. Every sender must pass an `Info` table even when all four members are nil; a listener reading `Data.Info.X` outside a nil guard errors if a sender omits `Info`. (Established from source: `Info` has no `ByteNet.optional` wrapper.)

**Note on `Extras`:** `ByteNet.unknown` (available in 0.4.6) serialises arbitrary values via ByteNet's references channel — it is what lets the map carry Instances or mixed types.

Source comment on this packet (paraphrased from the file): the structure "could be changed once more skills require more things" — the schema is expected to grow; add fields as `optional` to stay backward compatible.

### RequestSkill

**Purpose:** Intended client→server skill request carrying a single `Name = ByteNet.string`.

**Status — DEFINED BUT UNUSED:** `RequestSkill` has no sender and no server listener anywhere in `src` (established by repo-wide search: its only occurrence is its definition in this file). A validation layer is planned when it is wired; until then the packet is schema-only.

---

## Internal State & Constants

- **Namespace name:** `"Combat"` — must match the `WaitForChild("Combat")` path in the client guard and the folder ByteNet creates under `ReplicatedStorage.BytenetStorage`.
- **Packet schemas:** `InformClientSkill`, `RequestSkill` — fixed after load; adding optional fields is backward compatible, removing/reordering fields is breaking (see [[concepts/bytenet-046-api-pin|ByteNet 0.4.6 API pin]]).
- No mutable module state: the module returns the namespace table and nothing else.

---

## Events & Lifecycle

- **Load (both contexts):** module body runs once per require; the client branch yields on `WaitForChild` before `defineNamespace`.
- **Client registration:** after the guard, ByteNet exposes `ReplicatedStorage.BytenetStorage.Combat`; listeners attach via `.listen(cb)` at require time in [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]].
- No event connections, timers, or cleanup logic exist in this module — connection lifetime is owned by the requiring scripts.

---

## Important Behaviour & Maintenance Notes

1. **Init-order hazard (client):** the `WaitForChild("BytenetStorage"):WaitForChild("Combat")` guard runs *before* `defineNamespace`. Do not reorder or remove it — ByteNet's client `values.access()` uses `FindFirstChild` (non-yielding), so an early require can miss the namespace instead of waiting.
2. **`Info` is a required struct field** — every sender must pass a table. Listeners must nil-guard `Data.Info` before member access if there is any chance a sender omits it.
3. **Append-only wire shape:** new skill metadata goes into `Info` as `optional` fields (or into `Extras`), never by changing existing field order/types.
4. **`RequestSkill` is dormant** — wiring it needs both a sender and a validating server listener; do not assume it works.
5. **Payload-first API:** `sendToAll(dataTable)` / `listen(cb)` — unlike the legacy RemoteEvent's positional args, callers pass one named-field table.
6. **No validation here:** schema enforcement (types/required fields) is ByteNet's; semantic validation is the sender's (and, for `RequestSkill`, the future server listener's).

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]] — sibling namespace, same ByteNet migration pattern (Stage 1)
- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] — sole `InformClientSkill` listener
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — sole `InformClientSkill` sender (`OnDodgeCast`)
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] — dispatch target of the listener
- [[codebase/src/ReplicatedStorage/Modules/Skills/Movesets/Astral|Astral moveset]] — first consumer (`Astral.Dodge`)
- [[codebase/src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client|CombatVFXHandler.client]] — neutral VFX listeners (serial-thread contrast)
- [[concepts/skill-event-routing|skill-event routing]]
- [[concepts/bytenet-transport-vs-handrolled|ByteNet transport decision]]
- [[concepts/bytenet-046-api-pin|ByteNet 0.4.6 API pin]]
