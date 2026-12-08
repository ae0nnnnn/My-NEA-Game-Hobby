---
title: Astral Client Moveset
tags: [combat, client, module, moveset, astral, dodge, vfx]
sourceRefs: [src/ReplicatedStorage/Modules/Skills/Movesets/Astral/init.lua, src/ReplicatedStorage/Modules/Skills/Movesets/Astral/Ultils.lua]
lastReviewed: 2026-11-26
---

# Astral Client Moveset

**Path:** `src/ReplicatedStorage/Modules/Skills/Movesets/Astral/init.lua` + `Ultils.lua`

## Overview

Astral Client Moveset is the **client-side VFX choreography for Astral element dodges** (Mode2). It implements the "zigzag dodge" (static-ladder v2) with staggered ghost clones, glass pulse beats, pink wash, and flicker effects. The module exports config values read by `Dodge.lua` and `MovementValidator`, and provides the `Astral.Dodge(char, Params)` function triggered via ByteNet `Net/Combat.InformClientSkill` (`PassiveManger.OnDodgeCast` → `ClientSkillManager` → `SkillMaster.DispatchMoveset` → `Astral.Dodge`; migrated off the deleted `Events.Skill` RemoteEvent 2026-11-26). The packet's `Info` table arrives as the `Params: ClientTypes.SkillInfo` argument; `Params.Kind` carries `"air" | "ground" | "spot"`.

**Role:** Astral Mode2 dodge VFX choreography. Pure client-side — movement, i-frames, and charge bank stay in `Dodge.lua` + `MovementServer`.

**Key Design (Clone-Only Redesign 2026-11-12):**
- Straight velocity, unsteered — zigzag lives in afterimage clones
- Static-ladder v2: RIGHT 3 → LEFT 3 → FORWARD 2 over 0.025s cadence
- Pink wash via viewport LightColor (#E87FD7), not part.Color
- Flicker (spot only) vs wash (travel) split
- Staggered clone consumption (v3) with shared end fade

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Animations, Effects |
| `TweenService` | Service | `game:GetService("TweenService")` | Animations |
| `Debris` | Service | `game:GetService("Debris")` | Cleanup |
| `SoundService` | Service | `game:GetService("SoundService")` | SFX |
| `SoundsModule` | Module | `RS.Modules.Combat.SoundsModule` | Sound playback |
| `EffectsModule` | Module | `RS.Modules.Combat.EffectsModule` | VFX primitives (Ghost, GlassPulse, Flicker, triggerEffects) |
| `Ut` | Module | `script.Ultils` | Config, schedules, cloneSchedule, turnTimes |
| `ClientTypes` | Module | `RS.Modules.ClientTypes` | Types `Params: ClientTypes.SkillInfo` on `Astral.Dodge` |

---

## Exported Config Values (Read by Dodge.lua / MovementValidator)

| Export | Source | Description |
|--------|--------|-------------|
| `Astral.SpotDuration` | `Ut.CONFIG.SpotDuration` | Spot dodge hold duration (B6) |
| `Astral.DodgeDuration` | `Ut.CONFIG.DodgeDuration` | Travel dodge total duration (ground/air) |
| `Astral.DodgeCharges` | `Ut.CONFIG.DodgeCharges` | Double-dodge bank size (2) |
| `Astral.DodgeDistanceMult` | `Ut.CONFIG.DodgeDistanceMult` | Dash distance multiplier |

**Lock:** No Astral numbers in `Movement/Data.lua` — all config in `Ut.CONFIG` (plan A3).

---

## Functions

### Astral.Dodge(char, Params)

**Purpose:** Full Astral Mode2 boost-dodge VFX choreography — the moveset's single public entry point, reached only through the `Net/Combat.InformClientSkill` wire.

**Parameters:**
- `char` (Model) — Dodging character (`Data.Caster`).
- `Params` (`ClientTypes.SkillInfo`) — the packet `Info` table. `Params.Kind` = `"air" | "ground" | "spot"` (nil = travel). The source parameter is spelled `Parrams` (cosmetic typo, kept); the contract comment above the function documents the shape.

**Returns:** nothing (all effects are side effects — tweens, clones, attributes, SFX).

**Execution Flow:**

1. **Archivable:** `char.Archivable = true` (for cloning).
2. **Start SFX:** `playStartSfx()` — plays `SoundService.SFX.Movesets.Astral.Astral_Dash` at HRP (on start + RIGHT/LEFT clone list starts).
3. **Dodge Track:** `GetDodgeTrack(char)` — resolves animation by `CurrentMoveKey` (W/A/S/D, default W).
4. **Ghost Setup:**
   - `GhostBaseTransparency = 0` (full-opacity parts)
   - `DodgeDuration = Ut.CONFIG.DodgeDuration` (travel window)
   - `FlickerPulses = 3`, `FlickerDuration = 0.15` (spot flicker)
   - `CloneSpawns = Ut.cloneSchedule(Ut.CONFIG, 0.04, 0.35)` — staggered spawns
5. **Kind Branch:**
   - **Spot (`kind == "spot"`):**
     - Destroys any `AstralDodgeWash` Highlight.
     - `EffectsModule.Flicker(char, 3, 0.15, max(0, DodgeDuration - FlickerOutDur))` — 3-pulse flicker.
     - Returns early (no clones, no wash).
   - **Travel (`kind ~= "spot"`):**
     - **Beat Effects:** For each `Ut.turnTimes()` beat (RIGHT/LEFT/FORWARD/REAPPEAR):
       - SFX on beats 1-2 (RIGHT/LEFT).
       - `EffectsModule.GlassPulse` at rung offset (0.2s duration, 1.75 start transparency).
       - `EffectsModule.triggerEffects` for asset emit at rung position.
     - **Wash (Pink Highlight):**
       - `washEpoch = os.clock()` stored in `AstralWashEpoch` attribute.
       - `EffectsModule.SnapVanish(char, DodgeDuration)` — instant vanish + fade-in.
       - Creates `AstralDodgeWash` Highlight (AlwaysOnTop, FillColor #E87FD7, FillTransparency -3).
       - Entrance: 0.1s Quad Out to FillTransparency -3.
       - Exit at `DodgeDuration`: 0.08s Quad Out to FillTransparency 1, then destroy.
       - Epoch check prevents stale wash from previous dodge.
     - **Clone Weave (Staggered v3):**
       - `CloneSpawns` from `Ut.cloneSchedule` (earliest 0.04, latest 0.35, 0.025 cadence).
       - **Staggered-Consumption v3:** Per-set bookkeeping (`perSet`, `prevSetFinal`).
       - `task.delay` per spawn (absolute deadlines from shared `t0`) — error-isolated.
       - **Stagger Rule:** Each spawn tweens out previous list's final clone (`prevSetFinal`).
       - **Shared End Fade:** `closeWeave()` at `DodgeDuration` fades all remaining ghosts via `EffectsModule.FadeViewportGhost`.
       - `weaveClosed` flag prevents late spawns from spawning ghosts.
       - `task.delay` per spawn (error-isolated, re-reads HRP via `FindFirstChild`).
       - Ghost spawn: `EffectsModule.SpawnViewportGhost` with `offset`, `pose` (frozen anim at 0.12s).
       - Per-set grouping for stagger bookkeeping.

**Nested functions (inside `Astral.Dodge`):**

#### playStartSfx()
Plays `SoundService.SFX.Movesets.Astral.Astral_Dash` at the HumanoidRootPart on dodge start and at the RIGHT/LEFT clone-list starts. All asset lookups are silent no-op until the user authors the sounds.

#### GetDodgeTrack(targetChar) → AnimationTrack?
Resolves the dodge animation track by `targetChar.CurrentMoveKey` (W/A/S/D, default W). Re-reads the character each call (spawns may fire after parents changed).

#### closeWeave()
Runs at `DodgeDuration` — fades all still-alive ghosts via `EffectsModule.FadeViewportGhost` and sets the `weaveClosed` flag so late spawns no-op. Guarded so it fires once.

---

## Ultils.lua (Config & Schedules)

**Path:** `src/ReplicatedStorage/Modules/Skills/Movesets/Astral/Ultils.lua`

### CONFIG (Locked — Plan A3)

| Constant | Value | Description |
|----------|-------|-------------|
| `SpotDuration` | `0.40` | Spot dodge hold (B6 parity) |
| `DodgeDuration` | `0.40` | Travel dodge duration (compressed 0.8→0.6→0.4) |
| `DodgeCharges` | `2` | Double-dodge bank |
| `DodgeDistanceMult` | `1.15` | Dash distance multiplier |
| `CloneOffset` | `3.5` | Lateral rung offset |
| `Sets` | 3 sets (RIGHT 3, LEFT 3, FORWARD 2) | Clone lists with `side` (±1) |
| `CloneOffset` | 3.5 | Lateral shift per rung |

### cloneSchedule(CONFIG, earliest, latest) → { {at, side, offset, setIndex, rungIndex} }

Generates absolute spawn times for staggered clones (earliest 0.04, latest 0.35, 0.025 cadence). Returns array of spawn objects with timing, side, offset, set/rung indices.

### turnTimes(CONFIG, DodgeDuration) → {number}

Returns beat timestamps for direction-change VFX (RIGHT/LEFT/FORWARD/REAPPEAR).

### cloneSchedule(Ut.CONFIG, 0.04, 0.35) — returns spawn objects

Each spawn: `{ at, side, offset, setIndex, rungIndex }`.

---

## Important Behaviour & Maintenance Notes

1. **Plan A3 Lock:** No Astral numbers in `Movement/Data.lua` — all config in `Ut.CONFIG`.

2. **VFX Composition Rule:** Shared VFX uses `EffectsModule` primitives; Astral-private (pink wash) tweens locally.

3. **Client-Only:** Player dodges run client-side; NPCs run server-side (never reach this module).

4. **Staggered-Consumption v3:** 
   - Per-set bookkeeping (`perSet`, `prevSetFinal`).
   - Last spawn of list tweens out older members of that list.
   - Next list's first spawn tweens out previous list's final clone.
   - Shared end fade at `DodgeDuration` via `closeWeave()`.

5. **Ghost Tint:** Viewport `LightColor = #E87FD7` (astral wash) — not part.Color. Highlight doesn't render in ViewportFrame.

6. **Beat VFX:** GlassPulse (always) + asset emit (when present). RIGHT/LEFT = glass + asset + SFX; FORWARD = glass only; REAPPEAR = glass + asset.

7. **Wash Epoch:** `AstralWashEpoch` attribute prevents stale wash from previous dodge.

8. **Clone Schedule Rewrite (2026-11-15):** One `task.delay` per spawn off shared `t0` base (not serial `task.wait` loop) — prevents cadence collapse from hitches.

9. **SnapVanish + Wash Atomic:** Wash created synchronously after `SnapVanish` — no window where char is invisible without pink cover.

10. **Spot vs Travel Split:** Spot = Flicker only (no clones, no wash). Travel = clones + wash + beats.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]] (Ghost, GlassPulse, Flicker, SnapVanish, FadeViewportGhost)
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] (DispatchMoveset)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge|Dodge.lua]] (reads config)
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] (reads DodgeCharges)
- [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat (InformClientSkill)]] — the wire this moveset rides
- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] — packet listener that routes to `DispatchMoveset`