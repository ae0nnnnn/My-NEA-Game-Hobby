# Decision: WuWa Gamescope Isolation via Native Caelestia GameMode (Keybind-Gated)

## Date
2026-09-10

## Context
- Game: **Wuthering Waves** (Steam app `3513350`, UE + AntiCheatExpert) launched via **Steam + Gamescope** (`gamescope ... -- %command%`).
- Symptom: **ACE kicks after joining** (reaches menu/character, disconnected on join). Suspected trigger: Caelestia/Hyprland layers stealing focus or mutating the Gamescope container (opacity/blur/focus events).
- Stack: Hyprland `0.56.2` with **Lua config provider** (`hyprctl status` → `configProvider: lua`), Caelestia shell (`qs -c caelestia`), active config `~/.config/hypr/hyprland.lua` → `hyprland/rules.lua` + `~/.config/caelestia/hypr-user.lua`.
- `~/hypr/` is a dead backup (Jun 29); `windowrulev2 = ...` INI syntax is legacy on 0.56 — Lua path is authoritative.
- `rules.lua:120-124,181` already tags `gamescope` (+ `steam_app_[0-9]+`) with `game_tag` → `opaque + immediate + idle_inhibit always`. So `immediate` for Gamescope was already covered.
- Global opacity rule (`rules.lua:43`, `0.95 override`) matches only `fullscreen=false`, so fullscreen Gamescope already dodges it.
- Misc: `focus_on_activate=true`, `on_focus_under_fullscreen=2`; bar `persistent:true`, wallpaper enabled — all focus-steal vectors for ACE.

## Decision
Retire the custom `SUPER+SHIFT+G` perf toggle and delegate to **Caelestia native GameMode**, with WuWa Gamescope isolation **gated behind the same keybind** (not always-on, not GUI-toggleable).

### Comparison: custom perf vs native GameMode (drove the decision)
- Custom (`hypr-user.lua:121-148`, since deleted): `animations:enabled=false` + 13 per-leaf kills, `blur/shadow` off, `rounding 0`, `gaps 0/0`, `border 1`, `misc:vfr 1`, `powerprofilesctl set performance`, `notify-send`. OFF path: `hyprctl reload` + `powerprofilesctl set performance` (bug: never restores — stays performance forever). State in ephemeral Lua `perfActive` bool; invisible to Caelestia; OFF `reload` re-triggers native's `onConfigReloaded` re-apply → looks stuck if native also on.
- Native (`services/GameMode.qml:15-38`): `animations 0, shadow 0, blur 0, gaps 0/0, border 1, rounding 0, allow_tearing 1`; OFF via `reload`; `PersistentProperties reloadableId:"gameMode"` + re-apply on `configReloaded` + Toaster toast + IPC `caelestia shell gameMode {toggle,enable,disable,isEnabled}` + gamepad quick-toggle in Utilities panel.
- Native wins on persistence, tearing (`allow_tearing=1` is the Gamescope `immediate` path the custom mode lacked), and single source of truth. Per-leaf kills redundant (`animations:enabled=0` gates the custom `wind` curves). `misc:vfr` and `powerprofilesctl` dropped from compositor logic — power kept as sidecar per user vote (see wrapper below).

### Change 1 — `~/.config/caelestia/hypr-user.lua:116-122`
Deleted `perfActive` block; single bind:
```lua
hl.bind(mainMod .. " + SHIFT + G", exec("~/.config/hypr/scripts/gamemode-wuwa.sh"))
```

### Change 2 — new `~/.config/hypr/scripts/gamemode-wuwa.sh` (0755)
```bash
caelestia shell gameMode toggle
sleep 0.5
if [ "$(caelestia shell gameMode isEnabled)" = "true" ]; then
  powerprofilesctl set performance
  hyprctl eval 'hl.window_rule({ name="wuwa-gamescope-fs", match={ class="^gamescope$" }, fullscreen=true, no_anim=true, no_blur=true, no_shadow=true, rounding=0 })'
  hyprctl eval 'hl.window_rule({ name="wuwa-gamescope-lock", match={ class="^gamescope$" }, stay_focused=true })'
else
  powerprofilesctl set performance   # preserves old never-restore quirk intentionally
fi
```
- Dynamic `eval` rules vanish on native's OFF `reload` → free cleanup, no handle plumbing.
- `hyprctl keyword windowrule` is **dead on Lua provider** (manpage: use `eval`) — verified.
- Only **named** rules are toggleable; anonymous are fire-and-forget.

### Change 3 — `forceinput` dropped (tested, not guessed)
- `hl.window_rule` on 0.56.2 rejects **both** `forceinput` and `force_input` (`unknown field`, verified via `hyprctl eval` probes). `stay_focused=true` returns `ok`, as do `fullscreen/no_anim/no_blur/no_shadow/rounding`.
- Original 4-liner (`immediate/fullscreen/forceinput/stayfocused`) therefore becomes: `immediate` redundant (game_tag), `fullscreen` kept, `forceinput` impossible in Lua, `stayfocused` kept as `stay_focused`.

### Change 4 — GUI-accident nag in `~/.config/quickshell/caelestia/services/GameMode.qml:32`
- Enable toast body → `"Visuals off, tearing on. WuWa focus lock needs the SUPER+SHIFT+G keybind — this toggle alone is visuals-only."` Disable toast untouched.
- Bottom-right gamepad toggle is **visuals-only by design**; isolation only flows through the keybind. Shell restarted to apply (`caelestia shell -k` + `-d`), IPC verified (`isEnabled` → `false` baseline).

## Rationale
- **Keybind-gated over always-on:** `stay_focused` traps focus (Steam overlay, password prompts spawn behind). Gating ties the footgun to gaming sessions only.
- **No `GameMode.qml` logic patch:** only the toast string changed. Full rule-injection there would be overwritten by `caelestia update` with zero trace; toast is one line to re-apply.
- **Keep-performance semantics:** user voted to keep `powerprofilesctl set performance` side-effect, including the never-restore behavior. Proper restore (balanced on exit) needs a wrapper that reads `isEnabled` post-toggle — deferred.

## Verification (2026-09-10)
- `bash -n gamemode-wuwa.sh` OK, `hyprctl reload` → `ok`, `hyprctl configerrors` empty.
- `hyprctl eval` probes: fs-rule `ok`, `stay_focused` alone `ok`, `forceinput`/`force_input` both `error: unknown field`. Test rules wiped via `reload`.
- Post-shell-restart: `caelestia shell gameMode isEnabled` → `false`, IPC alive.
- **Not yet tested (needs WuWa session):** join world + idle 10 min with keybind ON (previous kick case); Steam overlay behavior under `stay_focused`; `hyprctl clients` class confirmation (`gamescope` vs `steam_app_3513350` outer/inner).

## Consequences / Maintenance
- `caelestia update` (shell package) **overwrites `services/GameMode.qml`** → re-apply the one-line toast after every update.
- `paru -Syu caelestia-shell` also still overwrites `/etc/xdg` Bar patch (see Migrate log) — same drill, separate file.
- If Hyprland 0.57+ renames `stay_focused` or adds a Lua `forceinput` equivalent, revisit Change 3.
- If GUI toggle ever needs full parity, options are (a) accept limitation (current), or (b) patch `setDynamicConfs()` with eval rules and accept overwrite risk.

## Rollback
- `hypr-user.lua`: restore deleted `perfActive` block (git/vault history or `~/.config/hypr.bak.nekoro` era backup if present).
- `rm ~/.config/hypr/scripts/gamemode-wuwa.sh`; `hyprctl reload`.
- `GameMode.qml:32` body back to `"Disabled Hyprland animations, blur, gaps and shadows"`; restart shell.

## Absolute Paths
- `~/.config/caelestia/hypr-user.lua` (bind, line ~122)
- `~/.config/hypr/scripts/gamemode-wuwa.sh`
- `~/.config/quickshell/caelestia/services/GameMode.qml` (toast, line 32)
- `~/.config/hypr/hyprland/rules.lua` (`game_tag`, lines 120-124, 181 — untouched)
- `/usr/share/hypr/stubs/hl.meta.lua` (`HL.WindowRule.set_enabled`, lines 788-790)
