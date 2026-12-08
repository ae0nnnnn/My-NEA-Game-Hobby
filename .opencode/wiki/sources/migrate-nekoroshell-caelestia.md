# Decision: Migrate NeKoRoSHELL (hyprlang) to Caelestia + Caelestia-AW (Lua)

## Date
2026-09-08

## Context
- Current desktop: **NeKoRoSHELL** (`https://github.com/NeKoRoSYS/NeKoRoSHELL`) deployed to `~/.config/hypr/` (legacy `hyprland.conf` + `conf.d/*.conf` + `user/configs/*.conf`), backed by `wallust` + `swww/awww` + `mpvpaper --hwdec=nvdec` + Waybar + SwayNC + Rofi + Wlogout + Kitty.
- Skin: `legacy` — `gaps_in 5 gaps_out 20 border 2 rounding 10` `blur size 5 passes 2 vibrancy 0.1696` `shadow range 4` `opacity 0.825/0.3` custom `wind/winIn/winOut` beziers. Palette from `~/.cache/wallust/colors-hyprland.conf` (`saliencedark`, `$color13 #D4935A`) generated from video wallpaper `megumin-lying-on-the-sofa...mp4`.
- Hyprland `0.56.2` (last version with hyprlang fallback). Upstream PR #15539 (`config: remove legacy config support`, merged 2026-07-22) removes legacy for `0.57`. NeKoRoSHELL unmaintained for hyprlang → must migrate to Lua.
- User fears: losing keybinds, performance drop, colour scheme loss, performance-mode loss.
- SDDM: custom `qylock` fork (`Darkkal44/qylock` `main@db61a97`) at `~/qylock` with 2 untracked video themes `megumin` (33 MB `bg.mp4`) + `wuwa-cartethyia` (26 MB) installed to `/usr/share/sddm/themes/{megumin,wuwa-cartethyia}`, active `Current=megumin` in `/etc/sddm.conf.d/theme.conf`. Second custom had `metadata.desktop` bug `Name=enfield`.
- ZZZ mods: `~/zzz-mods` + `~/.local/bin/zzz-mods(760 lines)/zzz-mods-menu(221)/zzz-mods-status(82)` + Waybar `custom/zzzmods` (`exec zzz-mods-status interval 60 return-type json signal RTMIN+8`, pill styled `alpha(@background,0.75)` + `@color5`, icon `󰊳`).
- Caelestia upstream: `caelestia-dots/shell 2.4.0` (Quickshell QML bar/dash/launcher) + `caelestia-dots/caelestia` (Lua dots) + `caelestia-cli 1.1.2`. Replaces Waybar/SwayNC/Rofi with single `quickshell-git` process. Uses `materialyoucolor` (not wallust) for dynamic colours.
- Gap: upstream Caelestia has **zero video wallpaper support** (`is_valid_image` rejects `.mp4`, `Wallpaper.qml` uses `CachingImage` only). User has 5 mp4s (`megumin`, 3× cartethyia 4K, bad-apple) via `mpvpaper`.

## Decision
Migrate to **Caelestia 2.4.0 + Caelestia-AW fork** (`AdiAmbassador/caelestia-aw v1.1.4` patches `Caelestia 2.3.0` + `caelestia-shell-aw` + `caelestia-cli-aw`) to retain video wallpapers natively via Qt6Multimedia.

### Phases Executed 2026-09-08

#### Phase 0 — Backups + Fixes (no sudo)
- `cp -r ~/.config/hypr ~/.config/hypr.bak.nekoro` (also `~/.config.bak` created by `caelestia install`)
- `cp -r waybar → waybar.bak`, `rofi → rofi.bak`, `swaync → swaync.bak`
- `cp ~/.cache/wallust/colors-hyprland.conf ~/wallust-palette-backup.conf`
- `~/qylock/themes/megumin` + `wuwa-cartethyia` → `~/Backups/qylock-pre-caelestia-2026-09-08/` + `~/Backups/qylock-*` + `/tmp/*.bak`
- Fixed `wuwa-cartethyia/metadata.desktop`: `Name=enfield` → `wuwa-cartethyia`
- `mkdir -p ~/Pictures/Wallpapers/Animated && cp ~/.config/wallpapers/*.mp4 → Animated/ (5) && cp *.{jpg,png} → Wallpapers/ (28)` — Caelestia convention (`Paths.wallsdir`)

#### Phase 1 — Install Caelestia + AW (required SUDO_ASKPASS)
- `paru -S caelestia-cli caelestia-shell` — resolved providers `1/1`, conflict `quickshell → quickshell-git` (first failed with `dart-sass/uv` 404 on UK mirrors, fixed via `pacman -Syy` then `pacman -R quickshell && pacman -U quickshell-git-0.3.1.r10.g2d3b3e9-1`)
- `caelestia install --noconfirm` — failed first as `sudo -A caelestia` (wrote to `/root/.config`), succeeded as `SUDO_ASKPASS=/tmp/askpass2.sh SUDO_PASS=damiete@91 caelestia install --noconfirm` (user `aeon`). Created `~/.config/hypr/hyprland.lua:1767` + `hyprland/*.lua` (11 modules) + `variables.lua:6066` + `scheme/`.
- `git clone https://github.com/AdiAmbassador/caelestia-aw.git ~/.local/share/caelestia-aw && patch.sh` — prompted `asusctl` (answered `y`), built via `cmake -DVERSION=2.3.0 -G Ninja` → `/etc/xdg/quickshell/caelestia` + patched `site-packages/caelestia/utils/wallpaper.py` (adds `is_video`, `djb2_hash`, `extract_thumbnail` via `ffprobe 30% + ffmpeg scale=-1:720`, `convert_video` via first frame). Verified `VideoWallpaper.qml:6810` exists.

#### Phase 2 — 1:1 Keybind Replica
- Created `~/.config/caelestia/hypr-vars.lua:1108` — overrides `terminal kitty`, `fileManager dolphin`, `windowBorderSize 2`, `rounding 10`, `opacity 0.825/0.3`, `blur 5/2`, `gaps 5/20` + disables conflicting Caelestia defaults (`kbMoveWindow F13`, `kbResizeWindow F14`, `kbCloseWindow F15`, `kbPinWindow F16`, `kbMusicWs F17`, `kbCommunicationWs F18`, `kbTodoWs F19`, `kbBrowser F20`, etc.) to avoid duplicate binds.
- Created `~/.config/caelestia/hypr-user.lua:9166` (152 lines, `luac -p` OK) — `hl.env` cursor/PATH, `hl.config` input `gb/follow_mouse`, gestures `3 horizontal/close + 4 pinch`, `window_rule` pip/dashboard, `wind` curves `6/5`, 28 binds:
  - `SUPER+Z kitty`, `X killactive`, `SUPER ALT+C → caelestia launcher run`, `SHIFT+C → game`, `ALT+SPACE → caelestia drun`, `E vscodium`, `R vinegar`, `D dolphin`, `CTRL SHIFT+esc btop`, `V cliphist`, `Q/ALT+Q/SHIFT+Q hyprshot`, `O opaque`, `F/SHIFT+F/ALT+F floating`, `P pseudo`, `J togglesplit`, `N→controlCenter`, `L→session`, `B/SHIFT+B bar toggle`, `SHIFT+W `caelestia wallpaper -r`, `W→launcher wallpaper`, `M→zzz-mods-menu`, `S magic`, `SHIFT+slash show-keybinds`, plus base `SUPER arrows`, `1-10 workspaces`, media `XF86*`, mouse drags preserved via Caelestia defaults.
- `hyprland.lua` loads via `package.path ~/.config/caelestia/?.lua` → `require("hypr-vars")` overrides `variables` → `require("hypr-user")` at end.

#### Phase 3 — Performance Mode (Aggressive)
- Replaced `~/.local/bin/nekoroshell/nk-gamemode` (`animations:enabled 0 + drop_shadow 0 + blur 0 + gaps 0 + border 1 + rounding 0 + pkill mpvpaper/swww`) with `SUPER SHIFT+G` Lua toggle in `hypr-user.lua`:
  - Perf ON: `hyprctl --batch` `animations 0 blur 0 drop_shadow 0 gaps 0/0 border 1 rounding 0 active/inactive 1 misc:vfr 1` + `pkill mpvpaper/swww/awww` + `powerprofilesctl set performance` + notify
  - Perf OFF: `hyprctl reload` + `powerprofilesctl set balanced` + restore wallpaper
- Keeps `hypr-nice` renicer (`~/.local/bin/nekoroshell/hypr-nice`) + `power-profiles-daemon` Waybar module replaced by Caelestia power.
- AW `WallpaperPauser.qml` adds auto-pause (`≥2 windows` or `≥70% coverage` or `onBattery` if enabled, `50ms` debounce + `150ms` resume, HW decode `VAAPI/VDPAU/CUDA/VULKAN/DRM` via `QT_FFMPEG_DECODING_HW_DEVICE_TYPES`; tested `VAAPI ideal/no lag` per AW docs).

#### Phase 4 — ZzzMods Applet (Option A — Patch Bar.qml)
- Choice: **Option A** (hard-patch `Bar.qml` + `ZzzMods.qml`) over B (tray daemon) or C (dual bar). Rationale: survives as user `~/.config/quickshell/caelestia` (copied from `/etc/xdg/quickshell/caelestia`), pill matches Waybar styling, no extra process.
- Created `~/.config/caelestia/components/ZzzMods.qml` → copied to `~/.config/quickshell/caelestia/components/ZzzMods.qml` (qmllint 0):
  - Imports `Caelestia.Config`, `qs.components`, `qs.services`, `Quickshell.Io`; `Process zzz-mods-status + Timer 60s` parsing JSON `{"text":"󰊳","tooltip":"c→mod"}` (tested `8 active mods`), `StyledRect radius Tokens.rounding.full color alpha(m3surfaceContainer,0.75) border m3Primary` + `StyledText m3Primary` + `MouseArea → Quickshell.execDetached zzz-mods-menu + refresh 2.2s`
- Patched `~/.config/quickshell/caelestia/modules/bar/Bar.qml:201` → added `DelegateChoice roleValue:"zzzmods"` Loader for component (qmllint 0); fixed earlier `Appearance` → `Tokens`/`Colours` mismatch after inspecting `Clock.qml:60`.
- Created `~/Documents/caelestia-bar-zzz.patch` (22-line diff, re-apply after `paru -Syu caelestia-shell` which overwrites `/etc/xdg`)
- Created `~/.config/caelestia/shell.json:10` enabling `bar.entries` `logo/workspaces/spacer/activeWindow/spacer/tray/clock/zzzmods/statusIcons/power` + `background.wallpaperEnabled true`
- `~/.config/quickshell` hierarchy fixed: `chown aeon:aeon` + moved `assets/components/modules/services/utils/shell.qml` into `caelestia/` subdir (initial `cp -r /etc/xdg/quickshell/caelestia ~/.config/quickshell/` created wrong top-level, corrected).

#### Phase 5 — Cutover State
- Hyprland still running NeKoRoSHELL hyprlang (started `17:41` before lua existed). `hyprctl eval` → `eval is only supported with the lua config manager`, `hyprctl reload` returns `ok` but does not switch parser. Requires **reboot/logout** for Hyprland to detect `hyprland.lua` and start in lua mode (verified `gaps_in 5 rounding 10` already matches but binds still show `customize wallpaper random` legacy).
- `hyprctl binds -j` currently 71 binds (legacy), after lua will be >100 with caelestia + hypr-user.
- Video wallpapers ready: `caelestia-aw` `ffmpeg` thumbs at `~/.cache/caelestia/videothumbs/<hash>.jpg` (16 workers, `djb2_hash`), MaterialYou via `convert_video` first frame, HW decode selectable in Caelestia Nexus Settings (`VAAPI` recommended, fallback SW).

## Rationale
- **Lua migration non-optional** — 0.57 drops hyprlang; Caelestia already Lua-native (`hl.config`, `hl.bind`, `hl.window_rule`, etc. per `/usr/share/hypr/stubs/hl.meta.lua:67kB`).
- **Caelestia-AW chosen over vanilla Caelestia** — vanilla lacks video support (`is_valid_image` rejects `.mp4`, `Wallpaper.qml` only `CachingImage`). AW adds `MediaPlayer+VideoOutput` double-buffered (`playerA/B`, `Timer 100ms` swap), `scale=-1:720` thumbs, `materialyoucolor` from representative frame, `pauseOnBattery/pauseOnWindowOverlap` + `hwDecoder` persistence. Preserves 5 mp4s without `mpvpaper __NV_PRIME_RENDER_OFFLOAD/nvdec` hack.
- **1:1 keybinds via hypr-vars + hypr-user** — Caelestia's `variables.lua` is overrideable via `hypr-vars.lua` (`require("hypr-vars")` merges), and `hypr-user.lua` is appended (`require("hypr-user")`). Disabling conflicting defaults via `F13-23` unused keys avoids duplicate dispatches (Hyprland last bind wins, but duplicates clutter `hyprctl binds`).
- **Kill old stack** — Waybar/SwayNC/Rofi/Wlogout + `awww/swww/mpvpaper` + `wallust` are redundant; Caelestia `quickshell-git` replaces with single `WlrLayerShell` bar/dash/launcher/sidebar/notifications/OSD/lock. Reduces layer count from 3 to 1, RAM ~90-150 MB vs 60-80 MB but less compositor churn. `hypr-nice` kept for renice.
- **ZzzMods Option A** — `bar.entries` is typed `EntryList` (`logo/workspaces/spacer/activeWindow/tray/clock/statusIcons/power`) with no native `custom`; PR #1453 `bar: add custom entries` not merged. Hard-patching `Bar.qml` in user `~/.config/quickshell/caelestia` survives config reloads (`shell.json` watched) and mirrors Waybar `custom/zzzmods` (`interval 60 + RTMIN+8 → Process+Timer + MouseArea`). Tray daemon (B) would be smaller but icon-only; dual bar (C) layer conflicts.
- **SDDM preservation** — `megumin` active (`/etc/sddm.conf.d/theme.conf`), 2 customs untracked in `~/qylock` (32/26 MB) would be lost on `git reset --hard` or `caelestia-sddm-theme` install (overwrites `Current=caelestia`). Backed up before `caelestia install`.

## Consequences
- **Positive:** Lua-ready for 0.57, video wallpapers native with HW decode + auto-pause (battery/70% rule) + MaterialYou per video, keybinds preserved (including `ALT+SPACE` drun), aggressive perf mode tied to `powerprofilesctl`, ZzzMods pill in bar, wallpapers moved to `~/Pictures/Wallpapers/Animated` for launcher picker.
- **Negative / Maintenance:**
  - Every `paru -Syu caelestia-shell/cli` overwrites `/etc/xdg/quickshell/caelestia` + `site-packages/caelestia` → must `cd ~/.local/share/caelestia-aw && git pull && bash patch.sh` (AW pinned `2.3.0` while upstream is `2.4.0`, few-days delay expected).
  - `~/.config/quickshell/caelestia/modules/bar/Bar.qml` patch must be re-applied after each shell update (saved at `~/Documents/caelestia-bar-zzz.patch`).
  - `~/.config/hypr/hyprland.conf` + `conf.d/` remain on disk but ignored after lua takeover; delete only after reboot survives 0.57.
  - `hypr-user.lua` uses `hl.dsp.set_prop` — verify against `hl.meta.lua` (51 dispatchers) after reboot; if invalid, fallback to `hl.dispatch`.
- **Video performance:** QtMultimedia SW fallback heavier than `mpv --hwdec=nvdec`; 4K may lag on low-end per AW warning. Select `VAAPI` in Nexus Settings, requires `libva-nvidia-driver` for NVIDIA; fallback to SW if driver missing (CUDA/VULKAN slight/2s lag per AW).
- **SDDM:** `caelestia-sddm-theme` not installed; installing would shadow `megumin`. Re-apply via `sudo bash ~/qylock/sddm.sh` selecting `megumin`.
- **Waybar/SwayNC/Rofi**: to be killed after reboot via `pkill waybar swaync swww awww mpvpaper` if lua active.

## Alternatives Considered
- **Vanilla Caelestia (no AW)** — rejected: would sacrifice all 5 mp4s or require `ffmpeg thumb → caelestia wallpaper -f thumb` wrapper + `background.wallpaperEnabled false` hybrid, more friction.
- **Keep NeKoRoSHELL + `hyprlang2lua` conversion only** — rejected: dots unmaintained, no 0.57 support, still need bar/launcher replacement.
- **Hybrid keep `mpvpaper` + disable Caelestia background** (`shell.json background.wallpaperEnabled false` + `check-video.sh` + `postHook` ffmpeg) — considered as fallback if AW unstable; AW supersedes it.

## Verification
- `pacman -Q`: `caelestia-cli 1.1.2-1`, `caelestia-shell 2.4.0-1`, `quickshell-git 0.3.1.r10.g2d3b3e9-1`, `hyprland 0.56.2-2`
- `ls`: `~/.config/hypr/hyprland.lua:1767` exists, `~/.config/hypr/hyprland.lua` imports `hypr-vars.lua` + `hypr-user.lua`, `variables.lua:6066` shows `kbMoveWindow SUPER+Z` etc.
- `luac -p ~/.config/caelestia/hypr-{vars,user}.lua` → OK, `qmllint` ZzzMods/Bar.qml → 0, `hyprctl reload` → ok (but still hyprlang until reboot)
- `hyprctl binds -j` currently 71 (legacy); after reboot expect `SUPER+Z kitty`, `SUPER+M zzz-mods-menu`, `SUPER+W caelestia wallpaper` etc.
- `zzz-mods-status` → `{"text":"󰊳","tooltip":"alice→Alice Bunny Maid... yixuan 8 mods"}`
- `~/Pictures/Wallpapers/Animated/*.mp4` 5, `Wallpapers/*.{jpg,png}` 28, thumbs not yet generated (requires launcher Refresh post-reboot)

## Absolute Paths
- Backups: `~/.config/hypr.bak.nekoro`, `~/.config.bak`, `~/.config/waybar.bak`, `~/.config/rofi.bak`, `~/.config/swaync.bak`, `~/wallust-palette-backup.conf`, `~/Backups/qylock-pre-caelestia-2026-09-08/{megumin,wuwa-cartethyia}`, `/tmp/megumin|wuwa-sddm.bak`
- Dots: `~/qylock` (`Darkkal44/qylock` `main@db61a97`), `~/NeKoRoSHELL`, `~/.local/share/caelestia-aw` (`AdiAmbassador/caelestia-aw v1.1.4`, `caelestia-shell-aw`, `caelestia-cli-aw`)
- Caelestia: `~/.config/hypr/hyprland.lua`, `~/.config/hypr/{variables.lua,hyprland/*.lua,scheme/}`, `~/.config/caelestia/{hypr-vars.lua,hypr-user.lua,components/ZzzMods.qml,shell.json}`, `~/.config/quickshell/caelestia/{shell.qml,modules/bar/Bar.qml,components/ZzzMods.qml}`, `/etc/xdg/quickshell/caelestia/modules/background/{Wallpaper.qml,VideoWallpaper.qml,WallpaperPauser.qml}`, `/usr/lib/python*/site-packages/caelestia/utils/wallpaper.py`, `~/Pictures/Wallpapers/{*,Animated/*.mp4}`, `~/.cache/caelestia/{videothumbs/,wallpaper/}`, `~/.local/state/caelestia/{scheme.json,dots-state.json}`
- SDDM: `/usr/share/sddm/themes/{megumin,wuwa-cartethyia,enfield,wuwa}`, `/etc/sddm.conf.d/theme.conf`, `/etc/sddm.conf.d/kde_settings.conf`
- Hypr: `/home/aeon/.config/hypr/{hyprland.conf,conf.d/06-keybinds.conf,user/configs/keybinds.conf,scripts/capslock-notify.sh}`, `/usr/share/hypr/{hyprland.lua,stubs/hl.meta.lua}`

## Next Steps
- Reboot → `hyprctl eval "print('lua active')"` + `hyprctl binds -j` verification
- Launcher `SUPER >wallpaper` → Animated → Refresh → test `megumin...mp4` playback + colour extraction
- Test `SUPER SHIFT+G` perf toggle + `powerprofilesctl get`
- After confirming lua, `pkill waybar swaync` and later delete `hyprland.conf` before 0.57


---

## Amendment 2026-09-08 — Restore Pre-Caelestia Terminal Config

### Context
`caelestia install --noconfirm` backed up `~/.config` to `~/.config.bak` and overwrote terminal configs (`fastfetch`, `btop`, `starship`, `fish`, `cava`, `foot`) with Caelestia's minimal/white-box theme. User requested restoration of old Megumin-themed term config.

### Decision
Restored from `~/.config.bak` to `~/.config`:
- `fastfetch/config.jsonc` — Megumin_Icon (`~/Downloads/Megumin_Icon-removebg-preview.png`), separator ` : `, red/yellow/green/blue boxed modules (OS, kernel, packages, display, terminal, WM, title, cpu, gpu, memory, OS Age `stat -c %W /`, uptime, colors circle) — replaced Caelestia's `logo null` + `│` pipe box.
- `btop/btop.conf` — `color_theme Default` + `theme_background true` — replaced Caelestia's `caelestia` theme + `false`.
- `starship.toml` — simple two-line `format $username$hostname$directory$git_branch$git_status + $character` + `[directory cyan, git_branch purple, git_status red]` — replaced Caelestia's 117-line `nix_shell$container$fill$git_metrics` heavy prompt.
- `fish/config.fish` — 519-line `converted from .zshrc` (`fastfetch` on `is-interactive` except vscode, `starship init`, `fish_add_path ~/.local/bin + ~/.npm-global/bin + LM Studio`) — replaced Caelestia's `eza/zoxide/direnv/abbrs + cat sequences.txt + user-config.fish` variant (1303 lines). Kept `fish/functions/fish_greeting.fish` (caelestia extra, harmless).
- `cava/config` — restore full `mode/sensitivity/bars` commented template — replaced Caelestia's optimized 2-line framerate template.
- `kitty/kitty.conf` — unchanged (`include ~/.cache/wallust/colors-kitty.conf`, JetBrains Mono, `shell fish`, `padding 5 10`, `cursor_trail 3`) — identical in bak, no restore needed; `wallust` include retained even though `wallust` theming is now dormant (Caelestia uses `materialyoucolor` sequences).

Kept current Caelestia versions at `~/.config/caelestia-term-backup-2026-09-08/` (`fastfetch-caelestia.jsonc`, `btop-caelestia.conf`, `starship-caelestia.toml`, `fish-caelestia.fish`, `cava-caelestia.config`) for reference.

Rationale: User explicitly prefers Megumin fastfetch/box aesthetic and simple starship/btop over Caelestia's theming. Terminal theming is orthogonal to bar/launcher (which remains Caelestia `quickshell-git` + `materialyoucolor`).

Verification: `fastfetch` prints Megumin boxed output, `btop` shows Default theme, `head` checks pass.

---

## Amendment 2026-09-08 — Fish Double-Fastfetch + Opaque Dispatch Fix + Pre-Reboot Keybind Audit

### Context
- `fish_greeting.fish:1` (Caelestia) printed 5-line `______  / ____/` ASCII + `fastfetch --key-padding-left 5`, duplicating `config.fish:4`'s `fastfetch` (once per greeting + once per interactive startup) → term showed Caelestia tag + double fastfetch.
- `hypr-user.lua:89` used `hl.dsp.set_prop({prop="opaque",value="toggle"})` — `hl.meta.lua:925` declares `set_prop` but Hyprland wiki `setprop` dispatcher signature is `active opaque toggle` via `hyprctl dispatch`; stub usage uncertain for lua `hl.dsp` wrapper.
- `hyprctl eval` still error `eval is only supported with the lua config manager` → Hyprland still hyprlang (started `17:41` before `hyprland.lua:1767` created `20:30`), `hyprctl reload` does not switch parser; reboot required.
- User asked final verification that 1:1 keybinds will survive lua takeover.

### Decision
- **Term:** Deleted Caelestia's `fish_greeting.fish:10` and replaced with empty `function fish_greeting # no greeting` at `~/.config/fish/functions/fish_greeting.fish:1`. Now `fish -i -c 'exit'` prints single Megumin box (verified `fish -c 'functions fish_greeting'` shows no greeting, `fastfetch 2>&1 | head` once). Kept `fish/config.fish:4` single `fastfetch` guard `if test "$TERM_PROGRAM" != "vscode"`.
- **Hypr opaque:** `hypr-user.lua:89` `hl.dsp.set_prop(...)` → `exec("hyprctl dispatch setprop active opaque toggle")` — deterministic via `exec_cmd`, `luac -p` still OK, `hyprctl reload` still `ok`.
- **Keybind audit:** `hyprctl binds -j` legacy `71` binds: all 28 NeKoRoSHELL expected present except `SUPER ALT+C` (`launcher run`) and `SUPER+F / SHIFT+F` (`fullscreen 1/0`) flagged `MISSING/LUA_ONLY` only because legacy strings are `customize wallpaper random` vs lua `caelestia wallpaper -r` and `fullscreen,1` syntax difference — functional equivalents. Lua staged `30 hl.bind` in `hypr-user.lua:68` (counts `grep hl.bind | wc -l` → 30) + `hypr-vars.lua:1108` disables `kbMoveWindow F13` etc. (`luac -p` OK for all). `hyprctl binds | grep` confirms `SUPER+Z kitty`, `V cliphist`, `Q hyprshot`, `M zzz-mods-menu`, `SHIFT+G nk-gamemode` currently OK; `SUPER+F` will be `hl.dsp.window.fullscreen` after reboot.

### Verification
- `qmllint` `ZzzMods.qml` + `Bar.qml` 0, `luac -p` all lua OK
- `hyprctl configerrors` empty, `hyprctl getoption general:gaps_in` `5` `rounding 10` matches legacy+lua
- `zzz-mods-status` → `8 active mods`, `hyprctl binds` 71 pre-reboot; post-reboot expected `SUPER+Z kitty`, `SUPER+M zzz-mods-menu`, `SUPER+W caelestia wallpaper`, `SUPER ALT+SPACE drun` preserved

### Next Step
- Reboot → Hyprland picks `hyprland.lua` → `hyprctl eval "print('lua active')"` must not error → re-verify `hyprctl binds -j` and `SUPER SHIFT+G` perf + Animated wallpaper Refresh

---

## Amendment 2026-09-12 — Dashboard ZZZ tab + Home (Enka live, UID + HoYoLAB keys)

### Context
- Bar pill from Phase 4 (`Bar.qml` + `ZzzMods.qml`) wasn't enough — wanted account-level status inside the top dashboard, not just active-mod count.
- `Enka ZZZ` (`https://enka.network/api/zzz/uid/`) is now off maintenance, so public profile fetch works again. Private Battery/engagement still needs opt-in HoYoLAB cookie.
- Keys added as needed: `~/.config/zzz-mods/account` (UID) + `~/.config/zzz-mods/hoyolab-cookie` (`600`). Values redacted here — paths/perms only.

### Decision
Dashboard gets a permanent **ZZZ tab** (index 1) with **Home | Mods** sub-tabs, Home default. `SUPER+M` repointed from rofi `zzz-mods-menu` to the dashboard tab.

### Changes
- **`~/.config/quickshell/caelestia/modules/dashboard/Content.qml:11,19-33`** — `import qs.modules.zzzmods as ZzzMods`, insert `{ component: zzzComponent, iconName: "extension", text: "ZZZ", enabled: true }` between Dashboard and Media. Always enabled (ignores `Config.dashboard.show*`). `zzzComponent` → `ZzzMods.ZzzTab`.
- **`~/.config/quickshell/caelestia/modules/zzzmods/ZzzTab.qml:24-70`** — pill sub-bar `Home | Mods`, `subTab 0` default → `Home{}`, `1` → `Content{}` (existing mod swapper: char list, activate/archive, delete, keybinds stub).
- **`~/.config/quickshell/caelestia/modules/zzzmods/Home.qml:579`** — homepage:
  - Local counts via `zzz-mods-json --status` (`statusProc`), header `"<n> chars • <n> active • <n> archived"`.
  - Account card: UID field → `fetchEnka()` persists to `account` file, `curl -sL --max-time 15 https://enka.network/api/zzz/uid/<uid>`. Parses `PlayerInfo/avatarInfoList` (both casings), shows `Nickname • IK <level>` + `<n> showcased` strip (`slice(0,12)`). `uidLoadProc` restores saved UID on load.
  - Maintenance fallback kept: `enkaMaintenance` detects `"data service"|"maintenance"` in error → tertiary banner `"Enka ZZZ is under maintenance — showing local mods only..."`.
  - Private note via `zzz-zzz-note --note` (`noteProc`): Battery bar (`current/max` + `Full in h/m`), engagement, weekly, hollow-zero. `noteTimer 600s` refresh. `cookieCheckProc` checks `hoyolab-cookie` presence (`linked/missing`); auto-refresh when linked. `ltuid_v2`-missing hint when cookie lacks numeric id. HoYoLAB/Enka open buttons (`xdg-open`).
- **`~/.config/quickshell/caelestia/modules/Shortcuts.qml:50-66`** — `CustomShortcut name: "zzzmods"` toggles `dashboardTab=1 + dashboard=true`, else closes (`dashboard=false`). Fullscreen-guarded.
- **`~/.config/caelestia/hypr-user.lua:106-107`** — `SUPER+M → hl.dsp.global("caelestia:zzzmods")` (was rofi `zzz-mods-menu`).
- **Keys (files, not keybinds):**
  - `~/.config/zzz-mods/account` — plain UID, written on Fetch (`mkdir -p + printf`), read on Home load. Present (10B, 2026-09-10).
  - `~/.config/zzz-mods/hoyolab-cookie` — `ltoken_v2 + ltuid_v2` paste, `chmod 600`. Present (512B, 2026-09-10). UI text documents the path + `sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note` + DS-signing note.
  - `~/.config/zzz-mods/config` unchanged: `ZZMI_BASE=.../twintaillauncher/extras/xxmi/zzmi`, `ARCHIVE_DIR=~/.local/share/zzz-mods/archive` (outside ZZMI tree so launcher wipes can't take it).
- **Helpers:** `~/.local/bin/zzz-mods-json` (status/activate/archive) + `~/.local/bin/zzz-zzz-note` (`--note`).

### Verification
- `qmllint` on `ZzzTab/Home/Content.qml` + `dashboard/Content.qml` + `Shortcuts.qml` → 0.
- `SUPER+M` opens dashboard ZZZ tab; again closes; fullscreen client blocks toggle (by design).
- UID Fetch populates name/IK-level/showcase count; `cat account` persists; reload restores field.
- Cookie linked → pill `cookie saved` + Battery bar + engagement rows; `ls -l ~/.config/zzz-mods/` shows `hoyolab-cookie -rw-------`.
- No secrets pasted in vault/shell — files stay `~/.config/zzz-mods/` only.

### Consequences / Maintenance
- `paru -Syu caelestia-shell` overwrites `dashboard/Content.qml + Shortcuts.qml + Panels.qml` (same drill as Bar patch + `GameMode.qml` toast) → re-apply ZZZ tab + `zzzmods` shortcut after every update. User-local `modules/zzzmods/*` survives.
- Cookie file never committed/copied; `chmod 600` enforced. Enka may re-enter maintenance → banner path stays, local mods still work.
- `Wrapper.qml` (`modules/zzzmods/Wrapper.qml`) is the standalone-drawer variant; dashboard path uses `ZzzTab` directly — don't confuse the two when re-patching `Panels.qml`.

---

## Amendment 2026-09-12 (pm) — Home grid + portraits + keybind cleaning

### Context
- The stacked full-build cards from the morning amendment blew past 1080p dashboard space (Wrapper drops from top, no scroll — tall content falls off-screen).
- Enka serves all needed images (`https://enka.network/ui/zzz/...` all 200: circle 40KB, splash 1MB, weapon/suit ~18KB) — verified with `curl`.
- Keybind popup showed raw 3dmigoto tokens (`No_Alt No_Ctrl left`, `KeySwap_1_12`) — unreadable.

### Decision
Home becomes **agent grid (left) + account/battery rail (right)**; tiles show remote portraits with hover-expand builds; keybinds cleaned into real binds with outfit/UI grouping.

### Changes
- **`~/.local/bin/zzz-enka-showcase`** — added `portrait` (`CircleIcon`), `splash` (`Image`), `weapon.icon` (`ImagePath`), disc `setIcon`, all as `https://enka.network + path`. Verified: 6/6 portraits, 4/4 equipped weapons (2 agents unequipped — correct).
- **`modules/zzzmods/Home.qml`** — `implicitWidth 900 → 1280`; `mainCol` gains body `RowLayout`: left showcase `Grid { columns: 4 }` (left-aligned, 7-8 tiles of 208px: 72px portrait + name + `Lv + S/A profession` + weapon line; hover flips `expanded` revealing skills flow + disc lines) + right rail 320px (account card top-right, Battery/note + ltuid hint + HoYoLAB card bottom-right). Old stacked `showcaseCol` block deleted. UID auto-fetch kept.
- **`~/.local/bin/zzz-mods-json --keybinds`** — new `display` (`Ctrl+←`, `Alt+←`, `←`, `5`, `H`), `label` (`KeyJacketColor → Jacket Color`; indexed `KeySwap_N_M → $var · options`), `group` (`ui` for KeyHelp/KeyMenu/KeyToggleUI, else `outfit`), `isToggle`. Fixed two heredoc `$` expansions (`$swapkey13` docstring, `(\$...)` regex → `([$]...)`).
- **`modules/zzzmods/Content.qml`** — keybind popup now renders `display` pills + `label · var`, outfit binds first with a separate dimmed `UI` section. Toggle-only rule: keeps every `[Key*]` with a `key =` line (all observed types cycle/hold/Toggle are toggles); non-Key sections already excluded.
- **Deferred:** repo/GitHub consolidation (`~/zzz-mods` vs `~/.local/bin` drift, 3 helpers uncommitted, `main` ahead 1, SSH remote unreachable) — parked per user, after this.

### Verification
- Braces/brackets/parens balanced in both QMLs (`qmllint` exits 255 on all files incl. untouched baseline — env noise, not our change).
- `zzz-enka-showcase 1505631347` → 6 agents, real names, portraits/weapon icons resolve.
- `zzz-mods-json --keybinds` Ye Shunguang → 21 cleaned (`← | $swapkey0 · 2`); Orphie → 10 (`Ctrl+← | Hands`, `Alt+← | Jacket Color`); missing mod → empty list.
- Shell restart needed (`caelestia shell -k`) to see grid + portraits.
- **Bug fixed same day:** grid rendered empty — bare `Grid` positioner reports no implicit size, collapsing the card (plus `clip` hid the overflow). Swapped to `GridLayout` + `Layout.preferredWidth: 208` tiles, `Layout.minimumWidth: 600` left / `Layout.maximumWidth: 320` rail. Verified via screenshot: 4-across tiles with portraits, hover-expand builds, rail side-by-side.
- **Follow-up polish (same day):** hover now dims sibling tiles (`hoveredAgent` + opacity `Behavior`); expanded tile is a mini info grid (skills 3-col `GridLayout`, discs grouped by set with suit icons); weapon icons in tile headers (plain `width/height` is ignored inside layouts — must use `Layout.preferred*` + `sourceSize`); account card spiced with namecard banner, gold title text (`ColorA/B`), signature line, medal icons row (PFP `AvatarId 2021` unresolvable in store → hidden gracefully); `Content.qml` char switch clears stale `selectedMod`/sheet via `onSelectedCharChanged`. New profile stores (`pfps/namecards/medals/titles.json`) in `enka-store`; skin-aware portraits (`SkinId` → `Skins`, all 0 today). All screenshot-verified.
- **Skill pill spill fix:** 3-col cells (~60px) overflowed `Special 12` — now 2-col with `clip` + elide. Verified hovered.
- **Mod preview window ("Big Gertha"):** `zzz-mods-json --preview` decodes kind (mesh-swap/texture-only/fx/gui), size, ext counts, body-part × map matrix from filenames, mesh slots/verts from `draw` lines, toggle counts, root-txt notes, author `H.png`, + ImageMagick-cached Diffuse thumbnails (`~/.cache/caelestia/zzz-previews/`, BC7 verified). `Content.qml` Preview button (with Keybinds) opens a right-docked segment (chars|mods|preview): image, kind/size/active, stat line, part chips, notes, thumb strip; stale-safe reload on mod/char switch. Screenshot-verified on Miyabi (99MB, Hair/Body/Face, 11289 verts).

---

## Amendment 2026-09-12 (pulls) — ZZZ Signal Search history scraping (decided, not built)

### Context
- Home tab shows Enka showcase + Battery; mod preview decoding (DDS → cached PNG thumb via new `zzz-mods-json --preview`, QML `Image` in action sheet) was scoped just before this.
- User asked if pull history can be scraped, accepting manual refresh cadence ("open pull history every once in a while"). Follow-up: keep our own local JSON so pulls aging past Hoyo's 6-month server window are never lost.

### Findings (verified read-only 2026-09-12)
- Game data: `/home/aeon/.local/share/sleepy-launcher/Zenless Zone Zero/ZenlessZoneZero_Data/` with versioned `webCaches/<ver>/` (glob the version, don't hardcode — observed `2.51.0.0`).
- Wine prefix: `/home/aeon/.local/share/twintaillauncher/compatibility/prefixes/nap_global/lslazqgf57lojkqq0pj2gid7/pfx/`; `Player.log` at `drive_c/users/steamuser/AppData/LocalLow/miHoYo/ZenlessZoneZero/` has 0 `getGachaLog` hits (stale Aug 23 / Unity doesn't log it) — not the source.
- `webCaches/.../Cache/Cache_Data/data_2` (touched Sep 6) contains a **complete** gacha URL: host `public-operation-common-sg.hoyoverse.com/common/gacha_record/api/getGachaLog` with `authkey + game_biz + region + gacha_type + end_id` all present (key redacted during inspection). Authkey itself expired (~24h life) but extraction mechanism proven on real disk.
- `genshin.py 1.0.0` installed with `Game.ZZZ` + `ZZZBannerType` (1 standard, 2 character, 3 W-engine, 5 Bangboo, 102/103 rescreening) + game-agnostic `_get_gacha_page(game=...)` / `request_gacha_info` — no raw HTTP needed. `wish_history` is Genshin-only; use the generic page API.

### Decision
Build **`~/.local/bin/zzz-zzz-pulls`** (python3 + genshin.py, mirroring `zzz-zzz-note` conventions) with three subcommands, plus **pity chips on Home** and a **Pulls sub-tab** (`Home | Mods | Pulls` in `ZzzTab.qml`):
- `--extract-authkey` — scan `webCaches/*/Cache/Cache_Data/data_*` (split on `1/0/`, newest valid `getGachaLog` URL, cheap `size=1` probe), strip to retained params (`authkey authkey_ver sign_type game_biz lang`), write `~/.config/zzz-mods/gacha-authkey` `chmod 600`. `Player.log` grep as fallback. Never prints the key. Manual URL paste as guaranteed fallback regardless of prefix weirdness.
- `--fetch [uid]` — paginate each banner via `end_id`, stop when newest returned `id` matches stored newest `id` (incremental; first fetch takes all pages until empty = up-to-6-month baseline). Merge into `~/.local/share/zzz-mods/pulls/<uid>.json` (per-UID, newest-first, deduped by `id`). Expired key → `{"error": "authkey expired — open Signal Search History in game, then Refresh"}`.
- `--stats [uid]` — pure local, no network: per-banner pulls-since-last-S, A-rank drought, S-rank history (name/date/pulls-ago), totals, date range, `updated`. Pity caps stay named constants verified at build, not assumptions.
- **Local JSON is the archive, not a cache:** store full pull objects (never bare counts — counts/pity always derived so they can't drift); fetch path has no delete code path; UID from pull data sanity-checked against `~/.config/zzz-mods/account`, refuse to merge on mismatch.
- **Coverage guardrail (the anti-loss mechanism):** file stores fetch timestamps; Pulls tab shows `Updated X ago — N pulls, <range>` healthy vs `Updated 5+ months ago — refresh soon, pulls older than 6 months are lost permanently` warning. Refresh cadence "every month or two" makes loss impossible. Known limits: ~1h API delay on new pulls; first fetch can't recover anything already past 6 months.
- **UI:** Home gets a pity-chip strip (one chip per banner: current pity + last S name; one extra `--stats` Process, zero network; quiet empty state pre-first-fetch). Pulls tab: banner selector, pity counters, S-rank history, Refresh button (`--extract-authkey` → `--fetch`), inline prerequisite text ("open Signal Search → History in game first").
- **Security:** `gacha-authkey` `chmod 600` next to `hoyolab-cookie`; QML never displays it; no secrets in vault/shell.

### Verification (so far)
- Cache URL completeness confirmed via redacted strings extraction (params list, host) — mechanism proven, live fetch not yet attempted.
- `request_gacha_info` ZZZ-global host routing still needs one live verification call during build.

### Consequences / Maintenance
- `~/.local/share/zzz-mods/pulls/` must be covered by whatever backs up the mod archive (same tree — confirm Backups setup).
- Refresh is manual by design (authkey can't be renewed without opening History in game); dashboard degrades to last-known stats + `updated` age, never blocks or errors.
- Build order: extract → verify on real cache (redacted) → fetch → stats → Home strip → Pulls tab; each terminal-testable before QML.
