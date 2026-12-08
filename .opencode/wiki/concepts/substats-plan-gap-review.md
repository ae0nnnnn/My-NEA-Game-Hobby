---
title: SubStats/Flaw Plan — Gap Review
tags: [substats, mfort, mfat, plan-review, flaws]
sourceRefs: [Vault/Documentation/Plan - SubStats, Signed Costs and MF Flaw System.md, src/ServerStorage/Modules/Other/Helpful.lua, src/ServerScriptService/Combat/BlockingDecrease.server.lua, src/ReplicatedStorage/Modules/ClientHelpfull.lua, src/ServerStorage/Modules/Combat/PassiveManger.lua]
lastReviewed: 2026-10-06
---

# Gap review: "Plan — Signed Costs, SubStats and MF Flaw System"

Reviewed 2026-10-06 against the working tree. **All Group A/B/C findings were fixed in the doc same day** (user approved decisions C1–C9). This page records what was found and the decisions locked, for future reference.

## Decisions locked 2026-10-06 (C1–C9)

- **C1 Flaw source:** player reads persisted `Data.SLOT_1.Flaw` (Template.lua:91); NPC uses per-NPC `NPC_Info` key else random pick at spawn (log it). Contract: string key into FlawInfo; absent/`""`/`"None"`/unknown → `GetMods` returns nil, no overlay. Player flaw *earning* mechanism out of scope.
- **C2:** keep `SpeedBonus` + `SpellPotency` (typo fixed from `SpellPotentcy`); both flagged "no consumer yet, config TBD".
- **C3 `CONFIG.MFORT`:** `{ Max = 100, BaseDrain = 1, RatioScale = 4, RecoveryRate = 3, OverflowChipScale = 1.0 }` per second, tunable.
- **C4 triggers:** recompute on any of the seven stat signals + MFort change + StatMult; race/item inputs deferred until those pipelines exist.
- **C5 order:** base SubStats → StatMult → flaw overlay LAST (transform never dilutes a tier debuff).
- **C6:** NPC cost path (ManageCosts NPC branch charges MF-only, no Stamina/Mana pools) documented as intended contract in Step 4.
- **C7:** Flaw intended to be visible eventually — no UI exists yet, so attribute is debug-read only until a stats screen lands.
- **C8:** overflow chip always applies on cast; `Casting` gates only the passive drain/recovery loop.
- **C9:** per-skill cost table out of scope — separate balance pass.

## Findings (all resolved in the doc)

- Stray fence at old line 8 swallowed §1–§3 into a code block — removed.
- Section order was 1,2,3,4,5,6,8,9,7 — renumbered; combat states now §7, MFat/MFort §8, checklist §9 (all internal §refs updated).
- Status line claimed rename done + costs unshipped; reality is inverse — replaced with verified status table.
- Line anchors refreshed (SkillInfo:105, Helpful:635, BlockingDecrease:297, SlashStorm:167, Template:91, PassiveManger crits at 59/63-64, HitService:135-139).
- Checklist gained: Mana atomicity, NPC cost path, legacy alias, Flaw replication, seven-stat recompute, M1 MF-vent tests.

## Verification findings worth keeping (still true)

| Step | Doc status (pre-fix) | Actual code state 2026-10-06 |
|---|---|---|
| 3a `MF→MFat` rename | "renamed 2026-10-06" (past tense) | NOT executed — zero `MFat` in `src/`, `git log -S MFat` empty |
| 4 ManageCosts | "still planned" | SHIPPED `Helpful.lua:635`, called `SlashStorm.lua:167` |
| 5 SetupManaRegen | planned | SHIPPED `BlockingDecrease.server.lua:297` |
| 7 CheckCosts | planned | SHIPPED `ClientHelpfull.lua:199` |
| 6 TotalRes | planned | not started — `PassiveManger.lua:165,346` still 0.25 |
| 1/2/3b | planned | not started (but SubStats type shells exist: ServerTypes 247/302, BonusSubStats 171) |

## Pre-existing code facts discovered during the review

- `NPC_Info` STAT_POINTS already clean (VIT/STR/SPT/DEX/AGL/WPN at lines 24,43,62,81,100,120,141); END intentionally absent for NPCs per file header. Only `Flaw` key remains to add.
- `HitService.lua:135-139` is a new MF site (M1-hit vents −5% max MF) not in the original Step 3a rename list.
- `ItemInfo.lua` carries unconsumed stat keys (`Speed_Bonus`, `Crit_RateBonus`, `PEN`…) — future item-mod input for SubStats.
- `Helpful.lua` still has empty `ManageMana` stub ("when I start the spell and skill system fully").

## Related

- [[substats-schema]] (future)
- [[mfat-mfort-split]] (future)
