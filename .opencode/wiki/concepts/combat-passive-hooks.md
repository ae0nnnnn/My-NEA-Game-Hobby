---
title: Combat passive hooks (PassiveManger)
tags: [combat, passives, skills, require-cycle, crit, karma]
sourceRefs:
  - src/ServerStorage/Modules/Combat/PassiveManger.lua
  - src/ServerStorage/Modules/Other/Helpful.lua
  - src/ServerStorage/Modules/Combat/SkillMasterController/WPN/SlashStorm.lua
  - src/ServerStorage/Modules/Dictionaries/SkillInfo.lua
  - src/StarterGui/HealthBar/HealthbarScript.client.lua
  - src/ServerStorage/Modules/HitService.lua
  - src/ServerStorage/Modules/Element/Time.lua
lastReviewed: 2026-11-02
---

# Combat passive hooks (PassiveManger)

Built 2026-11-02. Two hook altitudes, chosen deliberately:

- **Defence hooks LOW** — `PassiveManger.DefensivePassive(attackerChar, defenderChar, result, _incomingDamage, _intent)` fires inside `Helpful.CheckForStatus` (`if stop then`, post-cascade, pre-armour). Every attacker path (M1 via `HitService`, SlashStorm, future skills) resolves defence through that one function, so no skill file can forget to call it. Result is allowlist-filtered: `Parried | Hypr-Parried | Blocked | GuardBroken | Dodged` — `BlockModule` also yields `"WasHit"` (posture overcap) and `"Missed"` (nil-guard), which are not defence successes. Caveat: Multi skills fire this per 0.1s tick — rate-limit procs with `allowProc(defenderChar, intent, interval)`.
- **Landing hooks HIGH** — `PassiveManger.OnSkillLanded(attackerObj, defenderObj, damage, skill)` is called by each skill's `OnHit` *instead of* `Helpful.DamageDealer`. Skills bypass `HitService` entirely, so no shared choke point exists for the damage side.

## Return contract (both landing hooks)

`(finalDamage, isCrit, damageAlreadydealt, hitConnected)`:

- Caller applies damage only when `damageAlreadydealt == false` (passives may convert damage: Time dodge nulls it, Karma turns it into additional damage over time).
- `hitConnected` is false **only** when the defender negated the hit (Time dodge). Damage deferral (Karma) keeps it true. `HitService` gates the M1 resource refunds (`+10% stam / +9% mana / −5% MF`) on `hitConnected`, not on `damageAlreadydealt` — otherwise Karma hits would lose their refunds. Skills have no refunds to gate, but they **do** consume it for hit feedback: `SlashStorm.OnHit` suppresses its blood VFX *and* impact sound when `hitConnected` is false, because `PlayDodgerAnim` has already fired the dodge reaction on the defender — blood on a whiff reads as a hit that never landed. (Destructure all four: `local dmg, isCrit, already, hitConnected = ...` — taking only three silently drops the gate.)

## Shared core

`landedCore(attackerObj, defenderObj, damage, STAT_POINTS, opts)` is the single element/crit body for both M1 and skills (`opts = { canCrit, procInterval, skill, hitType }`). `M1LandedPassive` is a thin wrapper (`canCrit = true`); do not fork the Time/Astral maths into a second copy.

## SkillInfo contract

- `CanCrit` — opt-in per skill; **nil reads as false**. SlashStorm ships `false` (up to 40 hits per target per cast).
- `ProcInterval` — element-proc gate for Multi hits (Time attacker Karma application only, 0.4s). Dodge side is NOT gated (multi-hit dodges are free).
- `HitType = "Multi"` — drives NPC defence (`DefensiveReact` re-rolls) and Time defender behaviour: `"Multi"` = free negate (no charge cost), nil/`"Single"` = consume charges.

## Require-cycle rules (load-bearing)

Triangle: `BlockModule → PassiveManger → Helpful`. Therefore `Helpful` lazy-requires `PassiveManger` (local `Passive()`, same pattern as `BlockingModule()`), and `PassiveManger` must **never** top-level-require `Objects.plr`/`Objects.npc` (`npc → HitService → PassiveManger` is a known cycle) — callers resolve combat objects at the call site. New top-level requires in `PassiveManger` must be pure: `StatFormulas`, `SkillInfo` qualify; `IntentService` is safe for `Helpful` (requires nothing at load, pcall-requires `Objects.plr` lazily).

## Time Element changes (2026-11-02 rework)

**Defender (Mode2):**
- Multi hits (`HitType = "Multi"`, e.g. SlashStorm): FREE negate — all ticks negated, **no dodge charge consumed**.
- Single hits (M1, single-hit skills): consume 1 dodge charge per hit (old behavior).

**Dodge anim** — `PlayDodgerAnim(dodgerChar, dodgeCount)` (PassiveManger) plays a random `RS.Animations.Weapons.TwinSpears.Dodge.Dodge1..4` on the **char that got hit**, never the one that swung, plus a `VFX "AfterImage"` — the same shape as `HitService.Normal_Hitbox`'s `defenderDodges` block. It stops/destroys any playing `Dodge%d+` track first, so negates cancel rather than overlap (the anims are a frame long, so kill-and-repick is safe even at SlashStorm's 0.1s tick). Gated on `dodgeCount > 0`: no charges held = no anim, though the negate itself still fires (multi negation is ungated by design). Callers pass `opts.skill` as their gate — **M1s are deliberately excluded** because `HitService.Normal_Hitbox` already animates them there; firing both would restart the same track and double the AfterImage.

**Attacker (Mode2):**
- NEW KARMA SYSTEM: attacks land **normally** (instant damage dealt). `KarmaDamage` accumulates as **additional** damage: `floor(MultipliedDamage * (1 + Karma/50))` (max 2x at 50 Karma). Stored per-defender on `Element.Data.KarmaDamage[defenderKey]`.
- One loop per defender burns `KarmaDamage` at `min(3, currentKarmaDmg)/tick` while `Karma > 0`. Same tickRates by Karma stage (3/2/1).
- If defender's Karma reaches 0, **all KarmaDamage wipes** and loop ends. Next hit restarts accumulation.
- `ProcInterval` (0.4s on SlashStorm) gates **Karma application only** (not dodge).

## Decisions

1. **Momentum**: `OnSkillLanded` tags both ways (`CombatTagService.TagCombat`) but fires **no** `MovementEvent "HitLanded"` remote — that remote mints client flow; 0.1s ticks would farm it. Attribute = tag's job, flow number = targeted remote's.
2. **M1-only resources**: the `+10% stam / +9% mana / −5% MF` refunds live in `HitService`, outside `landedCore` — per-tick refunds off a held skill would be infinite stamina (and refunding mana on skill land encourages range-mage spam).
3. **Crit**: M1 always; skills need `CanCrit = true`. `CritTest` attribute overrides both (debug wins).
4. **Health bar**: `karmaBar` mirrors `healthPercent`; the `Karma` attribute only picks tween speed. `HealthbarScript` now listens on `GetAttributeChangedSignal("Karma")` (rebound on respawn) instead of relying on `HealthChanged`/`UI_Update` — no per-skill `UI_Update` fire needed.
5. **Skill object resolution**: skill `OnHit` must resolve PLR objects via lazy `require(SSModules.Objects.plr)` + `GetPLRFromPlayer` (HitService shape) — a raw `Player` instance lacks `.Element`/stat fields and would silently skip all element passives while damage lands.

## Health bar — projected vs live (2026-11-02)

Two bars, two different numbers (`HealthbarScript.client.lua`):

- **Health bar = projected** = `(Humanoid.Health − PendingKarma) / MaxHealth` — where health lands once all pending Karma damage is dealt. **Flat across a Karma tick** (health −3 and pending −3 cancel), moves only on raw damage.
- **Karma bar = live** = `Humanoid.Health / MaxHealth` — the decaying value itself; sits at or above the health bar and converges on it as pending drains. Slow tween (`tweenSlow`) while pending > 0, fast otherwise.

`PendingKarma` is an **attribute written only by `PassiveManger.bumpPendingKarma(defenderChar, delta)`**, not `UI_Update`. Reason: the decay ticks live inside `landedCore`'s loop and never pass through `HitService`, so a remote fired there would not cover them. The attribute is the **sum across every attacker** on that defender (each attacker keeps its own slice in `Element.Data.KarmaDamage[defenderKey]` for the future Mode2-R detonation). Mutated at exactly three points: bank on accumulate (+), each loop tick (−), loop-exit wipe (−remaining). Read-modify-write with no yield between, so it cannot interleave; a respawn builds a fresh Model so a new life starts at 0 (also reset explicitly beside `Karma = 0` in `plr`/`npc`/`Brain`).

Loop-end animation: when `PendingKarma` transitions >0 → 0, `retireKarmaBar()` fades the karma bar to transparency 1, waits for the fade *and* the size tween to settle, snaps `karmaBar.Size = healthBar.Size`, then fades back in — so the size correction is never seen as a moving edge. That transition is detected only by the `PendingKarma` listener, because a wipe clears the bank with **no health change**.

**Wipe rule enforced on every loop exit**, not just the bottom of the loop: the original in-loop check missed the top-of-loop `break` (Karma hitting 0, or the target dying), which left a live bank that would be burned against the defender's *next* life — Karma resets to 0 on spawn, so the leftover would still fire on the first hit after. The wipe now runs after the `pcall`, so it also covers a mid-loop error.

## Related

- Karma system rework + `KarmaDamage` table: see quirk "Karma system REWORK 2026-11-02".
- Fixed same session: `SlashStorm.OnHit` passed `weaponData.BlockDmg` as `CheckForStatus`'s `blockingDamage` (typo — posture stat fed chip maths); damage is now computed before the status check and passed as the real damage, matching `HitService`.