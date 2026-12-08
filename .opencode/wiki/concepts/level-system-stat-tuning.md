# Level System and Stat Tuning — Plan

Date: 2026-10-25
Updated: 2026-10-25 (Power Level tiers, EXP reward curve, VFX every level, PvE-only)
Status: planned, build order: Phase 0 now (no asset reqs), Phase 1, Phase 2
Source: raw stats dump + Deepwoken damage formula reference + `Stats Mega-Tree and Spell Mastery - Design.md`

## Goal

Make `Level` functional: gate it behind stat investment, auto-level on EXP threshold, award skill points and periodic stat bonuses. Tune the level rewards so they're meaningful but not game-breaking.

## Locked decisions

- **Max level = 100** (`MAX_LEVEL = 100` hard cap).
- **Level gate:** `CanLevelUp = avgStats >= level * 0.5 and totalStats <= 350`. At 350 cap (avg=50) this allows level 100. Starting avg=10 allows level 20 before any investment is required.
- **Auto-level:** when `GeneralExp >= RequiredLevelUpExp(Level)` AND `CanLevelUp`, level up automatically (per dump: "once the cap it reached you will lvl up on your own"). Player does not manually trigger level-ups.
- **VFX:** fires every level (not every 5).
- **PvE Dmg bonus:** applies to NPC damage only (not PvP).
- **Power Level caps:** 7 tiers gate stat investment and (via formula) level. Each requires a level threshold + quest (quest = noted req, not built until Beta).

  | Tier | LevelReq | StatCap (per stat) | TotalCap | MaxAvg | MaxLevel |
  |---|---|---|---|---|---|
  | Peasant | 1 | 15 | 105 | 15 | 30 |
  | Squire | 15 | 25 | 175 | 25 | 50 |
  | Knight | 30 | 35 | 245 | 35 | 70 |
  | Nobel | 45 | 42 | 294 | 42 | 84 |
  | Royal | 60 | 46 | 322 | 46 | 92 |
  | Emperor | 80 | 48 | 336 | 48 | 96 |
  | Calamity | 95 | 50 | 350 | 50 | 100 |

  StatCap limits per-stat investment; TotalCap limits total across all 7 stats. Level gate `avgStats >= level * 0.5` derives max level from the stat cap.
  **Calamity LevelReq = 95 (not 100):** the L99→100 gate needs avg 49.5, which only Calamity's StatCap 50 permits — at LevelReq 100 the tier would unlock *after* the level that needs it, deadlocking everyone at 97. At 95, avg 47.5+ still has to be earned first.
- **EXP reward curve:** diminishing based on `NPCLevel - PlayerLevel`. Killing above your level (should have killed you) gives bonus; killing below gives reduced reward.

  ```
  LevelDiff = NPCLevel - PlayerLevel
  if LevelDiff >= 0: EXP *= (1 + LevelDiff × 0.1)   -- +10% per level above you
  if LevelDiff < 0:  EXP *= max(0.1, 1 + LevelDiff × 0.05)  -- -5% per level below, floor 10%
  ```

  Example: kill a level 30 NPC at level 10 → 3× EXP. Kill a level 5 NPC at level 30 → 20% EXP.
- **Skill points:** +2 `SkillPoints` per level (for mega-tree, per dump).
- **Level rewards (every 5 levels):**
  - `+5 Health`
  - `+3 MaxMF`
  - `+3 Stamina`
  - `+3 Mana`
  - PvE Dmg — separate curve, see below (revised 2026-11-07; the old `+2.25%/5lvls` flat bonus was far too weak)
- **Reward persistence:** computed from `Level` on load via `floor(Level/5) × value`. No stored fields to desync.
- **Total @ Lv100:** +100 Health, +60 MaxMF, +60 Stamina, +60 Mana, PvE dmg ×6.23 (bonus +5.23).
- **No DVM:** the Deepwoken Damage-VS-Monsters% component is not implemented. `PveDmgBonus` is a pure level-scaled multiplier on PVE damage only.

## Damage formula reference (Deepwoken-derived, no DVM)

```
DamagePerM1 = (3(Power+3.33)) × (WeaponDamage × 0.089) × (1 + PveDmgBonus)
Hits = MonsterHealth / ((100 - Resistance%100) × DamagePerM1)
```

Where `Power = Level` and:

```
PveDmgBonus = 3(max(1, ceil(Level/5)) + 3.33) × 0.089 − 1   -- StatFormulas.PveDmgBonus(level)
```

Returns a BONUS (multiplier − 1), steps every 5 levels. Maps Deepwoken's Power 1-20 onto our Level 1-100: 1.16× at Lv1, 6.23× at Lv100 (their P20 = our max).

**Application point (revised 2026-11-07):** END of the M1 damage chain in `HitService.Normal_Hitbox` — input is the final damage after passives, crit and WPN points (`PassiveCheckDmg` from `M1LandedPassive`), applied immediately before `DamageDealer`, gated `if Enpc`. PvP is never touched. Written to the `PveDmgBonus` character attribute in both `SetupStats` and `plr:LevelUp()` (spawn-time only would go stale mid-session). Skill paths (SlashStorm/Revenge/Blink) do NOT apply it yet — M1 only, "for now".

Boss kill time (50k HP, 55% resist, 40 weapon dmg):

| Level | Formula mult | PveDmgBonus | Total mult | Hits |
|---|---|---|---|---|
| 20 | 69.99 | +0.96× | 1.96× | 228 |
| 50 | 159.99 | +2.56× | 3.56× | 55 |
| 100 | 309.99 | +5.23× | 6.23× | 16 |

## Current state (broken / missing)

| What | Status |
|---|---|
| `Template.lua` `Level = 1`, `GeneralExp = 0` | Exists, never modified |
| `StatFormulas.RequiredEXP(StatPoints)` | Attribute EXP curve (works) |
| `StatsManger.server.lua` Train_Item / Train_Free | Works (15% conversion, FreePoints) |
| `plr:IncreaseStat` | Works (increments STAT_POINTS) |
| Level-up logic | **Does not exist** |
| `DataManager.AddExperience` | **Writes to wrong key** (`Data[currentSlot].Experience` instead of `GeneralExp`) |
| Level attribute on character | **Does not exist** |
| `RequiredLevelUpExp` | **Does not exist** |

## Phase 0 — Fix foundation

1. **Fix `DataManager.AddExperience`** (`DataManager.lua:93`): change `profile.Data[currentSlot].Experience` → `profile.Data.GeneralExp`. This is the key the rest of the system reads.

2. **Add `RequiredLevelUpExp(Level)` to `StatFormulas.lua`:**
   ```lua
   LEVEL_EXP = {
       k = 0.06,
       MidPoint = 30,
       Base = 150,
       Gain = 8000,
   }
   -- Level 1→2: ~180 EXP
   -- Level 30→31: ~4150 EXP
   -- Level 57→58: ~8100 EXP
   ```
   Separate sigmoid from `RequiredEXP` (attribute curve). Steeper because levels are rarer.

   **Add `POWER_LEVELS` config:**
   ```lua
   POWER_LEVELS = {
       {Name = "Peasant",  LevelReq = 1,   StatCap = 15, TotalCap = 105},
       {Name = "Squire",   LevelReq = 15,  StatCap = 25, TotalCap = 175},
       {Name = "Knight",   LevelReq = 30,  StatCap = 35, TotalCap = 245},
       {Name = "Nobel",    LevelReq = 45,  StatCap = 42, TotalCap = 294},
       {Name = "Royal",    LevelReq = 60,  StatCap = 46, TotalCap = 322},
       {Name = "Emperor",  LevelReq = 80,  StatCap = 48, TotalCap = 336},
       {Name = "Calamity", LevelReq = 95, StatCap = 50, TotalCap = 350},
   }
   ```

3. **Add `CanLevelUp` to `StatFormulas.lua`:**
   ```lua
   function module.CanLevelUp(level: number, avgStats: number, totalStats: number, powerLevel: number): boolean
       if level >= 100 then return false end
       local tier = module.POWER_LEVELS[powerLevel]
       if tier and (totalStats > tier.TotalCap or avgStats > tier.StatCap) then return false end
       return avgStats >= level * 0.5
   end
   ```
   Pure function — no side effects, easy to test. Power Level tier caps stats/level progression.

4. **Add `plr:LevelUp()` to `plr.lua`:**
   - Increment `Data.Level`
   - Add `2` to `Data.SkillPoints`
   - If `Data.Level % 5 == 0`: fire level-up VFX/event (bonuses are computed, not stored)
   - `char:SetAttribute("Level", Data.Level)` for client access

## Phase 1 — Level-up flow

5. **Auto-level in `StatsManger.server.lua`:** after Train_Item converts EXP, check:
   ```lua
   if PLR.Data.GeneralExp >= StatFormulas.RequiredLevelUpExp(PLR.Data.Level)
       and StatFormulas.CanLevelUp(PLR.Data.Level, avgStats, totalStats) then
       PLR.Data.GeneralExp -= StatFormulas.RequiredLevelUpExp(PLR.Data.Level)
       PLR:LevelUp()
   end
   ```
   Loop while both conditions hold (player might have enough EXP for multiple levels).

6. **On character spawn:** apply level bonuses by computing from `Level`:
   ```lua
   local levelBonus = math.floor(PLR.Data.Level / 5)
   local healthBonus = levelBonus * 5
   local mfBonus = levelBonus * 3
   local stamBonus = levelBonus * 3
   local manaBonus = levelBonus * 3
   local pveDmgBonus = levelBonus * 0.0225
   ```
   Set as character attributes or bake into `StatFormulas` calls.

## Phase 2 — EXP sources

7. **Wire `AddExperience` calls** from:
   - Kill rewards (enemy level-scaled)
   - Quest completion
   - Boss kills
   - Mission completion
   - Distortion Zone clears

   Each source calls `DataManager.AddExperience(plr, amount)` with an appropriate amount. Exact values TBD per system.

## Verify

- New player (Level 1, avg=10) can level to 20 without investing stats.
- After investing to avg=25, can level to 50.
- At 350 cap (avg=50), can level to 100.
- Cannot level past 100 even with EXP.
- Auto-level triggers when EXP threshold + stat gate both met.
- Every 5 levels: Health/MF/Stam/Mana bonuses apply on next spawn.
- `PveDmgBonus` scales damage in PVE encounters.
- `DataManager.AddExperience` writes `GeneralExp` (not slot Experience).
- +2 SkillPoints per level available for mega-tree.

## Open questions

1. EXP reward amounts per source (kill, quest, boss, etc.) — tune during Phase 2.
2. Should level-up VFX/event fire only on every-5 or every level? (Currently: every-5.)
3. Does `PveDmgBonus` apply to player-vs-player damage? (Assumed no — PVE only per name.)
