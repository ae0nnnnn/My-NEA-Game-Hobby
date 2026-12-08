---
title: OnDodgeCast hook (PassiveManger)
tags: [combat, dodge, passive-manger, server, extension-point, talents]
sourceRefs:
  - src/ServerStorage/Modules/Combat/PassiveManger.lua
  - src/ServerScriptService/Combat/MovementServer.server.lua
lastReviewed: 2026-11-26
---

# OnDodgeCast hook (PassiveManger)

`PassiveManger.OnDodgeCast(char, dodgeKind, isBoost)` is the single server-side choke point for
everything that fires the MOMENT a dodge is cast. Replaced the inline
`if element == "Astral" and Mode2 then FireAllClients("AfterImage", ...)` block
that used to sit in MovementServer's `"Dodge"` action.

## Why

The inline `if Astral then ... end` in MovementServer gave talents nowhere
clean to attach: overwriting the dodge mechanic (replace the ghost trail,
grant on-cast procs, alter iframe rules) meant editing the movement remote
handler. The hook moves that decision into PassiveManger alongside the other
passive hooks (`DodgeLanded`, `OnSkillLanded`, `DefensivePassive`), so a
talent branches there instead.

## Contract

```lua
function PassiveManger.OnDodgeCast(char: Model?, dodgeKind: string?, isBoost: boolean?)
```

- Server-only; called from `MovementServer.server.lua` "Dodge" action right
  after `char:SetAttribute("Dodging", true)` / burn clear, with the
  authoritative airborne-derived kind (`"air" | "ground" | "spot"`) and the
  boost flag.
- Nil-guarded and `isBoost`-gated (gate added 2026-11-25): tap Q = regular
  dodge = NO packet (distance only); hold Q = boost dodge = full VFX.
- Currently emits the Astral Mode2 boost-dodge VFX as ByteNet
  `Net/Combat.InformClientSkill.sendToAll{ Caster, MovesetName = "Astral",
  SkillName = "Dodge", Info = { Kind = dodgeKind } }` (gated on
  `Element == "Astral"` + `Mode2`). The interim `Events.Skill` RemoteEvent
  and the older `Events.VFX ("AfterImage", …, "AstralDodge")` broadcast are
  both deleted — do not reintroduce them.
- Future authoritative dodge-cast effects (iframe grants, talent overwrites)
  belong HERE, not in MovementServer.

Require is safe at MovementServer top level: PassiveManger's top-level
requires are CombatTagService / Helpful / StatFormulas / SkillInfo /
Net.VFX / Net.Combat only (no cycle — see the require-cycle note at the
top of PassiveManger).

## Related

- [[concepts/astral-ghost-overlay]] — what the afterimage VFX renders through
- [[sources/viewport-frame-always-on-top]] — why the overlay was needed
