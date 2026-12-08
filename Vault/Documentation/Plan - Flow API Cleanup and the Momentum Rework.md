# Plan — Flow API cleanup and the momentum rework

Date: 2026-10-19
Status: wired 2026-10-26 — all four steps in code (playtest pending; see "Landed")
Source docs: Vault/Documentation/Plan - DMC Style Meter, Speed Rebalance and Stamina Economy.md

## The verdict: nothing needs deleting

A read-only audit (Luna) found seven flow APIs with zero callers:

| API | What it does | Who needs it |
|---|---|---|
| `OnLanding` | stores the landing velocity into `flow.StoredVelocity` (scaled by `LandingMomentumRetention`), temporarily boosts `flow.CurrentSpeed`, and restores the sprint after `LandingGracePeriod` | **ground bounces, edge springs, vaults, slide-dash chaining** |
| `ApplyStoredMomentum` | applies `flow.StoredVelocity` to the character (additive or absolute) | **slide-dash chaining, grapples, vaults** |
| `GetFlowBonus` | getter for the chain bonus | **swings** — wired server-side via `Helpful.GetCharFlowBonus` (players: client-synced store; NPCs: their server Flow). This client getter keeps zero callers until a client combo consumer exists |
| `ResetChain` | resets `ChainCount` **only** — `FlowBonus` is deliberately never snapped (FlowBonusDecay glides it home; a hard snap drops earned speed in one frame) | chain expiry, wired in the heartbeat; a future combo wipe can zero `flow.FlowBonus` itself |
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
sprint, double jump (nearly), dodge cancelling, dives, **wall bounces** (built and
chain-wired via `OnMechanicJump` — this row was stale), **landing momentum**
(`OnLanding` live), **flow-scaled wallrun / dodge / dive**, **swing chain bonus**.
Outstanding: slide-dash chaining, vaults, edge springs, ground bounces, grapples —
all of them read `ApplyStoredMomentum`, whose writers (`StoreVelocity` + `OnLanding`)
are live and waiting.

## Landed 2026-10-26 — all four steps wired

**Step 2 (structural).** `OnWallRunStart` feeds the run's entry speed through
`SetTargetSpeed` and pins `BaseSpeed`/`CurrentSpeed` to it. `OnWallRunEnd` and
`OnSlideEnd` hand the target back state-aware (EX/sprint/walk getter;
`CurrentSpeed` is left to the grounded lerp, never snapped). `OnCrouchStart`
uses the AGL-scaled `CrouchSpeed` getter instead of the raw knob. The
heartbeat's mobility flip re-derive is guarded out during a wallrun — the run's
target IS its entry speed, a flip must not stomp it with a walk getter. The
wallrun loop scales its base by the flow's live speed:
`runSpeed = liveSpeed * (runSpeed / entrySpeed)` — composes with corner carry,
the wrap's `speedOverride` and `hugVelocity`, and reduces byte-for-byte to the
old speed at zero bonus/momentum/global. Dodge and Dive read `GetFlowSpeeds`
(clamped) for `speedFactor` at entry instead of raw `CurrentSpeed`; Dive's
ceiling now comes from `Dodge.MAX_SPEED_FACTOR` (the hardcoded 1.6 twin is
gone).

**Step 3 (landing pipeline).** `OnLanding` is called from Animate's `Landed`
handler — after the dive teardown, so a dive's killed velocity is what the flow
stores (storing the pre-zero fall would arm a railgun for any future
`ApplyStoredMomentum` consumer). The sprint-restore callback mirrors Wallrun's.
`ApplyStoredMomentum` stays consumer-pending: every writer is live, the readers
are the outstanding mechanics above.

**Step 4 (chain/intent).** `ClearIntent` lives in
`Sprinting.ForceStopAllSprinting` — every deliberate stop (W-release via
`NormalToggle`, server `StopSprint`, EX-reject, NPC brain) kills the 0.35s
restore intent, so an action ending inside that window can no longer
ghost-sprint. Chain expiry runs in the heartbeat: `ChainExpiry = 1.5` (the same
window `OnMechanicJump` increments against) calls `ResetChain`, which now
zeroes only `ChainCount`. Swings snapshot the chain bonus at windup:
`attackSpeed *= HelpfullModule.GetCharFlowBonus(char)` in CombatHelper —
players read the client-synced `FlowUpdate` store, NPCs their server Flow.

**Playtest-sensitive (watch these):** swing speed scales up to ×1.3 while
chained; dodge/dive/wallrun speed now scales with momentum fill (standing dodge
with a full pool ≈1.43× at base AGL, capped 1.6); fast landings boost
`CurrentSpeed` up to 1.5×base with a sprint restore 0.2s later. Zero-bonus,
empty-pool values are numerically unchanged from the old reads.
