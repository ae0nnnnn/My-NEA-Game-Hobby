---
title: Sweep adoption fit — parry / dodge / skills (analysis, not ported)
tags: [sweep, parry, dodge, slashstorm, time-mode1-r, adoption, design-analysis]
sourceRefs: ["src/ServerStorage/Modules/Parrying.lua", "src/ServerStorage/Modules/BlockModule.lua", "src/ServerStorage/Modules/Combat/SkillMasterController/Stats/WPN/SlashStorm/init.lua", "src/ReplicatedStorage/Modules/Skills/Movesets/Astral/Ultils.lua"]
lastReviewed: 2026-11-29
---

# Sweep adoption fit (read-only analysis, decided NOT ported yet)

User request: "see where sweep might fight" across three actions. Companion to
[[sources/sweep-module|Sweep module reference]].

## Verdict ranking

**Skills > Parry > Dodge.** Skills are already a hand-rolled Sweep; parry would win
deterministic connection teardown; dodge fits worst (attribute-expiry paradigm, config
fan-out, anti-cheat hot path).

## 1. Parrying (Reg + Hypr attempt) and landing both types

Today (Parrying.lua + BlockModule.lua):
- `ParryAttempt` sets Parrying/HyprParry attrs (12f/6f), connects 3 track connections
  (HyprParryOver, ParryOver markers + Ended) that are **never explicitly disconnected**,
  stores `ParryAnims[identifier]`.
- Landing paths in BlockModule (`Parrying` → "Parried", Hypr path → "Hypr-Parried",
  `APParrying` chain window 0.3/0.18) stop the anim + call idempotent `clearParryState`.
- Result tables keyed by identifier (`ParryCD`, `Success`, `HyprSucess`, `AP_Table`)
  are **read cross-module after the attempt ends**.

Sketch:
```lua
local attempt = Sweep.Bind(identifier)   -- new attempt destroys previous
attempt:LinkToInstance(char)
attempt:GiveTask(connHypr) attempt:GiveTask(connReg) attempt:GiveTask(connEnded)
attempt:GiveTask(function() clearParryState(char, npc) end)  -- despawn/whiff rollback
```

Gains: deterministic disconnect of the 3 marker connections (today: implicit GC);
despawn-mid-parry teardown via LinkToInstance; Bind replaces the `ParryAnims[identifier]`
replace-by-hand dance.

Fights:
- Sweep is **lifetime, not state** — `Success`/`ParryCD`/`AP_Table` must stay module
  tables; two owners for one action's bookkeeping.
- Rollback order: `DoCleaning` iterates with `next()` over a **hash dict — cleanup
  callbacks run in arbitrary order**, vs today's fixed explicit order. Any rollback pair
  with ordering dependency would break.
- Destroy must be called *after* BlockModule registers the result (Success flag, AP
  stamp), or the rollback wipes it — a new ordering invariant.

## 2. Dodging (regular + Astral boost)

Today: lifetime is **distributed** — client Dodge.lua (budget/Stop/charges), MovementServer
(DashDur i-frame, `DodgeExpire = tick()+dur` attribute read by BlockModule.Dodging),
EffectsModule AstralDodge (cloneSchedule FIFO, perSet/prevSetFinal state, RenderStepped
sampling, turnTimes task.delay beats), PassiveManger.OnDodgeCast VFX.

Sketch: per-dodge `Sweep` client-side owning RenderStepped sampler + `Once` per turn beat +
clone models; server `Sweep.Bind(identifier)` owning the DodgeExpire reset.

Gains: per-dodge scope for the staggered-consumption v3 bookkeeping (kills cross-dodge
residue class); turnTimes beats become cancellable if dodge interrupted early.

Fights (why it ranks last):
- `DodgeDuration` fan-out coupling (client/server/VFX from one config) — Sweep fixes
  none of it.
- `DodgeCharges` is a **deliberately shared cross-dodge bank** — must NOT be owned by a
  per-dodge Sweep; easy to get wrong.
- `DodgeExpire` attribute semantics are time-based reads (`tick()+dur`), not event-based —
  Sweep can only own the reset callback; the attribute stays.
- Anti-cheat hot path: `Sweep.Add` with no index allocates `HttpService:GenerateGUID`
  per task per dodge — must always pass keys.

## 3. Skills — Slashstorm + Time Mode 1 R

Today SlashStorm is **already a hand-rolled Sweep**: `state` + `cleaned` guard, manual
`cleanup()`, marker connections, `task.delay(DURATION_CAP)`, stop-fn return contract,
`ActiveStates[identifier]` registry, `SlashStorm.stop` lookup.

Sketch:
```lua
local skill = Sweep.Bind(identifier)
skill:LinkToInstance(char)
skill:GiveTask(function() -- rollback: attrs + intent + registry end)
skill:Once("Cap", DURATION_CAP, cleanup)
skill:WaitFor("HitEnd", track:GetMarkerReachedSignal("HitboxEnd"), cleanup)
skill:BindToEvent(track:GetMarkerReachedSignal("HitboxStart"), SpawnHitbox)
```

Gains:
- `state.cleaned` guard ≡ Sweep's one-shot `Destroy` (maps perfectly — Stopped/HitboxEnd/
  DURATION_CAP triple-fire already needs the guard).
- **Concrete bug-class fix:** `Casting=false` as a GiveTask rollback guarantees the clear
  on every destroy path incl. despawn — directly kills the documented hazard that a skill
  ending without clearing Casting strands the Time Mode 1 R swap queue for its 5s TTL.
- `Sweep.Bind(identifier)` replaces `ActiveStates[identifier]` lifetime half.

Fights:
- **`AnimationTrack` is NOT a valid Sweep Task type** (typeof "AnimationTrack" matches no
  branch in `_cleanTask` — silently no-ops). Our code is animation-heavy; tracks need
  `GiveTask(function() track:Stop() end)` wrappers everywhere.
- `state` (data: targetCooldowns, hitbox refs) must stay separate from Sweep.Tasks —
  two objects where today there is one.
- `start()`'s returned stop function (consumed by Skills_Manger) must be preserved.

## Cross-cutting fight list

1. State-vs-lifetime split (identifier-keyed result tables outlive the action Sweep).
2. Hash-order (`next()`) cleanup callbacks — no ordering guarantees.
3. Attribute-expiry paradigm (`*Expire = tick()+n`) coexists; Sweep never replaces it.
4. GUID allocation if `Add` called unindexed in hot paths.
5. `AnimationTrack` unsupported as Task.
6. Type-sync convention: any typed wrapper needs ClientTypes/ServerTypes entries.

Related: [[sources/sweep-module|Sweep module reference]]
