# Double Jump Stamina and IsLow Centralization

**Status:** Accepted (built)
**Date:** 2026-08-14
**Related:** [Movement Speed Scaling, AGL and Anti-Cheat](../Documentation/Movement%20Speed%20Scaling%2C%20AGL%20and%20Anti-Cheat.md) §9

## Decision

Four coupled changes, confirmed via Q&A:

1. **Air-dodge camera pitch** `AirDodgeCamUpAngle` 25° → 45°, with the camera read fresh at dodge time (`GetCamera()`) instead of the require-time capture, plus a client-only diagnostic print on every air dodge.
2. **Declarable free double-jump pool** on `MovementObj.InfoTable.DoubleJump.FreeJumps` (talents write it). Both client gate and server validator read the per-character pool.
3. **Stamina-paid air jumps** past the free pool out of combat: `DoubleJumpStaminaCost = 15`, client pre-check (`CheckStamina`), server authority + kick (`ManageStamina` in MovementServer, same pattern as Dodge).
4. **In combat, hard cap** at the free pool — no stamina-purchased jumps (validator spoof-kicks past it).
5. **IsLow + InCombat = ×0.65** on all movement speeds, centralized in `Speed.lua.GetIsLowFactor`. Trigger is `IsLow AND InCombat` (kept the old gate). All old scattered penalties removed to prevent double-stacking.

## Rationale

- **Free-jump pool as a variable** lets talents grant extra jumps without touching combat code — a single authority (`MovementObj`) shared by client logic, validator, and server.
- **Stamina cost only out of combat** keeps combat reads honest (you can't pay your way out of a pressured fight) while preserving mobility between fights. The combat cap also removes the AC complexity of stamina-checks mid-fight.
- **×0.65, not ×0.35:** the user chose "reduce **to** 65%", not "by 65%" — low health slows you meaningfully but doesn't cripple.
- **Centralization over scattering:** the factor lives in one place (`GetIsLowFactor`) and is multiplied into every getter. The old `ResetMobility` lowPenalty (0.5) and the `SprintSpeedLow`/`ExSprintSpeedLow`/`ExSprintFallbackLow` key swaps (Helpful.lua + Sprinting.lua) were the exact kind of duplication that double-stacks; all removed, low keys deleted from `Data.lua`.

## Consequences

- Dodge AC budget bound (`ExSprintFallbackSpeed × 1.5`) is deliberately **unreduced** — no change, still safe (can't false-positive).
- Old low-speed Data keys are gone; anything reading them breaks (grep confirmed zero refs post-change).
- Diagnostic print requires Studio Output filter set to "All Messages" — a silent Output window was the likely cause of the "cam/prints don't work" report.

## Verification

- `selene` all touched files: 0 errors, 0 new warnings.

## Update (2026-08-15) — free pool default, in-combat stamina, pending TODO

Changes from this session (double-jump stamina):
- `Data.lua` `DoubleJumps` default **1 → 2** (free pool; `FreeJumps` stays the talent hook).
- `DoubleJump.lua` pool gate is now **combat-only** (out-of-combat overflow passes through to the stamina gate).
- **In combat, every jump now costs stamina** too (previously hard-capped and free) — client pre-check + server `ManageStamina`, validator still spoof-kicks past the pool in combat.

TODO (COMPLETE — 2026-08-15, walked through in teaching mode):
1. **Air-dodge camera pitch is inverted** — `Dodge.lua` `math.max(0, cam.CFrame.LookVector.Y)` now tilts up when looking up; dive-fuse print fires on `LookVector.Y < 0` (pitched down). **DONE**
2. **Flow debug mute** — `Flow.lua` `Config.FlowDebug = false` gates the `[FLOW DEBUG]` monitor; `[FLOW INFO]` dodge prints deleted. `[Dodge] AIR DODGE` diagnostic still fires. **DONE**
3. **Dodge carries aligned incoming momentum** — `Data.lua` `DodgeMomentumRetention = 0.5`; `Dodge.lua` projects incoming horizontal velocity onto the dash direction and adds `retained` to both air/ground launches, passing `retained.Magnitude` via the Dodge remote (`ServerRequest` now varargs `...any`, typed in `Types.lua`). Server plausibility-gates it (kick `Speed Spoofing for Dodge Momentum`) and adds it to the `ActiveDodges` budget so no false "Dodge Speed Validation Failure". **DONE**

Selene: 0 errors across the batch.

Follow-up (2026-08-15, dodge-cancel false kick):
- **Dodge-cancel chains false-kicked** — the server plausibility gate compared client-claimed `retained` against the server's lagging `AssemblyLinearVelocity`, which underestimates velocity mid-chain (incoming legitimately includes the *previous* dodge's momentum). Fixed: bound against `MaxDodgeSpeed * 2` (covers Astral double-speed) `* DodgeMomentumRetention + 20` instead of live server speed. Legit retained max ~112 (Astral) vs gate at 140; only gross forgeries trip it now. Tradeoff: gate no longer catches mid-range budget inflation, only absurd values.
