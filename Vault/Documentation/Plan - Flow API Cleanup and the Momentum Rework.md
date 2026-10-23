# Plan — Flow API cleanup and the momentum rework

Date: 2026-10-19
Status: planned, first piece landed (`GetFlowSpeeds`)
Source docs: Vault/Documentation/Plan - DMC Style Meter, Speed Rebalance and Stamina Economy.md

## The verdict: nothing needs deleting

A read-only audit (Luna) found seven flow APIs with zero callers:

| API | What it does | Who needs it |
|---|---|---|
| `OnLanding` | stores the landing velocity into `flow.StoredVelocity` (scaled by `LandingMomentumRetention`), temporarily boosts `flow.CurrentSpeed`, and restores the sprint after `LandingGracePeriod` | **ground bounces, edge springs, vaults, slide-dash chaining** |
| `ApplyStoredMomentum` | applies `flow.StoredVelocity` to the character (additive or absolute) | **slide-dash chaining, grapples, vaults** |
| `GetFlowBonus` | getter for the chain bonus | **swings** (and any action that snapshots the flow) |
| `ResetChain` | resets `ChainCount` / `FlowBonus` | the chain expiry for **combo mechanics** |
| `SetTargetSpeed` | sets `flow.TargetSpeed` | the structural fix (below) |
| `SetLocked` | sets `flow.IsTransitioning` | the structural fix (below) |
| `ClearIntent` | clears the sprint intent | the sprint-cancel path |

Every one of them maps onto a planned mechanic. They are **scaffolding, not dead code** —
so the task is to wire them, not to remove them.

## The structural problem behind half of them

The flow heartbeat only writes `hum.WalkSpeed` when `flow.IsTransitioning` is false, so
during any transition the action module is the sole owner of the speed. Six of eight
actions therefore own their speed and **snapshot the flow once at entry**, which means
the flow's momentum ramp and `FlowBonus` never reach them:

| Action | Speed source | Consequence |
|---|---|---|
| Sprint / EX-sprint | flow, but also hard-writes `hum.WalkSpeed` and snaps `flow.CurrentSpeed` | two owners, one state |
| Crouch | flow target is the **raw** `CrouchSpeed`; the module writes the AGL-scaled getter | two different numbers for one state; `flow.TargetSpeed` stays unscaled |
| Slide | own (BodyVelocity) | `OnSlideEnd` does not restore `flow.TargetSpeed` / `BaseSpeed` |
| Dodge | own; `speedFactor` reads `flow.CurrentSpeed` **once at entry** | dead the moment the target moves; the live re-derive also *skips* dodge-like states |
| Dive | own, same one-shot snapshot | still hardcodes the `1.6` sprint factor that `Dodge.lua` now exports as `MAX_SPEED_FACTOR` (drift) |
| Wallrun | own; `WallrunSpeed` snapshotted at entry, then mutated by the corner carry | the flow's wall-run momentum ramp and `FlowBonus` **never reach the speed** |
| Double jump | own | flow only takes the chain/momentum credit |
| Resting | none | never enters the flow at all |

## The order of work

1. **Give the flow a live speed getter** — `FlowManager.GetFlowSpeeds` (landed
   2026-10-19). It computes the same final/clamped speed the heartbeat does, so
   actions can read the flow *now* instead of snapshotting the target at entry.
   The heartbeat now calls it, so there is one implementation of the maths.
2. **`SetTargetSpeed` + `SetLocked`** — the structural fix: an action that owns its
   speed sets the flow's target and locks the flow, instead of writing
   `hum.WalkSpeed` behind the flow's back. Start with the wallrun (the momentum
   ramp is most valuable there) and work outward to the dodge, the dive, the slide
   and crouch.
3. **`OnLanding` + `ApplyStoredMomentum`** — the landing-momentum pipeline. This is
   the keystone for four planned mechanics (ground bounces, edge springs, vaults,
   slide-dash chaining) and it needs `StoreVelocity` (already live) to be the
   writer and `ApplyStoredMomentum` to be the reader.
4. **`GetFlowBonus` + `ResetChain` + `ClearIntent`** — the chain and intent
   bookkeeping for the combo mechanics (swings, dodge cancelling).

## Planned mechanics this serves

Done: momentum, classic wall run, wall run change-over, standard sprint, boosted
sprint, double jump (nearly), dodge cancelling, dives.
Outstanding: slide-dash chaining, swings, vaults, edge springs, wall bounces,
ground bounces, grapples.
