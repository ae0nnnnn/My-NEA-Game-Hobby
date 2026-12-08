---
title: Astral double-dodge charge bank
tags: [astral, dodge, movement, anti-cheat, cooldown, charges, mode2]
sourceRefs:
  - /home/aeon/.opencode/plan/astral-zigzag-dodge.md
  - src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge.lua
  - src/ReplicatedStorage/Modules/Skills/Movesets/Astral/Ultils.lua
  - src/ReplicatedStorage/Modules/Skills/Movesets/Astral/init.lua
  - src/ServerStorage/Modules/Movement/MovementValidator.lua
  - src/ReplicatedStorage/Modules/Movement/Data.lua
lastReviewed: 2026-11-12
---

# Astral double-dodge charge bank

User spec (2026-11-12): "give Astral two back to back dodges without a cooldown
(So second dodge triggers the cooldown and dodge cancel would only refresh one
dodge)". Every Astral Mode2 dodge — ground, air, spot — draws from ONE shared
bank sized `Ut.CONFIG.DodgeCharges = 2` (moveset config, never
`Movement/Data.lua` — plan A3 lock).

## Model

```
2 banked → dodge #1 free → dodge #2 free → #2's Stop() stamps Data.DodgeCooldown
(0.55) → expiry refills BOTH charges; DodgeCancel refunds exactly 1 (clamped)
```

The fixed cooldown only bites when the bank is empty, so in practice the *second*
dodge is what arms it. The bank is the bound, not the timer: an honest client
cannot chain iframe windows back-to-back past the two charges.

## Client gate (Dodge.lua)

- `AstralDodgeCharges(char)` — nil unless `Element == "Astral"` + `Mode2`, reads
  `Astral.DodgeCharges` (≥ 1, floored) via `ClientSkillMasterController.GetMoveset`.
  Nil selects the original single-cooldown path, byte-for-byte unchanged.
- **Entry gate** in `Dodge.Dodge`: lazy-init the per-object `DodgeCharges[MObj]`
  bank; refill to full when the bank is partial and `DodgeCoolDowns[MObj]` has
  aged past `DodgeCooldown`; `have <= 0` → reject. A surviving charge bypasses
  the fixed cooldown entirely.
- **Spend at commit only** (`chargeToConsume` set at the gate, decremented when
  `IsActing.Dodging = true`) — early returns between gate and commit (stamina,
  attributes, zero-direction air) never consume.
- **`Stop()` always stamps**, so the refill timer naturally arms on the second
  dodge's stop; expiry restores both charges.
- **`StopGens` ownership token**: each committed dodge claims `myGen` at entry
  and bumps it only at `MovementObj.InfoTable.Dodge.Stop = Stop`. A stale Stop
  (gen mismatch — e.g. the old dodge's scheduled `stopDur` task firing after a
  cancel-then-redodge) tears down ONLY its own animation/mover/aligner
  (track ops pcall'd — instances may already be dead) plus refreshes the
  cooldown stamp, and leaves shared state alone: flags, intent, flow, camera,
  `InfoTable` connections, wall chain, glide keeper. The `budgetWindow` task is
  gen-guarded too, so a superseded dodge never clears the newer one's flag.
- **`DodgeCancel`**: refunds exactly 1 charge (clamped to bank size) and must
  NOT zero `DodgeCoolDowns` for Astral — zeroing would age the stamp out
  instantly and refill BOTH charges, i.e. refresh two dodges. Non-Astral keeps
  the original `DodgeCoolDowns[MObj] = 0`.

## Server mirror (MovementValidator.lua)

- `AstralDodgeCharges(char)` again, this time a **pcall'd direct require** of
  `RS.Modules.Skills.Movesets.Astral` (a broken/absent moveset degrades to the
  classic fixed rate, never errors the validator).
- **Rate block**: for Astral the fixed `RATES.Dodge` (0.55) spacing is replaced
  by `state.dodgeCharges` — a charge available = free (spacing bypassed),
  empty bank = `"rate"` (never a kick). Lazy refill when the last **accepted**
  dodge ages past `Data.DodgeCooldown`. The server stamps at *accept* while the
  client stamps at *Stop*, so the server can refill up to a stop earlier —
  acceptable: the client gate binds honest play, the server bound exists to stop
  chargeless iframe chaining.
- **Spend on accept**: `state._astralDodgeCharge` is set by the rate gate and
  cleared when the accepted dodge decrements `state.dodgeCharges` — rejected
  attempts never consume. Accepted `DodgeCancel` refunds `+1` clamped to max.
- **`CheckAction` Dodge branch**: while the mirror still says dodging, Astral
  returns `"rate"` instead of `"spoof"` — the frame/RTT race on the second
  charge must never kick an honest player. Every other element keeps the classic
  provable `"spoof"`.

## Rules touched

- No `Object:Method` added → no `ClientTypes.lua` / `ServerTypes.lua` entries.
- No Astral config in `Movement/Data.lua` (`RATES.Dodge` still reads
  `Data.DodgeCooldown`, doubling as the non-Astral spacing AND the astral refill
  window).
- selene: 0 errors on Dodge.lua + MovementValidator.lua (pre-existing warnings
  tolerated).

## See also

- [[concepts/astral-zigzag-dodge]] — the feature this bank serves
