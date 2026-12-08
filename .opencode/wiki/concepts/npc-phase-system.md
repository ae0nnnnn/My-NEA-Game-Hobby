---
title: NPC Phase System (ProgressPhase ladder)
tags: [npc, combat, modes, phase, brain, datastore]
sourceRefs:
  - src/ServerStorage/Modules/Objects/npc.lua
  - src/ServerStorage/Brains/Brain.server.lua
  - src/ServerStorage/Modules/Combat/Mode_Module/init.lua
  - src/ServerStorage/Modules/Dictionaries/NPC_Info.lua
  - src/ServerStorage/Modules/ServerTypes.lua
lastReviewed: 2026-11-04
---

# NPC Phase System — the `ProgressPhase` ladder

Built 2026-11-04. Backbone decision: **Option B — one NPC runs all phases** (user's call; Elden-Ring-style single continuous identity). Option A (recreate per phase, `X_Phase1`/`X_Phase2` dictionary entries) was rejected as the default because it would orphan karma banks (`"NPC_"..tostring(obj)` keyed), reset aggro ThreatTable, lose pack group, and double dictionary maintenance. The transform animation *is* the phase beat.

## The ladder

`npc:ProgressPhase()` steps **nothing → Mode1 → Mode2**, one rung per call. **Order matters: `Mode2` is checked FIRST, unconditionally** (fixed 2026-11-07 after a gamebreaking bug):

```lua
if not self.Element or not char or char:GetAttribute("IsTransforming") then return end
if char:GetAttribute("Mode2") then return end          -- max rung, full stop
if not char:GetAttribute("Mode1") then ModeModule.Mode1(self)
else ModeModule.Mode2(self) end
```

- **Why Mode2-first:** `Helpful.ChangeWeapon` (Helpful.lua:139-140) blanket-clears `Mode1=false` AND `Mode2=false` on *every* weapon swap — including inside **Mode2's own marker callback**, which then sets `Mode2=true`. So a fully-phased NPC reads `Mode1=false, Mode2=true`. The original `if not Mode1 → Mode1` ordering misread that as rung 0: the next damage tick or Chase re-aggro re-fired `ModeModule.Mode1` mid-Mode2 — the boss visually dropped back to Mode1 immediately after phasing, the forced transform desynced weapon/equipped state (M1s misrouting to dodge) while Time's FX loop kept spinning. `Mode1` alone only means "Mode1 completed and no later weapon swap cleared it". Rejected fix: re-setting `Mode1=true` in Mode2's marker (would change `Mode1`'s meaning for every reader — skills, Revert, UI) — read-order fixes both callers locally instead.
- **Element guard**: beast NPCs (`Element = nil`) would otherwise warn-spam `Mode_Module`'s invalid-element path on every aggro tick.
- **IsTransforming guard**: the in-flight transform owns `EquipDebounce`; re-entry must not queue a second.
- Attribute semantics: `Mode1=true` is set in `ModeModule.Mode1`'s **marker callback** (init.lua:154) alongside `IsTransforming=false` — only when the transform actually completes. `Mode2=true` is set ONLY in Mode2's marker callback (the early prologue set was removed by the user — marker-callback early-returns can't strand `Mode2=true` with an unsapped weapon). `Brain.server.lua:35` initializes `Mode1=false`/`Mode2=false` on every NPC at startup, so ladder reads never see nil.

**`module.Revert` is NEVER called for NPCs.** It bails at `local Identifier = plr; if not Identifier then return end`. Its only call sites: `WeaponsServer:84` (player keybind remote) and `Mode_Module`'s MF-drain coroutine (player-gated *and* broken — passes `char`, so `obj.Character` is nil and it no-ops for everyone). Anything that "reverts" an NPC is some other path — historically it was this ladder bug itself.

## The two callers

1. **Brain `Chase.Enter` (Brain.server.lua:246)** — first aggro runs nothing → Mode1. The `not char:GetAttribute("Mode1")` condition at the call site is **load-bearing**: without it every re-aggro (leash re-entry, Idle↔Chase flicker) would find Mode1 already true and `ProgressPhase` would advance to Mode2, skipping the `Phase2At` threshold entirely. `char` here is Brain's upvalue `char = script.Parent` (the NPC character model).
2. **`npc.new` Phase2At trigger (npc.lua:331-356)** — a `Humanoid.HealthChanged` connection fires `ProgressPhase` when `health/MaxHealth <= Phase2At`. Lives in `npc.new`, NOT Brain: one shared Brain serves every tier, brainless dummies would never phase, and `Phase2At` is per-type dictionary data like `Health`.

## Latch semantics (the trap)

The Phase2At connection **disconnects only once `Mode2 == true`** — never on first fire. If the threshold hits while `IsTransforming` (mid-Mode1) or while aggro never fired (so `ProgressPhase` stepped Mode1 instead), latching early would strand the NPC in Mode1 with the threshold spent. Because `HealthChanged` fires on every damage event, the trigger simply retries on the next hit below threshold. `npc:Destroy` disconnects `_phaseConn` before the `table.clear`/`table.freeze` at its tail (npc.lua:562-567).

## Heal gate

`ModeModule.Mode2`'s transform heal (`hum.Health += 100`, init.lua:212-218) is now **players only**, using the same `(obj::ServerTypes.PLR).Player ~= nil` idiom as the MF-drain coroutine. A boss phase transition must never heal — `Phase2At` math assumes the bar only goes down (flat +100 ≈ 10% refund on a 1000 HP boss).

## Known hazards (pre-existing, still open)

- **Marker-callback strand**: Mode1/Mode2 marker callbacks early-return on mid-swing/attribute checks *before* clearing `IsTransforming`/`EquipDebounce` — a stranded NPC can never `ProgressPhase` again (guards refuse rather than double-fire — correct behaviour, but the NPC is stuck). User's hoisted element checks fixed the element-validation strand; the swing strand remains.
- **`Revert` is not NPC-safe** (`Identifier = plr`, early-returns on nil) — an NPC can enter Mode1/Mode2 and never leave. Fine for bosses that never revert; a bug if anything ever tries.
- **No caller for NPC death → `npc:Destroy`** yet (Brain's `Died` handler only disconnects path/intent).

## Related

- [[concepts/element-lifecycle]] — `Destory` hooks fired by `plr.Cleanup` / `plr.ChangeElement` / `npc:Destroy`.
- Type-sync: `NPCMethods.ProgressPhase`, `NPCData._phaseConn`/`_cleaned` in `ServerTypes.lua`.
