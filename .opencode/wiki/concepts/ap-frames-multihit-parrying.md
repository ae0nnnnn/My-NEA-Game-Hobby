# AP Frames — Multihit Parrying

> **Status:** Implemented and verified.
> **Test bed:** `SlashStorm` (WPN skill, `ParryInterupt = false`) + `SlashStormSpammer` NPC (brain: `src/ServerStorage/Brains/SlashStormSpammer.server.lua`, registered in `NPC_Info.lua`).

## The Problem

After a successful regular parry, `Parrying` is set false (`BlockModule.lua:319`) and `ParryCD.Reg` is reset to nil (`Parrying.lua:104`) — so mashing parry already works cooldown-wise. The real gap: hit 2 of a multihit arrives *after* the parry window closes with nothing to catch it.

## Design (Confirmed)

- **AP frames** = 0.2s window armed only after a *successful regular parry*.
- Only another raw parry that lands a regular parry re-arms them — **AP auto-parries never refresh the window**.
- During AP frames, all parryable attacks are **auto-parried**:
  - Hit damage is negated.
  - Attacker is **not** interrupted (storm keeps going).
  - Parrier's `Blocking` attribute is drained by a flat **5** per auto-parry.
- If a multihit outlasts the 0.125s window, the player re-parries (mashes). Landing a regular parry reboots AP frames and the cycle continues.
- **Scope: standard parries only. HyprParry is untouched** — keeps current behavior and check priority (Hypr resolves first). Hypr will only be armed on "clunky" moves in the future; it's only on M1s right now for debugging. This means the AP chain currently won't start while Hypr is armed (first hit of a storm becomes a Hypr parry) — that resolves itself once Hypr is scoped to clunky moves. **No Hypr changes needed.**

## ParryInterupt Flag

Added to the skills info dictionary (`SkillInfo.lua`), per skill entry:

```lua
Mode1 = { Name = "", Type = "Heavy", ParryInterupt = true }
```

- `true` (default): parry shuts the skill down — current behavior (attacker stunned, anims stopped).
- `false`: the skill survives parries — a regular parry negates that hit and drains Blocking as normal, but the attacker is **not** stopped/stunned, so the defender relies on AP frames + mashing. Example: a slash storm.

## Implementation Plan

### Check order (in `CheckForStatus`)
`HyprParry` → Reg `Parrying` → **AP frames** → Blocking → Dodge

### File changes

| File | Change |
|------|--------|
| `SkillInfo.lua` | Add `ParryInterupt = true` to every entry in `Elements`. Real multihit skills set `false`. `ResolveIntentType` only reads `Type` — no breakage. |
| `CombatData.lua` | Add `CombatData.APFrames = {}` keyed by identifier (`[id] = tick() expiry`). Auto-cleaned by `ClearForPlayer`. |
| `Helpful.lua` → `CheckForStatus` | Add `skillData` as 10th param. New AP check between regular-Parrying and Blocking. If `CheckForParrying` and `APFrames[defenderId]` is still in the future → `BlockingModule.APParrying(...)`. Forward `skillData` into `Parrying`. |
| `BlockModule.lua` | New `APParrying(char, eChar, hitPos, npc)`: negates hit (returns `"Parried"` so no damage), **no** `stopAnims`/stun/GotParried on attacker, `eChar.Blocking = math.max(0, eChar.Blocking - 5)`, existing Parry VFX/sound, never refreshes `APFrames`. Modify `Parrying(...)`: on success arm `APFrames[identifier] = tick() + 0.125`; if `skillData.ParryInterupt == false`, skip attacker-side `stopAnims` + `StunHandler.Stun` + GotParried anim (defender reaction, Blocking drain, VFX stay). |
| `HitService.lua` | `Normal_Hitbox` / `Blink_Hitbox` swap the bare `...` for explicit `hitAnim, skillData`, forwarded to `CheckForStatus`. Existing `CombatHelper.lua` callers untouched (nil default = `ParryInterupt = true`). |
| `Parrying.lua` | No changes. |

### Re-arming rule
AP frames arm/refresh on a successful **regular** parry only. Whiffed parries don't arm them. AP auto-parries never refresh them.

### Known notes
- A regular parry already kills the M1 combo / Blink (`ParryInterupt = true` default) — AP frames are what makes a `ParryInterupt = false` multihit skill survivable. Player hits land / M1 gets parried exactly as before.
- AP parries when `Blocking` hits 0: clamped to 0 (same as regular parry). No guard break — that only fires at `Blocking >= 100` from blocking.

## Implementation Notes (vs. this plan)

### Deviations from the plan above
- **Intent-based `ParryInterupt` resolution, not `skillData` threading.** The `skillData` 10th param into `CheckForStatus` (and the `HitService.lua` row) was dropped. `Parrying` reads the attacker's intent at parry time via `IntentService.GetIntent(char, npc)` and resolves it through `SkillInfo.getSkill`. `HitService` is unchanged — both hitboxes already pass `CheckForParrying = true` and gate all damage on `stop`. M1 (`Swing`) / `Blink` intents resolve to nil → `ParryInterupt = true` → current behavior.
- **NPC attackers needed an intent fix (bug found during implementation).** `Parrying` is reached with the *defender's* npc threaded through, so `GetIntent` for an NPC attacker returned nil and the storm was still killed on the first parry. `IntentService.SetIntent` now mirrors intent onto `char:SetAttribute("Intent", ...)` and `GetIntent` falls back to that attribute when the combat object can't be resolved.
- **`checkForHyprParry = false` on `SlashStorm` hits.** Hypr is untouched globally, but the storm ships with the Hypr check disabled on its hits (user call) — so it already behaves like a "clunky" move instead of waiting for Hypr to be re-scoped.

### Post-implementation bug: stale `HyprParry` flag
`ParryAttempt` arms `HyprParry = true` together with `Parrying` on the same parry tap (`Parrying.lua:51,59`). On a successful regular parry the parry anim is stopped early, so the `HyprParryOver` marker never fires and the `Ended` handler's success branch never clears it — leaving `HyprParry` stuck `true`. Consequences: the next `ParryAttempt` bails (`Parrying.lua:41` — parry lockout), and the next hit with `checkForHyprParry = true` triggers an unintended Hypr-parry. Fix: `Parrying` and `APParrying` both clear `eChar.HyprParry` when a parry is consumed (`BlockModule.lua`).

### Verification checklist (Studio)
1. Parry hit 1 of the storm → NPC is NOT stunned, storm keeps going, AP frames arm.
2. Hits inside the 0.125s window → auto-parried, `Blocking - 5` each, attacker never interrupted.
3. Window expires → hits land normally (mash a raw parry to reboot the window).
4. `Blocking` at 0 during AP → clamped to 0, no guard break.
5. Parry an M1 → attacker still stunned (interrupt behavior unchanged).
6. After a parry that armed Hypr + AP frames, the next `ParryAttempt` is accepted (no parry lockout).
