# Caelestia Rice Overhaul — Plan

> Source: Plan mode session Sep 17 2026. Necroshell -> Caelestia feels flat, want spice. Final decisions: rotate bar 90° around arch logo pivot, vertical dashboard strip, desktop widgets suite with blur + performance hide/pause.

## Goals

1. **Bar to top, 90° rotation around arch logo** — same bar content, horizontal. Arch stays top-left pivot, remainder flows right: `logo | workspaces | spacer | activeWindow | spacer | tray | clock | zzzmods | statusIcons | power`.
2. **Dashboard -> left vertical drawer** — narrow strip same width as current dashboard (`Wrapper.qml:34` fallback `854`). Slides from left instead of top. Trigger zone moves from `inTopPanel` to `inLeftPanel`.
3. **Desktop widgets — no community widgets exist** (web search Sep 2026: only full forks like mattmaddux/JohannesPertl, no widget marketplace). We build infra. Initial set:
   - ZZZ slim (battery/engagement/weekly/hollow + account name/level/pfp — no showcase grid, no pity chips) — seeded from `modules/zzzmods/Home.qml:550-830`
   - Spotify/Media with thumbnail — from `services/Players.qml` + `components/widgets/CoverArt.qml` + `modules/dashboard/media/Details.qml`
   - Clock — refactored from `modules/background/DesktopClock.qml`
   - GIF player — `AnimatedImage` + random folder mode
   - Image holder(s) — `CachingImage` + random folder mode — N instances via repeater
   - Right-click on gif/image -> menu: Set single file (`FileDialog` filters `Images.validImageExtensions` + `gif`) vs Random from folder (seeded, shuffled list + Timer interval)
4. **Edit mode** — `Meta+O` jiggle (iOS-style wiggle + dashed outline, draggable, drag to reposition, save to `shell.json` on release), `Meta+I` invis (opacity 0, click-through, keeps desktop visible). Persist `x/y/scale` per widget per-screen.
5. **Visuals** — transparent blur behind *every* widget (like DesktopClock), hide/pause when windows cover or performance mode to save GPU.
6. **Commit** — staying on Caelestia till unrecognizable (not bailing). Branch + backup before edits.

## Current Architecture (verified)

- `shell.qml:7-42` -> `Background` + `Drawers` + `AreaPicker`.
- **Bar**: `modules/bar/BarWrapper.qml:22` `contentWidth`, `exclusiveZone` left, `implicitWidth` anim. `ContentWindow.qml:311-321` anchors `top/bottom/right`. `Bar.qml:13` `ColumnLayout`, `EntryWrapper:195-209` `topMargin/bottomMargin + AlignHCenter`.
- **Dashboard**: `modules/drawers/Panels.qml:112-119` `horizontalCenter+top`, `modules/dashboard/Wrapper.qml:32` `topMargin: (-implicitHeight)*offsetScale`, `modules/dashboard/Content.qml:55` `nonAnimWidth 854`.
- **Triggers**: `modules/drawers/Interactions.qml:210-227` `inTopPanel`, dragThreshold, `bar.isHovered`. `modules/drawers/Regions.qml:30-34` `y:0 height: panel.height*(1-offsetScale)+border`.
- **Background widget**: `modules/background/Background.qml:37-61` `Variants` per screen, `StyledWindow` `WlrLayer.Background`, only `clockLoader` with states `top-left` etc. Clock blur: `DesktopClock.qml:42-72` `ShaderEffectSource(sourceItem: wallpaper, sourceRect: ...)` -> `MultiEffect blurMax:64 maskSource: backgroundPlate` + `StyledRect opacity 0.7`.
- **ZZZ data**: `Home.qml:10-70` `statusData/battery/engagement/playerName` via `zzz-mods-json --status`, `zzz-zzz-note --note` (battery/engagement), `zzz-enka-showcase` (account). Battery `current/max + seconds_till_full`, engagement `current/max`.
- **Media**: `services/Players.qml:14` `Mpris.players.values`, `CoverArt.qml:96` `FadeImage source: Players.getArtUrl`, `Details.qml:38` slider + buttons.
- **Keybinds**: `modules/Shortcuts.qml:36` `CustomShortcut` -> `hl.dsp.global("caelestia:xyz")`, wired in `hyprland/keybinds.lua:63` `create_bind`.
- **GameMode**: `services/GameMode.qml:12` `enabled` toggles `animations:enabled 0, blur 0, gaps 0` via `Hypr.extras.applyOptions`. `DesktopClock` already gates blur `&& !GameMode.enabled`.

## New Visual Requirements (late adds)

### Transparent Blur — every widget

Copy `DesktopClock.qml:42-72` pattern for **each widget**:

```qml
readonly property bool blurEnabled: bgEnabled && config.background.blur && !GameMode.enabled
Loader {
  active: blurEnabled
  sourceComponent: MultiEffect {
    source: ShaderEffectSource { sourceItem: wallpaperBehind; sourceRect: Qt.rect(widgetAbsX, widgetAbsY, width, height) }
    maskSource: backgroundPlate
    maskEnabled: true
    blurEnabled: true; blur: 1; blurMax: 64; autoPaddingEnabled: false
  }
}
StyledRect {
  id: backgroundPlate
  visible: bgEnabled
  radius: Tokens.rounding.extraLarge * scale
  opacity: Config.desktopWidgets.background.opacity // e.g. 0.72
  color: Colours.palette.m3surface
  layer.enabled: blurEnabled
}
RowLayout { /* widget content */ }
```

- `wallpaperBehind` comes from `Background.qml:18` `behindClock` Item (the wallpaper Item). Pass `absX/absY` as `mapToItem(wallpaperRoot)`.
- `Tokens.rounding.extraLarge` + `Tokens.padding.large` consistent.
- Respects `Config.appearance.transparency.enabled` + per-widget `background.enabled/opacity/blur`.
- When `GameMode.enabled`, `blurEnabled=false` automatically -> `MultiEffect` loader inactive, saves GPU (mirrors clock).
- Also gate on `Config.background.wallpaperEnabled` — if wallpaper off, just `m3surfaceContainer` color, no blur.

### Hide/Pause When Window in Front / Performance Mode

Goal: no blur/shaders/AnimatedImage ticking when tiled windows obscure widgets or game mode.

**Hide condition** — evaluate per-screen in `WidgetManager`:

```qml
readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
readonly property bool hasToplevel: (monitor?.activeWorkspace?.toplevels.values.length ?? 0) > 0
readonly property bool hasFullscreen: ContentWindow.hasFullscreen // or Hypr.activeToplevel fullscreen>1
readonly property bool shouldHide: (GameMode.enabled || hasFullscreen || (hasToplevel && !WidgetState.jiggle))
```

- `GameMode.enabled` (`services/GameMode.qml:12`) = hide all + pause.
- `hasFullscreen` = from `ContentWindow.qml:27-36` logic (checks `monitor.lastIpcObject.specialWorkspace` + `fullscreen>1`). If true, widgets already under overlay — hide to avoid peeking.
- `hasToplevel` — any tiled window on active workspace. Simpler than per-rect overlap check (overlap would need `HyprlandToplevel`s geometry vs widget `x/y/w/h`). If you need precise overlap later, iterate `Hypr.toplevels.values` and test rect intersection.
- Exception: **jiggle mode** forces visible even with windows — user is positioning.

**Pause vs hide:**

- `visible: !shouldHide && !WidgetState.hidden` — sets `Layer.enabled = false` implicitly, but also explicitly:
- `AnimatedImage.playing: !shouldHide && mode=="random" && !hidden && !jiggle` — pause gif decoding.
- `Timer.running: mode=="random" && !shouldHide && !hidden` — stop random rotation timer.
- `CoverVisualiser` or `CoverArt` rotation `paused: shouldHide || !Players.active?.isPlaying`.
- `MultiEffect blur` loader `active: blurEnabled && !shouldHide`.

Transitions: `Behavior on opacity { Anim { type: Anim.FastEffects } }` so hide is fade, not pop.

**Per-widget override:** `config.hideOnCover` bool — if user wants a widget always visible (e.g. clock), respect it; but default hide for gpu.

## Widget Specs

### ZzzWidget (`modules/desktopWidgets/ZzzWidget.qml`)

- **Data**: same 3 Processes as `Home.qml:99-207` — `statusProc`, `noteProc` (10m Timer), `enka`/`uidLoad`. Trimmed: no showcase `GridLayout`, no pity `Repeater:313`, no medals `Flow`. Keep:
  - Account: avatar 48 + `playerName + playerLevel` (`Home.qml:63-82`), namecard banner if exists
  - Battery: `battery.current/max` + `batteryFullIn` (`Home.qml:49-54`) + bar `Home.qml:776-789`
  - Engagement `bolt` + weekly `weekly_task` + hollow zero `hollow_zero.investigation_point` (`Home.qml:807-818`)
- Size `320x ~220`, `StyledRect radius: large, color: m3surfaceContainerHigh`.
- Right-click? No, ZZZ is data, not file pick.

### MediaWidget (`MediaWidget.qml`)

- `RowLayout { CoverArt 64-72px + Column { title font.title.large, artist font.title.medium, album? } }` + `StyledSlider wavy` compact + `IconButton` row `prev/playPause/next` (from `Details.qml:120-192` but scaled 0.8).
- Uses `Players.active` — `trackTitle/artist/album/getArtUrl/position/length/canTogglePlaying`.
- `CoverArt` mask `shape: Cookie9Sided` rotation 23.5s when playing, paused when `shouldHide`.
- Size `360x130`.

### ClockWidget (`ClockWidget.qml`)

- Extracted from `DesktopClock.qml:73-150` but widget-scaled. `Time.hourStr/minuteStr/amPmStr/format("MMMM dd dddd")`.
- Props: `clockScale = config.scale`, `bgEnabled`, `blurEnabled`, same `safePrimary/secondary/tertiary` colors.
- Size `layout.implicitWidth + padding*4*scale`.
- No FileDialog.

### GifWidget / ImageWidget

- **Gif**: `AnimatedImage { source: current; playing: !shouldHide; cache:true; asynchronous:true; fillMode: PreserveAspectCrop }` inside `StyledClippingRect radius: Tokens.rounding.large`. Drop shadow optional `MultiEffect shadowEnabled: Config.desktopWidgets.shadow`.
- **Image**: `CachingImage/FadeImage { source: ... }` same container.
- **Right-click**: `MouseArea { acceptedButtons: Qt.RightButton; onClicked: menu.popup() }` -> `Menu { MenuItem "Set file..." -> FileDialog { filters: type=="gif"?["gif"]:Images.validImageExtensions } ; MenuItem "Set folder (random)..." -> folder picker; MenuItem "Randomize now" enabled when random; MenuSeparator; MenuItem "Size S/M/L"; MenuItem "Remove" }`
- **Random mode**: on folder pick, `Process { command: ["bash","-c","find \"$folder\" -type f \\( -iname '*.jpg' -o -iname '*.png' ... \\) | shuf"] }` -> store `config.current` + optionally full list `config.list`. `Timer { interval: config.interval ?? 30000; running: mode=="random" && !shouldHide }` onTriggered pick next random via `list[Math.floor(Math.random()*list.length)]`. For gif list filter `*.gif`.
- **Multiple holders**: `WidgetManager` Repeater over `shell.json` `desktopWidgets.widgets` filtered `type=="image"` — duplicate id `img0`, `img1`. Add via right-click menu `Add image holder` -> pushes new entry and opens folder picker.

## Config Schema (`~/.config/caelestia/shell.json`)

```json
{
  "desktopWidgets": {
    "enabled": true,
    "background": { "opacity": 0.72, "blur": true },
    "widgets": [
      {"id":"zzz0", "type":"zzz", "x":100, "y":120, "scale":1, "enabled":true, "hideOnCover":true},
      {"id":"media0", "type":"media", "x":500, "y":100, "scale":1, "enabled":true},
      {"id":"clock0", "type":"clock", "x":900, "y":80, "scale":1, "enabled":true, "hideOnCover":false},
      {"id":"gif0", "type":"gif", "x":120, "y":520, "mode":"random", "folder":"~/Pictures/gifs", "current":"~/Pictures/gifs/a.gif", "interval":15000, "scale":1, "enabled":true},
      {"id":"img0", "type":"image", "x":420, "y":560, "mode":"single", "path":"~/Pictures/frames/a.jpg", "scale":1, "enabled":true},
      {"id":"img1", "type":"image", "x":720, "y":560, "mode":"random", "folder":"~/Pictures/frames", "interval":60000, "scale":1, "enabled":true}
    ]
  },
  "bar": { "position": "top", "...": "..." },
  "dashboard": { "position": "left", "...": "..." }
}
```

`Config.desktopWidgets` auto-exposed via Caelestia config system if declared in `config.json` schema (cli will pick up).

## Keybinds

- `modules/Shortcuts.qml` add:
```qml
CustomShortcut { name: "widgetJiggle"; description: "Toggle widget edit mode"; onPressed: WidgetState.jiggle = !WidgetState.jiggle }
CustomShortcut { name: "widgetVisibility"; description: "Toggle widgets visibility"; onPressed: WidgetState.hidden = !WidgetState.hidden }
```
- `hypr/hyprland/variables.lua` add `kbWidgetJiggle = "SUPER + O"`, `kbWidgetVisibility = "SUPER + I"`
- `hyprland/keybinds.lua:63` `create_bind(vars.kbWidgetJiggle, hl.dsp.global("caelestia:widgetJiggle"))` same for vis.
- Also respect `GameMode` IPC already `caelestia shell gameMode toggle` — widgets auto-hide, no extra bind needed.

## Implementation Order (teach mode — one per message)

Pre: backup `~/.config/quickshell/caelestia` + `hypr/` -> `caelestia-backup-staging` + `git checkout -b rice-hell`

1. **BarWrapper top geometry** — `implicitHeight`, `exclusionMode` top, `anchors left/top/right`
2. **Bar.qml rotation** — `RowLayout`, margins, `childAt(x,height/2)`, workspaces horizontal
3. **ContentWindow blob** — `borderTop`, `sdfBorderOffset`, `PanelBg x/y`
4. **Panels dashboard left** — `anchors verticalCenter+left`
5. **Wrapper leftMargin slide** — `leftMargin: (-implicitWidth)*offsetScale`
6. **Interactions + Regions** — `inLeftPanel`, `hasToplevel` reuse, `x < panel.width`
7. **Widget infra** — `modules/desktopWidgets/Widget.qml` base + `WidgetManager.qml` + `WidgetState.qml` singleton (jiggle/hidden)
8. **Background injection** — `Background.qml` insert `WidgetManager` + pass `wallpaper` for blur source + `shouldHide` logic
9. **ZzzWidget** slim
10. **MediaWidget** + CoverArt
11. **ClockWidget** refactored
12. **ImageWidget** + right-click single file
13. **GifWidget** (AnimatedImage)
14. **Random folder mode** + Timer + `find | shuf` to both gif/img
15. **Blur per-widget** (ShaderEffectSource+MultiEffect) + opacity
16. **Hide/pause logic** (GameMode + hasToplevel + hasFullscreen + timers)
17. **Shortcuts** jiggle/invis + hypr vars/keybinds
18. **Polish** — verify, screenshot, `qs -c caelestia` hot reload

## Risks & Mitigations

- **Upstream `git pull` clobber** -> branch `rice-hell`, rebase manually.
- **Blur heavy** -> gate `!GameMode.enabled && !shouldHide`, `blurMax 64` only when needed, same as clock today.
- **Gif decode GPU** -> `AnimatedImage.playing: false` when hidden/covered, stops decoding.
- **Blob deform** top->left rotation may stretch — tune `deformAmount 0.1` + `rawDeformMatrix`.
- **Popouts** anchored to left bar currently -> after top bar they must drop below (`y = bar.implicitHeight`). Verify `popoutsWrapper` positioning.
- **Overlap calc** naive `hasToplevel` hides even if window not covering widgets — refine later to rect intersection if needed.

## Verification

Each step: `caelestia shell -d` / `qs -c caelestia`, `hyprctl layers`, `hyprctl workspaces`, drag in jiggle, `Meta+I` hide, open tiled window -> widgets fade/pause, enable `caelestia shell gameMode toggle` -> blur off + widgets hidden, check GPU `nvtop/intel_gpu_top` flat.
