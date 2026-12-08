# Market Research #1 — Type Soul Copy (M1s, NPC AI, Skills)

Date: 2026-10-08
Subject: `Type Soul (Subscribe to FrenchBread).rbxlx` via Studio MCP (edit peer, plugin 3.0.0)
Caveat: client-heavy leak. `ServerScriptService` 0 scripts, `ServerStorage` 0 scripts, `Workspace.NPCs` / `Workspace.Entities` empty in edit mode. Server AI + server combat handler are NOT in the file. All server-side conclusions are inferred from client protocol + shared data + VFX. Client var names obfuscated (`u52`, `v278`) but remote/event/attribute strings intact.

## 1. NPC AI — streaming, not brains, in the file

- `ReplicatedStorage.Modules.ClientModules.NPCReplication` (145 lines) is culling/streaming only:
  - `STATE_HIDDEN=0 / STATE_STREAM=1 / STATE_QUEST=2`, `CULL_PERIOD=0.1s`, `StreamRadius` attribute default 80
  - Server pushes `OnUpdate` via `Remotes.NPCReplication`; client reparents between `workspace.NPCs` <-> `ReplicatedStorage.ClientHiddenNPCs`, toggles `QuestBadge` billboard
  - Initial fetch `Requests.NPCREPLICATION:InvokeServer()` on character add
- No AI logic client-side. Client treats NPCs as targets only:
  - Lock-on (`ClientHandler:2432+`): scan `workspace.Entities` with `PrimaryPart`, skip self + `CurrentState=="Unconscious"`, range ~136, raycast LOS with `Filter={workspace.Entities}`, nearest wins
  - `Workspace.Entities.*.Animate*` are animation controllers, not brains
  - `ClientEntities` (60KB) likely entity tracker/health bars — unexamined
- Ours: `ServerStorage/Modules/Objects/npc.lua` + `Brains/` + `ThreatTable` + Pack Tactics + `Intent` buffer. Explicit and in-file.
- Takeaway: same implied architecture (server brains, client streaming), but they stream aggressively (80-stud cull, hidden storage) for high NPC counts. We do no NPC streaming. Steal if entity count grows.

## 2. M1s — server-authoritative, client spams intent + plays VFX

Protocol (`ClientComponents.Character` + `ClientHandler`, strings clean):
- `Remotes.ServerCombatHandler:FireServer("LightAttack")` — intent only, no args
- `("CriticalAttack", keys)` / `("ReleaseRHold")` for heavy hold-release
- Movement/defense on separate per-character remotes (`Character.CharacterHandler.Remotes.M2/Block/Sprint/Dash/Flashstep`); M1 + skills on the global combat remote
- Client gating: `HoldM1` attribute + `CurrentState ~= "Attacking"/"ItemState"` + no Tool. If `HoldM1`, client resends `LightAttack` every `RenderStepped` until state flips (`ClientHandler:1529-1545`). Same pattern for crit hold (`BufferMacro`). = client-side input buffer via spam; server owns combo/state
- State is a single `CurrentState` string enum (`Attacking`, `ItemState`, `Sprinting`, `Unconscious`, `TrueStunned`, `PostureBroken`, …). Ours is a 15-attribute bag (`Attacking/Swing/Stunned/IsBlocking/Dodging/Iframes/Parry/HyprArmour/…` + `*Expire` stamps)

Where the hit lives:
- `ClientLightAttacks` (3705 lines): VFX ONLY. `Clone()` from `Assets.Effects/LightAttacks`, parent `workspace.Effects[char]`, tween + `Debris(0.15-5s)`, `PlayOnRemove` sounds. No `FireServer`, no hitbox/damage/cooldown. Combo only read (`GetAttribute("Combo")`) to pick slash variant/side/finisher offset. No lunge, no hitstop; shake only on select moves (Starrk/Bambietta presets, sniper FOV tween)
- `ClientHitEffects` (3105 lines): cosmetic only. `ApplyHitEffect(char,name)` dispatch (`Punch/Default/Critical/Stab/HeavyImpact` + per-skill bespoke), blood/attachments/debuff visuals. No stun/knockback/camera. `PostureBreak` = Guardbroken + Dizzy attachments + BlockBreak sound
- Conclusion: server owns hitbox/combo/damage/stun (not leaked). Client predicts nothing but input + VFX reaction

Stun schema (from data, not code):
- Per-hit fields: `TrueStunTime / SoftStunTime / StunAnimation / BlockDamage / Endlag / NoHitEffect / DeflectDamage` (e.g. `Voltage.OvertimeStacking`: True 1, Soft 0). Two-tier stun + posture (`PostureBroken`) + `Unconscious` execution state
- Ours: single `StunHandlerV2` WalkSpeed=0 + `StunKind Reg/Revenge` + armour pierce. Coarser but serviceable

Vs our clunk (from prior audit):
- Their snappy feel comes from buffered input + short endlag + strong VFX/shake, NOT client auth. Our clicks during `Attacking=true` are dropped (`CheckForAttributes` early-return). Adding a ~0.2s buffer/queue is the cheapest big win, before touching netcode or `SwingFade` (currently 0.15-0.25s; battlegrounds-style usually 0.05-0.1)

## 3. Skills — unlock data vs runtime vs VFX, three layers

1. Unlock data: `Modules.Utility.SkillReqs.<Name>` (200+ entries) = `{Race, Description, StatReq1={SP, Category}, HakudaType/KidoType, Alternatives}`. No cooldowns/damage. (`Byakurai`: Shinigami/Visored, 8 SP Kido. `Tora Reach`: 40 SP Hakuda, ground/air variants)
2. Client VFX per skill: `ClientSkills/Skills/MoveVFX/…` bespoke modules, many early-out on `TrueStunned/PostureBroken`. `ClientSkills` root is an auto-loader (require all descendants by name)
3. Server logic missing: invoked via `ServerCombatHandler:FireServer("Skill"/"ShikaiSkill"/"BankaiSkill"/"CyberneticSkill"/"ClanSpecialSkill", slot, "Pressed"/"Released")`. Pressed/Released = holdables. Slots `1-6 → Z/X/C/G/T/Y`, T/G routed to Bankai. Toolbar (`hotbar`, `confirmSkillUsage/releaseSkill`) uses same `inventory(slot,bool)` path. Cooldown UI via `Remotes.CooldownUIUpdate`

Ours: `SkillInfo.lua` (only `WPN.SlashStorm` real: `Cooldown 8, Costs {Stam -15, Mana -15, MF +15}, CanParry true`) + `SkillMasterController` (`start()->cleanup`, `stop()`, `CooldownManager`, `ManageCosts`, `Intent`, 0.1s throttle, 4s cap) + `SkillEvent R/Z/X/C/V`. Rest are `Name=""` placeholders.

Comparison:
- Same shape (data + per-skill module + intent remote + cooldowns). Scale differs: 1 real skill vs 200+ data + per-skill VFX
- Their differences worth copying: Pressed/Released hold pattern (we only do instant fires), slot abstraction (toolbar 1-12 + keybind map vs hardcoded RZXCV), unlock data decoupled from runtime (StatReq/Race gating client-visible)
- Our extras with no visible analogue: signed `Costs`, MF overflow punish

## Actionable takeaways

1. M1 input buffer (~0.2s queue or RenderStepped-style resend while not `Attacking`) — biggest clunk fix, cheapest
2. Consider a derived single `CurrentState` getter over our attribute bag — easier to audit `TrueStun vs SoftStun` priority later
3. Per-hit fields (`True/SoftStun, Endlag, BlockDamage, NoHitEffect`) — note for when `StunTime` float + armour bools feel coarse
4. Skills: add Pressed/Released to `SkillEvent` protocol when holdables arrive; split unlock data from runtime data when scaling
5. NPC streaming (`ClientHiddenNPCs` + `StreamRadius` + 0.1s cull) — only if entity count hurts

## 4. Chrono (Parihsz/Chrono@2.2.0) — custom replication + lag comp

Date: 2026-10-09. Status: **planned, not installed**. Package: `parihsz/chrono@2.2.0`, MIT, Wally-native, zero runtime deps. Target path `RS.Modules.Packages.Chrono` (vendored, matches existing Signal/Timer convention), boot NATIVE mode via `Start()` on server (`ServerScriptService/script.server.lua`) + dedicated `Chrono.client.lua`.

### Gains

- Smaller configurable interpolation delay vs Roblox 20Hz default — smoother NPC/player motion without touching combat feel (§2)
- Snapshot history + `Entity.GetAtTime(t)` rewind = real lag compensation for hit registration (Type Soul leak shows none client-side; their server hitbox unseen)
- Distance-based tick (full/half/culled) + frustum culling = ready-made version of takeaway §5 (their 80-stud `StreamRadius` + 0.1s cull hand-rolled)
- `NATIVE_WITH_LOCK`/`CUSTOM` bench below Roblox default server-send (28.98 / 22.10 vs 34.57 Kbps) — headroom if entity counts grow. Plain NATIVE costs more (56.81)
- `CUSTOM` split models (simple server hitbox rig, detailed client rig) + `Align` interp keeps a future ragdoll path open
- Drop-in start, debugger + snapshot inspection included

### Losses

- Plain NATIVE costs *more* bandwidth — only lock/custom win, and those have strings attached
- `NATIVE_WITH_LOCK`: server `Touched` stops firing; hidden-weld lock method flagged by author as not thoroughly live-tested; ownership can snap back to Auto when adding welds/parts (`SyncOwnerShip` dance)
- `CUSTOM`: must author + register both models, handle `PlayerGui` staging / out-of-range re-adds
- Lag-comp timestamps are exploiter-controlled input — must validate/clamp vs `GetNetworkPing` or you hand them time travel (per Chrono's own docs, on us)
- New dependency + config surface (tick rates, distances, replication/interp modes) on a 135-star project
- Fixes smoothness, not our clunk (§2 input buffer still the biggest win)

### Use cases (gated)

1. NPC counts hurt → Chrono distance-tick instead of hand-rolled `ClientHiddenNPCs`
2. M1 trades feel unfair at ping → server-side `GetServerTimeNow` + rewind on hitboxes only (below)
3. Bosses/large NPCs → `CUSTOM` simple-server / detailed-client models
4. Ragdolls later → `Align` interpolation mode
- Not now: players-only replication, small entity counts, or before the §2 input buffer lands

### Verdict: hitboxes yes, parry no

- Chrono snapshots are **positions only** (`GetAtTime` → CFrame, no attribute/state history). Hit registration is a position question → rewind fits. Parry is an attribute-time question (`Parrying` 12f / `HyprParry` 6f + `APFrames` grace, all resolved at server-touch time in `CheckForStatus`) → Chrono contributes nothing; parry fairness goes via timestamped intents + `APFrames` grace extension, separate milestone.
- Rewind scope = all four hitbox casters, via one shared `LagCompService.ValidateHit` called before `CheckForStatus`, fail-closed to today's behavior:

| Caster | Site | Mode / prediction today |
|---|---|---|
| M1 | `CombatHelper:182` | Default debounce, `VelocityPrediction = true` |
| Revenge | `CombatHelper:442` | No prediction, 0.35s life |
| Blink | `CombatHelper:567` | `HitOnce`, no prediction, fixed 0.5s life, unparryable per its own TODO |
| SlashStorm | `SlashStorm:99` | `ConstantDetection` + own 0.1s per-target cooldown, no prediction, skips hypr-parry by design |

- Independent of Chrono (can land first): `VelocityPrediction = true` on Revenge/Blink/SlashStorm; Blink anim-event TODO so it becomes parryable.
- Rewind fires only when attacker is a lagged player (NPC attackers stamp server time = server truth, no rewind needed). Requires entity registration hooks in `plr.lua` / `npc.lua` first (`GetAtTime` is nil otherwise).
