---
title: PassiveManger
tags: [server, combat, passive, elemental, serverstorage]
sourceRefs: [src/ServerStorage/Modules/Combat/PassiveManger.lua]
lastReviewed: 2026-11-26
---

# PassiveManger

Central passive resolution hub for elemental effects (Time, Astral), crit calculation, and defensive/dodge/skill hooks. Owns the **shared `landedCore`** damage pipeline used by M1, skills, and (via hooks) defence resolution. Ensures single source of truth for element maths — duplicated logic in Time/Astral skill files would drift.

## Overview

`PassiveManger` is the **authoritative server module** for:
- **Elemental passives** — Time (dodge charges + Karma DoT), Astral (SPT damage scaling)
- **Crit calculation** — Shared `CalcCrit` (DEX scaling, same formula as `Helpful.CalculateCrit`)
- **Landed-hit pipeline** — `landedCore` called by `M1LandedPassive` (HitService), `OnSkillLanded` (skills), and conceptually by defence resolution
- **Defence hook** — `DefensivePassive` called from `Helpful.CheckForStatus` (single choke for all attacker paths: M1, SlashStorm, future skills)
- **Dodge hooks** — `DodgeLanded` (momentum mint), `OnDodgeCast` (Astral Mode2 **boost**-dodge VFX → ByteNet `Net/Combat.InformClientSkill`), `GetPostDodgeSwing` (punish-mark read)
- **Proc gating** — Per-defender rate limiting for multi-hit skills (SlashStorm)

Key architectural role: **Single copy of element/crit maths**. HitService calls `M1LandedPassive`; skills call `OnSkillLanded`; both route through `landedCore`. Defence resolution calls `DefensivePassive` (reactive-only, no return). This prevents the "same disease as ClientTypes type-sync rule" — duplicated Time/Astral logic WILL drift.

## Dependencies

### Required Modules
- `ServerStorage.Modules.Combat.CombatTagService` — `TagCombat` for FightingMomentum
- `ServerStorage.Modules.Other.Helpful` — `DamageDealer` (applies damage/knockdown)
- `ReplicatedStorage.Modules.Other.StatFormulas` — `GetStat` (DEX/WPN/SPT with Mode2 scaling)
- `ServerStorage.Modules.Dictionaries.SkillInfo` — `getSkill` (CanCrit, ProcInterval, HitType)
- `ReplicatedStorage.Modules.Net.VFX` — ByteNet packets (neutral AfterImage for generic dodges)
- `ReplicatedStorage.Modules.Net.Combat` — ByteNet packet `InformClientSkill` (`sendToAll`); the moveset skill wire

### Roblox Services
- `ReplicatedStorage`
- `ServerStorage`

### Remotes / Packets
- ByteNet `Net/Combat.InformClientSkill` — no RemoteEvent (see [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]]). `OnDodgeCast` fires `sendToAll{ Caster, MovesetName = "Astral", SkillName = "Dodge", Info = { Kind = dodgeKind } }` → ClientSkillManager → SkillMaster.DispatchMoveset → `Astral.Dodge(char, Info)`. The old `Events.Skill` RemoteEvent was deleted with the ByteNet migration (2026-11-26) — nothing creates it any more.

### Assets
- `ReplicatedStorage.Animations.Weapons.TwinSpears.Dodge` — Dodge1..Dodge4 anims for `PlayDodgerAnim`

### Lazy/Avoided Dependencies (Cycle Breakers)
- **Objects.plr / Objects.npc** — NOT required at top level. Cycle: `npc → HitService → PassiveManger`. Resolved lazily via `pcall` inside passive logic when needed.
- **Helpful** — Required at top level (safe: IntentService requires nothing at load, Helpful lazy-requires BlockModule/PassiveManger)

---

## Constants

| Constant | Value | Purpose |
|----------|-------|---------|
| `p` | 2.0 | Soft cap exponent for crit damage |
| `BaseCritDmg` | 1.5 | Base crit damage multiplier |
| `MaxBonus` | 1.7 | Max crit damage multiplier |
| `CritDropoffRate` | 0.02 | DEX crit rate scaling drop-off (same as Helpful's `k`) |
| `BaseCritRate` | 0.15 | Base crit rate (15%) |
| `MaxCritRate` | 0.45 | Max crit rate from DEX (45%) |
| `DamageModifiers` | 10 | Flat damage % multiplier in `landedCore` |
| `TotalRes` | 0.25 | Flat resistance % in `landedCore` |

### Internal State Tables (Weak-Keyed for GC)
```lua
local procGate: { [defenderObj]: { [key]: lastTick } } = setmetatable({}, { __mode = "k" })
local karmaLoopActive: { [defenderObj]: boolean } = setmetatable({}, { __mode = "k" })
```
- `procGate` — Per-defender rate limiting for multi-hit procs (key = skill name/intent)
- `karmaLoopActive` — One active Karma DoT loop per defender (prevents concurrent loops racing same pool)

### Allowlist: Defence Results That Proc Passives
```lua
local DEFENCE_RESULTS = {
	Parried = true,
	["Hypr-Parried"] = true,
	Blocked = true,
	GuardBroken = true,
	Dodged = true,
}
```
Degenerate strings from BlockModule (`"WasHit"`, `"Missed"`) are excluded.

---

## Function Reference

### CalcCrit (Local)
```lua
local function CalcCrit(DEX: number): boolean
```

**Purpose:** Shared crit roll with DEX exponential scaling. Identical to `Helpful.CalculateCrit`.

**Logic:** `CritChance = BaseCritRate + (MaxCritRate - BaseCritRate) * (1 - exp(-CritDropoffRate * DEX))` × 100. Roll 1-100.

**Returns:** `boolean` — true on crit

---

### PlayDodgerAnim (Local)
```lua
local function PlayDodgerAnim(dodgerChar: Model, dodgeCount: number)
```

**Purpose:** Plays random TwinSpears dodge anim (Dodge1..Dodge4) + AfterImage VFX. Stops any existing Dodge* tracks first (frame-long anims, clean kill-and-repick even at SlashStorm 0.1s tick).

**Parameters:**
- `dodgerChar` (Model) — Defender who dodged
- `dodgeCount` (number) — Current dodge charges (gate: if ≤0, no anim)

**Execution Flow:**
1. Get humanoid/animator; early return if missing
2. Find `WeaponsAnimations.TwinSpears.Dodge` folder
3. Stop/destroy any playing tracks with Animation.Name matching `^Dodge%d+$`
4. Pick random `Dodge1`..`Dodge4`, LoadAnimation, Play
5. Fire `VFX.AfterImage.sendToAll({char = dodgerChar, anim = anim})`

**Returns:** None

**Dependencies:** `VFX`, `WeaponsAnimations`

---

### bumpPendingKarma (Local)
```lua
local function bumpPendingKarma(defenderChar: Model, delta: number)
```

**Purpose:** Updates `PendingKarma` attribute (sum of all attackers' KarmaDamage on this defender). Read-modify-write with no yield — cannot interleave. New life (respawn) starts fresh Model with no attribute = 0.

**Parameters:**
- `defenderChar` (Model)
- `delta` (number) — Positive to add, negative to subtract

**Returns:** None

**Side Effects:** Sets `PendingKarma` attribute

---

### _allowProc (Local)
```lua
local function _allowProc(defenderObj, key: string, interval: number?): boolean
```

**Purpose:** Per-defender rate gate for multi-hit procs. Returns `true` if enough time passed since last proc for this key.

**Parameters:**
- `defenderObj` — Defender PLR/NPC object (table key)
- `key` (string) — Proc identifier (e.g., skill name/intent)
- `interval` (number?) — Minimum seconds between procs; nil/≤0 = always allow

**Returns:** `boolean` — true = allow proc

**Dependencies:** `procGate` weak table

---

### LandedOpts (Type)
```lua
type LandedOpts = {
	canCrit: boolean,       -- M1: true (DEX crit identity). Skills: opt-in via SkillInfo.CanCrit; nil = false
	procInterval: number?,  -- SkillInfo.ProcInterval for Multi skills; nil = proc every call (M1)
	skill: string?,         -- Skill name for gate keying; nil for M1
	hitType: string?,       -- "Multi" | "Single" | nil. nil = single (dodge charges apply). "Multi" = free negate (Time rework 2026-11-02)
}
```

---

### landedCore (Local)
```lua
local function landedCore(attackerObj, defenderObj, damage, STAT_POINTS, opts: LandedOpts)
	-- Returns: (finalDamage, isCrit, damageAlreadydealt, hitConnected)
	--   damageAlreadydealt = true when defender negated (Time dodge) or Karma DoT applied
	--   hitConnected = false ONLY when defender negated hit (Time dodge); Karma DoT keeps true
```

**Purpose:** Shared damage pipeline for M1 and skills. Single copy of element/crit maths.

**Parameters:**
- `attackerObj` — Attacker PLR/NPC object
- `defenderObj` — Defender PLR/NPC object
- `damage` (number) — Base damage from scaling
- `STAT_POINTS` — `{ DEX, WPN, SPT }` (resolved in caller: HitService for M1, here for skills)
- `opts` (LandedOpts) — Crit/proc/hitType config

**Execution Flow:**
1. Early return if missing objects/characters
2. Extract `DEX_Points`, `AttackerElement`, `DefenderElement`, `Mode2` checks
3. Base damage: `MultipliedDamage = damage * 1.10 * 0.75` (DamageModifiers=10%, TotalRes=25%)
4. **Crit:**
   - `CritTest` attribute → forced crit
   - `opts.canCrit` → `CalcCrit(DEX_Points)`
   - Else → no crit
   - If crit: `MultipliedDamage *= CritDmgMult` where `CritDmgMult = BaseCritDmg + (MaxBonus-BaseCritDmg) * (DEX/99)^p`
5. **Time Defender (Mode2):**
   - Get dodge count from `defenderObj.Element:GetState(defenderChar).Dodges`
   - **HitType = "Multi"** (SlashStorm): FREE negate — `MultipliedDamage=0`, no charge cost, `damageAlreadydealt=true`, `hitConnected=false`, tag combat, `PlayDodgerAnim` (skill path only)
   - **HitType = nil/"Single"** (M1, single skills): If `DodgeCounter > 0` → consume 1 charge, negate, same flags; else apply damage
6. **Time Attacker (Mode2) — Karma System (2026-11-02 rework):**
   - Attacks land NORMALLY (`damageAlreadydealt=false`)
   - `defenderChar.Karma += 5` (capped 50)
   - `karmaDmg = floor(MultipliedDamage * 0.2 * (1 + Karma/50))` — 20-40% of hit banked again (rebalanced 2026-11-07 from 100-200%)
   - Store per-defender on attacker's element state: `atkState.KarmaDamage[defenderKey] += karmaDmg`
   - `bumpPendingKarma(defenderChar, karmaDmg)`
   - If no active Karma loop → spawn DoT loop:
     - Tick rate: Karma>33→1s, >16→2s, else→3s
     - `dotDamage = min(3, currentKarmaDmg)`
     - `Helpful.DamageDealer(defenderChar, dotDamage)`
     - Burn Karma: `Karma -= 2*tickRate`, burn KarmaDamage
     - Loop while `Karma>0` and `KarmaDamage>0` and target alive
   - **WIPE RULE** (on EVERY exit): if Karma ran out before bank emptied → remainder forfeit, `bank[defenderKey]=0`, `bumpPendingKarma(-remaining)`. Prevents leftover burning on defender's next life.
7. **Astral Attacker (Mode2):**
   - `SPT_Bonus = 1 + (SPT * 0.01)`
   - Recompute damage with SPT bonus, reroll crit, apply crit mult
8. Return `(MultipliedDamage, isCrit, damageAlreadydealt, hitConnected)`

**Logic & Calculations:**
- Base multiplier: `1.10 * 0.75 = 0.825` (10% mod, 25% res)
- Crit damage: `1.5 + 0.2 * (DEX/99)^2` → 1.5x to 1.7x
- Time dodge: Multi = free, Single = consume charges
- Karma DoT: 20-40% of hit banked, ticks 1-3s dealing min(3, bank), burns 2×tickRate Karma
- WIPE RULE critical: prevents cross-life KarmaDamage persistence

**Returns:**
- `finalDamage` (number) — Damage to apply (0 if negated)
- `isCrit` (boolean)
- `damageAlreadydealt` (boolean) — True if negated or Karma DoT applied (caller skips DamageDealer)
- `hitConnected` (boolean) — False ONLY on Time dodge negation; True on Karma (attack connected, M1 refunds still apply)

**Dependencies:** `CombatTagService`, `HelpfulModule.DamageDealer`, `PlayDodgerAnim`, `bumpPendingKarma`, `StatFormulas`, element `GetState`

**Side Effects:**
- Modifies `Karma`, `PendingKarma`, element state `KarmaDamage`
- Spawns Karma DoT task (weak-keyed loop guard)
- Fires `CombatTagService.TagCombat`
- Calls `DamageDealer` on Karma ticks

---

### M1LandedPassive
```lua
function PassiveManger.M1LandedPassive(attackerObj, defenderObj, damage, STAT_POINTS)
```

**Purpose:** Light-attack landing hook. Called from `HitService.Normal_Hitbox`. M1-only resource refunds (stam/mana/MF) deliberately NOT in `landedCore` — per-tick refunds off held skill would be infinite stamina.

**Parameters:**
- `attackerObj`, `defenderObj` — PLR/NPC objects
- `damage` (number) — Base M1 damage
- `STAT_POINTS` — `{ DEX, WPN, SPT }` from HitService

**Execution Flow:** Calls `landedCore` with `{ canCrit = true }` (M1 always crits on DEX)

**Returns:** `(finalDamage, isCrit, damageAlreadydealt, hitConnected)`

**Dependencies:** `landedCore`

**Callers:** `HitService.Normal_Hitbox`

---

### DefensivePassive
```lua
function PassiveManger.DefensivePassive(
	attackerChar: Model?,
	defenderChar: Model?,
	result: string?,
	_incomingDamage: number?,
	_intent: string?
)
```

**Purpose:** Defence-resolution hook. Called from `Helpful.CheckForStatus` — the ONE place every attacker path (M1, SlashStorm, future skills) resolves defence through. Skill files never call this themselves.

**Parameters:**
- `attackerChar`, `defenderChar` (Model?) — Characters (call site holds chars, not objects)
- `result` (string?) — Defence result from BlockModule
- `_incomingDamage` (number?) — Unused (reactive-only design)
- `_intent` (string?) — Attacker intent ("SlashStorm", "Swing", ...) for passive branching

**Execution Flow:**
1. Early return if missing chars/result or not parented
2. Allowlist check: only `Parried`, `Hypr-Parried`, `Blocked`, `GuardBroken`, `Dodged` proc passives
3. `incomingDamage` / `intent` currently unused — reserved for future passives
4. **Multi-skill note:** Fires once per 0.1s tick for SlashStorm. Rate-limit procs with `_allowProc(defenderChar, intent, interval)`

**Design:** Reactive-only. Chip/posture already applied in BlockModule before this runs. No return value — passive modifying chip would need to thread through Blocking's maths (balance surface not opened).

**Dependencies:** `DEFENCE_RESULTS`, `_allowProc`

**Callers:** `Helpful.CheckForStatus`

---

### DodgeLanded
```lua
function PassiveManger.DodgeLanded(dodgerChar: Model?, attackerChar: Model?)
```

**Purpose:** Successful dodge momentum mint. Tags both ways (like parry/block) — `CombatTagService.TagCombat` is the only writer of `FightingMomentum`.

**Parameters:** Characters (call site holds chars; players-only gate in `TagCombat`)

**Execution Flow:** Early return if missing/not parented → `TagCombat(dodger, attacker)` + `TagCombat(attacker, dodger)`

**Dependencies:** `CombatTagService`

**Callers:** `BlockModule.Dodging`

---

### GetPostDodgeSwing
```lua
function PassiveManger.GetPostDodgeSwing(char: Model?): string?
```

**Purpose:** Reads punish-mark for talent procs. `PostDodgeSwing` attribute is "Spot" | "Manual" | nil, copied at swing start from banked `PostDodgeMark` (whiff wastes it), cleared in `CombatHelper.cleanupSwing`.

**Parameters:** `char` (Model?)

**Returns:** `"Spot"` | `"Manual"` | `nil`

**Dependencies:** Character attribute `PostDodgeSwing`

---

### OnDodgeCast
```lua
function PassiveManger.OnDodgeCast(char: Model?, dodgeKind: string?, isBoost: boolean?)
```

**Purpose:** Dodge-cast hook. Single choke point for everything that fires the MOMENT a dodge is cast (talents that overwrite the dodge mechanic branch here, not in MovementServer). Emits the Astral Mode2 **boost**-dodge VFX packet; anything authoritative (iframe grants, stat bumps) belongs here too.

**Parameters:**
- `char` (Model?) — Dodger character; nil → early return.
- `dodgeKind` (string?) — `"air"` | `"ground"` | `"spot"` (computed by MovementServer from its authoritative airborne check + the missing client peak); rides the packet as `Info.Kind`. Legacy/nil consumers read nil.
- `isBoost: boolean?` (added 2026-11-25) — **gate:** hold Q = boost dodge (full VFX), tap Q = regular dodge (distance only). Falsy → early return, NO packet fires at all.

**Execution Flow:**
1. `char` nil → return.
2. `isBoost` falsy → return (tap dodges emit no VFX).
3. If attribute `Element == "Astral"` and `Mode2` → `Combat.InformClientSkill.sendToAll{ Caster = char, MovesetName = "Astral", SkillName = "Dodge", Info = { Kind = dodgeKind } }` → ClientSkillManager → SkillMaster.DispatchMoveset → Astral.Dodge(char, Info).

**Dependencies:** [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Net/Combat]] `InformClientSkill`; character attributes `Element`, `Mode2`

**Callers:** `MovementServer` ("Dodge" action, after the authoritative airborne check)

**Migration Note:** The old `Events.Skill` RemoteEvent wire and the older `Events.VFX` ("AfterImage", …, "AstralDodge", kind) broadcast are both deleted (Stage 1 ByteNet). Neutral type-nil afterimages ride `Net/VFX.AfterImage`.

---

### BackStabPassive (Stub)
```lua
function PassiveManger.BackStabPassive(_attackerObj, _defenderObj, _damage)
```

**Purpose:** Placeholder for backstab passive logic. Currently empty.

---

### OnSkillLanded
```lua
function PassiveManger.OnSkillLanded(attackerObj, defenderObj, damage, skill: string)
```

**Purpose:** Skill landing hook. Called from each skill's `OnHit` INSTEAD of direct `Helpful.DamageDealer`. Skills bypass HitService entirely, so no shared choke point — this is the hook.

**Parameters:**
- `attackerObj`, `defenderObj` — PLR/NPC objects
- `damage` (number) — Base skill damage (skill modules compute WPN only)
- `skill` (string) — Skill name (resolves CanCrit/ProcInterval/HitType via SkillInfo)

**Execution Flow:**
1. Early return if missing objects/chars
2. `skillData = SkillInfo.getSkill(skill)`
3. Resolve `STAT_POINTS` HERE (not call site): crit needs DEX, Astral needs SPT, skills only compute WPN
   - `npcStats = if attackerObj.Player then nil else attackerObj`
   - `DEX = StatFormulas.GetStat(attackerChar, "DEX", npcStats.DEX)`
   - `WPN = StatFormulas.GetStat(attackerChar, "WPN", npcStats.WPN)`
   - `SPT = StatFormulas.GetStat(attackerChar, "SPT", npcStats.SPT)`
4. Tag both ways: `TagCombat(attacker, defender)` + `TagCombat(defender, attacker)` — skills previously skipped tagging on clean hits
5. **NO `MovementEvent "HitLanded"`** — that remote mints client flow; 0.1s tick would farm it
6. Call `landedCore` with `{ canCrit = skillData.CanCrit == true, procInterval, skill, hitType }`

**Returns:** `(finalDamage, isCrit, damageAlreadydealt, hitConnected)` — same shape as `M1LandedPassive`

**Dependencies:** `SkillInfo`, `StatFormulas`, `CombatTagService`, `landedCore`

**Callers:** Individual skill modules (Astral, Time, SlashStorm, etc.)

---

## Elemental Passives Detail

### Time (Defender) — Dodge Charges
- **Mode2 active** required
- **Single hits (M1, single skills):** Consumes 1 dodge charge per hit, negates damage, tags combat, plays dodge anim
- **Multi hits (HitType="Multi", e.g., SlashStorm):** FREE negate — no charge cost, no gate, negates every tick
- Dodge count from `defenderObj.Element:GetState(defenderChar).Dodges`

### Time (Attacker) — Karma DoT (2026-11-02 Rework)
- **Mode2 active** required, only if attack NOT dodged
- `defenderChar.Karma += 5` (capped 50)
- `karmaDmg = floor(MultipliedDamage * 0.2 * (1 + Karma/50))` — 20-40% of hit (rebalanced 2026-11-07 from 100-200%)
- Stored per-defender on attacker's element state: `atkState.KarmaDamage[defenderKey]`
- `PendingKarma` attribute = sum across all attackers (health bar)
- One DoT loop per defender (weak-keyed `karmaLoopActive` guard):
  - Tick rate: Karma>33→1s, >16→2s, else→3s
  - Deals `min(3, currentKarmaDmg)` per tick via `Helpful.DamageDealer`
  - Burns Karma: `2 × tickRate`, burns KarmaDamage
- **WIPE RULE** (critical): On EVERY loop exit (Karma=0, target dead, attacker destroyed), if `KarmaDamage[defenderKey] > 0` → zero it, `bumpPendingKarma(-remaining)`. Prevents cross-life persistence.

### Astral (Attacker) — SPT Damage Scaling
- **Mode2 active** required
- `SPT_Bonus = 1 + (SPT * 0.01)` — 1% damage per SPT point
- Recomputes base damage with bonus, rerolls crit, applies crit mult

---

## Important Behaviour & Maintenance Notes

### Single Source of Truth (CRITICAL)
`landedCore` is the **only** place element/crit maths live. HitService calls `M1LandedPassive`; skills call `OnSkillLanded`; both route through `landedCore`. Duplicated logic in Time/Astral skill files WILL drift — same disease as ClientTypes type-sync rule.

### M1 Resource Refunds Separate
M1-only stam/mana/MF refunds live in `HitService.Normal_Hitbox`, NOT in `landedCore`. Per-tick refunds off a held skill would be infinite stamina. `hitConnected` (4th return) gates M1 refunds — false only on Time dodge negation; true on Karma (attack connected).

### Lazy Object Resolution (Cycle Breaker)
`npc → HitService → PassiveManger` cycle. PassiveManger does NOT top-level require `Objects.plr/npc`. Element state reads (`GetState`) resolved lazily via `pcall` inside `landedCore` when first needed.

### Karma WIPE RULE (2026-11-07 Fix)
Old in-loop check missed top-of-loop break (Karma hitting 0 or target dying) → leftover KarmaDamage burned on defender's NEXT life (Karma resets to 0 on spawn). New rule: wipe on EVERY exit (pcall finally block equivalent).

### Proc Gating for Multi Skills
`_allowProc(defenderObj, key, interval)` — per-defender rate limit. SlashStorm fires `DefensivePassive` once per 0.1s tick. Passives must use this gate.

### Defence Allowlist
Only `Parried`, `Hypr-Parried`, `Blocked`, `GuardBroken`, `Dodged` trigger `DefensivePassive`. BlockModule's `"WasHit"` (posture overcap) and `"Missed"` (nil-guard) are degenerate and excluded.

### Skill Tagging Both Ways
Skills now tag both attacker→defender AND defender→attacker (previously skipped clean hits). `FightingMomentum` tint requires mutual tag.

### No HitLanded Remote on Skills
`MovementEvent "HitLanded"` mints client flow. 0.1s SlashStorm tick would farm it. Momentum split: attribute = tag's job, flow number = targeted remote's job.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]]
- [[codebase/src/ServerStorage/Modules/Combat/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]]
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]]
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]]
- [[codebase/src/ReplicatedStorage/Events/Remotes#SkillEvent|Skill (RemoteEvent)]]
- [[codebase/src/ServerScriptService/Combat/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]]
- [[codebase/src/ServerStorage/Modules/Objects/plr|plr]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|npc]]