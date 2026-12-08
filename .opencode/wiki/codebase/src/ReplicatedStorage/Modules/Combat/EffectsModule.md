---
title: EffectsModule
tags: [combat, client, module, vfx, effects, ghost-overlay, glass-pulse, afterimage]
sourceRefs: [src/ReplicatedStorage/Modules/Combat/EffectsModule.lua]
lastReviewed: 2026-11-23
---

# EffectsModule

**Path:** `src/ReplicatedStorage/Modules/Combat/EffectsModule.lua`

## Overview

EffectsModule is a **client-side VFX utility library** with functions for:
- UI bar animations (Hide/Show/Tween/Reset)
- Particle emission (EmitEffect)
- Glass distortion pulse (GlassPulse)
- Highlight tweens (Highlight)
- World VFX spawning (triggerEffects)
- **Astral Ghost Overlay** — fullscreen camera-synced ViewportFrame for Astral dodge ghosts (Option B architecture)

**Role:** Client VFX primitive library. Used by `CombatHelper`, `HitService`, `BlockModule`, `MovementServer`, and Astral moveset.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Debris` | Service | `game:GetService("Debris")` | Auto-cleanup |
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | (Unused?) |
| `TweenService` | Service | `game:GetService("TweenService")` | Animations |
| `Players` | Service | `game:GetService("Players")` | LocalPlayer |
| `RunService` | Service | `game:GetService("RunService")` | RenderStep for ghost overlay |
| `UserInputService` | Service | `game:GetService("UserInputService")` | Mouse behavior (Shiftoff) |

---

## UI Functions

### HideUI(char)
Hides all ScreenGui (except MovementUI) and BillboardGui/SurfaceGui on character. Stores hidden in `hiddenElements` table.

### ShowUI()
Restores all hidden GUI elements, clears `hiddenElements`.

### TweenBars(char)
Slides MovementUI Top/Bottom bars into view (0.12s Quad InOut).

### ResetBars(char)
Slides MovementUI Top/Bottom bars out of view (hidden positions).

### Shiftoff(char)
Sets mouse behavior to Default, camera mode to Classic, disables AutoRotate.

---

## VFX Functions

### EmitEffect(Targeteffect, cframe, destroytime)
**Purpose:** Spawn particle effect at CFrame.

**Execution Flow:**
1. Clones `Targeteffect` to `workspace.VFX`.
2. Sets `CFrame = cframe`.
3. For each `ParticleEmitter` descendant: `Emit(EmitCount attribute)`.
4. `Debris:AddItem(effect, destroytime)`.

---

### GlassPulse(cframe, opts?)
**Purpose:** Glass distortion ball (HyprParry, multi-part skills). Expanding/fading sphere with lensing effect.

**Parameters:**
| Opt | Default | Description |
|-----|---------|-------------|
| `startSize` | 1.5 | Initial ball size |
| `endSize` | 6 | Final ball size |
| `stretch` | "Uniform" | "Uniform" \| "Horizontal" (X/Z out, Y squashed) |
| `duration` | 0.35 | Tween duration |
| `startTransparency` | 1.5 | **Deliberate out-of-range** (1.5 > 1) — engine quirk for lensing at quality 17 |

**Execution Flow:**
1. Creates Ball Part (Glass material, white, anchored, non-collidable).
2. Adds `Highlight` (DepthMode=AlwaysOnTop, invisible) — forces render at Transparency=1 for sun-glare.
3. Parents to `workspace.VFX`.
4. Tweens Size (Uniform → `endSize` sphere, Horizontal → X/Z stretch) + Transparency to 1.
5. **Teardown Order (Critical):**
   - `Completed` → destroy Highlight FIRST (stops forced render).
   - `task.defer` → destroy ball one frame later.
   - Prevents "snap out of existence" visual artifact.
6. Safety: `Debris:AddItem(ball, duration + 0.5)`.

**Returns:** Ball instance.

---

### Highlight(char, duration, FillColor, OutlineColor, buggedver?)
**Purpose:** Standard highlight with fade.

**Parameters:**
- `buggedver` (false): If true, two-phase fade (45% snap to 0, 55% fade to 1). If false, single sine fade.

**Execution Flow:**
1. Creates Highlight on character (DepthMode=Occluded).
2. If `buggedver`: two-phase tween (snap → fade). Else: single sine fade.
3. `Debris:AddItem(Highlight, duration)`.

---

### triggerEffects(parentObject, char, customOffset?)
**Purpose:** Spawn complex VFX (particles, beams, sounds) attached to character.

**Execution Flow:**
1. Clones `parentObject` to `workspace.VFX`.
2. Sets `OwnerCharacter` attribute, positions at HRP * offset.
3. For each descendant (ParticleEmitter, Beam, Sound):
   - Spawns task with `EmitDelay`/`EmitDuration` attributes.
   - Sounds: `Play()`, tracks `TimeLength` for cleanup.
   - ParticleEmitters: `Emit(EmitCount)` or timed `Enabled`.
   - Beams: clones, enables, waits `beamDuration` (default 0.03), destroys.
4. Tracks max `cleanupTime` across all effects.
5. `task.delay(cleanupTime + 1)` → destroys EffectPart.

**Returns:** EffectPart.

---

## Astral Ghost Overlay (Option B Architecture)

**Purpose:** Fullscreen camera-synced ViewportFrame for Astral dodge ghosts. Renders ON TOP of world at full color.

### Architecture
- **Single ViewportFrame** in ScreenGui (DisplayOrder = -1: over world, under HUD).
- **Camera** copies `workspace.CurrentCamera.CFrame/FOV` every frame (RenderPriority.Camera + 1).
- **Lighting:** `Ambient = 1,1,1` (full-bright), `LightColor = #E87FD7` (astral wash), `LightDirection = (-1,-1,-1)`.
- **Refcounted:** `RetainGhostOverlay()` / `ReleaseGhostOverlay()` — last ghost tears down.
- **Hard Expiry:** `GHOST_MAX_LIFE = 2s` per ghost (backstop).

### Ghost Lifecycle

#### SpawnViewportGhost(sourceChar, opts?) → GhostEntry
**Opts:**
| Opt | Default | Description |
|-----|---------|-------------|
| `baseTransparency` | 0 | Part transparency (0.6 rejected) |
| `pose` | nil | Frozen animation (played at speed 0) |
| `poseTime` | 0.12 | Animation time position |
| `offset` | nil | Lateral shift (Astral rung offset) |
| `lifetime` | 2s | Hard expiry |

**Execution Flow:**
1. `sourceChar.Archivable = true`, clones.
2. **Strips:** Scripts, LocalScripts, ModuleScripts, BillboardGui, Highlight (Animate/Highlight break in viewport).
3. **Keeps:** Decals, Textures, MeshParts (full-color ghosts).
4. BaseParts (except HRP): `Transparency = baseTransparency`, `CollisionGroup = VFX_Models`, `CanCollide=false`, `Anchored=true`.
5. HRP: Transparency=1, Anchored=true, CFrames to source.
6. **RetainGhostOverlay() BEFORE risky source reads** — safety for mid-spawn source death.
7. Parents to `overlay.viewport`.
8. Optional `offset` pivot, optional frozen `pose` animation (speed 0).
8. Returns `{ clone, release, faded }`.

**Safety:** `task.delay(lifetime)` → destroys clone, calls `releaseGhost()`.

#### FadeViewportGhost(entry, dur?)
**Purpose:** Tween ghost parts to Transparency=1, then release.

**Execution Flow:**
1. Flags `entry.faded = true` (idempotent).
2. Collects BaseParts (except HRP).
3. Tweens Transparency to 1 (default 0.2s Quad Out).
4. On last tween complete: destroys clone, calls `release()`.

---

## Important Behaviour & Maintenance Notes

1. **ViewportFrame Rules (from wiki research):**
   - Lighting is LOCAL — Ambient/LightColor set here (full-bright + astral wash).
   - Instance lights (PointLight) do NOT render — dropped old astral PointLight.
   - Highlight does NOT render — astral wash is viewport's LightColor.
   - Per-ghost fade via part Transparency (ImageTransparency fades whole viewport).
   - Content under PlayerGui — Scripts must be stripped (Animate would run).

2. **GlassPulse Teardown Order:** Highlight destroyed FIRST (stops forced render), then ball deferred — prevents "snap out of existence".

3. **Ghost Overlay Refcount:** `Retain` before risky ops, `Release` after. `GHOST_MAX_LIFE` backstop.

3. **GlassPulse Transparency 1.5:** Deliberate out-of-range — engine quirk for lensing at quality 17. Do NOT "fix".

4. **Ghost Stripping:** Scripts/Highlight removed (Animate/Highlight break in viewport). Decals/Textures kept (full-color).

5. **Camera Sync:** `BindToRenderStep(Camera + 1)` — tracks AFTER camera resolves.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]]
- [[sources/viewport-frame-always-on-top|ViewportFrame Research]]