---
title: SkillInfo
tags: [combat, shared, module, dictionary, skills, metadata, parry, cooldown]
sourceRefs: [src/ServerStorage/Modules/Dictionaries/SkillInfo.lua]
lastReviewed: 2026-11-23
---

# SkillInfo

**Path:** `src/ServerStorage/Modules/Dictionaries/SkillInfo.lua`

## Overview

SkillInfo is the **central metadata dictionary** for all skills in the game. It defines per-skill properties: type (Light/Heavy/None), parry interaction (`ParryInterupt`, `CanParry`, `CanHyprParry`), hit type (Single/Multi), crit eligibility, proc interval for multi-hits, cooldown, and resource costs. Used by `CooldownManager`, `BlockModule`/`Parrying` (interrupt checks), `PassiveManger` (proc gates), `Skills_Manger` (intent resolution), and `DefensiveReact` (NPC defence re-rolls).

**Role:** Single source of truth for "what are the rules for this skill?" Shared by server (logic) and potentially client (UI).

**Systems interacted with:**
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]] — `GetBaseCooldown` reads `Cooldown` field.
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — `ParryInterupt` for interrupt gate.
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] — `CanParry`, `CanHyprParry` for defence eligibility.
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — `HitType`, `CanCrit`, `ProcInterval` for Karma/proc logic.
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]] — `ResolveIntentType` reads `Type` for intent.
- [[codebase/src/ServerStorage/Modules/Combat/DefensiveReact|DefensiveReact]] — `HitType` for NPC defence re-roll cadence.
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — `Costs` for resource spending (via `ManageCosts`).

---

## Type Definitions

### SkillEntry (Luau Type)

```lua
export type SkillEntry = {
	Name: string,                    -- Display/internal name (e.g., "WeaponSwap", "SlashStorm")
	Type: string,                    -- "Light" | "Heavy" | "None"
	DamageType: string,              -- "Phys" | etc. (future: Magical, True, etc.)
	ParryInterupt: boolean,          -- true = parry stops this skill (default). false = uninterruptible.
	CanParry: boolean?,              -- nil/false = cannot be parried. true = regular parry works.
	CanHyprParry: boolean?,          -- nil/false = cannot be hypr-parried. true = hypr parry works.
	HitType: string?,                -- "Multi" | "Single" | nil (nil = "Single")
	CanCrit: boolean?,               -- nil/false = no crit. true = crit eligible (opt-in).
	ProcInterval: number?,           -- Seconds between proc gates for Multi hits (Karma, etc.).
	Cooldown: number?,               -- Base cooldown seconds (CooldownManager fallback).
	Costs: { [string]: number }?,    -- Resource costs: negative=spend, positive=gain (MF only).
}
```

**Cost Convention:** Negative = spend (Stamina, Mana). Positive = gain (MF only — fatigue). Legacy positive Stamina/Mana warn and treated as spends.

---

## Data Structure

### SkillInfo.Elements

Per-element, per-slot (R/Z/X/C/V), per-mode (Mode1/Mode2) skill metadata. Most entries are **placeholders** (`Name = ""`) — actual skill logic lives in element modules (`Time`, `Astral`, etc.). Only `Time.R.Mode1` ("WeaponSwap") and `WPN.SlashStorm` are fully defined.

#### Astral
| Slot | Mode1 | Mode2 |
|------|-------|-------|
| R | Heavy, ParryInterupt=true, CanParry=true, **CanHyprParry=false** | Heavy, ParryInterupt=true |
| Z | Light, ParryInterupt=true | Light, ParryInterupt=true |
| X | Light, ParryInterupt=true | Light, ParryInterupt=true |
| C | Heavy, ParryInterupt=true | Heavy, ParryInterupt=true |
| V | Heavy, ParryInterupt=true | Heavy, ParryInterupt=true |

**Note:** Astral R Mode1 explicitly `CanHyprParry = false` — cannot be HyprParried (heavy skill but hypr-immune?).

#### Time
| Slot | Mode1 | Mode2 |
|------|-------|-------|
| R | **WeaponSwap**, Type="None", **ParryInterupt=false**, Cooldown=0.45 | Heavy, ParryInterupt=true |
| Z | Light, ParryInterupt=true | Light, ParryInterupt=true |
| X | Light, ParryInterupt=true | Light, ParryInterupt=true |
| C | Heavy, ParryInterupt=true | Heavy, ParryInterupt=true |
| V | Heavy, ParryInterupt=true | Heavy, ParryInterupt=true |

**Time.R.Mode1 (WeaponSwap) — Special Case:**
- `Type = "None"` — not Light/Heavy, no intent set? (Skills_Manger resolves intent from Type).
- `ParryInterupt = false` — **uninterruptible by parry**. Cannot be stopped by parry/AP/spot dodge.
- `Cooldown = 0.45` — but comment says "Cooldown starts in Time.doSwap (not at press) so the queue window is not double-charged. Cooldown has been overruled... meant to be a debounce to prevent cycle spam."
- No animation, swap lands ~2 frames after press.

### SkillInfo.Stats

Stat-specific skills (currently only WPN has entries).

#### WPN
| Skill | Fields |
|-------|--------|
| **SlashStorm** | Name="SlashStorm", Type="Light", DamageType="Phys", ParryInterupt=false, CanParry=true, CanHyprParry=false, **HitType="Multi"**, CanCrit=false, **ProcInterval=0.4**, Cooldown=8, Costs={Stamina=-15, Mana=-15, MF=15} |

**SlashStorm Details:**
- `HitType = "Multi"` — held hitbox, re-rolls NPC defence while intent persists (DefensiveReact).
- `CanCrit = false` — opt-in only; 40 hits/cast would be too strong with crits.
- `ProcInterval = 0.4` — Karma/proc gate: Time attacker's karma+5/DoT spawn at most once per 0.4s, not per 0.1s tick. Matches DefensiveReact Multi re-roll cadence.
- `ParryInterupt = false` — uninterruptible.
- `CanParry = true`, `CanHyprParry = false` — regular parry works, hypr does not.
- Costs: -15 Stamina, -15 Mana, +15 MF (fatigue).

Other stat folders (DEX, STR, AGL, SPT) currently empty.

---

## Functions

### getSkill(skillName)

**Purpose:** Lookup skill metadata by name. Searches Stats folders first, then Elements.

**Parameters:** `skillName` (string)

**Execution Flow:**
1. Iterates `SkillInfo.Stats` folders (WPN, DEX, STR, AGL, SPT) → returns if found.
2. Iterates `SkillInfo.Elements` → slots → modes → matches `mode.Name == skillName`.
3. Returns `nil` if not found.

**Returns:** `SkillEntry?`

**Used By:**
- `CooldownManager.GetBaseCooldown` → reads `Cooldown`.
- `BlockModule`/`Parrying` → reads `ParryInterupt`, `CanParry`, `CanHyprParry`.
- `PassiveManger` → reads `HitType`, `CanCrit`, `ProcInterval`.
- `Skills_Manger.ResolveIntentType` → reads `Type`.
- `DefensiveReact` → reads `HitType`.

---

## Important Behaviour & Maintenance Notes

1. **Two Lookup Paths:** Stats skills (SlashStorm) checked first, then Element skills. Stats skills are standalone (not tied to element/slot). Element skills are per-element/slot/mode.

2. **Placeholder Entries:** Most `Name = ""` — actual skill names resolved at runtime by element modules. Only `WeaponSwap` and `SlashStorm` have real names. This means `getSkill` by name only works for named skills.

3. **ParryInterupt Default = true:** Most skills interruptible. Explicit `false` for WeaponSwap, SlashStorm, and potentially others. **Uninterruptible = parry stops hitbox but attacker keeps action (rooted+marked). Stun still applies (pierces armour) — "earned punish".**

4. **CanParry / CanHyprParry Default = false (nil):** Opt-in. Most skills don't define these → cannot be parried/hypr-parried. Astral R Mode1 explicitly `CanParry=true`, `CanHyprParry=false`.

5. **HitType "Multi" = Held Hitbox:** `SlashStorm` only Multi currently. Drives:
   - NPC defence re-roll cadence (DefensiveReact re-rolls while intent persists).
   - Karma/proc gate (PassiveManger `allowProc` uses `ProcInterval`).
   - Crit handling (opt-in via `CanCrit`).

6. **ProcInterval:** Only for Multi hits. Gates attacker procs (Karma) and defender re-rolls. Dodge side NOT gated (2026-11-02 Time rework: multi-hit dodges are free).

7. **Costs Convention:** Negative = spend. Positive = MF gain (fatigue). `Helpful.ManageCosts` handles application.

8. **CooldownManager Fallback:** `Cooldown` field used by `CooldownManager.GetBaseCooldown`. If missing, falls back to `Fallbacks` (Blink=0.5) or fail-closed 1s.

9. **NPC Skills (Commented):** `SkillInfo.NPCs` structure commented out for future mob skills.

10. **Luau Types:** `export type SkillEntry` provides IDE autocomplete and type checking.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]]
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]]
- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]]
- [[codebase/src/ServerStorage/Modules/Combat/DefensiveReact|DefensiveReact]]
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]