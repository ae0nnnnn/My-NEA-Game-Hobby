# Plan — Signed Costs, SubStats and MF Flaw System

Date: 2026-08-22
Status: Partially shipped — §8 combat states implemented 2026-09-29 (playtest pending); SubStats/flaw/costs overlay still planned; §9 MFat/MFort split locked 2026-10-06
Scope: `SkillInfo.Costs` signed-delta refactor + new `SubStats` derived layer for `plr`/`npc` + `MFat/MaxMFat` fatigue gauge + hidden `MFort` flaw meter (Wrath etc.)
Author: Luna (archived conversation 2026-08-22)

```
---

## 1. Context & Motivation

Current `SkillInfo.lua:56` only knows `Costs = { Stamina = 15 }` (positive = cost) and `Helpful.lua:328` only deducts `Stamina`. `Mana` and `MFat` (renamed from `MF` 2026-10-06, see §9) exist as attributes (`plr.lua:100-103`, `BlockingDecrease:35`) but are never charged by skills. `MFat` currently decays (`BlockingDecrease:171`) and builds in `Mode_Module:307` (`+0.5/s` in Mode2), but has no cost gate. `MFort` (new hidden meter, §9) does not exist yet.

Requested change: `Costs = { Stamina = -15, Mana = -15, MFat = +15 }` where negative = spend, positive = fatigue gain. At low `MFort/MaxMFort` a flaw-linked debuff applies (MFort drains faster the higher `MFat/MaxMFat` runs). No physical resistance stats exist yet, so we need a unified derived layer.

## 2. Decisions Locked (2026-08-22 Q&A)

1. **MFat overflow (SHIPPED 2026-09-28, renamed 2026-10-06, see §9):** `MFat + delta > MaxMFat` → clamp to max + punish `StopTime_MFat += MF_OVERFLOW_PUNISH` (5s, tunable in `Helpful.lua`) + chip `MFort` by overflow amount (see §9.4); casts never fail on MFat. Stamina/Mana shortfalls still fail atomically with all pools untouched.
2. **First debuff tier (SUPERSEDED by §9 — tiers now key off MFort, low = worse):** was `50%` `MF/MaxMF`, then `60%`, `80%`. Now: `MFort/MaxMFort <= 50%`, then `<= 40%`, `<= 20%` (inverted comparator, §4).
3. **Wrath example:** global debuff — both `PhysArmour%` and `MagicArmour%` down, both `PhysPEN%` and `MagicPEN%` up. Not split per damage type.
4. **Live update:** `SubStats` + flaw overlay recomputed on *any* `MFort` change (drain tick, recovery tick, overflow chip). `MFat` changes drive MFort drain rate but do NOT directly select tiers.
5. **NPC parity:** bosses/elites also get `SubStats` + flaws.
6. **Replication:** mirror `SubStats` to `char:SetAttribute()` for UI (cheaper than RemoteFunction polling, batch replicates with character).
7. **% vs raw:** `%` fields are decimals `0.15 = 15%`; `MaxStamina`, `MaxMana`, `MaxMFat` are raw ints; `LuckBonus` is multiplier `1 = baseline`.
8. **MFat/MFort split (locked 2026-10-06 Q&A, see §9):** `MF` → `MFat`, `MaxMF` → `MaxMFat` (big-bang rename, same fill-up behaviour); new hidden `MFort/MaxMFort` (static 100, starts full, drains down) is the sole flaw-severity input.

## 3. Target SubStats Schema

On `ServerTypes.lua:55,85` add to `PLRData` and `NPCData`:

```lua
SubStats: {
  PhysPEN: number,      -- % as 0.15
  MagicPEN: number,     -- %
  PhysArmour: number,   -- %
  MagicArmour: number,  -- %
  MaxStamina: number,   -- int
  MaxMana: number,      -- int
  MaxMFat: number,      -- int (renamed from MaxMF 2026-10-06, see §9)
  CritRate: number,     -- %
  CritDmg: number,      -- % (1.5 = 150%)
  LuckBonus: number,    -- 1 baseline
  SpeedBonus:number,    -- % 
  SpellPotentcy:number -- int --> going to be used in status effect scaling from spells and the spells themselves
  -- optional later: CooldownReduction, Tenacity, MoveSpeedMult, AttackSpeedMult, HealingBonus, 
}
```

Do NOT persist `SubStats` in `Template.lua:152` — compute on load from `STAT_POINTS + race bonuses + item mods + flaw tier`. `Template.lua:44` `Flaw = "..."` remains the persisted source. `MFort` is runtime-only (like `MFat`) — never persisted, never a SubStat.

## 4. Tier / Flaw Design (new file)

**New:** `ServerStorage/Modules/Dictionaries/FlawInfo.lua`

> Tiers keyed off **MFort** (low = worse) since §9. Old `MF/MaxMF >=` thresholds are dead.

```lua
local FlawInfo = {
  Wrath = {
    tiers = {
      { threshold = 0.50, mods = { PhysArmour = -0.10, MagicArmour = -0.10, PhysPEN = 0.08, MagicPEN = 0.08 } },
      { threshold = 0.40, mods = { PhysArmour = -0.20, MagicArmour = -0.20, PhysPEN = 0.15, MagicPEN = 0.15 } },
      { threshold = 0.20, mods = { PhysArmour = -0.35, MagicArmour = -0.35, PhysPEN = 0.25, MagicPEN = 0.25 } },
    }
  },
  -- Pride, Sloth, etc. same shape
}
function FlawInfo.GetMods(flaw, mfortRatio) -> mods -- highest-severity tier where mfortRatio <= threshold, else nil
```

Mods are **multiplicative** overlays: `finalArmour = base * (1 + mod.PhysArmour)`. Non-destructive — recovery above 0.50 clears overlay. Base SubStats untouched.

## 5. File-by-File Implementation Order

### Step 1 — Foundation: `ServerTypes.lua` + `StatFormulas.lua`
- Add `SubStats` type to `PLR/NPC` (shells already exist `ServerTypes.lua:65,108` — use `MaxMFat`, not `MaxMF`).
- In `StatFormulas.lua` add `CONFIG.SUBSTATS` + `BuildSubStats(baseStats)` → returns full `SubStats`. Move `CritRate/Dmg` constants from `PassiveManger.lua:9,13` into `StatFormulas.CONFIG.CRIT` so SubStats is single source. `CONFIG.MF` → `CONFIG.MFAT` + `MaxMFat(SPT,END)` (same curve, renamed); add `CONFIG.MFORT = { Max = 100, BaseDrain, RatioScale, RecoveryRate, OverflowChipScale }` (start `1/s, 4/s, 3/s`, tunable). Keep `MaxMana/MaxMFat/MaxStamina/WeaponPoints` curves, add `PhysArmour/MagicArmour/PEN/Luck` placeholders (linear for now).

### Step 2 — Dictionary: `FlawInfo.lua`
Create tier table above (MFort-keyed, `<=` comparator). Pure data, testable offline.

### Step 3 — Wiring: `plr.lua:86-205` + `npc.lua:111-207` + `Template.lua:44` + `NPC_Info.lua:13`
- Step 3a (mechanical rename, no logic change): `MF` → `MFat`, `MaxMF` → `MaxMFat`, `StopTime_MF` → `StopTime_MFat`, `CONFIG.MF` → `CONFIG.MFAT`, `StartMFDecay` → `StartMFatDecay`, `BumpMFTimer` → `BumpMFatTimer`, `MF_OVERFLOW_PUNISH` stays (retargeted). Sites: `plr.lua:99-100,110,124,201`, `npc.lua:231-235`, `Helpful.lua:516-591`, `BlockingDecrease:36-39,193-240,245,260-272,302-304`, `Mode_Module:356-357`, `StaminaBars.client:32,110-118,193-195`, `ClientHelpfull:183,193-195`. Verify: grep leaves zero `Get/SetAttribute("MF")` / `"MaxMF"` / `"StopTime_MF"`.
- Step 3b (new MFort runtime): attributes `MFort` (spawn = `MaxMFort`), `MaxMFort` (= `CONFIG.MFORT.Max`, static 100), `StopTime_MFort`. Spawn init in `plr.lua SetupStates` + `npc.lua` fallback (mirror MFat pattern). New `BlockingDecrease.StartMFortLoop` (every `0.5s`): `drain = BaseDrain + RatioScale * (MFat/MaxMFat)`; `MFort -= drain` when fatigued, `MFort += RecoveryRate` when `MFat/MaxMFat < 0.2` (rested). `Casting` freezes it (§8.3 covers both loops now).
- Fix `NPC_Info.lua:13-22`: remove `Stamina/MaxStamina` from `STAT_POINTS` (currently polluted), keep only `VIT/END/STR/SPT/DEX/AGL/WPN` + add `Flaw`.
- `plr.lua:SetupStats()` → `SetupSubStats(plr)`: `self.SubStats = BuildSubStats(self.Stats)` → `MirrorToAttributes(char, subStats)` (`SetAttribute("PhysArmour", v)` etc.). Re-run on `END/SPT/VIT` signals + `MFort` changed + `STAT_MULT_ATTRIBUTE`.
- `npc.lua:163` loop `self[i]=v` → `self.Stats[i]=v` + `self.SubStats = BuildSubStats(...)` + attribute mirror.
- Both set `char:SetAttribute("Flaw", flaw)` for client.
- `MFort` signal → compute `mfortRatio = MFort/MaxMFort`, fetch `FlawInfo.GetMods`, apply overlay, re-mirror.

### Step 4 — Costs: `SkillInfo.lua:56` + `Helpful.lua:294`
- `SkillInfo.lua` header comment: `-- Costs: negative = spend, positive = gain` and example `Costs = { Stamina = -15, Mana = -15, MFat = 15 }`. Legacy guard: `Costs.MF` treated as `MFat` + warn (one patch cycle, then delete).
- `Helpful.lua` new `ManageCosts(char, skillName)`:
  1. Validate all `Costs` atomically: `delta<0` → `cur >= -delta` else fail; `delta>0` + `MFat` → never fails (overflow path below).
  2. Apply all: `cur+delta`, bump `StopTime_Stam/Mana/MFat`. Overflow: `MFat+dMFat > MaxMFat` → clamp to max + `StopTime_MFat += MF_OVERFLOW_PUNISH` + `MFort = max(0, MFort - overflow * OverflowChipScale)` + bump `StopTime_MFort`.
  3. `mfortRatio` → `FlawInfo.GetMods` → overlay → mirror.
  Legacy guard: `delta>0` for Stamina/Mana warns and treats as `-delta`.
- Keep `ManageStamina` for `Dodge/Swing/ExSprint`, or alias. Update callsite `SlashStorm.lua:141` (and `CombatHelper.lua:61` if renamed).

### Step 5 — Regen: `BlockingDecrease.server.lua:240`
Implement `SetupManaRegen()` mirroring `StartStaminaRegen` with `CONFIG.MANA`, wire `Mana` changed signal, use `connectionRunning_Mana`. Bump `StopTime_Mana` on cast. MFat decay loop is the renamed `StartMFatDecay` (same `BASE_DECAY_TIME=3`, `BASE_DECAY_PERCENT=10`); MFort drain/recovery is the separate `StartMFortLoop` from Step 3b.

### Step 6 — Combat Consumers: `HitService.lua:61-96` + `PassiveManger.lua:69-212`
- Replace hardcoded `TotalRes=0.25` with `physRes = clamp(def.PhysArmour - atk.PhysPEN, -0.5, 0.75)` (same for magic, pick path by weapon scaling).
- Pull `CritRate/CritDmg` from `SubStats`, apply `LuckBonus`.

### Step 7 — Client: `StaminaBars.client.lua:110` + `ClientHelpfull.lua:82`
- MF bar rebinds to `MFat/MaxMFat` (`GetAttributeChangedSignal("MFat")`, same tween). MFort is **invisible by design** — no bar; optional debug-only `MFort` listener.
- `ClientHelpfull.CheckCosts(char, skillName)` mirrors server validation for prediction (`dMFat` ignored same as `dMF` was).

## 6. Risks & Gotchas

- Migrating legacy `Stamina=15` → `+15` would heal if naïvely `cur+delta`. Guard with warn + `-delta` fallback. Same for `Costs.MF` → `Costs.MFat` (warn + alias, one patch cycle).
- `MFat` may be `nil` early — fallback `or 0`. `MFort` may be `nil` early (pre-Spawn init) — fallback to `MaxMFort` (full = healthy), not 0.
- `StopTime_MFat` must bump on MFat gain or decay timer double-triggers. Same for `StopTime_MFort` on drain/chip/recovery.
- Attribute mirror is throttled to `MFort` ticks + casts (~1/sec in Mode2) → ~10 attrs/sec negligible vs RemoteFunction polling.
- Mode2 revert stays on **MFat cap** (`MFat == MaxMFat` → `Revert`), NOT on MFort. MFort empty only deepens flaw tiers, never forces revert.

## 8. Combat States (locked 2026-09-28 Q&A — SHIPPED 2026-09-29, playtest pending)

New character attributes + per-skill bypass flags. Naming follows the
`Hypr` house style (`HyprParry`, `HyprAtt`, `CanHyprParry`).

1. **`HyprArmour` (bool):** skill-held window — skill sets `true` on startup
   frames, clears on end/cleanup (same lifecycle as `HyprParry` markers in
   `Parrying.lua:72-83`). While true, stun applications are eaten: damage
   still lands, no interrupt, until frames end. Bypass: per-skill
   `checkForHyprArmour` on `Helpful.CheckForStatus` (pass `false` to pierce,
   same pattern as `checkForHyprParry` and others). Hook points: stun setters
   `StunHandlerV2.lua:100`, `BlockModule.lua:209-210`, `Parrying.lua:53`.
2. **`SuperArmour` (bool):** same held-window lifecycle, single charge — first
   absorbed hit's stun is eaten and consumes it (`false`); further hits
   interrupt normally. Own `checkForSuperArmour` flag, plus cascade:
   `checkForHyprArmour=false` on a skill auto-skips Super too (no need to
   set both).
3. **`Casting` (bool):** set by persistent/held skills (`SlashStorm.start`
   first, cleared in `cleanup`). While true, blocks all
   `BlockingDecrease` loops — stamina + mana regen ticks AND MFat decay
   AND MFort drain/recovery (anti-resource-stall; neither fatigue nor
   fortitude moves mid-storm).
4. **`TrueStun` / `TrueRagdoll` (bools, forward-declared):** no readers yet.
   Contract for the evasive pass: the future Evasive module and
   ragdoll-cancel must check these before allowing a cancel out of
   `Stunned`/`IsRagdoll`. Documented hook points: `StunHandlerV2`,
   `R6RagdollServer`, `PassiveManger`. Spec-only until evasives land.

## 9. MFat / MFort Split (locked 2026-10-06 Q&A)

User correction: `MF` was doing two jobs. Split it.

1. **`MFat` (Mental Fatigue, renamed from `MF`):** the visible cap of people's ability to use spells. Fill-up gauge `0 → MaxMFat`. Skills add (`Costs.MFat = +15`), `BlockingDecrease` decays (`ceil(10% MaxMFat)` per tick after 3s idle), Mode2 builds `+0.5/s`. Overflow: clamp + `StopTime_MFat += 5s`, casts never fail. UI bar shows `MFat/MaxMFat`. `MaxMFat` scales with `SPT/END` (same curve as old `MaxMF`).
2. **`MFort` (Mental Fortitude, NEW):** the invisible meter that actually determines flaw severity. Starts full (`MFort = MaxMFort = 100`, static, not stat-derived). Drains down; **low = worse**. Drain rate scales with fatigue: `drain = BaseDrain + RatioScale * (MFat/MaxMFat)` per tick. Recovers when rested (`MFat/MaxMFat < 0.2` → `+RecoveryRate`). No UI bar by design.
3. **Coupling:** high MFat → fast MFort drain; low MFat → MFort recovery. Flaw tiers read ONLY `mfortRatio = MFort/MaxMFort` (§4, `<=` comparator). `MFat` ratio never selects tiers directly.
4. **Overflow extra (locked 2026-10-06):** `overflow = (MFat + dMFat) - MaxMFat` also chips `MFort -= overflow * OverflowChipScale` on top of the 5s punish.
5. **Migration:** big-bang rename `MF→MFat` etc. (runtime attributes only, nothing persisted — safe). `Costs.MF` aliased to `Costs.MFat` + warn for one patch cycle. Mode2 revert stays on MFat cap.

## 7. Verification Checklist

- [ ] `selene`/`luau` pass after `ServerTypes` change.
- [ ] Spawn player/NPC: `GetAttribute("MaxStamina") == SubStats.MaxStamina`. `MFat=0`, `MaxMFat=curve`, `MFort=100=MaxMFort`.
- [ ] Skill `Stamina=-15` at `Stamina=10` blocks, leaves `Mana/MFat/MFort` untouched.
- [ ] `MFat=130, Max=140, delta 15` fires, clamps to 140, decay paused ~5s, MFort chipped by overflow.
- [ ] Grep: zero remaining `Get/SetAttribute("MF")` / `"MaxMF"` / `"StopTime_MF"` / `Costs.MF`.
- [ ] Cast at high `MFat/MaxMFat`: MFort ticks down faster than at low MFat. Rest near 0: MFort climbs back.
- [ ] At `MFort 50%` Wrath `PhysArmour` attribute drops ~10%, at 40% ~20%, at 20% ~35%; recovery above 50% clears.
- [ ] `Casting` freezes stamina + mana + MFat + MFort loops (watch `[Regen]` go quiet). (code: `BlockingDecrease` gates + `SlashStorm.start` sets `Casting`/`HyprArmour`, `cleanup` clears)
- [ ] HyprArmour eats stun but HP drops; pierce flag ignores it. (code: `StunHandlerV2` guard + `CheckForStatus` `"HyprArmoured"` fall-through in `HitService` x3 / `SlashStorm.OnHit`)
- [ ] SuperArmour consumed after one hit; Hypr-pierce auto-skips Super. (code: consumed in `CheckForStatus` + `StunHandlerV2`; cascade on `CheckHyprArmour=false` / `pierceHypr`)
- [ ] Mode2 `+0.5/s` MFat still functions with overlay; revert fires at MFat cap, never on MFort.
- [ ] Hit with Wrath tier 3: higher damage dealt but higher damage taken.



---

*Next action when approved:* playtest §8 states, then Step 0 `MF→MFat` rename, then walkthrough Step 1 `ServerTypes.lua` + `StatFormulas.lua` one hunk at a time (teaching mode). (Note: `SubStats` type shells already exist in `ServerTypes.lua:65,108` — Step 1 is now `StatFormulas.BuildSubStats` + MFort loop + flaw overlay wiring.)
