# Test Log — Working-Tree Verification

> **Date:** 2026-10-14 (was 2026-10-06)
> **Scope:** uncommitted working tree (+1642/−1576 across 49 files, was +1014/−172 across 31) + 7 untracked additions (Brain.server.lua 662, CombatTagService 351, StatesViewer 335, DefensiveReact 263, CooldownManager 232, ForgiveServer 99, Party/)
> **Tester:** Aeon | **Recorded by:** Luna
> **Rule:** groups marked WORKING get committed first; UNCONFIRMED / BLOCKED stay dirty until kicked in Studio.

## Statuses

| # | Group | Status | Notes |
|---|-------|--------|-------|
| 1 | Combat states §8 (HyprArmour / SuperArmour / Casting) | PARTIAL — Hypr/Casting WORKING (freeze re-confirmed 2026-10-14 via SlashStorm window) | `EnsureCombatStates` added (`Helpful`), `CheckForStatus` now opts-table (`CheckHyprArmour/SuperArmour`), returns `HyprArmoured/SuperArmoured`. **SuperArmour still BLOCKED** — still no granter, single-charge consume only. `TrueStun/TrueRagdoll` spec-only. Retest: SlashStorm Hypr eats stun but damage lands; `Casting` freezes stam/mana/MF loops. |
| 2 | Punish pass (parry punishes, spot/manual marks) | RETEST (2026-10-14 — stun redesign) | Parry is defense + posture now, NOT a combo starter: regular/AP stuns 1.2/0.5 → **0.35/0.35** (`BlockModule.lua:360,423`). Interrupt + posture damage unchanged. M1s skip Hypr (`CheckHyprParry=false`); Revenge/Blink/SlashStorm keep it. Payoff path is GuardBreak 1.35 at full meter. **Open:** Dive-stamina removal + Dive retune intent confirm. |
| 3 | Signed costs + MF overflow + mana regen | WORKING (2026-10-14, Aeon confirm — freeze verified, debug prints removed) | `BlockingDecrease`: `CheckForStatus`→`ShouldBlockStamRegen` (Swing no longer hard-blocks, only Dodge/EX + `Casting` freeze), new `SetupManaRegen` (combat/out-of-combat rates), NPC ignore path (MF-decay only, `NPC_BASE_MAX_MF=100`), `CombatTagService.Track` on setup. Has `[Regen]` debug prints removed 2026-10-14. NPC MF-decay-only path code-complete, needs a dummy-spawn eyeball when convenient. |
| 4 | CooldownManager (new) | WIRED, NOT PLAYTESTED | Blink migrated (`CanUse`/`Set` 0.5s). No other callers yet. |
| 5 | CombatTagService + ForgiveServer (new) | WIRED, NOT PLAYTESTED | Now the only writer of `InCombat`/`FightingMomentum`: `BlockModule` (Hypr/Parry/AP/Block), `PassiveManger.M1Landed` + new `DodgeLanded(dodger,attacker)`. `Track()` called in `BlockingDecrease.SetupCharacter`. |
| 6 | Party system (new) | NOT TESTED | `Party/` + ServerTypes + `plr Party = nil`. Untouched since 10-06. |
| 7 | StatesViewer billboards (new) | WORKING (2026-10-06), EXTENDED | New stamps since: `RevengeExpire`, `APExpire`, `PostDodgeExpire`, `SwingExpire`/`AttackExpire` (HitEnd÷attackSpeed), `DodgeExpire`, `DownExpire`. Display-only. |
| 8 | Fighting Momentum | WORKING (2026-10-06) | `Flow` efficiency 0.5 + `GetAttackSpeed` ×1.25 behind `FightingMomentum` attr. Unchanged since. |
| 9 | Dodge retune 2026-09-30 | WORKING (2026-10-06), AIR-BUDGET EXTENDED | `DodgeSpeed 40` / `MaxDodge 65` / `Retention 0.20` / `AGLStrength 0.43` live. New: `AirDodgeDuration 0.45`, per-type decay + gravity + `stopDur` + `DashDur`. Evasive E2 (flag lives to `Stop()`) NOT yet done — early `task.delay(budgetWindow)` clear still present. |
| 10 | Inventory + base-kit self-heal | WORKING, needs proper confirm — DIRTY AGAIN | `InventoryClient` +107, `InventoryManager` tweaks, `Template`/`Data_Innit` slot changes since the 10-06 pass. Wants a full load/equip/respawn pass again. |
| 11 | UI/misc (StaminaBars, Promp_Handler, stamps) | FIXED 2026-10-07, DIRTY AGAIN — needs playtest | `StaminaBars` +98, `Promp_Handler` +158 since fix. Retest respawn bars + convo sweep from scratch. `Resting.lua`/`EquipModule.lua`/`sourcemap.json` still ignorable. `StateMachine` print now debug-gated — trivial. |
| 12 | Cast swept branch + Visualize fix (2026-10-13) | WIRED, NOT PLAYTESTED | Now has a caller (Blink). Velocity branch still zero callers. |
| 13 | Blink rework: swept endpoint + clone trail (2026-10-13) | NOT TESTED | Unchanged since 10-13. Supersedes group 4's old Blink note. |
| 14 | Ragdoll merge (2026-10-13) | NOT TESTED | Unchanged. `Helpful.DamageDealer` + `Ragdoll` canonical (+`DownExpire` stamp), guard+set synchronous. |
| 15 | Knockdown-dupe + Parry stun-proxy (2026-10-13) | CODE-VERIFIED, no Studio needed | Unchanged. |
| 16 | Brain consolidation (2026-10-14) | WORKING (2026-10-14, Aeon confirm) | Unified `Brain` runs all tiers (SmallFry/Elite/Boss spawned via debug lineup). Fixes since: `npc:130` Clone-of-nil guard + TestNPC fallback + missing-`NPC_Info` guard; Chase→Combat/Idle now halts (`path:Stop` + `MoveTo` self, was perpetual drift/overshoot loop). Debug spawner (`script.server.lua`) spawns SmallFry+Elite+Boss offset 10/20. Boss assumed OK for brains; feel in borrowed rig still open. |
| 17 | DefensiveReact shared module (untracked 263 lines) | WORKING (2026-10-14, Aeon confirm) | Parry/block/dodge reads fire, no spam. Tested alongside 16. |
| 18 | Dialogue/convo edits (dirty) | NOT TESTED | `DialogueServer` + `DialogueModule/init` + `text/init` + `ClientHelpfull`/`Proxy`/`EffectsModule`/`CombatVFXHandler` changes. Retest with 11b convo-sweep checks. |

## Outstanding tests (checklist)

- [ ] SuperArmour: blocked until a skill grants it — do not retest before then.
- [ ] Group 2 follow-up: confirm Dive stamina removal + Dive retune (1.12→1.25, 0.40→0.65 arc) intentional; verify `ChangeWeapon` keeping `Iframes` doesn't leak.
- [ ] Group 3: remove `[Regen]` debug prints before commit; verify stam/mana/MF freeze under `Casting`, NPCs run MF-decay only.
- [ ] Group 10: full inventory load → equip → respawn → hotbar intact (re-run, tree dirty again).
- [ ] Group 11a: momentum tint + fresh-life reset on respawn (bars fix needs confirm — no yield, bars re-anchor).
- [ ] Group 11b: convo UI fully hidden after reset-mid-conversation (subtitle sweep needs confirm).
- [ ] Convo reset-lock (new 2026-10-07): reset button greys out at convo start, returns at end / walk-away / respawn; 120s backstop releases a stuck lock.
- [ ] Groups 4–6: first-ever playtest (tags, cooldowns incl. Blink, Forgive "mb all", Party create/leave).
- [ ] Group 1: SlashStorm HyprArmour eats stun but damage lands; `Casting` freezes all three `BlockingDecrease` loops; Super absorb consumes single charge.
- [ ] Group 12: Blink-at-wall exercises swept branch (stops short, not inside); velocity branch still N/A.
- [ ] Group 13: blink at wall (stops short, not inside), cross-map blink (trail density sane), point-blank blink (no clones, no error), kill mid-Blink (no orphaned clones — they self-fade anyway).
- [x] Group 14 (DONE 2026-10-14): downing confirmed.
- [x] Group 10 (DONE 2026-10-14): inventory confirmed.
- [x] Group 16+17 (DONE 2026-10-14): unified Brain per tier; movement-halt fix; `StateMachine DEBUG` stays false.
- [x] Group 2 (DONE 2026-10-14): punish smoke passed.
- [x] Group 1+3 (DONE 2026-10-14): `Casting` freeze confirmed via SlashStorm; prints removed. SuperArmour still blocked (no granter).
- [x] Group 11a + 11b (DONE 2026-10-14): Rojo port (`DialogueHandler` + `StaminaUpdater` in `src/StarterPlayer/StarterPlayerScripts/`, orphans deleted) — all UI updates correctly on death/respawn.
- [x] Group 2 (DONE 2026-10-14): M1-Hypr rule confirmed — M1s regular-parry, skills Hypr.
- [x] Dive retune (DONE 2026-10-14): feel + free confirmed intentional.
- [x] Dive landing cancel (DONE 2026-10-14): feet-down leveling + sink clamp + whole-rig bleed — dives plant clean, debug prints removed.
- [x] Group 2 (DONE 2026-10-14): posture cap confirmed — meter stops at 100, GB only via block.
- [ ] Groups 4–6 (DEFERRED 2026-10-14): needs multiplayer (server + client) — on hold for specs.
- [x] M1 buffering (DONE 2026-10-14): confirmed perfect.
- [x] Group 13 (DONE 2026-10-14): blink behind-landing + M1 hitbox confirmed fine. Blink+M1 burst kept by design (no lockout).
- [x] Dodge bugs (DONE 2026-10-14): 3D air direction + billboard guard confirmed.
- [ ] M1 buffering (BUILT 2026-10-14 — TEST): server single-slot queue (0.2s) in `CombatHelper` + client hold-resend (0.1s) in `Keybinds`. Mash = overwrite slot; hold = resend; feint keeps queue; stun/ragdoll/death drop. Test: mash = zero drops; hold = chains till release; release mid-swing = stops after current; stale clicks die; broke fighters fail silent.
- [x] Group 13 fling (DONE 2026-10-14): velocity-zero + behind-landing fixed it.
- [ ] Group 11b (NEXT): reset mid-conversation — subtitle UI fully swept, no orphans; reset button grey-out + return; 120s backstop.
- [ ] Group 18: dialogue start → reset-mid-convo sweep → no orphaned subtitle/shake UI.
- [ ] NPC air-swing (IMPLEMENTED 2026-10-14, needs playtest): `Brain.server.lua` Combat now `MoveTo`s when `dist > AttackRange*0.9` instead of swinging; `>1.2x` still exits to Chase. Retest: backdash once, confirm step-in not whiff strings.
- [ ] Revenge timing (IMPLEMENTED 2026-10-14, needs playtest): `CanRevenge` now fires at `task.delay(0.45)` (0.2 hitstop + 0.25 slide) not 0.2. Retest: hypr → confirm revenger stationary before dash.
- [ ] Defence returns offensive use (PART-DONE 2026-10-14): `Dodging()` now returns `"Dodged"`/`"Missed"` and `CheckForStatus` banks it — fixes Revenge/Blink dealing damage through dodges (Normal already skipped damage, just mislabeled). Full NPC offence memory still NOT queued (boss-only future).
