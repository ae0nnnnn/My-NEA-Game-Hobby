# Time (ex-Bone) — Element Design Doc

> Rename: all `Bone` references -> `Time`. This doc supersedes `Bone.lua:1` and `SkillInfo.lua:26`.
> Source file (pre-rename): `src/ServerStorage/Modules/Element/Bone.lua` (374 lines, 2026-09-07 snapshot)

## 1. Identity

| Old | New | Notes |
|-----|-----|-------|
| `Bone` module | `Time` module | `src/ServerStorage/Modules/Element/Time.lua` (rename + re-register) |
| `Name = "Bone" :: "Bone"` (`Bone.lua:64`) | `Name = "Time" :: "Time"` | |
| `type BoneData` / `BoneObject` | `type TimeData` / `TimeObject` | `Bone.lua:20-46` |
| `SkillInfo.Elements.Bone` | `SkillInfo.Elements.Time` | `src/ServerStorage/Modules/Dictionaries/SkillInfo.lua:26` |
| `RS.Animations.Weapons.Transformations.Bone` | `...Transformations.Time` (or delete for Mode1 R) | |
| `RS.Animations.Weapons.Transformations.Bone.WeaponSwap` | **Deleted** for Mode1 R | Anim stripped |
| `ElementInfo` entry `Bone` | `Time` | `src/ServerStorage/Modules/Dictionaries/ElementInfo.lua` |
| Any `GetElement("Bone")` / datastore `Element="Bone"` | `Time` | Migration: accept both on load, write `Time` |

Grep to sweep: `rg -n '"Bone"|Bone\.|Element.*Bone'` across `src/`, `src/ServerScriptService/Data/`, `sourcemap.json`.

## 2. Mode1 R — Weapon Swap (the rework)

### 2.1 Current spec (pre-rework, logged for diff)

- File: `Bone.lua:93-194` `Mode1_R(self, char)`
- Guards: `EquipDebounce[Identifier]` (`CombatData.lua:10`) + `IsTransforming=true` (`:112`) + `WeaponSwap` anim load (`:113`) + marker `Swap` (`:117`) + `Stopped` fallback (`:157`). Two duplicate `ChangeWeapon` blocks (`:127-149` vs `:169-192`).
- Internal stun gate `stun=false` (`CheckForAttributes(..., false, ...)` at `:124` and `:166` -> `Helpful.lua:266` `CheckForAttributes(char, attack, swing, stun, ragdoll, equipped, blocking, Dodging, Sprinting, EXSprint)`), but external `Skills_Manger.server.lua:61` still blocks with `stun=true` before dispatch `plrObj.Element:R(char)` (`:82`).
- Arsenal: `WeaponArsenal = {"Tooth_And_Nail","Judgement","Fang","DrakeFang","Glock"}` (`:80-86`) size 5, wrap `>4` (`:147`) off-by-one (skips Glock).
- No cooldown, no `SkillActive` gate, anim-bound ~0.3-0.5s swap.

### 2.2 New spec (approved 2026-09-07)

| Property | Value |
|----------|-------|
| Name | `Mode1 R : Weapon Swap` — `SkillInfo.Elements.Time.R.Mode1.Name = "WeaponSwap"` (`SkillInfo.lua:28`) |
| Type | `Type = "None"` (pure utility, no parry interrupt) |
| Cooldown | **12s** per `Identifier` (`Player | NPC table`) |
| Stun | **Usable while stunned** — remove `Stunned` gate |
| Animation | **Stripped** — pure swap, no `IsTransforming`, no `WeaponSwap` track |
| Execution | **Frame 2-3** after availability (2x `RunService.Heartbeat:Wait()` = ~33-50ms @60fps) |
| Queue | **Queue only for `Swing` and `SkillActive`** (`Attacking` alone does NOT queue). If `Swing=true` or `SkillActive=true` at press, queue to next available frame; else immediate |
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
Helpful.ChangeWeapon(Identifier, char, torso) -- note: currently clears Stunned at Helpful.lua:63 — must NOT clear for Time R
if Welds[Identifier] then
  Welds[Identifier].Part0 = rightArm
  Welds[Identifier].C0 = WeaponsWeld[TargetWeapon].HoldingWeaponWeld.C0
end
IdleAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[TargetWeapon].Main.Idle)
EquipAnims[Identifier] = hum.Animator:LoadAnimation(WeaponsAnimations[TargetWeapon].Main.Equip)
if IdleAnims[Identifier] then IdleAnims[Identifier]:Play() end
Data.WeaponCounter = (Data.WeaponCounter % #Data.WeaponArsenal) + 1
Cooldowns[Identifier] = tick()
```

### 2.4 Cooldown

- `local Cooldowns: {[any]: number} = {}` top of `Time.lua`
- Guard at entry: `if Cooldowns[Id] and tick() - Cooldowns[Id] < 12 then return end`
- Mirrors `SlashStorm.lua:33/133` pattern (`COOLDOWN=8` there)

### 2.5 Stun bypass

- `Skills_Manger.server.lua:61` currently: `if Helpful.CheckForAttributes(char, true,true,true,...) then return end` before `ResolveIntentType`/`Element:R`.
- Change to conditional: if `slot=="R" and mode=="Mode1" and plrObj.Element.Name=="Time"` then `CheckForAttributes(char, true,true,false, nil,true,true,true,nil,true, true)` (`stun=false`, `SkillActive=true` for queue branch) else existing. Or move `Time:R` dispatch above the gate entirely.
- `Keybinds.client.lua:397` `R Move` has no stun check — no change.
- Verify `Helpful.ChangeWeapon` (`Helpful.lua:60-73`) line `char:SetAttribute("Stunned", false)` does NOT fire for stun-preserving swap (gate behind param or remove).

### 2.6 SkillActive gate (new attr)

`Helpful.lua:266` add 11th param `SkillActive?: boolean`:

```lua
function module.CheckForAttributes(char, attack, swing, stun, ragdoll, equipped, blocking, Dodging, Sprinting, EXSprint, SkillActive)
  local isSkill = char:GetAttribute("SkillActive")
  if SkillActive and isSkill then stop = true end
end
```

- Setters: `SkillMasterController/init.lua:36` `OnSkillCalled` (set before `skillModule.start`, clear on `ActiveSkills` cleanup) + `SlashStorm.lua:164/189` (`char:SetAttribute("SkillActive", true/false)` in `start`/`cleanup`) for parity. Future stat skills write same attr.
- All skill entries that should block on active skill now pass `true` as last arg: `SlashStorm.lua:137`, `CombatHelper.lua:59`, `Skills_Manger.server.lua:61` (for non-Time skills).

### 2.7 Queue — swing + skill only, frame 2-3

State: `local Queued: {[any]: {char: Model, target: string, exp: number}} = {}` + `local QueueConns: {[any]: RBXScriptConnection} = {}`

`Mode1_R` flow:

```
if cd then return end
local isSwing = char:GetAttribute("Swing") -- CombatHelper.lua:72 / :194
local isSkill = char:GetAttribute("SkillActive")
if isSwing or isSkill then
  Queued[Id] = {char=char, exp=tick()+5}
  if not QueueConns[Id] then
    QueueConns[Id] = char:GetAttributeChangedSignal("Swing"):Connect(tryFlush)
    char:GetAttributeChangedSignal("SkillActive"):Connect(tryFlush)
    char.AncestryChanged:Connect(cancel)
  end
  -- tryFlush: if not char:GetAttribute("Swing") and not char:GetAttribute("SkillActive") then
  --   for i=1,2 do RunService.Heartbeat:Wait() end; doSwap(); Cooldowns[Id]=tick(); cleanup
else
  -- immediate, still frame 2-3 (no waiting for anim)
  for i=1,2 do RunService.Heartbeat:Wait() end
  doSwap()
end
```

Why this satisfies `combo1 -> swap -> combo2`:
- `CombatHelper.lua:185-202`: `HitEnd` -> `Swing=false` immediately, then `task.wait(swingReset/attackSpeed)` (0.14-0.28s `WeaponStats.lua:15`) before `Attacking=false`. Swap fires on `Swing` false transition +2 heartbeats, while `Attacking` still true (next `CombatHelper.Attack` at `:59` is gated by `Attacking` true, so combo2 cannot start until after the swap). Press during recovery (`Swing=false, Attacking=true`) takes the `else` path = immediate 2-frame swap, still before combo2.

### 2.8 Invariants & edge cases

- `Mode2_R` (`Bone.lua:199`) untouched.
- `Mode1Init`/`Mode2Init` (`Bone.lua:210/212`) keep `Dodges=0/21` highlight logic, just rename type.
- `Welds[Identifier]` rewire must run after `Helpful.ChangeWeapon` (which parents `IdleWeaponWeld` clone to `torso`).
- Expire queued swap if `char.Parent==nil` / `Mode1` lost / >5s stale / cd flush.
- One pending per `Id` coalesced — double tap overwrites.

## 3. Rename sweep — Bone → Time (all refs)

| Area | Action |
|------|--------|
| `src/ServerStorage/Modules/Element/Bone.lua` | Rename file to `Time.lua`, `Bone` -> `Time`, `__index`, types, `CONFIG` unchanged |
| `SkillInfo.lua:26-47` | `Bone = { R={Mode1={Name="WeaponSwap"...}}}` -> `Time = {...}` |
| `ElementInfo.lua` | `Bone = {Mode1="DrakeFang", Mode2="TwinSpears", ...}` -> `Time` |
| `SS.Modules` loader / `plr.lua` / `npc.lua` element registry | Any `require(...Element.Bone)` or `Elements.Bone` map |
| Animations | `WeaponsAnimations.Transformations.Bone` -> `Time` or remove `WeaponSwap` entry |
| Datastore / profiles | `profile.Data.Element == "Bone"` migration on load -> `Time` |
| Dialogue / UI | `Time` strings (was `<h>Asmondaios...` — keep or rebrand) |
| Docs / comments | `Bone.DodgeRandomTP` -> `Time.DodgeRandomTP` (`Bone.lua:268`) |

## 4. Verification checklist

- [ ] `rg Bone` returns only historical comments / not runtime
- [ ] `Time.lua` has no `WeaponSwapAnimation/DidSwap/Connection/IsTransforming` (`grep -n WeaponSwap Time.lua` empty)
- [ ] `Time.lua:WeaponCounter` wraps `> #WeaponArsenal`
- [ ] `Skills_Manger.server.lua:61` shows `stun=false` branch for `Time R Mode1`
- [ ] While `StunHandlerV2.Stun(hum,2)` active, `R` swaps in ~2 frames
- [ ] `combo1` `HitStart`..`HitEnd` press `R` queues, swaps after `Swing=false` before `Attacking=false`
- [ ] During `SlashStorm` `SkillActive=true`, `R` queues until `cleanup` then swaps
- [ ] `R` double-tap within 12s blocked (`Cooldowns`)
- [ ] `Helpful.lua:CheckForAttributes` 11th param present where `SkillActive` gating desired

## 5. Open questions (when you next touch Time)

- Keep `Helpful.ChangeWeapon` clearing `Stunned` for non-Time paths? Recommend param `preserveStun: boolean` for `Time R`.
- Queue survivor policy: should queued swap fire if player gets stunned *after* queuing? Current design: yes (queue only checks `Swing`/`SkillActive`, not stun).
