---
title: Render-on-top full-color ghosts (ViewportFrame research)
tags: [vfx, viewportframe, afterimage, gui, rendering, research]
sourceRefs:
  - https://create.roblox.com/docs/reference/engine/classes/ViewportFrame.md
  - https://create.roblox.com/docs/en-us/ui/viewport-frames.md
  - https://devforum.roblox.com/t/types-of-rendering-a-viewmodel/2002479/1
  - https://devforum.roblox.com/t/viewportframes-dont-properly-render-on-billboardguis-placed-in-the-workspace/3807500
  - src/ReplicatedStorage/Modules/Combat/EffectsModule.lua
  - src/StarterPlayer/StarterPlayerScripts/DialogueHandler.client.lua
  - src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client.lua
lastReviewed: 2026-11-09
---

# Render-on-top full-color ghosts (ViewportFrame research)

## The problem

A workspace clone (afterimage, ghost, dummy) is depth-tested like any other
part: the map occludes it, your own character z-fights/hides it at the same
CFrame, and there is no engine property to change that — `BasePart.AlwaysOnTop`
does not exist (feature request open since ~2011). "Higher z index" for 3D
geometry can only be faked; true on-top rendering means drawing through a
layer that is composited after the 3D world, i.e. the GUI layer.

Full color means real materials, textures, decals and per-part colors survive
— not a flat tinted silhouette.

## Why the two existing effects in this codebase cannot do it

`EffectsModule.AfterImage` (`src/ReplicatedStorage/Modules/Combat/EffectsModule.lua:231`):

- **`type == nil` path** — clones `RS.Effects.AfterImage` into `workspace.VFX`,
  plays the anim, fades parts. Keeps color, but it is a workspace clone:
  fully depth-tested (occluded by map and own character).
- **`AstralDodge` path** — full `char:Clone()`, but it actively DESTROYS full
  color: `part.TextureID = ""`, deletes `Decal`/`Texture`, forces
  `part.Color = startColor.Outline`, `part.Transparency = 0.5`. Its
  `Highlight.DepthMode = AlwaysOnTop` (`:331`) gets the silhouette through
  geometry, but a Highlight fill is a flat color — the devforum consensus is
  explicit that Highlights can never show textures/materials/shadows.

## The four known methods (devforum survey, 2022, still accurate 2026)

| Method | Through geometry? | Full color? | Verdict |
|---|---|---|---|
| Fake double-camera "viewmodel" | yes (near-camera render pass) | yes | FPS-weapon technique; not applicable to world-anchored ghosts |
| `Highlight` AlwaysOnTop | yes (fill/outline only) | **no** — flat fill, no textures | silhouette/tint effects only |
| `SurfaceGui` | yes | partial | rectangular, perf-heavy, universally discouraged |
| **`ViewportFrame`** | **yes** — GUI composites after the 3D world | **yes** — renders real materials/textures/decals | the correct tool |

## ViewportFrame — what the engine guarantees

From the official class docs and viewport-frames guide:

- A ViewportFrame renders its child 3D objects into a 2D GUI frame. GUI always
  draws over the 3D world, so content is inherently "on top of map and
  character" — that is the higher z-index, achieved structurally.
- Caveats: no shadows/post-processing inside the viewport; Neon/Glass render
  at lowest quality; nested GuiObjects unsupported.
- **`Highlight` does NOT render inside a ViewportFrame** — parenting one to a
  model in the viewport shows nothing (devforum-confirmed across 2022-2026;
  the "support Highlight in ViewportFrames" feature request was still only
  "pending release" as of 2026-08). Tint/wash effects inside a viewport must
  be baked into `part.Color`/`Material` instead (this is why the ghost overlay
  lerps part colors rather than using a Highlight fill).
- Lighting is its own: set `Ambient`, `LightColor`, `LightDirection`
  (defaults `LightColor` silver 140,140,140; `LightDirection` (-1,-1,-1)) to
  approximate `workspace.Lighting`, or the ghost looks flat. Copying
  `Lighting.Ambient`/`OutdoorAmbient` alone came out darker than the real
  model (a viewport lacks the workspace's Ambient + OutdoorAmbient + sun
  stack) — the ghost overlay now uses full-bright ambient
  (`Color3.new(1,1,1)`) with a weak `LightColor` for form shading.
- `CurrentCamera` — a `Camera` used to render the children (defaults nil).
- `ImageColor3` (default white = untouched) tints the rendered image without
  touching the objects; `ImageTransparency` fades the WHOLE viewport image in
  one tween — but in a shared overlay that fades every ghost at once, so
  per-ghost fades must tween each part's `Transparency` instead.
- Animations work: an `Animator` inside the rig in the viewport plays tracks
  — proven in-repo by `DialogueHandler.client.lua:467-475` (clones an NPC into
  `SpeakerFrame`'s rig container, `LoadAnimation(...):Play(0,1,1)`).
- Known render-resolution cap ~1024x1024 ("the 1024x1024 curse" devforum
  2025): a fullscreen overlay on 1080p+ is upscaled — acceptable for fading
  ghosts, not for crisp UI-grade 3D.

## Architecture options for an afterimage ghost

### A. Per-ghost BillboardGui + ViewportFrame (sticker variant)

`BillboardGui` (in **PlayerGui**, `Adornee` = anchor part at the ghost's world
position, `AlwaysOnTop = true`, size in studs) containing a ViewportFrame with
its own camera framing the rig.

- The billboard handles world-to-screen; the rig is a camera-facing portrait.
- Gotcha (devforum, July 2025): ViewportFrames inside BillboardGuis parented
  **in workspace** render/update unreliably; the fix is putting the
  BillboardGui in PlayerGui and setting `Adornee` instead of parenting it to
  the part.
- One ViewportFrame per ghost = N extra scene renders per frame. Their
  AstralDodge spawns ~10 clones per 0.4s dodge — 10 simultaneous viewports is
  explicitly warned against ("ViewportFrames … multiple per Frame is going to
  harm performance").
- The billboard always faces the viewer: the ghost reads as a sticker, not a
  true 3D pose from your camera angle.

### B. Single fullscreen camera-synced overlay (recommended for this game)

One `ScreenGui` (`IgnoreGuiInset = true`, `BackgroundTransparency = 1`,
`DisplayOrder` below HUD) holding ONE full-screen ViewportFrame whose camera
copies the real camera every frame; all active ghost clones live inside at
their true world CFrames.

```lua
-- client only
RunService:BindToRenderStep("GhostOverlayCamera", Enum.RenderPriority.Camera.Value + 1, function()
	local cam = workspace.CurrentCamera
	overlayCam.CFrame = cam.CFrame
	overlayCam.FieldOfView = cam.FieldOfView
end)
```

- Exactly one extra scene render regardless of ghost count; ghosts project
  precisely where they belong (frozen dodge pose sits exactly over your body,
  then you move away and it stays) — true "clone on top of your char/map".
- Ghosts depth-test against each other inside the viewport (correct) and
  against nothing in the world (always on top).
- Destroy/`Enabled = false` the whole GUI when no ghosts are active.

## Gotchas checklist

1. **Client-side only.** The server cannot meaningfully create cameras for
   viewports (devforum 2025: "ViewportFrames have to be local"). Route ghost
   creation through the existing pipeline: server `VFX_Event:FireAllClients`
   -> `CombatVFXHandler.client.lua` -> `EffectsModule`. NOTE: the server-side
   direct call `CombatHelper.lua:772` currently bypasses the remote, and
   `CombatVFXHandler:40` forwards only `char, anim, type` — `overrideCF` is
   NOT forwarded; add it if that call moves to the remote path.
2. **Strip scripts in clones.** Content under a ScreenGui in PlayerGui is a
   LocalScript-valid context — cloned `LocalScript`s WOULD run. Strip
   `Script`/`LocalScript`/`ModuleScript` (the AstralDodge path already does).
   Keep `Decal`/`Texture` this time — they are the full color.
3. **`char.Archivable = true`** before `char:Clone()` (already handled in the
   AstralDodge path).
4. **Humanoid hygiene** in the clone: `DisplayDistanceType = None`, no health
   bar/name, and load anims via the clone's Animator.
5. **Lighting knobs** (`Ambient`/`LightColor`/`LightDirection`) — match
   workspace once, ghosts are transient so minor mismatch is invisible.
6. **Fade granularity**: `ImageTransparency` is per-viewport, part
   `Transparency` tweens are per-ghost (the existing fade-loop pattern
   ported into the viewport).
7. **GUI stacking**: within the overlay use `ZIndex`; against other UI use
   `DisplayOrder`/`ZIndexBehavior` — 3D world is always below any GUI.
8. **Idle cost**: tear down the overlay when the last ghost dies.

## In-repo precedents

- `DialogueHandler.client.lua:449-475` — clone into a ViewportFrame rig
  container + Animator playback. The pattern exists and works.
- `CombatVFXHandler.client.lua:31-40` — the `OnClientEvent` dispatch that any
  new ghost action plugs into (single serial connection; long-yielding
  branches stall other VFX — spawn, same lesson as `Flicker`).
- `EffectsModule.AfterImage` — both current variants described above.

## Decision status

Research only (2026-11-09); no implementation yet. Option B is the
recommendation if the goal is exact-pose full-color ghosts over map + self.
