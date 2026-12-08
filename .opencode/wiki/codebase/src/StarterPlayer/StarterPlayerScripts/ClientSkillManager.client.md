---
title: ClientSkillManager.client (skill-wire listener)
tags: [client, localscript, bytenet, skills, routing, skill-event]
sourceRefs: [src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client.lua]
lastReviewed: 2026-11-26
---

# ClientSkillManager.client

**Path:** `src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client.lua`

## Overview

ClientSkillManager is the **skill-wire listener LocalScript**: the single client-side entry point for the `Net/Combat.InformClientSkill` packet. It is skill-event refactor step 4 (2026-11-14) and was migrated off the legacy `Events.Skill` RemoteEvent onto ByteNet on 2026-11-26.

**Responsibility:** receive every `InformClientSkill` packet and route it to the correct dispatch path in [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] — moveset functions (`DispatchMoveset`) when `MovesetName` is present, skill phases (`Dispatch`) when it is not.

**Why a separate script (architecture):** [[codebase/src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client|CombatVFXHandler.client]]'s packet listeners run on a **serial thread** (ByteNet delivers one event fully before the next; the legacy `Events.VFX.OnClientEvent` behaved the same way). Skill VFX functions yield — `Astral.Dodge` tweens for roughly 0.4s+ and spawns clones — so skill events must be `task.spawn`'d on their own connection: a slow skill never delays the next packet. This separation is the whole reason the script exists.

**Notable considerations:** the listener is nil-guarded and never throws from the packet handler; unknown movesets/functions resolve to a silent `false` inside the dispatcher, so a bad name cannot break the wire.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | `RS.Modules.*` require root |
| [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController\|ClientSkillMasterController]] | Module | `RS.Modules.Skills.ClientSkillMasterController` | `Dispatch` / `DispatchMoveset` targets |
| [[codebase/src/ReplicatedStorage/Modules/Net/Combat\|Net/Combat]] | Module | `RS.Modules.Net.Combat` | ByteNet namespace; provides `InformClientSkill.listen` |
| [[codebase/src/ReplicatedStorage/Modules/Net/VFX\|Net/VFX]] | Module | `RS.Modules.Net.VFX` | Related wire: `VFX.Skill` phase packets are **pending** a listener here |

Load order: both requires are top-level and unconditional; `Net/Combat` itself performs the `BytenetStorage` client guard internally before exposing the namespace.

---

## Function Reference

The script defines no named functions. Its single anonymous `listen` callback (documented below) is the entire executable body after the requires.

### InformClientSkill listen callback (anonymous)

**Purpose:** The script's one connection. Receives each `InformClientSkill` packet and spawns the matching skill dispatch on its own thread.

**Parameters:**
- `Data` (table, required by ByteNet) — the packet payload: `{ Caster, MovesetName?, SkillName, Info }` (wire shape below).

**Execution Flow:**
1. `local char = Data.Caster`; **returns early if `char` is nil** (nil-guard — no dispatch for a packet with no caster).
2. Branch on `Data.MovesetName`:
   - If it is **not a string**, or is `""`, or is `nil` → skill-phase path: `task.spawn(SkillMaster.Dispatch, char, Data.SkillName, Data.Info.Phase, Data.Info)`.
   - Else (it is a non-empty string) → moveset path: `task.spawn(SkillMaster.DispatchMoveset, char, Data.MovesetName, Data.SkillName, Data.Info)`.
3. The callback itself returns nothing; the spawned thread owns the dispatch.

**Logic & Calculations:** The branch condition is `typeof(Data.MovesetName) ~= "string" or Data.MovesetName == "" or Data.MovesetName == nil` — Lua's `typeof(nil)` is `"nil"`, so the first clause already covers nil; the redundancy is harmless. Both arms hand the full `Data.Info` table through as the `Extras` argument (the dispatcher's `ClientTypes.SkillInfo` parameter). Dispatch happens inside `task.spawn` so a yielding skill VFX function never blocks the next packet on this connection.

**Returns:** Nothing (implicit nil). Success/failure of the dispatch is the spawned thread's concern; the dispatcher itself returns a boolean that this listener ignores.

**Side Effects:** Spawns a task per packet (one per skill event); those tasks call into [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]], which lazily requires and invokes skill/moveset modules (e.g. `Astral.Dodge(char, Info)`).

**Edge Cases:**
- `Data.Caster == nil` → early return, packet dropped silently.
- `Data.MovesetName` nil/empty → `Dispatch` branch (the **plan A0 skill-phase path**).
- **Latent gap:** that `Dispatch` branch currently has **zero server senders** — `SkillMasterController.FireSkillPhase` still fires `Net/VFX.Skill`, whose client listener is still pending in this script. Accepted as latent by the user.
- `Data.Info` is read unconditionally (`Data.Info.Phase`) — safe only while every sender passes the required `Info` struct (see [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]]); a sender omitting `Info` would error inside this callback.
- Unknown moveset/function names never error here: `DispatchMoveset`/`Dispatch` return `false` silently for misses.

**Interactions:**
- Called by ByteNet (packet delivery from any `sendToAll`, currently only [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]].`OnDodgeCast`).
- Calls `SkillMaster.Dispatch` / `SkillMaster.DispatchMoveset` (see signatures above) — e.g. moveset path: `Astral.Dodge`; phase path: `Skills/Stats/<STAT>/<Skill>Client` modules (none exist yet).

---

## Wire Shape (append-only)

```lua
InformClientSkill = {
    Caster      : Instance,        -- required
    MovesetName : string?,         -- optional; non-empty string => moveset path
    SkillName   : string,          -- required
    Info = {                      -- REQUIRED struct field
        Phase     : string?,
        EnemyChar : Instance?,
        Kind      : string?,       -- dodgeKind: "air" | "ground" | "spot"
        Extras    : { [string]: unknown }?,
    },
}
```

`Info` being a required struct field is the packet's main gotcha — see [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]].

---

## Internal State & Constants

- **`RS`** — `ReplicatedStorage` service handle (require root).
- **`SkillMaster`** — cached require of `RS.Modules.Skills.ClientSkillMasterController`.
- **`Combat`** — cached require of `RS.Modules.Net.Combat` (the namespace table).
- No mutable state, no module-level tables: the script holds two requires and one connection.

---

## Events & Lifecycle

- **Startup:** top-level requires run at LocalScript start; `Combat.InformClientSkill.listen(cb)` registers **one** connection for the script's lifetime.
- **Steady state:** every incoming `InformClientSkill` packet invokes the callback; dispatch continues in spawned tasks.
- **Cleanup:** none — the connection lives as long as the LocalScript (StarterPlayerScripts, i.e. the whole session). No disconnects, timers, or player-join handling.

---

## Important Behaviour & Maintenance Notes

1. **Serial vs. spawned:** this listener's whole purpose is `task.spawn`. Do not move skill listeners onto [[codebase/src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client|CombatVFXHandler.client]]'s connection — its handlers run one at a time and a 0.4s+ skill tween would stall every subsequent VFX packet.
2. **`Info` read is unguarded:** `Data.Info.Phase` is accessed directly. Every current sender passes `Info`; if a future sender omits it, this callback errors (per ByteNet's required-struct semantics). Nil-guard here if that ever becomes possible.
3. **Nil-caster guard is intentional** — packets without a `Caster` are dropped, not warned.
4. **Latent phase path:** the `MovesetName`-nil branch awaits a server sender. `SkillMasterController.FireSkillPhase` currently sends `Net/VFX.Skill` (no client listener yet); when the `VFX.Skill` listener lands here, this branch becomes live. Do not delete it as dead code.
5. **Dispatch failures are silent by design:** unknown moveset/skill/phase returns `false` inside the dispatcher; the listener ignores that boolean. Never `error()` from here for unknown names — the wire must stay alive.
6. **Wire shape is append-only** — add optional fields only (see table above).

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]] — packet schema (`InformClientSkill`, `RequestSkill`)
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] — `Dispatch` / `DispatchMoveset` targets
- [[codebase/src/ReplicatedStorage/Modules/Skills/Movesets/Astral|Astral moveset]] — `Astral.Dodge(char, Info)` consumer of the moveset path
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — sole sender (`OnDodgeCast`)
- [[codebase/src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client|CombatVFXHandler.client]] — neutral VFX listeners; serial-thread contrast
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|Net/VFX]] — `Skill` packet awaiting its listener
- [[concepts/skill-event-routing|skill-event routing]]
