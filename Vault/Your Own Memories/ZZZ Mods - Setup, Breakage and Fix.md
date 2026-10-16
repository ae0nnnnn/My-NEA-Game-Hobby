# ZZZ Mods — Setup, Breakage and Fix

> **Session context handoff note.** Written 2026-08-03 before a logout/login (context is wiped on logout). Read this to re-establish full context.

## TL;DR

We integrated a ZZZ (Zenless Zone Zero) 3dmigoto mod manager into the Hyprland desktop (NeKoRoSHELL). The integration broke **all rofi keybinds** and **waybar autostart**. Root cause: a hand-added `env = PATH,...` line in `user/configs/environment.conf` **clobbered** NeKoRoSHELL's `env = PATH,...nekoroshell...` line, dropping `~/.local/bin/nekoroshell` from the Hyprland session PATH.

**FIX APPLIED, but requires a logout/login to take effect** — Hyprland only applies `env = PATH` at session start (`hyprctl reload` does NOT re-apply it).

---

## The zzz-mods toolchain

Repo: `/home/aeon/zzz-mods/` — installed copies live in `~/.local/bin/` (identical; verified).

| Script | Role |
|---|---|
| `zzz-mods` | Main manager (fzf/terminal). Browse characters, swap active/archived mods, `-S` install, `-t` retag. |
| `zzz-mods-menu` | rofi-based menu wrapper (used by `Meta+M` and waybar on-click). |
| `zzz-mods-status` | Waybar custom module output — JSON `{"text","tooltip"}`. |

### Config & data

- Config file: `~/.config/zzz-mods/config`
  - `ZZMI_BASE="$HOME/.local/share/twintaillauncher/extras/xxmi/zzmi"`
  - Resolves to: `/home/aeon/.local/share/twintaillauncher/extras/xxmi/zzmi`
- `Mods/` = active mods (one per character), `archive/` = archived, per-character subfolders.
- Characters/tags come from `archive/.tags` (8 tags: Alice, Dialyn, Jane Doe, Jufufu, Miyabi, Remielle, ye_shunguang, Yixuan).
- Dependencies present: `fzf unzip unrar 7z rofi notify-send`.
- `zzz-mods-status` outputs valid JSON; 8 active mods in `Mods/`.

### Integration points

- **Hyprland keybind** `Meta+M` → `zzz-mods-menu` — in `~/.config/hypr/user/configs/keybinds.conf` line 39:
  ```
  bind = $mainMod, M, exec, $killPanel; pkill $launcher || zzz-mods-menu # ZZZ Mods
  ```
  (backup of pre-zzz version: `keybinds.conf.bak`)
- **Meta+W menu** (`customize` → rofi) — `~/.local/bin/nekoroshell/customize`:
  - added `zzzmods="ZZZ Mods"` to `OPTIONS` list, `lines: 9` in the rofi theme-str,
  - case entry `"$zzzmods") FEATURE=zzzmods ;;`,
  - handler at bottom: `zzzmods) zzz-mods-menu & ;;`
- **Waybar module** `custom/zzzmods` — `~/.config/waybar/skins/legacy/modules.jsonc`:
  - `exec-if: command -v zzz-mods-status`, `exec: zzz-mods-status`, `interval: 60`, `return-type: json`, `signal: 8`,
  - `on-click: zzz-mods-menu; pkill -RTMIN+8 waybar`
  - referenced in `layout.jsonc` `modules-center`: `["clock", "custom/zzzmods"]`
  - `~/.config/waybar/config.jsonc` is a NeKoRoSHELL wrapper including the `legacy` skin.

---

## The incident: what broke and why

### Symptoms
- **All rofi keybinds broken**: `Meta+Alt+C` (run), `Meta+Shift+C` (game), `Alt+Space` (drun), `Meta+V` (clipboard), `Meta+Shift+B` (navbar mode), and `Meta+W` (customize).
- **Waybar not auto-launching** (`start-navbar` at login failed). A manually-started waybar (from a fish shell, pid 5090) kept running, which masked it.
- `Meta+M` (zzz-mods-menu) was NOT broken — it's in `~/.local/bin`, which the new PATH line *did* add.

### Root cause — PATH overwrite war
Hyprland's last `env = PATH` line wins. Two competing lines:

1. `~/.config/hypr/conf.d/00-environment.conf` line 5 (NeKoRoSHELL-managed, sourced first):
   ```
   env = PATH,$HOME/bin/nekoroshell:$HOME/.local/bin/nekoroshell:$PATH
   ```
2. `~/.config/hypr/user/configs/environment.conf` line 27 (hand-added for zzz-mods, sourced LAST so it wins):
   ```
   env = PATH,$HOME/.local/bin:$PATH
   ```
   → effective PATH = `~/.local/bin:<base>` with **`nekoroshell` gone**.

Commands in `~/.local/bin/nekoroshell/` (`start-navbar`, `rofi-launch`, `customize`, `change-navbar-mode`) all became "command not found" from Hyprland → waybar autostart dead, rofi binds dead, Meta+W dead.

**Proof:** read `/proc/<pid>/environ` of Hyprland-spawned processes (swaync, hypridle, nm-applet, awww-daemon, librepods, wl-clip-persist, capslock-notify.sh) — all lacked `/home/aeon/.local/bin/nekoroshell`.

### Bonus bug (cleanup)
`customize` lines 202–203 had a **duplicate `CHOICE=`** — the added `CHOICE=$(printf ... | sed ...)` line redundantly re-overwrote the rofi output. Harmless but removed.

---

## The fix (applied)

### 1. `~/.config/hypr/user/configs/environment.conf` line 28
Replaced the clobbering PATH line with a **merged** one (keeps `~/.local/bin` for zzz-mods AND restores both nekoroshell dirs). User's cursor config above it is untouched:
```
# Add ~/.local/bin for user scripts (zzz-mods-menu, etc.) AND keep nekoroshell dirs on PATH.
# This must merge, not clobber: the last env = PATH line wins, so include nekoroshell here.
env = PATH,$HOME/.local/bin:$HOME/bin/nekoroshell:$HOME/.local/bin/nekoroshell:$PATH
```
Preserved in same file: `XCURSOR_THEME/HYPRCURSOR_THEME=Cartethyia`, sizes 24, `exec-once = hyprctl setcursor Cartethyia 24`, `XDG_MENU_PREFIX`.

### 2. `~/.local/bin/nekoroshell/customize`
Removed the duplicate line 203:
```
CHOICE=$(echo -e "$OPTIONS" | rofi -dmenu -theme-str 'listview { lines: 9; scrollbar: false; }' -no-cache -p "Select Action")
case "$CHOICE" in
```

---

## Verification status

**Already verified (passes):**
- All bind targets resolve under the new PATH (simulated):
  `start-navbar`, `rofi-launch`, `customize`, `change-navbar-mode`, `zzz-mods-menu`, `zzz-mods-status`, `waybar`, `rofi`, `pkill`.
- zzz-mods deps present; repo ↔ `~/.local/bin` scripts identical.
- `zzz-mods-status` → valid JSON; archive/Mods data intact.
- `bash -n` on `customize`, `rofi-launch`, `start-navbar` → OK.

**PENDING — do after logout/login:**
1. Relogin (Hyprland only applies `env = PATH` at session start; `hyprctl reload` does NOT).
2. Confirm a Hyprland-spawned proc PATH now contains `nekoroshell`:
   `tr '\0' '\n' < /proc/<swaync pid>/environ | grep ^PATH=` → should start `~/.local/bin:.../nekoroshell:...`
3. Test keybinds: `Meta+M`, `Alt+Space`, `Meta+W`, `Meta+Shift+B`, `Meta+Alt+C`.
4. Confirm waybar auto-launches (`pgrep -a waybar`; parent should NOT be fish).

## Key file map

| File | Notes |
|---|---|
| `/home/aeon/zzz-mods/` | Repo (git, branch main, 1 commit ahead of origin) |
| `~/.local/bin/zzz-mods*` | Installed scripts (identical to repo) |
| `~/.config/zzz-mods/config` | `ZZMI_BASE` |
| `~/.config/hypr/user/configs/environment.conf` | FIXED PATH line (line 28) |
| `~/.config/hypr/conf.d/00-environment.conf` | NeKoRoSHELL PATH (sourced first; do NOT edit — synced from `~/NeKoRoSHELL/.config/hypr/conf.d/`) |
| `~/.config/hypr/user/configs/keybinds.conf` | `Meta+M` zzz-mods bind (line 39); `.bak` = pre-zzz |
| `~/.local/bin/nekoroshell/customize` | Meta+W menu, `zzzmods` entry; `.bak` = pre-zzz |
| `~/.config/waybar/skins/legacy/modules.jsonc` | `custom/zzzmods` module |
| `~/.config/waybar/skins/legacy/layout.jsonc` | `modules-center` includes `custom/zzzmods` |

## Gotchas learned
- **Never add a second `env = PATH` line in Hyprland** — the last one wins and its `$PATH` expansion does not see earlier env-line values. Merge into one line.
- Hyprland `env` lines are read **only at session start**; `hyprctl reload` will not apply changes to running processes.
- `conf.d/*.conf` is NeKoRoSHELL-managed (synced from `~/NeKoRoSHELL/.config/`). Put user overrides in `hypr/user/configs/`.
