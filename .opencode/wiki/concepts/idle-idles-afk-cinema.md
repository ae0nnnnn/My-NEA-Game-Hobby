# Plan — Idle Idles (AFK Cinema)

Date: 2026-10-14
Status: planned, not built. Source: vault discussion 2026-10-14.
Related: validator timestamps (`MovementValidator` per-action `lastAction`), `WeaponStats` (fallback home), element modules (server-side owners).

## Concept

30s without game input → staged AFK cinematic: letterbox bars (straight, non-angled) tween down → FOV tighten → transition anim → secondary idle loop. Any input, damage, stun, or death exits fast (~0.2–0.3s).

## Locked decisions

- **Server owns state, client owns presentation.** Server: idle detection, element/class resolution, anim playback (server-played anims replicate — everyone sees it), prop lifecycle, cancel. Client: FOV + bars + transition playback only, driven by `IdleIdleStart/Stop` remotes to that client.
- **Idle detection with zero new traffic:** validator per-action timestamps + slow position poll. No actions + static position for 30s = AFK. Chat typing doesn't count. Suppressed while `InCombat`, dialogue active, or dead.
- **Element-owned cinema:** one function per element module (e.g. `Element:IdleIdle(char, phase)` with `"start"`/`"stop"`). Element clones prop, welds to its own dedicated slot (never the weapon `Welds[identifier]` slot — `SecondWeld` precedent), plays its anims, cleans up. New elements ship cinema without touching shared code. Stop must be idempotent and total.
- **No-element fallback → weapon class default** (Sword, axe, scythe… — NOT Heavy/Light/Med weight bands). Packages extend the `WeaponStats` parent table per class (`IdleIdle = { Transition, Secondary, Prop }`). Weapon swap mid-AFK re-resolves (cancel + restart under the new class).
- **Props are welded meshes/models only** (like weapons/accessories). No world placement, no collision thought. Missing piece degrades (default set / skip), never errors, never T-poses.
- **Failsafe sweep in v1:** server destroys any leftover `IdleProp_*`-tagged prop after stop. One bad element must never accumulate orphans.
- **Exit wins races:** FOV space is crowded (sprint 80/85, dive spikes) — exit restores captured FOV before movement tweens run. Respawn/death tears everything down server-side (no client sweep needed — death already ends it).

## Open (small)

- Exact FOV target for the tighten (base 70 → ?).
- Unarmed/no-weapon players: default set or nothing?

## Build order

1. Server detection (validator timestamps + position poll) + cancel paths (action/damage/stun/death/disconnect/element-swap).
2. Element interface + one reference implementation + Neutral/class fallback via `WeaponStats`.
3. Prop spawn/weld/destroy + failsafe sweep.
4. Client presentation (bars/FOV/transition) + Start/Stop remotes.
5. Playtest: trigger timing, all cancels, weapon swap mid-AFK, missing-piece degradation, no orphan props after looks.
