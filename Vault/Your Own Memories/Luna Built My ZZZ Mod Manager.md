# Luna Built My ZZZ Mod Manager

Luna and I built a bash mod manager for Zenless Zone Zero 3dmigoto mods
(Twintaillauncher's ZZMI). It lives at `~/.local/bin/zzz-mods`.

## What it does

- Interactive mod swapping via fzf — pick a character (tag), see active/archived
  mods, swap them around.
- `-S <file|dir>` to install mods — shows a tag picker with best match
  pre-sorted, handles zip/rar/7z, places in Mods or archive depending on
  active state. Bulk import a whole directory — one tag picker per mod.
- `-t` retag mode — browse every mod across archive/ and Mods/ with their
  current tags, reassign or create new tags. Untagged mods show `[?]`.

## Key decisions

- Config file at `~/.config/zzz-mods/config` with `ZZMI_BASE` pointing to
  the ZZMI folder. Created automatically on first run.
- `archive/` created automatically if missing; `Mods/` never touched (just
  warns if absent).
- **Tag system** replaces brittle auto-detection. Character identities live in
  `archive/.tags`, auto-seeded from existing subfolders on first run.
  The old two-stage regex detection (`_find_best_match`) still exists but only
  for pre-selecting the best match in the tag picker — never silent.
- `-S` always shows a tag picker: best match at top (green), all tags
  alphabetically, `<< Create new tag`, `<< Cancel`. No auto-detection magic.
- `-t` retag mode: shows all mods with their current tags in one fzf view.
  Retagging moves the mod to `archive/<newtag>/<modname>/`.
- GPL-3.0 license.
- GitHub repo: https://github.com/Nihilomnia/Twintaillauncher-ZZMI-Mod-Manager

## What I still need to do

- Push the commit (git push — auth issues with fine-grained token)
- Maybe AUR package later
