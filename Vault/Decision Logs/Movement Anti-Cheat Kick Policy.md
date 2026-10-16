# Decision: Movement Anti-Cheat Kick Policy

## Date
2026-08-14

## Context
The server-side `MovementValidator` was built to reject client-fired movement exploits without replicating the client's whole movement simulation. It mirrored authoritative humanoid state (air/ground) and `MovementObj.IsActing` flags, and escalated every "provable" failure to a kick.

Playtesting immediately produced **two false kicks** on legitimate play:
1. `WallRunJump` — kicked on every wall run jump. Root cause: the client fired `WallRunEnd` (teardown) before `WallRunJump`, so the server mirror was always false when the jump arrived. Deterministic, not mode-specific.
2. `SprintStart` — kicked while double-tapping W in the air. Root cause: the client legitimately starts sprinting airborne (`Sprinting.CanSprint` has no grounded gate), and client/server landing state diverges under latency.

Both kicks came from **airborne/grounded heuristic checks** — mirrored state that is inherently racy between client and server in a client-driven movement game.

## Decision
The validator only kicks for **provable hard constraints**; every airborne/grounded heuristic and mirror-consistency failure is downgraded to `blocked` (silently dropped, no kick):

**Kick (spoof) remains only for:**
- `DoubleJump` usage exceeding `Data.DoubleJumps` (hard count; the server resets ≥ the client resets, so legitimate play cannot trip it)
- `FlowUpdate` value outside `[1.0, MaxFlowBonus + 0.01]` (hard value bound)
- `Dodge` while the dodge mirror is still active (unreachable legitimately — 0.55s client cooldown vs 0.25s mirror window; the rate limiter drops fast spam first)

**Downgraded spoof → blocked:**
- `SprintStart` grounded check — removed entirely (airborne sprint start is legitimate client behavior)
- `WallRunStart` airborne mismatch
- `WallRunJump` mirror + airborne mismatch (the boost is fully client-side; the mirror is consistency-only)
- `DoubleJump` airborne mismatch (count remains the hard gate)
- `LedgeHold` airborne mismatch
- `DodgeCancel` mirror mismatch

## Rationale
- False kicks are the worst failure mode for a movement game — a single bad heuristic check turns a legit tech into a ban.
- In a client-driven movement system the server cannot *prove* an airborne/grounded mismatch is a cheat; it is indistinguishable from latency, buffered input, or client/server state divergence.
- The remaining kick conditions are value/count constraints where "legitimately impossible" is actually provable.
- Wall-run-jump / dodge exploits are client-side effects anyway; the server mirrors them for consistency, not authority.

## Consequences
- The validator is now effectively a **silent consistency filter + hard-constraint gate** rather than an exploit-ban tool.
- No movement-state divergence can produce a kick; rate abuse, state conflicts, and mirror mismatches are dropped.
- `WALLRUN_JUMP_GRACE`, `lastWallRunEndAt`, `WasRecentlyGrounded`, `GROUND_GRACE`, and `lastGroundedAt` became dead code and were removed.
- A genuine cheat that spams actions gets dropped, not kicked — acceptable trade for zero false kicks. If real exploits are later found, new hard-constraint checks should be added in the same "provable only" style.
