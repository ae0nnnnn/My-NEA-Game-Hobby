---
title: Astral ghost overlay (Option B ViewportFrame)
tags: [vfx, viewportframe, astral, dodge, effects-module, client]
sourceRefs:
  - src/ReplicatedStorage/Modules/Combat/EffectsModule.lua
  - src/ReplicatedStorage/Modules/Movement/Mechnanics/Dodge.lua
  - .opencode/wiki/sources/viewport-frame-always-on-top.md
lastReviewed: 2026-11-12
---

# Astral ghost overlay (Option B ViewportFrame)

Astral Mode2 dodge afterimages render through a single fullscreen
camera-synced ViewportFrame instead of workspace clones, so ghosts draw ON
TOP of the world at full color (textures/decals intact) rather than being
depth-tested against it.

Design research and the four render-on-top alternatives:
[[sources/viewport-frame-always-on-top]].

## Architecture (EffectsModule)

One lazily-created, refcounted overlay:

- `ScreenGui` "AstralGhostOverlay" in `LocalPlayer.PlayerGui` —
  `IgnoreGuiInset`, `ResetOnSpawn = false`, `DisplayOrder = -1` (over the 3D
  world, under every default-order GUI/HUD). NO `BackgroundTransparency` on
  the ScreenGui itself: it is a LayerCollector, not a GuiObject, and
  assigning that property throws "not a valid member" at runtime — the
  transparency lives on the ViewportFrame child, which does own the property.
- One fullscreen `ViewportFrame` (`UDim2.fromScale(1,1)`) with its own
  `Camera`, lighting set once to full-bright (`Ambient = Color3.new(1,1,1)`,
  `LightColor = RGB(40,40,40)` for mild form shading) — copying
  `Lighting.Ambient`/`OutdoorAmbient` came out "a slightly darker colour of
  my model" (user 2026-11-09) because a viewport can't reproduce the
  workspace's Ambient + OutdoorAmbient + sun stack.
- Camera sync: `RunService:BindToRenderStep("AstralGhostOverlaySync",
  Enum.RenderPriority.Camera.Value + 1)` copies
  `workspace.CurrentCamera.CFrame`/`FieldOfView` every frame, so ghosts
  parented at true world CFrames line up with the real world.
- Refcount: `RetainGhostOverlay()` per spawned ghost, `ReleaseGhostOverlay()`
  on fade-out destroy; last release unbinds the render step and destroys
  the gui. A `GHOST_MAX_LIFE = 2s` safety delay per ghost releases the count
  even if the spawn coroutine errors (source char dies mid-spawn).

Ghost spawn schedule comes from the moveset's static clone ladder since
redesign v2 (2026-11-12, see [[concepts/astral-zigzag-dodge]]): SIX ghosts —
RIGHT {0.15, 0.25, 0.35} then LEFT {0.45, 0.55, 0.65} within `DodgeDuration 0.80`
(the travel dash was stretched 0.40 → 0.8s the same day), each spawned at its
signed ladder offset (up to `CloneOffset` 8 studs off the movement centerline,
rungs linear down to the middle) and HELD static
(history: original 10-across-the-dash trail → fixed trio 0.14/0.20/0.26 →
segment-derived trio {0.155, 0.24, 0.31} → sliding two sets → static
ladder at 0.40 → the same ladder on the 0.8s window). Per-ghost lifecycle:
static hold → each LEFT spawn instantly destroys
the OLDEST live RIGHT ghost (FIFO L1→R1, L2→R2, L3→R3) → unconsumed survivors
share one in-place fade at 0.80 (0.2s Quad Out). The slide tween, the blink
(`BlinkCycles 3` / `BlinkStepDuration 0.07`) and the CFrame vibration were all
removed per user 2026-11-12; the scatter "explosion" — random fly-out CFrame +
Size growth — was removed per user 2026-11-09. Placement is one
`clone:PivotTo(clone:GetPivot() + lateral)` per spawn (per-part loop retired
the same day). Fidelity unchanged:

- **No texture stripping** — `Decal`/`Texture`/`TextureID` and `part.Color`
  are all kept (the old code destroyed them and force-tinted parts purple);
  since 2026-11-11 the parts are not color-changed at all (see wash below).
- **Script strip stays mandatory** — content under PlayerGui is
  LocalScript-valid, so `Script`/`LocalScript`/`ModuleScript`/
  `BillboardGui` are destroyed or Animate runs inside ghosts. Inherited
  `Highlight` instances (e.g. HyprVfx's) are destroyed too — see below.
- **No PointLight** — a viewport only honors its own
  `Ambient`/`LightColor`/`LightDirection`; instance lights do not render.
- **Wash is the viewport's `LightColor`, not `part.Color`** (user pivot
  2026-11-11, "rather than painting the parts why dont we change the colour
  of the light"): `EnsureGhostOverlay` sets `LightColor = #E87FD7`
  (232,127,215) with white `Ambient` and `LightDirection (-1,-1,-1)`.
  The previous mechanism — 5-entry near-black violet palette + `part.Color`
  `Lerp` at `GhostTintStrength = 0.7` — was deleted; clones spawn at real
  albedo and the directional light is the tint. This only affects AstralDodge
  clones (they render inside this viewport; the generic `type == nil`
  AfterImage spawns into `workspace.VFX` under world Lighting). Highlight
  still does NOT render inside a ViewportFrame (engine limit; devforum-
  confirmed) — that's why the light is the tint mechanism rather than a
  fill. Parts sit at `GhostBaseTransparency = 0` (0.6 tested and rejected
  2026-11-09 — user: doesn't work) and holds it until the shared end-fade.
  Per-ghost fade tweens part `Transparency` (`ImageTransparency` would fade the whole
  viewport); the fade-out is an in-place transparency tween — no scatter
  explosion.
- The non-Astral `AfterImage` (`type == nil`, swept-cast/blink) branch still
  spawns into `workspace.VFX` — only AstralDodge moved.

## Flicker sequence (Dodge.lua:89 vision)

The dodge reads as: flicker OUT -> invisible -> ghosts trail the dash ->
flicker IN -> visible. Implemented via `module.Flicker`'s optional 4th arg
`holdInvisible` (nil = legacy WeaponSwap behavior): ONE token-owned run does
the out-phases (the last pulse lands on invisible instead of base), holds
N seconds, then the in-phases (appear/disappear pairs landing on base). The
AstralDodge branch passes `hold = max(0, DodgeDuration - FlickerOutDur)`
with `FlickerOutDur = duration * (1 - 1/2n)` — shortened to 3 pulses / 0.15s
per half (user 2026-11-09) -> out ends 0.125, hold 0.275, flicker-in runs
0.40 -> 0.525 exactly at the travel end; first ghost spawns 0.14, just after
the body is fully gone. The WeaponSwap flicker keeps its own 4 / 0.25. Ownership
checks use `owned()` — token match AND originals-table identity — because
token values can recycle after a full supersede cycle during the long hold.
A WeaponSwap flicker mid-sequence supersedes it cleanly (character pops
visible early; cosmetic only).

## Status

Built 2026-11-09 (overlay + flicker sequence + dead-code cleanup),
selene-clean, not yet playtested in Studio. Same window: Astral Mode2's 2x
dodge-speed mult was removed from `Dodge.CalculateDodgeSpeed` (user edit;
the `:89` comment now points at this implementation), the orphaned `Element`
local it left behind was cleared, and the dead `AstralDodge` branch in
`Animate.client.lua` (WalkSpeed x5 / FOV 160 — nothing fired its
MovementEvent since the VFX moved to `Events.VFX`) was removed along with
its orphaned `baseSpeed` local.

## Related

- [[concepts/on-dodge-cast-hook]] — the server call site that fires this VFX
- [[sources/viewport-frame-always-on-top]] — render-on-top research
