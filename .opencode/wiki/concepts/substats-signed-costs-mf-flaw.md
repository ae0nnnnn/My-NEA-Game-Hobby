# Plan — Signed Costs, SubStats and MF Flaw System

Date: 2026-08-22
Updated: 2026-10-06 (gap review: status verified against tree, sections renumbered, decisions C1–C9 locked, line anchors refreshed)
Status: Partially shipped — see status table below
Scope: `SkillInfo.Costs` signed-delta refactor + new `SubStats` derived layer for `plr`/`npc` + `MFat/MaxMFat` fatigue gauge + hidden `MFort` flaw meter (Wrath etc.)
Out of scope: per-skill cost table (which skill costs what) — separate balance pass (C9)
Author: Luna (archived conversation 2026-08-22)

## Status (verified against `src/` 2026-10-06)

| Step | Status |
|---|---|
| 1 Foundation (`ServerTypes` + `StatFormulas`) | **partial** — `SubStats` type shells exist: `PLRData` (`ServerTypes.lua:247`), `NPCData` (`ServerTypes.lua:302`), weapon `BonusSubStats` (`ServerTypes.lua:171`); all still use `MaxMF`, `SpellPotency` absent. `BuildSubStats`, `CONFIG.SUBSTATS`, `CONFIG.MFORT`, CRIT move: not started. |
| 2 `FlawInfo.lua` | not started (file absent) |
| 3a `MF→MFat` rename | **not executed** — `MFat` occurs nowhere in `src/`, `git log -S MFat` empty |
| 3b MFort runtime | not started — no `MFort` attribute anywhere |
| 4 Costs (`ManageCosts`) | **shipped** — `Helpful.lua:635`, called `SlashStorm.lua:167`; MF-named, no MFort chip, no FlawInfo overlay |
| 5 Regen (`SetupManaRegen`) | **shipped** — `BlockingDecrease.server.lua:297` |
| 6 Combat consumers | not started — `TotalRes = 0.25` at `PassiveManger.lua:165,346` |
| 7 Client | **partial** — `ClientHelpfull.CheckCosts` shipped (`ClientHelpfull.lua:199`); MF bar still on `MF` (`StaminaBars.client.lua:129,215`) |
| §7 Combat states | shipped 2026-09-29, playtest pending |

---

## 1. Context & Motivation

Current `SkillInfo.lua:105` only knows `Costs = { Stamina = 15 }` (positive = cost) and the legacy `ManageStamina` path (`Helpful.lua:506`) only deducts `Stamina`. `Mana` exists as an attribute (`plr.lua:99-100`) but is never charged by skills — though `ManageCosts` (`Helpful.lua:635`) now validates/applies signed `Stamina`/`Mana`/`MF` deltas and `SetupManaRegen` (`BlockingDecrease.server.lua:297`) regenerates Mana. `MF` (rename to `MFat` locked 2026-10-06, **not yet executed** — see §8) decays (`BlockingDecrease` `StartMFDecay`, line 185) and builds in `Mode_Module:309` (`+0.5/s` in Mode2); the M1-hit path also vents it (`HitService.lua:135-139`, −5% max per hit). `MFort` (new hidden meter, §8) does not exist yet.

Requested change: `Costs = { Stamina = -15, Mana = -15, MFat = +15 }` where negative = spend, positive = fatigue gain. At low `MFort/MaxMFort` a flaw-linked debuff applies (MFort drains faster the higher `MFat/MaxMFat` runs). No physical resistance stats exist yet, so we need a unified derived layer.

## 2. Decisions Locked (2026-08-22 Q&A)

1. **MFat overflow (clamp + punish SHIPPED 2026-09-28 under `MF` names; rename + chip pending, §8):** `MFat + delta > MaxMFat` → clamp to max + punish `StopTime_MFat += MF_OVERFLOW_PUNISH` (5s, `Helpful.lua` `MF_OVERFLOW_PUNISH`) + chip `MFort` by overflow amount (§8.4 — **not shipped, MFort does not exist yet**); casts never fail on MFat. Stamina/Mana shortfalls still fail atomically with all pools untouched.
2. **First debuff tier (SUPERSEDED by §8 — tiers now key off MFort, low = worse):** was `50%` `MF/MaxMF`, then `60%`, `80%`. Now: `MFort/MaxMFort <= 50%`, then `<= 40%`, `<= 20%` (inverted comparator, §4).
3. **Wrath example:** global debuff — both `PhysArmour%` and `MagicArmour%` down, both `PhysPEN%` and `MagicPEN%` up. Not split per damage type.
4. **Live update:** `SubStats` + flaw overlay recomputed on *any* `MFort` change (drain tick, recovery tick, overflow chip). `MFat` changes drive MFort drain rate but do NOT directly select tiers.
5. **NPC parity:** bosses/elites also get `SubStats` + flaws.
6. **Replication:** mirror `SubStats` to `char:SetAttribute()` for UI (cheaper than RemoteFunction polling, batch replicates with character).
7. **% vs raw:** `%` fields are decimals `0.15 = 15%`; `MaxStamina`, `MaxMana`, `MaxMFat` are raw ints; `LuckBonus` is multiplier `1 = baseline`.
8. **MFat/MFort split (locked 2026-10-06 Q&A, §8):** `MF` → `MFat`, `MaxMF` → `MaxMFat` (big-bang rename, same fill-up behaviour — **locked, not yet executed**); new hidden `MFort/MaxMFort` (static 100, starts full, drains down) is the sole flaw-severity input.

## 3. Target SubStats Schema

On `ServerTypes.lua:247` (`PLRData`) and `ServerTypes.lua:302` (`NPCData`) — shells already exist, update in place:

```lua
SubStats: {
  PhysPEN: number,      -- % as 0.15
  MagicPEN: number,     -- %
  PhysArmour: number,   -- %
  MagicArmour: number,  -- %
  MaxStamina: number,   -- int
  MaxMana: number,      -- int
  MaxMFat: number,      -- int (rename from existing MaxMF field — Step 3a)
  CritRate: number,     -- %
  CritDmg: number,      -- % (1.5 = 150%)
  LuckBonus: number,    -- 1 baseline
  SpeedBonus: number,   -- % — no consumer yet, config TBD
  SpellPotency: number, -- int — status-effect/spell scaling, no consumer yet, config TBD
}
```

Notes:
- `SpellPotency` spelling fixed 2026-10-06 (was `SpellPotentcy`); `SpeedBonus` and `SpellPotency` kept per C2 despite having no consumer — both flagged config-TBD until something reads them.
- Weapon `BonusSubStats` (`ServerTypes.lua:171`) mirrors most of these fields (incl. `MaxMF`) — the Step 3a rename applies there too.
- Do NOT persist `SubStats` in `Template.lua` (STAT_POINTS at `Template.lua:206`) — compute on load from `STAT_POINTS + race bonuses + item mods + flaw tier`. `Template.lua:91` `Flaw = "..."` remains the persisted source for players. `MFort` is runtime-only (like `MFat`) — never persisted, never a SubStat.
- Deferred: `CooldownReduction, Tenacity, MoveSpeedMult, AttackSpeedMult, HealingBonus` (optional later).

## 4. Tier / Flaw Design (new file)

**New:** `ServerStorage/Modules/Dictionaries/FlawInfo.lua`

> Tiers keyed off **MFort** (low = worse) since §8. Old `MF/MaxMF >=` thresholds are dead.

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

**Flaw source (C1):**
- Player: read persisted `Data.SLOT_1.Flaw` (`Template.lua:91`). How a player *earns* their flaw at creation is out of scope here — the system only consumes the key.
- NPC: per-NPC `Flaw` key in `NPC_Info.lua` when present; otherwise **randomly picked at spawn** (log the pick).
- Contract: string key into `FlawInfo`. Absent / `""` / `"None"` / unknown key → `GetMods` returns `nil`, no overlay.

**Apply order (C5):** base SubStats (stats + future race/item inputs) → `StatMult` transform → **flaw overlay last**, so a transform never dilutes a tier debuff.

## 5. File-by-File Implementation Order

### Step 1 — Foundation: `ServerTypes.lua` + `StatFormulas.lua`
- `SubStats` shells already exist (`ServerTypes.lua:247` PLR, `:302` NPC) — Step 1 is: rename their `MaxMF` → `MaxMFat`, add `SpellPotency`, then build the computation.
- In `StatFormulas.lua` add `CONFIG.SUBSTATS` + `BuildSubStats(baseStats)` → returns full `SubStats`. Move crit constants from `PassiveManger.lua:59` (`BaseCritDmg`), `:63-64` (`BaseCritRate`/`MaxCritRate`) into `StatFormulas.CONFIG.CRIT` so SubStats is single source. `CONFIG.MF` (`StatFormulas.lua:18-30`) → `CONFIG.MFAT` + `MaxMFat(SPT,END)` (same curve, renamed; `MaxMF` fn at `:109-111`). Add `CONFIG.MFORT = { Max = 100, BaseDrain = 1, RatioScale = 4, RecoveryRate = 3, OverflowChipScale = 1.0 }` — rates per second, tunable (C3). Keep `MaxMana/MaxMFat/MaxStamina/WeaponPoints` curves, add `PhysArmour/MagicArmour/PEN/Luck` placeholders (linear for now).

### Step 2 — Dictionary: `FlawInfo.lua`
Create tier table above (MFort-keyed, `<=` comparator, C1 nil-contract for unknown/absent flaws). Pure data, testable offline.

### Step 3 — Wiring: `plr.lua` + `npc.lua` + `Template.lua:91` + `NPC_Info.lua`
- Step 3a (mechanical rename, no logic change): `MF` → `MFat`, `MaxMF` → `MaxMFat`, `StopTime_MF` → `StopTime_MFat`, `CONFIG.MF` → `CONFIG.MFAT`, `StartMFDecay` → `StartMFatDecay`, `BumpMFTimer` → `BumpMFatTimer`, `MF_OVERFLOW_PUNISH` stays (retargeted). **Current sites (refreshed 2026-10-06):** `plr.lua:101-102,108,112,121,126,205`, `npc.lua:265-269`, `Helpful.lua:285-286,618-631,648-660,667-668,705-712`, `BlockingDecrease.server.lua:185-218,244-256,287`, `Mode_Module/init.lua:301-310`, `HitService.lua:135-139` (M1-hit vent — new site, not in the original list), `StatFormulas.lua:18-30,109-111`, `ServerTypes.lua` SubStats/BonusSubStats `MaxMF` fields, `StaminaBars.client.lua:129,215-216`, `ClientHelpfull.lua:218-230`. Verify: grep leaves zero `Get/SetAttribute("MF")` / `"MaxMF"` / `"StopTime_MF"` / `Config.MF` (except `MaxMFat`/`MFAT` renames).
- Step 3b (new MFort runtime): attributes `MFort` (spawn = `MaxMFort`), `MaxMFort` (= `CONFIG.MFORT.Max`, static 100), `StopTime_MFort`. Spawn init in `plr.lua SetupStates` + `npc.lua` fallback (mirror MFat pattern). New `BlockingDecrease.StartMFortLoop` (every `0.5s`): `drain = BaseDrain + RatioScale * (MFat/MaxMFat)`; `MFort -= drain` when fatigued, `MFort += RecoveryRate` when `MFat/MaxMFat < 0.2` (rested). `Casting` freezes this loop (§7.3 covers both loops now); the overflow chip on cast is NOT gated by `Casting` (C8 — see Step 4).
- `NPC_Info.lua` STAT_POINTS are **already clean** (VIT/STR/SPT/DEX/AGL/WPN at lines 24,43,62,81,100,120,141; no Stamina pollution; END intentionally absent for NPCs per file header). Remaining work: add per-NPC `Flaw` key per C1 (random fallback at spawn if absent).
- `plr.lua:SetupStats()` → `SetupSubStats(plr)`: `self.SubStats = BuildSubStats(self.Stats)` → `MirrorToAttributes(char, subStats)` (`SetAttribute("PhysArmour", v)` etc.). Re-run on **any** `STAT_POINTS` change (all seven: VIT/END/STR/SPT/DEX/AGL/WPN) + `MFort` changed + `STAT_MULT_ATTRIBUTE` (C4). Race-bonus and item-mod inputs are part of the source list but **deferred until those pipelines exist**.
- `npc.lua:253` loop `for i,v in pairs(NPCinfo.STAT_POINTS)` → store on `self.Stats` + `self.SubStats = BuildSubStats(...)` + attribute mirror.
- Both set `char:SetAttribute("Flaw", flaw)` — resolution per C1 (player data / NPC_Info / random pick).
- `MFort` signal → compute `mfortRatio = MFort/MaxMFort`, fetch `FlawInfo.GetMods`, apply overlay **last** (C5), re-mirror.

### Step 4 — Costs: `SkillInfo.lua:105` + `Helpful.lua:635`
- `SkillInfo.lua` header comment (`SkillInfo.lua:2`): `-- Costs: negative = spend, positive = gain` and example `Costs = { Stamina = -15, Mana = -15, MFat = 15 }`. Legacy guard: `Costs.MF` treated as `MFat` + warn (one patch cycle, then delete).
- `Helpful.ManageCosts` (`Helpful.lua:635`) — **already shipped**; remaining work is the Step 3a rename + MFort chip + overlay step:
  1. Validate all `Costs` atomically: `delta<0` → `cur >= -delta` else fail; `delta>0` + `MFat` → never fails (overflow path below). (Present today.)
  2. Apply all: `cur+delta`, bump `StopTime_Stam/Mana/MFat`. Overflow: `MFat+dMFat > MaxMFat` → clamp to max + `StopTime_MFat += MF_OVERFLOW_PUNISH` + **new:** `MFort = max(0, MFort - overflow * OverflowChipScale)` + bump `StopTime_MFort`.
  3. **New:** `mfortRatio` → `FlawInfo.GetMods` → overlay → mirror.
  Legacy guard: `delta>0` for Stamina/Mana warns and treats as `-delta`. (Present today.)
  **Casting interaction (C8):** the chip fires on the cast itself and **always applies** — `Casting` gates only the passive drain/recovery loop (§7.3), never the chip.
- **NPC cost path (C6 — shipped behaviour, now the documented contract):** NPCs have no Stamina/Mana pools; `ManageCosts`'s NPC branch (`Helpful.lua:645-663`) validates and applies **MF only**. Keep this. M1-hit resource vent (`HitService.lua:135-139`) is player-only (`attackerNpcObject == nil`).
- Keep `ManageStamina` (`Helpful.lua:506`) for `Dodge/Swing/ExSprint`; `CombatHelper.lua:141` uses it for Swing and stays unchanged. `SlashStorm.lua:167` already calls `ManageCosts`.

### Step 5 — Regen: `BlockingDecrease.server.lua`
`SetupManaRegen` (**shipped**, defined `:297`, called `:275,:291`) mirrors `StartStaminaRegen` with `CONFIG.MANA`, wires `Mana` changed signal, uses `connectionRunning_Mana`, bumps `StopTime_Mana` on cast. MFat decay loop is the renamed `StartMFDecay` (`:185`, same `BASE_DECAY_TIME=3`, `BASE_DECAY_PERCENT=10`); MFort drain/recovery is the separate `StartMFortLoop` from Step 3b.

### Step 6 — Combat Consumers: `HitService.lua` + `PassiveManger.lua:141-194`
- Replace hardcoded `TotalRes = 0.25` (`PassiveManger.lua:165`, used `:180` and `:346`) with `physRes = clamp(def.PhysArmour - atk.PhysPEN, -0.5, 0.75)` (same for magic, pick path by weapon scaling).
- Pull `CritRate/CritDmg` from `SubStats` (replacing the constants moved in Step 1), apply `LuckBonus`.

### Step 7 — Client: `StaminaBars.client.lua` + `ClientHelpfull.lua:199`
- MF bar rebinds to `MFat/MaxMFat` (`StaminaBars.client.lua:129,215-216`, `GetAttributeChangedSignal("MFat")`, same tween). MFort is **invisible by design** — no bar; optional debug-only `MFort` listener.
- `ClientHelpfull.CheckCosts` (**shipped**, `:199`) mirrors server validation for prediction (`dMFat` ignored same as `dMF` was — `:218-230`).
- **Flaw UI (C7):** `Flaw` attribute mirrors to client for eventual display (stats/character screen) — **no UI exists yet**, so until one lands it is debug-read only. Visibility is intended; timing is deferred.

## 6. Risks & Gotchas

- Migrating legacy `Stamina=15` → `+15` would heal if naïvely `cur+delta`. Guard with warn + `-delta` fallback. Same for `Costs.MF` → `Costs.MFat` (warn + alias, one patch cycle).
- `MFat` may be `nil` early — fallback `or 0`. `MFort` may be `nil` early (pre-Spawn init) — fallback to `MaxMFort` (full = healthy), not 0. `Flaw` may be absent/`""`/unknown — `GetMods` returns `nil` (C1), never errors.
- `StopTime_MFat` must bump on MFat gain or decay timer double-triggers. Same for `StopTime_MFort` on drain/chip/recovery.
- Attribute mirror is throttled to `MFort` ticks + casts (~1/sec in Mode2) → ~10 attrs/sec negligible vs RemoteFunction polling.
- Mode2 revert stays on **MFat cap** (`MFat == MaxMFat` → `Revert`), NOT on MFort. MFort empty only deepens flaw tiers, never forces revert.
- Recompute trigger set must cover all seven stats, not just END/SPT/VIT — SubStats has STR/DEX/WPN-fed fields too (C4).

## 7. Combat States (locked 2026-09-28 Q&A — SHIPPED 2026-09-29, playtest pending)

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
   first, cleared in `cleanup`). While true, blocks all `BlockingDecrease`
   loops — stamina + mana regen ticks AND MFat decay AND MFort drain/recovery
   (anti-resource-stall; neither fatigue nor fortitude moves mid-storm).
   Does **not** gate the overflow chip, which fires on cast application (C8).
4. **`TrueStun` / `TrueRagdoll` (bools, forward-declared):** no readers yet.
   Contract for the evasive pass: the future Evasive module and
   ragdoll-cancel must check these before allowing a cancel out of
   `Stunned`/`IsRagdoll`. Documented hook points: `StunHandlerV2`,
   `R6RagdollServer`, `PassiveManger`. Spec-only until evasives land.

## 8. MFat / MFort Split (locked 2026-10-06 Q&A — rename NOT yet executed)

User correction: `MF` was doing two jobs. Split it.

1. **`MFat` (Mental Fatigue, rename of `MF`):** the visible cap of people's ability to use spells. Fill-up gauge `0 → MaxMFat`. Skills add (`Costs.MFat = +15`), `BlockingDecrease` decays (`ceil(10% MaxMFat)` per tick after 3s idle), Mode2 builds `+0.5/s` (`Mode_Module:309`), M1 hits vent `−5% max` (`HitService:138`). Overflow: clamp + `StopTime_MFat += 5s`, casts never fail. UI bar shows `MFat/MaxMFat`. `MaxMFat` scales with `SPT/END` (same curve as old `MaxMF`).
2. **`MFort` (Mental Fortitude, NEW):** the invisible meter that actually determines flaw severity. Starts full (`MFort = MaxMFort = 100`, static, not stat-derived). Drains down; **low = worse**. Drain rate scales with fatigue: `drain = BaseDrain + RatioScale * (MFat/MaxMFat)` per tick. Recovers when rested (`MFat/MaxMFat < 0.2` → `+RecoveryRate`). No UI bar by design.
3. **Coupling:** high MFat → fast MFort drain; low MFat → MFort recovery. Flaw tiers read ONLY `mfortRatio = MFort/MaxMFort` (§4, `<=` comparator). `MFat` ratio never selects tiers directly.
4. **Overflow extra (locked 2026-10-06):** `overflow = (MFat + dMFat) - MaxMFat` also chips `MFort -= overflow * OverflowChipScale` on top of the 5s punish. Always applies on cast — not gated by `Casting` (C8).
5. **Migration:** big-bang rename `MF→MFat` etc. (runtime attributes only, nothing persisted — safe). `Costs.MF` aliased to `Costs.MFat` + warn for one patch cycle. Mode2 revert stays on MFat cap.

## 9. Verification Checklist

Legend: items below are **pending** until their step ships; code-shipped items (Steps 4, 5, 7a) await runtime playtest.

- [ ] `selene`/`luau` pass after `ServerTypes` change.
- [ ] Spawn player/NPC: `GetAttribute("MaxStamina") == SubStats.MaxStamina`. `MFat=0`, `MaxMFat=curve`, `MFort=100=MaxMFort`.
- [ ] Skill `Stamina=-15` at `Stamina=10` blocks, leaves `Mana/MFat/MFort` untouched.
- [ ] Skill `Mana=-15` at low `Mana` blocks, leaves `Stamina/MFat/MFort` untouched (Mana path never playtested — `SetupManaRegen` shipped without a checklist item until 2026-10-06).
- [ ] NPC cast charges **MF only** — no Stamina/Mana path taken (`ManageCosts` NPC branch).
- [ ] Legacy `Costs.MF` alias warns once and behaves as `MFat`; positive `Stamina/Mana` costs warn and invert.
- [ ] `MFat=130, Max=140, delta 15` fires, clamps to 140, decay paused ~5s, MFort chipped by overflow (chip applies even mid-`Casting`).
- [ ] Grep: zero remaining `Get/SetAttribute("MF")` / `"MaxMF"` / `"StopTime_MF"` / `Costs.MF`.
- [ ] Cast at high `MFat/MaxMFat`: MFort ticks down faster than at low MFat. Rest near 0: MFort climbs back.
- [ ] At `MFort 50%` Wrath `PhysArmour` attribute drops ~10%, at 40% ~20%, at 20% ~35%; recovery above 50% clears.
- [ ] `Flaw` attribute replicates to client (`GetAttribute("Flaw")` readable); absent/`"None"` flaw → no overlay, no errors.
- [ ] Flaw source: player reads `Data.SLOT_1.Flaw`; NPC uses `NPC_Info` key or logged random pick.
- [ ] SubStats recompute fires on allocation of **any** of the seven stats + on `StatMult` toggle + on MFort change.
- [ ] `Casting` freezes stamina + mana + MFat + MFort passive loops (watch `[Regen]` go quiet). (code: `BlockingDecrease` gates + `SlashStorm.start` sets `Casting`/`HyprArmour`, `cleanup` clears)
- [ ] HyprArmour eats stun but HP drops; pierce flag ignores it. (code: `StunHandlerV2` guard + `CheckForStatus` `"HyprArmoured"` fall-through in `HitService` x3 / `SlashStorm.OnHit`)
- [ ] SuperArmour consumed after one hit; Hypr-pierce auto-skips Super. (code: consumed in `CheckForStatus` + `StunHandlerV2`; cascade on `CheckHyprArmour=false` / `pierceHypr`)
- [ ] Mode2 `+0.5/s` MFat still functions with overlay; revert fires at MFat cap, never on MFort.
- [ ] M1 hit vents 5% max MF without triggering overflow punish (`HitService.lua:135-139`).
- [ ] Hit with Wrath tier 3: higher damage dealt but higher damage taken.

---

*Next action when approved:* playtest §7 states, then Step 3a `MF→MFat` rename (site list above), then walkthrough Step 1 `StatFormulas.BuildSubStats` + MFort loop + flaw overlay wiring one hunk at a time (teaching mode).
