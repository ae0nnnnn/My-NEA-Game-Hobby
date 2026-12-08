# Time (ex-Bone) — Element Design Doc

> Rename: all `Bone` references -> `Time`. This doc supersedes `Bone.lua:1` and `SkillInfo.lua:26`.
> Source file (pre-rename): `src/ServerStorage/Modules/Element/Bone.lua` (374 lines, 2026-09-07 snapshot)
>
> **Staleness check 2026-11-07:** rename is DONE in code (see §1/§3 status). Mode1 R rework (§2) is NOT started — `Time.lua` still runs the 2026-09-07 anim-bound version. All line refs re-based onto the current `Time.lua` (490 lines). Implementation session starts today; tick §4 boxes as they land.

## 1. Identity

| Old | New | Status (2026-11-07) |
|-----|-----|-----------------|
| `Bone` module | `Time` module | DONE — `src/ServerStorage/Modules/Element/Time.lua` (490 lines) |
| `Name = "Bone"` | `Name = "Time"` | DONE — `Time.lua:114` |
| `type BoneData` / `BoneObject` | `type TimeData` / `TimeObject` | DONE — `Time.lua:24-58` |
| `SkillInfo.Elements.Bone` | `SkillInfo.Elements.Time` | DONE — `SkillInfo.lua:55-57` (`Mode1 = { Name = "WeaponSwap", Type = "None", ParryInterupt = false }` at `:57`) |
| `RS.Animations.Weapons.Transformations.Bone` | **GONE** | Folder `RS.Animations.Weapons.Transformations` was removed from the place 2026-10-23 (canonical now `RS.Animations.Element.*`). `Time.lua:163` still indexes the dead path — **Time Mode1 R currently ERRORS when pressed**; the whole anim block dies with the rework |
| `...Transformations.Bone.WeaponSwap` | **Deleted** for Mode1 R | Anim stripped (§2.2) |
| `ElementInfo` entry `Bone` | `Time` | DONE — `ElementInfo.lua:4` `["Time"]` |
| Datastore `Element="Bone"` | `Time` | NPC side DONE — `npc.lua:287` `if attr == "Bone" then attr = "Time" end`. **Player side MISSING** — no migration found in `src/ServerScriptService/Data/`; add on load if legacy profiles exist |

Remaining `rg 'Bone'` hits are noise: `SmartBone` library (`ReplicatedStorage/SmartBone/`), `IsA("Bone")` skeleton API in `Dialogue Tester.server.lua:38`, and the intentional NPC shim above.

## 2. Mode1 R — Weapon Swap (the rework)

### 2.1 Current spec (pre-rework, logged for diff — live code as of 2026-11-07)

- File: `Time.lua:144-245` `Mode1_R(self, char)`.
- Guards: `EquipDebounce[Identifier]` (entry) + `IsTransforming=true` (`Time.lua:162`) + anim load (`:163`) + marker `Swap` (`:167`) + `Stopped` fallback (`:207`). Two duplicate `ChangeWeapon` blocks (`:174-205` vs `:216-244`).
- Internal stun gate `stun=false`: `CheckForAttributes(..., false, ...)` at `Time.lua:174` (marker block) and `:216` (Stopped block). Signature ref: `Helpful.lua:426` `CheckForAttributes(char, attack, swing, stun, ragdoll, equipped, blocking, Dodging, Sprinting, EXSprint)` — still 10 params, no `SkillActive`.
- External gate still blocks: `Skills_Manger.server.lua:62` `CheckForAttributes(char, true, true, true, nil, true, true, true, nil, true)` (`stun=true`) runs before dispatch `elseif action == "R Move"` (`:100`) -> `plrObj.Element:R(char)`.
- Arsenal: `WeaponArsenal = {"Wyvern","Judgement","Fang","DrakeFang","Glock"}` (`Time.lua:130-136`) size 5, wrap `if WeaponCounter > 4 then = 1` in BOTH blocks (`:197`, `:240`) — off-by-one, skips Glock. (2026-09-07 doc said `Tooth_And_Nail` first; entry is now `Wyvern`.)
- No cooldown, no `SkillActive` gate, anim-bound ~0.3-0.5s swap.

### 2.2 New spec (approved 2026-09-07, unchanged)

| Property | Value |
|----------|-------|
| Name | `Mode1 R : Weapon Swap` — `SkillInfo.Elements.Time.R.Mode1.Name = "WeaponSwap"` (`SkillInfo.lua:57`, DONE) |
| Type | `Type = "None"` (pure utility, no parry interrupt) — DONE |
| Cooldown | **0.45s debounce per `Identifier`** (anti cycle-spam, NOT a long cooldown — user override 2026-11-07), via **`CooldownManager`** keyed by skillName `"WeaponSwap"`, value in `SkillInfo` entry `Cooldown = 0.45` |
| Stun | **Usable while stunned** — remove `Stunned` gate |
| Animation | **Stripped** — pure swap, no `IsTransforming`, no `WeaponSwap` track |
| Execution | **Frame 2-3** after availability (2x `RunService.Heartbeat:Wait()` = ~33-50ms @60fps) |
| Queue | **Queue only for `Swing` and `Casting`** (the held-skill window; `Attacking` alone does NOT queue). If `Swing=true` or `Casting=true` at press, queue to next available frame; else immediate |
| VFX | **Flicker** on swap (added 2026-11-07): whole-character transparency glitch — `VFX_Event:FireAllClients("Flicker", char)` at the end of `doSwap` → `CombatVFXHandler` → `EffectsModule.Flicker` (4 pulses / 0.25s, restores original transparencies) |
| Goal UX | `combo1` press `R` -> swaps **before** `combo2` input window (`Helpful.CheckForAttributes` `Attacking` recovery gap) |
| Arsenal | Cycles `WeaponArsenal` in order, fixed wrap `> #WeaponArsenal` |

### 2.3 Pure swap helper (replaces anim blocks)

Extract `local function doSwap(char, Identifier, TargetWeapon)`:

```lua
char:SetAttribute("CurrentWeapon", TargetWeapon)
for _, w in ipairs(WeaponsModels:GetChildren()) do
  local existing = char:FindFirstChild(w.Name)
  if existing then existing:Destroy() end
end
Helpful.ChangeWeapon(Identifier, char, torso) -- note: currently clears Stunned at Helpful.lua:134 — must NOT clear for Time R
if Welds[Identifier] then
  Welds[Identifier].Part0 = rightArm
  Welds[Identifier].C0 = WeaponsWeld[TargetWeapon].HoldingWeaponWeld.C0
end
IdleAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[TargetWeapon].Main.Idle)
EquipAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[TargetWeapon].Main.Equip)
if IdleAnims[Identifier] then IdleAnims[Identifier]:Play() end
VFX_Event:FireAllClients("Flicker", char) -- whole-char flicker VFX (§2.2)
Data.WeaponCounter = (Data.WeaponCounter % #Data.WeaponArsenal) + 1
CooldownManager.Set(Identifier, "WeaponSwap") -- 0.45s debounce from SkillInfo (§2.4)
```

### 2.4 Cooldown — via CooldownManager (revised 2026-11-07)

No local `Cooldowns` table. Use the central store `src/ServerStorage/Modules/Combat/CooldownManager.lua`:

- **Duration source:** `SkillInfo.Elements.Time.R.Mode1.Cooldown = 0.45` — a **debounce**, per user override 2026-11-07 (original spec said 12s): it exists to stop R-mash cycling the arsenal instantly, nothing more. `CooldownManager.GetBaseCooldown` resolves via `SkillInfo.getSkill("WeaponSwap")`. The `Cooldown: number?` field already exists on `SkillEntry`. (If it's ever missing, `GetBaseCooldown` fail-closes at 1s + warns — always fill the SkillInfo entry, don't rely on the `Fallbacks` escape hatch.)
- **Gate at entry:** `if not CooldownManager.CanUse(Identifier, "WeaponSwap") then return end`
- **Stamp on swap:** `CooldownManager.Set(Identifier, "WeaponSwap")` inside `doSwap` (replaces `Cooldowns[Identifier] = tick()`).
- **Identifier semantics match exactly:** `CooldownId = Player | { [string]: any }` — `Identifier` in Time.lua is `plr or GetNPCFromCharacter(char)`, the same player-or-NPC-table shape. Weak-keyed store + `npc.lua:58` `ClearForPlayer(self)` on destroy + `PlayerRemoving` cleanup = no leak management needed in Time.lua.
- **Pattern precedent:** `SlashStorm.lua:58/75` (`CanUse`/`Set` with `SKILL_NAME`, base from `SkillInfo.Stats.*.Cooldown = 8`) and `CombatHelper.lua:76/79` (Blink with explicit override `0.5`). WeaponSwap follows the SlashStorm shape — name from SkillInfo, no override.
- Note `skillName` is the lookup key: `SkillInfo.getSkill` matches `mode.Name == skillName`, and `"WeaponSwap"` is unique across Elements today. If a second element ever gets a `Name = "WeaponSwap"` entry, `getSkill` returns the first hit — keep the name unique or pass an explicit override duration.

### 2.5 Stun bypass — DONE 2026-11-07

`Skills_Manger.server.lua` handler restructured: `slot = SlotMap[action]` and `mode = GetMode(char)` are now hoisted ABOVE the gate (they are pure reads), then the gate branches:

```lua
if slot == "R" and mode == "Mode1" and plrObj.Element.Name == "Time" then
  -- attack=false, swing=false, stun=false, ragdoll=true, equipped=true,
  -- blocking=true, Dodging=true, Sprinting=nil, EXSprint=true, casting=nil
  if HelpfullModule.CheckForAttributes(char, false, false, false, true, true, true, true, nil, true) then return end
else
  -- existing full gate, + 11th arg casting=true (§2.6)
  if HelpfullModule.CheckForAttributes(char, true, true, true, nil, true, true, true, nil, true, true) then ... end
end
```

- **Deliberate deviation from the original §2.5 draft** (which kept `attack=true, swing=true`): those two would block the press before `Mode1_R` ever ran, making the §2.7 queue unreachable for its main case (combo1 `Swing=true`/`Attacking=true`, and the SlashStorm `Casting` window). Stun/attack/swing/casting are all owned by `Mode1_R`'s own `CanUse` gate + queue; the branch gate keeps only hard states (ragdoll/equipped/blocking/dodging/EX-sprint).
- `Keybinds.client.lua:555` `Moves_Event:FireServer("R Move")` has no stun check — no change.
- `Helpful.ChangeWeapon` now takes a 4th param `preserveState: boolean?` — `doSwap` passes `true`, which skips the clears of `Stunned`/`Swing`/`Attacking`/`Mode1`/`Mode2`. `Equipped` is still force-cleared at the top of `ChangeWeapon` (unconditional, every caller restores it) so `doSwap` sets it back to `true` right after. Because `ChangeWeapon`'s internal tail gate then often early-returns (it checks attack/swing/stun), `doSwap` stops the old Idle/Equip tracks itself and owns `EquipDebounce`.

### 2.6 Casting gate (11th param) — DONE 2026-11-07 (revised: reuse `Casting`, not a new `SkillActive`)

**Revision (2026-11-07, user decision): dropped the planned greenfield `SkillActive` attribute entirely — reuse the existing `Casting` attribute.** It is already set at exactly the right points (`SlashStorm.lua:194` in `start` after all gates / `:221` in `cleanup`), already consumed by `BlockingDecrease` (stamina/MF freeze) and `StatesViewer`, and defaults are already initialized (`Helpful.lua:326`, `npc.lua:297`). No `OnSkillCalled` setter/wrapper work is needed.

- `Helpful.CheckForAttributes` gained append-only 11th param `casting` (reads `GetAttribute("Casting")`); client mirror `ClientHelpfull.lua:76` has the identical change.
- Callers passing `casting=true` (block while a held-skill window is open): `SlashStorm.lua` start gate, `CombatHelper.lua:113` (Attack) and `:808` (UpperCut), `Skills_Manger.server.lua` non-Time-R branch.
- Time R Mode1 deliberately passes NO `casting` arg — its queue is the consumer (press during `Casting` queues, flushes on `Casting=false`).
- NEVER reorder the existing 10 params — every caller passes positionally.
- Future skills own their `Casting` set/clear (SlashStorm is the template); a skill that ends without clearing `Casting` would strand the queue until its 5s TTL.

### 2.7 Queue — swing + casting only, frame 2-3 — DONE 2026-11-07

State (module-level in `Time.lua`): `Queued: {[any]: {char: Model, exp: number}}` + `QueueConns: {[any]: {RBXScriptConnection}}`; constants `SWAP_SKILL="WeaponSwap"`, `QUEUE_TTL=5`, `SWAP_FRAME_DELAYS=2`; helpers `waitFrames(n)` (n × `RunService.Heartbeat:Wait()`) and `clearQueue(Identifier)` (disconnects all conns, nils both tables).

`Mode1_R` flow as implemented:

```
CanUse(Id,"WeaponSwap") gate at press; return if Queued[Id] exists (coalesce)
  or EquipDebounce[Id] or TargetWeapon nil
TargetWeapon = arsenal[WeaponCounter]
if not Swing and not Casting:
  task.spawn(waitFrames(2); doSwap())          -- immediate path
else:
  Queued[Id] = {char, exp=os.clock()+5}
  conns = { Swing changed -> tryFlush, Casting changed -> tryFlush,
            Mode1 changed -> cancel if false, AncestryChanged -> cancel if parent nil }
  task.delay(5s) -> drop if still queued (TTL)
tryFlush: bail unless this exact entry still queued; cancel if char gone/expired;
  bail if Swing or Casting still set; else clearQueue + task.spawn(waitFrames(2); doSwap())
doSwap re-checks at execution: char.Parent, Mode1 still set, CanUse (cd not spent), not EquipDebounce;
  then EquipDebounce=true -> CurrentWeapon -> destroy old models -> stop old tracks ->
  ChangeWeapon(Id,char,torso,true) -> Equipped=true -> rewire weld -> load+play Idle ->
  FireAllClients("Flicker", char) -> WeaponCounter = (WeaponCounter % #arsenal) + 1 ->
  CooldownManager.Set -> EquipDebounce=false
```

- Cooldown is stamped inside `doSwap`, so the up-to-5s queue window is never double-charged; a competing path that spent the cd during the wait drops the swap (`CanUse` re-check).
- One pending per Identifier — double-press while queued coalesces (no second entry, no conn churn).
- `Time:Destory` sweeps `Queued` for entries whose `char` matches and clears them.

Why this satisfies `combo1 -> swap -> combo2` (refs re-based 2026-11-07):
- `CombatHelper.lua:372-389`: `HitEnd` marker (`:372`) -> `Swing=false` (`:381`), then `task.wait(swingReset / attackSpeed)` (`:384-386`) before `Attacking=false` (`:389`). `swingReset` = `WeaponStats.SwingReset` (`CombatHelper.lua:190`) — since the 2026-10-31 archetype restructure this is `SwingAnimBase * archetype.SwingRatio` (Wyvern 0.162s, kunai 0.16s, ShootingStar 0.20s — see `WeaponStats.lua`), so the 0.14-0.28s window still holds.
- Swap fires on `Swing` false transition +2 heartbeats, while `Attacking` still true (next `CombatHelper.Attack` is gated by `Attacking` true at `:113`, so combo2 cannot start until after the swap). Press during recovery (`Swing=false, Attacking=true`) takes the `else` path = immediate 2-frame swap, still before combo2.

### 2.8 Invariants & edge cases

- `Mode2_R` (`Time.lua:247`) untouched.
- `Mode1Init` (`Time.lua:245`) is an empty stub — the old `Dodges=0/21` highlight logic lives only in `Mode2Init` (`:260+`, sets `Dodges = 21`). Doc's original "Mode1Init/Mode2Init keep highlight logic" only applies to Mode2 now.
- `Welds[Identifier]` rewire must run after `Helpful.ChangeWeapon` (which parents `IdleWeaponWeld` clone to `torso` — `Helpful.lua:156+`).
- Expire queued swap if `char.Parent==nil` / `Mode1` lost / >5s stale / cd flush.
- One pending per `Id` coalesced — double tap overwrites.

## 3. Rename sweep — Bone → Time (all refs) — DONE 2026-11-07 except noted

| Area | Status |
|------|--------|
| `src/ServerStorage/Modules/Element/Bone.lua` -> `Time.lua` | DONE |
| `SkillInfo.lua` `Bone = {...}` -> `Time` | DONE — `:55` |
| `ElementInfo.lua` | DONE — `:4` |
| `SS.Modules` loader / `plr.lua` / `npc.lua` element registry | DONE — no `Element.Bone` refs; `npc.lua:287` carries the load-time shim |
| Animations `Transformations.Bone` | MOOT — folder deleted 2026-10-23; `Time.lua:163` dead load dies with §2 rework |
| Datastore / profiles | NPC DONE (`npc.lua:287`); **player `profile.Data.Element == "Bone"` migration NOT found — TODO if legacy profiles exist** |
| Dialogue / UI | DONE — `Time` strings, Asmondaios dialogue kept (`Time.lua:116-121`) |
| Docs / comments | DONE — `Time.DodgeRandomTP` |

## 4. Verification checklist

- [x] `rg Bone` returns only historical comments / not runtime (verified 2026-11-07: SmartBone lib + `IsA("Bone")` + NPC shim only)
- [x] `Time.lua` has no `WeaponSwapAnimation/DidSwap/Connection/IsTransforming` (verified 2026-11-07 post-rework: zero refs; `"WeaponSwap"` remains only as the `SWAP_SKILL` cooldown key)
- [x] `Time.lua:WeaponCounter` wraps modulo `#WeaponArsenal` (2026-11-07: `(WeaponCounter % #arsenal) + 1` — selects Glock, wraps to Wyvern)
- [x] `Skills_Manger.server.lua` shows `stun=false` branch for `Time R Mode1` (2026-11-07: slot/mode hoisted above gate, Time-R branch passes attack/swing/stun=false)
- [ ] While `StunHandlerV2.Stun(hum,2)` active, `R` swaps in ~2 frames (playtest)
- [ ] `combo1` `HitStart`..`HitEnd` press `R` queues, swaps after `Swing=false` before `Attacking=false` (playtest)
- [ ] During `SlashStorm` `Casting=true`, `R` queues until `cleanup` then swaps (playtest)
- [ ] `R` re-tap within 0.45s blocked (`CooldownManager.CanUse` gate; `SkillInfo` Time R `Cooldown = 0.45` present so no fail-closed warn — debounce, not a 12s cooldown) (playtest)
- [ ] Flicker VFX fires on swap: whole character flickers ~0.25s and returns to its exact original transparency (no parts stuck at 1, correct restore on a character whose parts were already partly transparent) (playtest)
- [ ] Karma bonus damage rebalanced: at 50 Karma a hit banks `floor(hit * 0.4)` (was `floor(hit * 2)`); PendingKarma bar and burn loop still behave (playtest)
- [x] `CheckForAttributes` 11th param `casting` present server (`Helpful.lua`) + client (`ClientHelpfull.lua:76`); callers updated: `SlashStorm` start gate, `CombatHelper.lua:113`/`:808`, `Skills_Manger` non-Time branch (2026-11-07)
- [ ] Player datastore `Element=="Bone"` -> `Time` migration (only if legacy profiles exist)
- [ ] `selene` clean on changed files (2026-11-07: 0 errors; 27 warnings all pre-existing stubs) — keep re-running after final edits

## 5. Open questions (when you next touch Time)

- ~~ChangeWeapon stun/mode clearing~~ RESOLVED 2026-11-07: 4th param `preserveState: boolean?` — `doSwap` passes `true` (skips Stunned/Swing/Attacking/Mode1/Mode2 clears) and restores `Equipped=true` after. Non-Time callers unchanged (default `false`).
- Queue survivor policy: should queued swap fire if player gets stunned *after* queuing? Current design: YES (queue only checks `Swing`/`Casting`, not stun) — kept.
- If a future skill ends without clearing `Casting`, the queue waits out its 5s TTL and the swap is dropped; skills own their `Casting` lifecycle (SlashStorm is the template).

## 6. Balance changes (2026-11-07)

- **Karma bonus damage rebalanced** (user: "the bonus Karma dmg is too strong"). `PassiveManger.lua:259` accumulation formula changed from `floor(MultipliedDamage * (1 + Karma / 50))` (100–200% of the hit banked again — effectively double damage at 50 Karma) to `floor(MultipliedDamage * 0.2 * (1 + Karma / 50))` = **20–40%** of the hit. Scaling shape with Karma kept; burn/wipe/pending/health-bar logic untouched (only the accumulate line changed).
