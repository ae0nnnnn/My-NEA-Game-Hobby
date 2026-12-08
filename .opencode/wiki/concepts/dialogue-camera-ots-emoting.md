# Plan — Dialogue Camera (OTS Shot, Freeze, World-NPC Emoting)

Date: 2026-10-14
Status: planned, not built. Source: screenshot-driven design (OTS two-shot + DOF blur + dialogue box), vault discussion 2026-10-14.
Related code: `src/StarterPlayer/StarterPlayerScripts/DialogueHandler.client.lua` (Rojo-ported, ex-place), `RS.Modules.text` (typewriter + tags), `Promp_Handler` (reset-lock + respawn sweep).

## Locked decisions

- **Shot:** over-the-shoulder, player-right / NPC-left, computed ONCE at convo start from live player + NPC CFrames. Static for the conversation (no per-frame tracking). NPC wanders out of frame → shot holds until walk-away radius ends it. Tracking shot is a later milestone, not this one.
- **Align loop DELETED:** `AlignNPCToPLR` + `StoredCframe` position restore + `AlginConnection` teardown all go (~40 lines). Camera reads live CFrames; nothing ever rotates or repositions a live NPC. The restore was harmless for posed dummies and violence against wandering ones.
- **Blur:** `DepthOfFieldEffect` in Lighting on start (far blur, faces sharp), off on end. Created on first use if absent from the place.
- **Restore paths (non-negotiable v1):** normal end + walk-away + reset-mid-convo. A stuck `Scriptable` camera reads as "game broken," not "camera bug." `CharacterAdded` sweeps (both handlers) restore camera state alongside subtitles/reset-button.
- **Player freeze:** `WalkSpeed` + `JumpHeight` to 0 + movement-key sink, restored on every exit path. Cosmetic-only: world stays live (frozen players can still be hit; NPCs keep simming). True safe-zones are a separate server decision.
- **World-NPC idles + `<emotion>`:** client-local playback on the live model (`Params.ViewportModel` — no new plumbing). Idle on start, emotion track per tag, back to idle after; stop local tracks on end (server anims continue underneath). Same locality as camera + UI: your cinematic, your screen, no replication.
- **V1-crude accepted:** fixed shoulder offset, no wall-collision handling (back-to-wall convos may clip). Collision pull-in is the follow-up, not this build.
- **MainFrame slide-in (locked 2026-10-14):** root frame rests off-screen (below), tweens up on open, tweens back down on end. `UI.Enabled` stays the master switch; position is presentation. Teardown sets both — a reset mid-tween can't strand a half-raised frame (joins the sweep list).
- **Viewport "get up" (locked 2026-10-14):** dummy rises in on every open, then settles to idle. Asset assumed with idle/emotions (same folder). Open choreography: tween + get-up + idle; sweep kills all three legs on fast reset.

## Open questions (resolved 2026-10-14)

1. ~~Emotion assets~~ — RESOLVED: emotions live where idle lives (same Animations set, `<emotion>` name → animation). Hook reads the same folder, no new asset pipeline.
2. ~~NPC live vs held~~ — RESOLVED: dialogue NPCs are dumb (no brains), out of scope by definition. Combat NPC with dialogue = dupe a brain on normally (future, separate). No brain-pause state in this build.

## Build order

1. Camera save → Scriptable OTS tween + DOF on/off.
2. All three restore paths + respawn-sweep coverage.
3. Player freeze + restore.
4. Align-loop deletion + static-shot computation.
5. Idle/emotion local playback + `<emotion>` tag hook (assets resolved: same folder as idle).
6. Playtest: start/end/walk-away/reset-mid-convo × camera restore; frozen movement; emotion swap; back-to-wall clipping noted.

## Risks

- Local-track layering over server anims can double-play idles — verify on first emotion test.
- Missed exit path = cam-locked player. Test matrix above is mandatory, not aspirational.

## Advanced (not needed now): single-tree architecture

Verified 2026-10-14 against `DialogueHandler` implementation. One tree per NPC beats split trees:

- **Condition-gated paths/responses** — `CheckForCondition` runs leaf `ModuleScript.Run()` live per visit vs `Priority`. Trees change with game state, no splitting. Constraint: conditions must be LEAVES (connected conditions are silently ignored — no warning).
- **Root variant selector** — nothing executes the root itself; variant logic lives in a pass-through command node wired as root's output. "Script on the root tree," not "in" it.
- **Locks are latches, not gates** — `ToggleLock` flips permanently until flipped back. One-shot doors (quest progress, first-talk), never "show X while Y" (that's conditions' job).
- **Traversal is client-local** — client flips don't replicate, so players never stomp each other. The real constraint is server blindness: persist/progress state must live server-side.
- **Player data** — fetch ONCE at `OnEvent` (level, quest flags, gold), cache for the conversation; conditions read the cache. Per-visit `InvokeServer` compounds badly. Failed fetch degrades to branch-hidden, never bricks the convo.
- **Server validates every granting remote** — `FireEvents` lets traversal fire server remotes (rewards, quest advances). Client-invoked = exploiter candy without server-side validation. Non-negotiable when rewards exist.
