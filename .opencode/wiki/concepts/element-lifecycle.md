---
title: Element lifecycle — Innate / Mode Init / Destory
tags: [elements, lifecycle, destory, time, astral, mode2, servertypes]
sourceRefs:
  - src/ServerStorage/Modules/ServerTypes.lua
  - src/ServerStorage/Modules/Element/_Template.lua
  - src/ServerStorage/Modules/Element/Astral.lua
  - src/ServerStorage/Modules/Element/Time.lua
  - src/ServerStorage/Modules/Combat/Mode_Module/init.lua
  - src/ServerStorage/Modules/Objects/plr.lua
  - src/ServerStorage/Modules/Objects/npc.lua
lastReviewed: 2026-11-04
---

Every element (`src/ServerStorage/Modules/Element/`) is a plain table + metatable with four optional lifecycle hooks. `Element` contains exactly three files: `_Template.lua`, `Astral.lua`, `Time.lua`.

## The contract

Canonical type is `export type ElementBase<Data>` in `ServerTypes.lua:20-32`. **But** `Astral.lua` and `Time.lua` each carry their own local `ElementBaseNoData` copy (they intersect it with their own `Data` type to get `AstralObject`/`TimeObject`). So the signature exists in **three places that must be edited together** — the type-sync rule from `AGENTS.md` applies here as much as to `ClientTypes`.

All four hooks take `(self, char: Model)`:

```lua
Innate:    ((self: ElementBase<Data>, char: Model) -> ())?,
Mode1Init: ((self: ElementBase<Data>, char: Model) -> ())?,
Mode2Init: ((self: ElementBase<Data>, char: Model) -> ())?,
Destory:   ((self: ElementBase<Data>, char: Model) -> ())?,
```

The `?` sits **outside** the parens — "this method may be absent". Writing `-> ()?` puts it inside and means "required method returning nil", which is a different (and wrong) claim. Easy to get backwards; it was wrong on `Destory` until 2026-11-04.

## Who calls what

| Hook | Call site |
|------|-----------|
| `Innate` | `plr.lua:310` / `npc.lua:312` — `self.Element:Innate(self.Character)` |
| `Mode1Init` | `Mode_Module/init.lua:157` — `elemObj:Mode1Init(char)` |
| `Mode2Init` | `Mode_Module/init.lua:280` — `elemObj:Mode2Init(char)` |
| **`Destory`** | **`plr.lua:347`** — first statement of `plr.Cleanup`, after the `_cleaned` guard |

One hook covers every removal path because `plr:Destroy` *calls* `Cleanup`, and `PlayerInit`'s `CharacterAdded` calls `Cleanup` too: leave-game, slot-change, normal death respawn and `ChangeElement`'s forced respawn all fire it exactly once (`_cleaned` guard). `ChangeElement` also calls `Destory` directly at `plr.lua:444` before writing the profile — idempotent, so the `Cleanup` call that follows during the respawn is harmless.

**`npc:Destroy()` (npc.lua:518) is wired the same way** (2026-11-04): `_cleaned` guard, then `Destory(self.Character)` first — with `_cleaned: boolean?` declared on `NPCData` in `ServerTypes` per the type-sync rule. Death still only runs Brain's `Died` handler (disconnects path/intent, leaves the corpse and the `CharToNPC` entry); the NPC phase system ([[concepts/npc-phase-system]]) is wired but does not recreate or destroy NPCs (backbone B — one NPC runs all phases).

`Mode_Module.Revert` covers Mode2→Mode1 and Mode1→inactive (it calls `RemoveGlobalMult(char, "astral")` and zeroes `elemObj.Data.Dodges`). It does **not** cover "character goes away while still in Mode2" — death/leaving with no revert animation. That gap is what `Destory` exists to fill.

## ChangeElement — swapping at runtime

`plr.ChangeElement(self, newElementName): boolean` (`plr.lua:413`, typed in `ServerTypes.PLRMethods:267`) swaps the player's element and persists it, by letting the existing respawn pipeline rebuild everything instead of reconstructing anything by hand.

**Guards** (all `false` + warn, except the early-out):

- Unknown module / not a `ModuleScript` / name == `"_Template"` — the blank scaffold hands the player empty R/Z/X/C/V handlers.
- `char:GetAttribute("InCombat") == true` — read the attribute **raw** rather than calling `CombatTagService.IsInCombat`: `plr` is the most-required module in the codebase and must not gain a require edge to a module `PassiveManger` already top-level-requires. Same expression either way.
- `self._cleaned`.
- Already equipped → returns `true` **without** burning a respawn.

**Order is load-bearing:**

1. `self.Element:Destory(char)` — old element, while its character still exists.
2. `DataManger.ChangeElemment(self.Player, newElementName)` — pre-existing name, **triple-m** typo. Writes `profile.Data[currentSlot].Element`.
3. `self.Player:LoadCharacter()`.

Why not the reverse: `PlayerInit`'s `CharacterAdded` runs `oldPLR:Cleanup()` then `plr.new(plr, "SLOT_1")`, and `plr.new` reads `profile.Data[slot].Element` to choose the module. Respawn first → the player comes back with the **old** element still equipped.

**SLOT_1 trap.** `ChangeElemment` resolves its slot from the `CurrentSlot` attribute; the respawn reads `profile.Data["SLOT_1"]`, hardcoded in `PlayerInit`. Both are SLOT_1 today — if slots ever become real, that hardcode is the thing to fix, or the write lands in a slot the respawn never reads.

**Returns without waiting.** Once it returns `true`, `self` is a dead handle for `Character`/`Element`/`MovementObj` (`Cleanup` cleared it out of `playertoPLR`) — re-fetch via `GetPLRFromPlayer(self.Player)`. `self.Data` stays usable: it aliases `profile.Data[slot]`, which the new PLR also uses.

**Mode state on swap** is handled by the respawn itself: `SetupStates` resets `InCombat`/`MF`/`Karma`/`STAT_MULT` and rewrites the `Element` attribute, and `ModeModule.CleanupForPlayer` (already called inside `Cleanup`) disconnects any in-flight transform. Decision was **reset/respawn**, blocked only while `InCombat` — rejecting when in a mode was explicitly dropped.

**No caller exists yet** — the shop/NPC/UI that will invoke it hasn't been built. `npc:Destroy` now carries the same `Destory` hook (see call-site table above).

## Time: Mode2 visual state

`Time:Mode2Init` spawns a loop that bounces 3 `Highlight`s (parented to **ReplicatedStorage**) and 3 `Glitch` effect clones across the character's parts every 0.05–0.1s.

State lives on **`self.Data.Mode2FX`** (`{ active, highlights, effects }`), not in a module-level table. The previous design used `local conn = {} :: {[TimeObject]: RBXScriptConnection}` — which was wrong twice over: it held a `task.spawn` *thread* (so `conn[self]:Disconnect()` threw), and it was keyed by `self` and never cleared, so it accumulated dead element objects forever. Per-instance state needs no key at all.

`teardownMode2(self)` is **idempotent** and shared by three callers:
1. `Mode2Init`'s prologue — a re-enter (Mode2→Mode1→Mode2) must not orphan the previous run's thread and highlights.
2. The loop's own exit — covers "character gone, `Destory` never called", so highlights can't outlive the char in ReplicatedStorage.
3. `Destory` itself.

Exit condition is `while fx.active and char.Parent do`. The old `while char do` could **never** be false: `char` is a captured local that stays non-nil forever, so the loop outlived the character and then died inside `pickpart` at `math.random(1, 0)`.

Two non-obvious safety properties:

- **Flag-before-destroy is race-free without `task.cancel`.** Luau is cooperative and the loop's only yield is `task.wait` at the bottom of the body, so whenever `teardownMode2` runs the loop is necessarily parked there. It re-checks `active` the instant it wakes, *before* the body can touch the now-destroyed instances. (`task.cancel` was rejected anyway: it throws on an already-finished thread.)
- **The loop's self-teardown is ownership-checked** — `if self.Data.Mode2FX == fx then teardownMode2(self) end`. Without it, an older thread waking up after a re-entering `Mode2Init` would destroy the *new* run's visuals.

## What Destory deliberately does NOT touch

**`Time.Data.KarmaDamage` is left alone.** Its keys are opaque strings (`"PLR_123"`, `"NPC_0x…"`) with **no reverse lookup to a defender `Model`**, so `Time` cannot decrement that defender's `PendingKarma` attribute to match. Wiping the bank would strand phantom damage on the health bar with nothing ever left to pay it — and `retireKarmaBar` would never fire, because the pending total would never reach 0. `PassiveManger` owns that bookkeeping and already wipes on every loop exit (see [[concepts/combat-passive-hooks]]).

Same hazard applies to `Mode2Init`'s existing `self.Data.KarmaDamage = {}` reset — it can desync `PendingKarma` the same way if a DoT loop is mid-flight. Flagged, not changed.

## Astral: Destory

```lua
function Astral:Destory(char: Model)
	if not char then return end
	ClearTailDagger(self, char)
	Helpful.RemoveGlobalMult(char, "astral")
end
```

Safe to overlap with `Mode_Module`, which already removes `"astral"` on its two revert paths, because both halves are idempotent:
- `ClearTailDagger` nils the weld it just destroyed and guards every `FindFirstChild`.
- `Helpful.RemoveGlobalMult` ends in `mods[key] = nil` — a no-op when the key is already gone — and only early-returns when the whole `GlobalMultMods[char]` table is absent.

Note `Helpful` declares its functions as `function module.RemoveGlobalMult(...)`, not `function Helpful....`, so a grep for `function Helpful.RemoveGlobalMult` finds nothing.

## Lint note

`Template:Destory(char)` and `Time:Destory(char)` take `char` they never read, for signature parity with the siblings. That is 2 of the Element files' warnings and matches the existing idiom — every empty lifecycle stub in `_Template.lua` already warns the same way (15 of them).
