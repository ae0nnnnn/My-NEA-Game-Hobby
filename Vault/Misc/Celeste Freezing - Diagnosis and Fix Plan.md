# Celeste Freezing — Diagnosis & Fix Plan (2026-09-10)

## Status (updated 2026-09-15 12:08 — ROOT CAUSE FOUND + FIXED)
- ROOT CAUSE: wine-11.16 `winebth.sys` enumerating every BlueZ LE device into registry. 11,311 WINEBTH sections, 2.5M lines. 4.3M -> 193M in 5 days. wineserver 24.8% + winedevice 61.3% spinning. `bluetoothctl devices` showed ~20 random LE MACs (neighbor spam).
- FIX: killed Wine, pruned all WINEBTH keys (193M -> 3.6M, 89046 lines left), `bluetoothctl power off`, `reg add HKLM\System\CurrentControlSet\Services\WineBth /v Start /d 4` (disabled), `.desktop` added `PULSE_LATENCY_MSEC=60` for micro-freeze audio hitches.
- TEST: 20s boot PASSED — `GAME DISPLAYED 1636ms, DONE LOADING 2652ms`, wineserver 1.0%, reg stays 3.6M, 0 WINEBTH. Saves backed up to `~/Backups/celeste-saves-20260915-1207/` (active = `~/Celeste/Saves/` 17k Sep15, NOT `~/Saves/` 18k Sep9).
- WATCHDOG: `~/.local/bin/celeste-reg-watch` — run before play, warn if >20M.
- TODO: playtest Chapter 1 with BT OFF. If you need BT for controller, leave WineBth disabled — XInput won't need it. Re-enable BT after play with `bluetoothctl power on`. Do NOT re-enable WineBth.
- REBUILT: old 1.4G / 437MB system.reg prefix nuked. Fresh wow64 prefix: system.reg 4.3M, 816M total, `corefonts + d3dx9` only, NO dxvk.conf (wined3d-first per user).
- NOTE: 32-bit requested but impossible — wine-11.16 is wow64-only (`WINEARCH=win32` → "not supported in wow64 mode"). Clean 64-bit is the best available.
- `.desktop`: stripped to `WINEESYNC=1 WINEFSYNC=1 prime-run wine Celeste.exe` (no DXVK_ASYNC, no gamemoderun), added `Path=/home/aeon/Celeste/`.
- Hyprland: added `float on, noanim on, immediate on` for `Celeste.exe|wine|steam_app_504230` + title `Celeste`.
- TEST: 20s boot test PASSED — `GAME DISPLAYED in 2148ms, DONE LOADING in 3513ms`, stayed alive, no new error_log, registry stayed 4.3M. Saves backed up to `~/Backups/celeste-saves-20260910-1611/` (real location `~/Saves/`, NOT Goldberg path — that dir doesn't exist).
- TODO for user: playtest 10min Chapter 1, report freeze; if audio-loop persists add `PULSE_LATENCY_MSEC=60`; native Steam fallback still pending (Celeste not in steamapps/common).

## Applied .desktop state
- `celeste.desktop`: `WINEPREFIX=.../celeste WINEESYNC=1 WINEFSYNC=1 __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia DXVK_ASYNC=1 gamemoderun prime-run wine Celeste.exe`
- `neon-white.desktop`: same pattern, kept `version=n,b`, dropped `NO_WM=1`.
- `geometry-dash.desktop`: dropped `vblank_mode=0 MESA_LOADER_DRIVER_OVERRIDE=zink` (contradicted prime-run), added sync + `PULSE_LATENCY_MSEC=60` + gamemoderun.
- `dxvk.conf` (`dxvk.async = true`) added to all three prefixes.

## Celeste diagnosis (freeze = audio loops, image stuck → render thread starved)
1. **Prefix registry destroyed (primary suspect).** `~/.local/share/wineprefixes/celeste/system.reg` = 436MB / 5.89M lines / 58k sections (normal ~10MB). `wineserver` at 22.5% CPU (should be ~0%) spinning on registry locks. Suspect repeated wine-11.16 wow64 updates + d3dx9 (~40 d3dcompiler DLLs, prefix 856MB) + dxvk appending overrides.
2. **System redlining.** RAM 5.9/7.5GB, 137MB free, 1.2GB zram used (Firefox + Caelestia + Spotify + opencode resident). CPU package 92C (thermal throttle). VRAM 1731/4096MB with only Celeste running.
3. **Compositor + emu friction.** No Hyprland windowrule for Celeste (animated/popin + resize spam hits `Monocle.Engine.UpdateView()` — matches stale 2022 `error_log.txt` XNA crash). Goldberg emu (`steam_appid 504230`, saves in `Goldberg SteamEmu Saves/504230/`) hitches XNA fixed-timestep. Prefix has wine-mono only; Celeste wants .NET 4.5 + XNA 4.0 (`Celeste.exe.config`).
4. Celeste.exe confirmed on NVIDIA (C+G, PID 65541, 42% CPU) — offload works, so NOT an iGPU issue anymore.

## Plan (APPROVAL NEEDED before executing)
- **A:** Kill stuck Celeste.exe + wineserver. Back up `Goldberg SteamEmu Saves/504230/` + `steam_settings/` → `~/Backups/celeste-saves-<date>/`.
- **B:** Rebuild prefix clean as **32-bit** (`WINEARCH=win32`, avoids wow64-experimental warning). Install only `corefonts d3dx9` first; **test wined3d before dxvk** (2D XNA often smoother without DXVK on 4GB card). Defer `dotnet/xna40` unless content-load hitches persist.
- **C:** Test `.desktop` variant without `DXVK_ASYNC` + `gamemoderun` to isolate suspects. Add Hyprland rule (float, noanim, immediate). Add `PULSE_LATENCY_MSEC=60` if audio-loop freeze persists.
- **D:** Test with Firefox/Spotify closed (frees ~1.5GB) to confirm memory-pressure component. Cap to 60fps if thermals stay 90C+.
- **Fallback:** Native Steam Linux Celeste (FNA, AppID 504230, zero wine). Goldberg saves → `~/.local/share/Celeste/Saves/`.

## Open decisions for user
1. Approve kill + rebuild? 2. 32-bit clean vs keep 64-bit? 3. wined3d-first vs keep DXVK? 4. Prep native-Steam fallback in parallel?
