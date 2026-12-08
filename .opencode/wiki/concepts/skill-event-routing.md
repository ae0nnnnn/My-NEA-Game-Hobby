---
title: Skill-event routing (InformClientSkill + DispatchMoveset)
tags: [architecture, bytenet, skills, astral, skill-event-refactor]
sourceRefs:
  - src/ReplicatedStorage/Modules/Net/Combat.lua
  - src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController.lua
  - src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client.lua
  - src/ServerStorage/Modules/Combat/PassiveManger.lua
  - src/ReplicatedStorage/Modules/Skills/Movesets/Astral/init.lua
  - src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua
  - src/ReplicatedStorage/Modules/Combat/EffectsModule.lua
  - /home/aeon/.opencode/plan/skill-event-refactor.md
lastReviewed: 2026-11-26
---

# Skill-event routing (InformClientSkill + DispatchMoveset)

Skill-specific VFX (currently only the Astral Mode2 boost-dodge
choreography) ride their own wire, separate from the neutral combat VFX
thread. Landed 2026-11-11..14 as the "skill-event refactor" (8 steps, both
playtest gates green) on an `Events.Skill` RemoteEvent stopgap; migrated
onto ByteNet `Net/Combat.InformClientSkill` on 2026-11-26 — the
`Events.Skill` RemoteEvent was deleted with it (nothing creates it any
more).

## The wire

    MovementServer "Dodge" action
      -> PassiveManger.OnDodgeCast(char, dodgeKind, isBoost)   [server]
         -> nil-char / falsy-isBoost gates  (tap Q = NO packet at all)
         -> Element == "Astral" and Mode2
         -> Combat.InformClientSkill.sendToAll({
              Caster = char,
              MovesetName = "Astral",
              SkillName = "Dodge",
              Info = { Kind = dodgeKind },
            })                                                 [server]
            -> ClientSkillManager.client (StarterPlayerScripts)
               task.spawn(SkillMaster.DispatchMoveset,
                          char, movesetName, skillName, Info)
               -> ClientSkillMasterController.DispatchMoveset
                  -> GetMoveset("Astral") (lazy, cached, pcall-guarded)
                     -> Astral.Dodge(char, Params)  [Params.Kind read]

Wire shape (append-only, defined in
[[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]]):
`{ Caster: inst, MovesetName?: string, SkillName: string, Info: struct{
Phase?, EnemyChar?, Kind?, Extras? } }`. `Info` is a REQUIRED struct field
— senders must always pass a table, even an all-optional one; its members
are all optional. `sendToAll` broadcasts to every client (the old
`FireAllClients` semantics preserved); NPC dodges are server-side and
never come through here.

Listener branches on `ClientSkillManager`:

- `MovesetName` non-empty string → `DispatchMoveset` (LIVE: Astral.Dodge).
- `MovesetName` nil/empty → `Dispatch` with `Info.Phase` — the plan A0
  Stats skill-phase path. **Zero server senders today:**
  `SkillMasterController.FireSkillPhase` still fires `Net/VFX.Skill`,
  whose client listener is pending — that branch is latent until it lands.

Unknown moveset = silent false; missing function = warn + false. Never
throws out of the listener.

## Why a separate wire and a separate script

- **Its own ByteNet namespace packet, not `Net/VFX`** — user decision,
  reaffirmed in the ByteNet migration. `Net/VFX` stays the NEUTRAL combat
  wire: type-nil afterimages (HitService/BlockModule/PassiveManger
  generic ghosts), CombatEffects, SwingEffect, Trail, Highlight, the
  Stats "Skill" phases, etc. The interim `Events.Skill` RemoteEvent
  (user decision 2026-11-14, replaced 2026-11-26) is gone.
- **`ClientSkillManager` LocalScript owns the skill listener(s)** —
  because CombatVFXHandler's packet listeners are a SERIAL thread: one
  event fully processes before the next. Skill VFX yields hard
  (Astral.Dodge tweens ~0.4s+ and spawns a clone schedule), so every skill
  event is `task.spawn`ed — same lesson as `module.Flicker`'s task.spawn.

## ClientSkillMasterController — three jobs

1. `Dispatch(char, skillName, phase, Extras)` — Stats skill phases ->
   `Skills/Stats/<STAT>/<Skill>Client.lua` (module name minus `Client`
   suffix). Calls `fn(char, Extras or {})` — the packet `Info` table is
   the single second argument; the old `(char, part, ...)` shape is
   retired (`part` has no field in `Info`). Missing module = silent false
   (generic-path fallback). Latent: no sender until the `Net/VFX.Skill`
   listener lands. Planned rewrite: a per-skill hub function that routes
   on `Extras.Phase`/part (source comment on `DispatchMoveset`).
2. `GetMoveset(elementName)` — element moveset accessor (Dodge.lua spot
   path reads `Astral.SpotDuration` through it).
3. `DispatchMoveset(char, movesetName, SkillName, Extras)` — the
   skill-event router added by this refactor; composes on top of
   GetMoveset; calls `fn(char, Extras or {})`.

## What moved where (decomposition record)

- `EffectsModule.AfterImage`'s giant `if type == "AstralDodge" then` branch
  is **deleted** (acceptance: `grep AstralDodge EffectsModule.lua` = 0
  hits). Its whole body lives in `Astral.Dodge(char, Params)` in
  `Movesets/Astral/init.lua` — plain top-of-file requires (RS, TS, Debris,
  SoundService, SoundsModule, EffectsModule, ClientTypes), all server-safe
  (the server already requires EffectsModule/SoundsModule/Astral elsewhere).
- Neutral viewport-ghost primitives added in step 1 stay in EffectsModule:
  `SpawnViewportGhost` / `FadeViewportGhost` / `export type GhostEntry`.
- The pink wash (`AstralDodgeWash`) is **Astral-private**: stays inline in
  `Astral.Dodge` with raw TweenService/Debris, per user ruling 2026-11-14:
  "anything that no other move is going to use lets just keep it in
  Astral". This scopes the "NO raw TweenService/Debris" rule to SHARED
  VFX only (composed primitives); see [[concepts/astral-zigzag-dodge]].
- `CombatVFXHandler.client` is neutral/global only now (its Stats `Skill`
  branch was removed in the ByteNet migration; the replacement
  `Net/VFX.Skill` listener is planned for ClientSkillManager; its
  AfterImage handler passes no `kind`).
- `AfterImage` signature shrank to `(char, anim, type, overrideCF)` — the
  `kind` param rode the deleted branch and now rides `Info.Kind` on
  InformClientSkill.

## Contracts / gotchas

- **Broadcast semantics**: `sendToAll` (and the old `FireAllClients`)
  means every client renders every other player's dodge VFX. Any change
  must preserve broadcast, not targeted delivery.
- **dodgeKind threading** (`"air" | "ground" | "spot"`, append-only) rides
  `Info.Kind`; spot skips clones/beats/wash. A sender that omits `Kind`
  makes the consumer read nil (legacy path).
- **isBoost gate (2026-11-25)**: tap Q = regular dodge = distance only,
  NO packet emitted; hold Q = boost dodge = full VFX packet. Only boost
  dodges reach the wire.
- **`Info` is required**: a sender that omits `Info` fails at encode time;
  a listener reading `Data.Info.X` without a nil guard errors if some
  future sender passes `Info = nil`.
- **Naming rule**: client/server moveset fns are one-to-one, plain names
  (`Astral.Dodge`), no `_VFX`/`_Client` suffixes. Accepted asymmetry: no
  server `Astral.Dodge` twin (dodge movement lives in Dodge.lua +
  MovementServer).
- **Type-sync rule**: applies to `Object:Method` on game objects only;
  `Astral.Dodge` / `SkillMaster.*` are dot-called plain module fns, so no
  `ClientTypes.lua` Methods entries are required (verified by grep at
  step 7). The `Params` argument is typed `ClientTypes.SkillInfo`.
- The old `Events.VFX ("AfterImage", char, nil, "AstralDodge", kind)`
  broadcast, the thin delegation `require(Movesets.Astral).Dodge(...)` in
  EffectsModule, and the `Events.Skill` RemoteEvent are all gone — do not
  reintroduce them; new skill VFX go on `Net/Combat.InformClientSkill` via
  DispatchMoveset.

## Related

- [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]] — the
  packet definition.
- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] —
  the listener script.
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] —
  the two dispatch functions.
- [[concepts/on-dodge-cast-hook]] — the server choke point that fires the
  wire (talent overwrite point).
- [[concepts/astral-zigzag-dodge]] — what the choreography itself does.
- [[concepts/astral-ghost-overlay]] — the viewport rendering underneath.
- [[sources/typesoul-skill-architecture]] — the reference architecture that
  informed the moveset-function dispatch shape.
