---
title: SkillMasterController
tags: [combat, server, module, skill, dispatcher, byte-net]
sourceRefs: [src/ServerStorage/Modules/Combat/SkillMasterController/init.lua]
lastReviewed: 2026-11-23
---

# SkillMasterController

**Path:** `src/ServerStorage/Modules/Combat/SkillMasterController/init.lua`

## Overview

SkillMasterController is the **server-side skill dispatcher**. It owns the skill lookup table, manages active skill lifecycles (start/stop), and fires skill phase packets to clients via ByteNet. It scans the `Stats/` folder tree (mirroring `ClientSkillMasterController.STAT_FOLDERS`) and owns the skill start/stop lifecycle.

**Role:** Server skill authority. Called by `Skills_Manger.server` when players use skills. Fires skill phases to clients via ByteNet `VFX.Skill` packets.

**Systems interacted with:**
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]] — skill phase packets
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] — client dispatcher (mirrors STAT_FOLDERS)
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]] — calls `OnSkillCalled`
- Individual skill modules under `Stats/<STAT>/<Skill>` — `start(char, npc)` / `stop(char, npc)`

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | VFX ByteNet |
| `VFX` | Module | `RS.Modules.Net.VFX` | ByteNet namespace |

---

## Configuration

### STAT_FOLDERS (Locked — Must Match Client)

```lua
local STAT_FOLDERS = { "WPN", "DEX", "STR", "AGL", "SPT" }
```

**Must match** `ClientSkillMasterController.STAT_FOLDERS` exactly. Mismatch = skills not found.

---

## Internal State

| Table | Key | Description |
|-------|-----|-------------|
| `SkillLookup` | `skillName → module` | Scanned at require time from `Stats/<STAT>/` |
| `ActiveSkills` | `Player → stopFn` | Active skill stop functions for cleanup |

---

## Scanning Logic (At Require Time)

Scans `script.Stats` (one level deep per STAT folder):

1. For each `STAT_FOLDERS` folder under `Stats/`:
   - Iterates children.
   - If `ModuleScript` and name doesn't start with `_`:
     - `SkillLookup[child.Name] = require(child)`

**Note:** Names starting with `_` are templates and never dispatch.

---

## Functions

### OnSkillCalled(plr, skillName)

**Purpose:** Start a skill for a player.

**Parameters:**
- `plr` (Player) — Player using the skill.
- `skillName` (string) — Skill name (matches ModuleScript name under `Stats/<STAT>/`).

**Execution Flow:**
1. Validates `plr`, `skillName`, character, Humanoid.
2. Looks up `skillModule = SkillLookup[skillName]` → warns if missing.
3. Calls `skillModule.start(char, nil)`:
   - If returns `stopFn` → stores in `ActiveSkills[plr]`.
   - Else if `skillModule.stop` exists → wraps `skillModule.stop(char, nil)` as `stopFn`.

**Side Effects:** Stores `stopFn` in `ActiveSkills[plr]` for later cleanup.

**Returns:** `nil`.

---

### CleanupForPlayer(identifier)

**Purpose:** Stop and clean up active skill for a player (on death, reset, leave).

**Parameters:** `identifier` (Player)

**Execution Flow:**
1. If `ActiveSkills[identifier]` exists:
   - `pcall(ActiveSkills[identifier])` — calls stop function.
   - `ActiveSkills[identifier] = nil`.

**Returns:** `nil`.

**Called By:** Death handling, `PlayerRemoving`, element swap.

---

### FireSkillPhase(skillName, phase, char, part?)

**Purpose:** Fire a skill phase packet to all clients via ByteNet.

**Parameters:**
- `skillName` (string) — Skill name.
- `phase` (string) — `"Windup"` | `"Fire"` | `"End"`.
- `char` (Model) — Caster's character.
- `part` (number?) — Multi-part index (optional).

**Execution Flow:**
```lua
VFX.Skill.sendToAll({
    skillName = skillName,
    phase = phase,
    char = char,
    part = part,
})
```

**Wire Format (ByteNet Namespace "VFX", Packet "Skill"):**
```lua
{
    skillName = string,
    phase = "Windup" | "Fire" | "End",
    char = Model,
    part = number?  -- multi-part index
}
```

**Called By:** Skill modules from animation markers (`Windup` / `HitStart` / `HitEnd`).

---

## Skill Module Contract

Each skill module under `Stats/<STAT>/<Skill>` must export:

```lua
return {
    start = function(char, npc) -> stopFn?,  -- returns stop function or uses .stop
    stop = function(char, npc)?,            -- optional cleanup
    -- ... skill-specific logic
}
```

- `start(char, npc)` — Called on skill activation. Returns `stopFn` or uses `.stop`.
- `stop(char, npc)` — Optional cleanup. Called if `start` doesn't return a function.

---

## ByteNet Wire Format (Stage 1 Migration)

**Old (Events.VFX):**
```lua
Events.VFX:FireAllClients("Skill", skillName, phase, char, part, ...)
```

**New (Net/VFX):**
```lua
VFX.Skill.sendToAll({
    skillName = string,
    phase = "Windup" | "Fire" | "End",
    char = Model,
    part = number?  -- multi-part index
})
```

**Vararg Dropped:** Stage 1 migration dropped trailing `...` (zero callers). Future extras become typed fields on `Net/VFX.Skill` struct.

---

## Important Behaviour & Maintenance Notes

1. **STAT_FOLDERS Must Match Client:** `ClientSkillMasterController.STAT_FOLDERS` must match exactly. Mismatch = skills not found.

2. **Skill Lookup by ModuleScript Name:** `SkillLookup` keys are ModuleScript names (e.g., "SlashStorm"). `Skills_Manger.server` passes the skill name from `SlotMap` → `ResolveIntentType` → skill name.

3. **Template Exclusion:** Files starting with `_` (e.g., `_TemplateClient`) are ignored by scanner.

4. **ActiveSkills Cleanup:** `CleanupForPlayer` called on death, leave, element swap. Prevents orphaned skill loops.

5. **Skill Module Structure:** Each skill is a ModuleScript under `Stats/<STAT>/<SkillName>` with `start`/`stop`. Folder structure: `Stats/<STAT>/<SkillName>/` (init.lua + Ultils.lua + init.meta.json).

5. **Client Fallback:** If client has no module for skill, `ClientSkillMasterController.Dispatch` returns `false` → skill falls back to generic `CombatVFXHandler` actions.

6. **No Movesets Scanned Here:** `Movesets/` is deliberately NOT scanned — elements are required directly by PLR/NPC through their instance path. This controller only owns skill start/stop.

7. **ByteNet Migration:** Stage 1 complete — `VFX.Skill` packets replace `Events.VFX` string actions. Vararg dropped (zero callers).

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController/Stats/WPN/SlashStorm|SlashStorm Skill]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController/Movesets|Element Movesets]]