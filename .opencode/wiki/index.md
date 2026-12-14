---
title: Wiki index
tags: [meta, index]
sourceRefs: []
lastReviewed: 2026-12-04
---

# Wiki index

## Codebase Documentation (codebase/)

### ServerStorage Modules

#### Combat Core
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]] — Central combat action resolver: M1 swings, feints, Blink, RevengeCounter, UpperCut; hitbox orchestration, animation, stamina, intent, input buffering
- [[codebase/src/ServerStorage/Modules/Combat/IntentService|IntentService]] — Lightweight intent state machine (Swing/Feint/Blink/RevengeCounter/None); dual write to combat object + character attribute; BindableEvent broadcast
- [[codebase/src/ServerStorage/Modules/Combat/CooldownManager|CooldownManager]] — Server-authoritative cooldown store; timestamp-only, weak keys, SkillInfo base + Fallbacks + fail-closed 1s; modifiers (Multiply/Add/Subtract)
- [[codebase/src/ServerStorage/Modules/HitService|HitService]] — Hit resolution for Normal/Revenge/Blink hitboxes; damage calc, defensive checks, passives, knockback/stun, VFX/audio, combat tags, threat tables
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]] — Defensive resolution: HyprParry (heavy, hitstop), Parry/APParry (posture), GuardBreak, Blocking (chip), Dodging (Spot/Directional), combat tags
- [[codebase/src/ServerStorage/Modules/Parrying|Parrying]] — Parry attempt state machine: TryParry anim, 6f Hypr / 12f Reg windows, marker-driven, cooldowns, ClearParryState for punish-cancel
- [[codebase/src/ServerStorage/Modules/Combat/CombatTagService|CombatTagService]] — Single-timer takeover combat tags (PVE 45s/Player 55s/Boss 600s); claim sets, party immunity, ForgiveAll, FightingMomentum
- [[codebase/src/ServerStorage/Modules/CombatModule|CombatModule]] — Combo counter (2s window, max 4), animation stop, swing anim resolution
- [[codebase/src/ServerStorage/Modules/Combat/PassiveManger|PassiveManger]] — Elemental passives (Time/Astral), shared landedCore pipeline, crit/karma/dodge/skill hooks, Karma DoT
- [[codebase/src/ServerStorage/Modules/Combat/Data/CombatData|CombatData]] — Per-identifier state registry: anim tracks, debounces, status effects, NPC packs, parry flags, recovery tracks, AP frames
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]] — Server skill dispatcher: skill lookup, active skill lifecycle, ByteNet phase packets

#### Dictionaries
- [[codebase/src/ServerStorage/Modules/Dictionaries/SkillInfo|SkillInfo]] — Skill metadata: Type (Light/Heavy/None), ParryInterupt, CanParry/CanHyprParry, HitType (Multi/Single), CanCrit, ProcInterval, Cooldown, Costs
- [[codebase/src/ServerStorage/Modules/Dictionaries/WeaponStats|WeaponStats]] — Weapon archetypes (Fists/Dagger/Sword/Spear/Scythe) with SwingRatio math, per-weapon entries, LevelDmg by weight, DurabilityDamage, ProficiencyPool
- [[codebase/src/ServerStorage/Modules/Dictionaries/ElementInfo|ElementInfo]] — Element metadata: Mode1/Mode2 weapons, callouts, lore text with rich tags (Time/Astral/Brute)
- [[codebase/src/ServerStorage/Modules/Dictionaries/ItemInfo|ItemInfo]] — Items/accessories/materials/modifiers with stats, skills, stack behavior, rarity templates

#### Objects & Other
- [[codebase/src/ServerStorage/Modules/Objects/plr|PLR Object]] — Central player runtime: data, element, movement, stats, skills, talents, intent; Cleanup/Destroy/ChangeElement lifecycle
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]] — NPC runtime with Pack Tactics (Leader/Aggressor), Phase2At health trigger, feint logic, element assignment
- [[codebase/src/ServerStorage/Modules/Other/Helpful|Helpful]] — Server combat/movement helper: stamina costs, combat gates (CheckForAttributes), damage/crit, weapon swap, global speed mults, flow bonuses, mobility
- [[codebase/src/ServerStorage/Modules/Other/StunHandlerV2|StunHandlerV2]] — Non-yielding stun module; armour interaction (Hypr/Super), max-wins duration, speed banking (preserves Flow), PostDodgeMark consumption
- [[codebase/src/ServerStorage/Modules/Other/InventoryManager|InventoryManager]] — Inventory operations: add/remove/drop, stacking, world drops (bobbing), orphaned items, hotbar slots, inventory loading
- [[codebase/src/ServerStorage/Modules/Other/AccessoriesManager|AccessoriesManager]] — Equipped accessories (welds, animations) + race cosmetics (bare MeshParts, Motor6D welds), hair mesh loading
- [[codebase/src/ServerStorage/Modules/Other/DialogueModule|DialogueModule]] — Dialogue gatekeeper: validates range/ImportantFlag, grants Iframes+InDialogue, fires dialogue tree to client, 120s backstop
- [[codebase/src/ServerStorage/Modules/Other/Transformations|Transformations]] — Legacy Mode2 visual swap + energy drain; superseded by Mode_Module
- [[codebase/src/ServerStorage/Modules/ServerTypes|ServerTypes]] — Server type contract: re-exports ClientTypes, defines PLR/NPC/Resonator/Party types

#### Movement (Server)
- [[codebase/src/ServerStorage/Modules/Movement/MovementValidator|MovementValidator]] — Server-authoritative validation for client MovementEvent actions; air/ground mirror, landing stamp, fall speed sampler, per-action gates, Astral Mode2 charge bank, kick reasons
- [[codebase/src/ServerStorage/Modules/Movement/FallDamage|FallDamage]] — Fall damage with GroundBounce integration; deferred damage, END reduction, peak tracking

#### AI
- [[codebase/src/ServerStorage/Modules/AI/ThreatTable|ThreatTable]] — NPC aggro scoring: damage/healing-weighted threat per target with recency decay; picked by Brain scripts and HitService
- [[codebase/src/ServerStorage/Modules/AI/StateMachine|StateMachine]] — Generic NPC finite state machine: Enter/Update/Exit state callbacks, transition machinery, time-in-state tracking

#### Hitboxes
- [[codebase/src/ServerStorage/Modules/Hitboxes/MuchachoHitbox|MuchachoHitbox]] — Third-party hitbox vendor: spatial queries, detection modes, velocity prediction, visualizer

### ReplicatedStorage Modules

#### Client Helpers
- [[codebase/src/ReplicatedStorage/Modules/ClientHelpfull|ClientHelpfull]] — Client stamina prediction mirror (reserve-then-gate), combat gates, CheckInFront
- [[codebase/src/ReplicatedStorage/Modules/ClientTypes|ClientTypes]] — Shared type contract for MovementObj and ElementBase (TYPE SYNC authority)

#### Movement
- [[codebase/src/ReplicatedStorage/Modules/Movement/Data|Movement Data]] — Central movement constants (walk/sprint/dodge/dive/double-jump/vault/crouch/slide/climb/wallrun/walljump/fall/ground-bounce)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — Per-player movement state machine: flags (Proxy), InfoTable (Stop closures), Flow, walk cycles, UI, ServerRequest, StateChecker, CancelConflictingActions, CleanupOrphanPhysics
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]] — Speed lerp, momentum, chain bonus, FlowBonus, GlobalSpeedMult sync, transition custody (WallRun/Slide own targets)
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Speed|Speed]] — Single choke for all speed calculations: AGL scaling, combat mobility debuffs, action multipliers, global speed multipliers
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Proxy|Proxy]] — Generic table wrapper for attribute replication (fires signals on field changes)

#### Combat (Client)
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]] — ByteNet packet schemas for all VFX: CombatEffects, Ex_Sprint, AfterImage, SwingEffect, DestroyVFX, Trail, HyprParry, Highlight, HyprIndicator, Windup, CustomShake, Skill
- [[codebase/src/ReplicatedStorage/Modules/Net/Combat|Combat (ByteNet)]] — Skill/caster packet namespace: InformClientSkill (moveset wire: Caster, MovesetName?, SkillName, Info{Phase?, EnemyChar?, Kind?, Extras?}), RequestSkill (no server listener yet)
- [[codebase/src/ReplicatedStorage/Modules/Combat/SoundsModule|SoundsModule]] — Minimal sound playback helper: clone, play, Debris 5s cleanup
- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]] — VFX primitives: EmitEffect, GlassPulse, Highlight, triggerEffects, Astral Ghost Overlay (Option B ViewportFrame)
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]] — Client skill dispatcher (Dispatch/GetMoveset/DispatchMoveset), mirrors server SkillMasterController
- [[codebase/src/ReplicatedStorage/Modules/Skills/_TemplateClient|_TemplateClient]] — Skill VFX contract template: Windup/Fire/End phase hooks, compose from EffectsModule
- [[codebase/src/ReplicatedStorage/Modules/Skills/Movesets/Astral|Astral Client Moveset]] — Astral Mode2 boost-dodge VFX choreography (zigzag clones, pink wash, glass beats); config exports read by Dodge.lua/MovementValidator; rides Net/Combat.InformClientSkill

#### Other
- [[codebase/src/ReplicatedStorage/Modules/InventoryUI|InventoryUI]] — Client inventory UI: grid/hotbar rendering, item tooltips, equip/drop interactions over InventoryManager remotes
- [[codebase/src/ReplicatedStorage/Modules/Other/StatFormulas|StatFormulas]] — Pure stat math: sigmoid-with-linear-tail primary stat curves, XP logistics, Deepwoken-shaped PvE damage multiplier, MaxHealth/MaxStamina/MaxMana/MaxMF derivation
- [[codebase/src/ReplicatedStorage/Modules/CameraShaker|CameraShaker]] — Third-party camera shake (Leitnick/EZ Camera Shake port): one-time and sustained shakes on RenderStepped; used by CombatHelper, BlockModule, HitService, VFX
- [[codebase/src/ReplicatedStorage/Modules/Cast|Cast]] — Shared raycast helper: single options table for plain ray / radius blockcast / velocity sweeps, debug visualisation, part-axis direction lookup
- [[codebase/src/ReplicatedStorage/Modules/text|text]] — (to be documented)

### ServerScriptService Scripts

- [[codebase/src/ServerScriptService/Combat/Skills_Manger.server|Skills_Manger.server]] — Skill input router (Z/X/C/R/V); gates (Time Mode1 R bypass), punish-cancel, intent resolution, element delegation
- [[codebase/src/ServerScriptService/Combat/CombatServer.server|CombatServer.server]] — Basic combat input router (Swing, Feint, Blink); tool gate, Blink target validation
- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer.server]] — Server movement authority; validation gate, stamina, flow, dodge/dive/wallrun/groundbounce/climb/exsprint
- [[codebase/src/ServerScriptService/Combat/WeaponsServer.server|WeaponsServer.server]] — Multi-channel handler: equip/unequip, block/parry, transform (Mode1/Mode2/Revert), movement input key
- [[codebase/src/ServerScriptService/Data/Modules/DataManager|DataManager]] — Central player data authority: stats, skills, EXP, accessories, inventory, hotbar, auto-level-up
- [[codebase/src/ServerScriptService/Pre-Loading/AnimationPreloader.server|AnimationPreloader.server]] — Boot-time animation warmup: ContentProvider preload (combat pool first), per-character/per-NPC LoadAnimation warmup, `_G.WarmUpCombatAnimations`
- [[codebase/src/ServerScriptService/Pre-Loading/PlayerInit.server|PlayerInit.server]] — Player lifecycle: PLR creation on spawn, inventory load, cleanup on leave
- [[codebase/src/ServerScriptService/Pre-Loading/Data_Innit.server|Data_Innit.server]] — Boot-time data sessions: ProfileStore Test/Live store, StartSessionAsync + Reconcile into DataManager.Profiles, session-lock kicks, StarterGui ResetOnSpawn sweep
- [[codebase/src/ServerStorage/Modules/Combat/Mode_Module|Mode_Module]] — Transformation authority: Mode1/Mode2/Revert, StatMult×2.5, MF drain, element init, weapon swap

### StarterPlayerScripts

- [[codebase/src/StarterPlayer/StarterPlayerScripts/ClientSkillManager.client|ClientSkillManager.client]] — Skill-wire listener: single ByteNet Net/Combat.InformClientSkill connection routing to DispatchMoveset/Dispatch (task.spawn'd, off the serial VFX thread)
- [[codebase/src/StarterPlayer/StarterPlayerScripts/CombatVFXHandler.client|CombatVFXHandler.client]] — Neutral combat VFX listeners on ByteNet Net/VFX (AfterImage, HyprIndicator, Highlight, CombatEffects…); skill phases moved out

### Instance Reference Pages

- [[codebase/src/ReplicatedStorage/Events/Remotes|ReplicatedStorage Events & Remotes]] — Stamina, MovementEvent, Skill, VFX (ByteNet), CombatEvent, InventoryEvent, DialogueEvent, PartyEvent, DataEvent

## Concepts

- [[concepts/stats-mega-tree-spell-mastery]] — Stats Mega-Tree & Spell Mastery: one infinite canvas per stat (VIT/END/STR/DEX/SPT/AGL/WPN), class chains (Sub→Class→Ultra), spell mastery as separate per-spell trees with slot-aware variants.
- [[concepts/aeons-toolbox-versioning]] — aeons_toolbox versioning scheme: major = version, minor = feature batches, patch = fixes/polish since the last feature (reset on minor bump, not cumulative). 12 of 15 release zips survive; history for 1.1.0/1.2.0/1.3.0/1.3.1 is inferred, not observed. Rule adopted at 1.3.4: user-visible capability bumps the minor, and when in doubt bump the minor.
- [[concepts/adopt-fusion-client-ui]] — Decision: Adopt Fusion for Client UI (2026-07-19). Converted Healthbar, Blocking, Stamina from imperative to reactive; attribute bridge pattern; `ForValues`/`Tween`/`Computed` cut boilerplate ~50%.
- [[concepts/agl-balance-pass-dodge-anti-cheat]] — Decision: AGL Balance Pass & Dodge Anti-Cheat. IsLow centralization, stamina costs, dodge distance scaling with AGL.
- [[concepts/astral-dodge-charges]] — 2-charge back-to-back dodge bank for Astral Mode2 (client gate + StopGens token, server mirror in MovementValidator, cancel refunds exactly one) — full B1–B7 map + tuning knobs.
- [[concepts/astral-ghost-overlay]] — Option B fullscreen camera-synced ViewportFrame that renders Astral Mode2 dodge ghosts on top of the world at full color; refcounted overlay, per-part fade, gotchas.
- [[concepts/astral-zigzag-dodge]] — Astral Mode2 W-dodge (static-ladder v2): straight velocity, right/left static clone ladders with FIFO consumption, 0.8s travel window, fade at 0.80, cues, spot hold, tuning knobs.
- [[concepts/blender-extension-packaging]] — Blender extension packaging: there is NO `.blenderignore`; exclusion lives in `blender_manifest.toml` `[build] paths_exclude_pattern`, and declaring `[build]` REPLACES the default excludes rather than merging. Pattern semantics + CLI + build.sh gates.
- [[concepts/bytenet-046-api-pin]] — ByteNet 0.4.6 API pin from shipped source: flat exports (no `dataTypes.*()`, no Color3), payload-first sends, init-order guard, malformed-buffer/wrong-type/NaN behavior, spike files list.
- [[concepts/bytenet-transport-vs-handrolled]] — Decision: ByteNet Transport over Hand-Rolled Bridge. Chosen for reliability, ordering, and reduced maintenance burden.
- [[concepts/cast-swept-projectiles]] — Plan: Cast Swept Projectiles — continuous collision for fast projectiles, hitbox sweep integration.
- [[concepts/code-abbreviations-module-headers]] — Code Abbreviations & Module Headers: naming conventions, header comment standard, export patterns.
- [[concepts/combat-passive-hooks]] — PassiveManger passives: crit/karma hooks, the skill-landing hook (skills bypass HitService), require-cycle workarounds.
- [[concepts/combat-punish-pass-parry-dodge-cancel]] — TODO: Combat Punish Pass (Parry-Dodge-Cancel) — design for reactive punish window off parry/dodge.
- [[concepts/combat-timings-stun-swing-audit]] — Stub: CombatTimings — Stun and Swing Audit — frame data for hitstun, swing windows, cancel points.
- [[concepts/crouch-flow-kill-slide]] — Plan: Crouch Flow-Kill & Slide — crouch-slide as mobility option, flow-kill on crouch-cancel.
- [[concepts/dialogue-camera-ots-emoting]] — Plan: Dialogue Camera (OTS Shot, Freeze, World-NPC Emoting) — over-the-shoulder camera lock during dialogue, NPC emote sync.
- [[concepts/dmc-style-meter-stamina-economy]] — Plan: DMC Style Meter, Speed Rebalance & Stamina Economy — style rank decay, speed tier thresholds, stamina as pacing resource.
- [[concepts/double-jump-stamina-islow-centralization]] — Decision: Double Jump Stamina & IsLow Centralization — IsLow as single source of truth for grounded/airborne state.
- [[concepts/element-lifecycle]] — Element Innate / Mode1Init / Mode2Init / Destroy contract and mode state. NOTE: sourceRefs still point at pre-A0 `ServerStorage/Modules/Element/` paths (folder deleted 2026-11-11); body not yet re-verified post-restructure.
- [[concepts/enemy-ai-system-full-design]] — Stub: Enemy AI System — Full Design — behavior trees, aggro, patrol/combat states, difficulty scaling.
- [[concepts/flow-api-cleanup-momentum-rework]] — Plan: Flow API Cleanup & Momentum Rework — simplifying the momentum accumulation API, removing dead code paths.
- [[concepts/gated-quiz-workflow-homepage-stats]] — Plan: Gated Quiz Workflow & Homepage Stats Tab — progression-gated quiz unlocks, stats dashboard in main menu.
- [[concepts/ground-bounce-roll]] — Plan: Ground Bounce & Roll — M1 landing bounce input buffer, roll as mobility/defensive option.
- [[concepts/hypr-parry-polish-multi-part-skills]] — Plan: Hypr Parry Polish, Multi-Part Skills, Revenge & Blink Markers — parry window tuning, multi-hit skill choreography, marker-based telegraphs.
- [[concepts/hyprparry-retune]] — Decision (archived): Hyprparry Retune — earlier parry window/balance iteration, superseded by Hypr Parry Polish.
- [[concepts/idle-idles-afk-cinema]] — Plan: Idle Idles (AFK Cinema) — ambient idle variations, cinematic camera after AFK timeout.
- [[concepts/inventory-location-contract]] — Decision (archived): Inventory-Location Contract — item location schema, moved to completed.
- [[concepts/level-system-stat-tuning]] — Level System & Stat Tuning (2026-10-25): MAX_LEVEL=100, Power Level tiers (Peasant→Calamity), auto-level on EXP+stat gate, +2 SkillPoints/lvl, every-5 rewards (Health/MF/Stam/Mana), PvE dmg bonus from Deepwoken formula, EXP reward curve by level diff. Phase 0 fixes `DataManager.AddExperience` (wrong key) and adds `RequiredLevelUpExp`/`CanLevelUp`/`plr:LevelUp()`.
- [[concepts/method1-stub]] — Stub: method 1 — early sketch, superseded.
- [[concepts/momentum-scaling-agl]] — Decision: Momentum Scaling with AGL — momentum gain/decay rates scale with Agility stat.
- [[concepts/movement-anti-cheat-kick-policy]] — Decision: Movement Anti-Cheat Kick Policy — server-authoritative validation thresholds, kick vs. rubber-band escalation.
- [[concepts/movement-overhaul-wallrun-double-jump]] — Plan (archived): Movement Overhaul — Wallrun, Double Jump, Data Module — consolidated movement data module, wallrun state machine, double jump charges.
- [[concepts/movement-speed-scaling-agl-anti-cheat]] — Plan: Movement Speed Scaling, AGL & Anti-Cheat — speed formula tied to AGL, anti-cheat checks on velocity deltas.
- [[concepts/multi-agent-opencode-setup]] — Multi-agent OpenCode setup: crosstalk protocol, peer discovery, lease coordination, session roles.
- [[concepts/networking-bridge-bytenet-options]] — Networking Bridge plan vs ByteNet/BridgeNet2/Zap landscape, two-layer (transport vs policy) framing, staleness audit of the Vault design doc (2026-11-15). DECISION: Option B (ByteNet + hand-built policy).
- [[concepts/networking-bridge-design-option]] — Networking Bridge — Design Option: alternative transport layer evaluation (BridgeNet2, Zap, custom), two-layer framing rationale.
- [[concepts/npc-phase-system]] — NPC ProgressPhase ladder: Brain-driven phase escalation, Mode_Module interplay, DataStore flags.
- [[concepts/npc-rebirth-brain-transplant]] — The Great NPC Rebirth: Brain transplant, optimizations, division of labour, actual leg usage — Brain module split, pathfinding offload, animation sync.
- [[concepts/npc-render-distance-streamingenabled]] — Decision: NPC Render Distance — StreamingEnabled over Manual Culling. Uses Roblox StreamingEnabled for LOD instead of custom distance culling.
- [[concepts/on-dodge-cast-hook]] — PassiveManger.OnDodgeCast: the server choke point for dodge-cast effects and the talent overwrite point that replaced MovementServer's inline Astral block.
- [[concepts/plan-mode-wall-bypass-shell-guard]] — Decision: Plan-Mode Wall Bypass — Shell Guard Enforcement — preventing plan-mode edits from bypassing shell guard checks.
- [[concepts/race-accessory-physics-mass-policy]] — Decision: Race Accessory Physics & Mass Policy — mass assignment per accessory tier, physics simulation constraints.
- [[concepts/resonators-weapon-objects-durability]] — Plan: Resonators, Weapon Objects, Durability-Break & Weapon Modding — weapon as object with durability, resonator slots, mod sockets, break/repair flow.
- [[concepts/settingsui-prereqs]] — SettingsUI Prereqs — dependency graph for settings UI modules, load order, migration path.
- [[concepts/skill-event-routing]] — InformClientSkill wire (ByteNet; was Events.Skill) + DispatchMoveset: how skill-specific VFX (Astral.Dodge) reach the client off the serial neutral VFX thread; what moved where in the 8-step refactor.
- [[concepts/sound-audit-movement-combat]] — Sound Audit — Movement & Combat Coverage: missing SFX inventory, trigger mapping, priority ducking.
- [[concepts/sound-audit-triage]] — Decision: Sound Audit Triage — D-01 Fix, D-02 Accepted Risk, D-04 Deferred — categorization of missing sounds by severity.
- [[concepts/spot-dodge-evade-uptilt]] — Plan: Spot-Dodge Evade Uptilt — spot-dodge as distinct evade with uptilt follow-up, iframe window, cancel rules.
- [[concepts/substats-plan-gap-review]] — Gap review of the SubStats/signed costs/MF flaw plan against the then-current code.
- [[concepts/substats-signed-costs-mf-flaw]] — Plan: SubStats, Signed Costs & MF Flaw System — sub-stat derivation from base stats, signed cost accounting, Magic Find flaw mitigation.
- [[concepts/time]] — Time: in-game time system, day/night cycle, timed events, cron-like scheduler.
- [[concepts/wall-bounce-dodge-wallrun-transition]] — Plan: Wall Bounce & Dodge → Wallrun Transition — state machine edges for wall interactions, bounce→wallrun chaining.
- [[concepts/wallrun-dive-split-speed-hud]] — Plan: Wallrun Corner Wrap, Dive Split & Speed HUD — corner-wrapping wallrun, dive-split maneuver, speedometer HUD.
- [[concepts/weapon-swing-reset-archetype-split]] — Decision: Weapon Swing Reset — Archetype Split & Ratio Model — swing reset frames split by weapon archetype, ratio-based timing.
- [[concepts/working-tree-verification-log]] — Test Log: Working Tree Verification — git worktree setup validation, parallel session isolation.

## Entities

- [[entities/aeons-toolbox]] — Blender extension `aeons_toolbox` (repo `Documents/Work/Blender/aeons_toolbox`): seven rigging/animation tools, the `register`/`unregister`/`draw_panel` tool contract, four sync traps (TOOLS↔PANELS, icons.NAMES, VERSION, `templates/rig1.blend`), Create Rig and why a plain Roblox import cannot be welded, **why the rig template must sit at rest pose and why `rotation_euler` cannot be used to check that**, the hierarchy-derived tail chain, Ripple's travelling-packet model (`ripple_motions`: a **zero-mean** Hann×sin packet for 45% of the period, crest walks root→tip, rest between passes, stiff 0.25/0.5 spring that escaped the ~44-frame resonance trap that still governs Wag) — including **why a one-sided bump pinned the chain at +31° and dropped the tip a unit below rest**, the `(n-1)×phase_delay < period` cancellation invariant, the `_bake` base-capture fix, and `tip_scale`'s role in tip lashing, preferences, keymaps, the `@persistent` save_pre/save_post/load_post handlers that keep onion-skin ghosts out of the .blend, the `depsgraph_update_post` action-identity guard that makes unparent windows action-specific, release flow.
- [[entities/groundbounce]] — GroundBounce M1 landing bounce: input buffer, anims, fall-damage interplay, anti-cheat window.
- [[entities/npc-rig-lifecycle]] — NPC Rig Lifecycle: rig assembly, Brain attachment, animation controller init, cleanup on death/despawn.
- [[entities/race-accessories]] — Race Accessories: accessory slots per race, visual variants, stat modifiers, unlock conditions.
- [[entities/rig-rotation-authority]] — Rig Rotation Authority: who owns character rotation (client vs server), interpolation, replication smoothing.

## Sources

- [[sources/caelestia-rice-overhaul]] — Caelestia Rice Overhaul: external dotfiles/WM migration notes, not project code.
- [[sources/celeste-freezing-diagnosis]] — Celeste Freezing — Diagnosis & Fix Plan: external game debug, not project code.
- [[sources/migrate-nekoroshell-caelestia]] — Migrate NeKoRoSHELL to Caelestia-AW: shell config migration, external.
- [[sources/mx-master-3s-bluetooth-fix]] — MX Master 3S Bluetooth Fix — Arch: external hardware fix, not project code.
- [[sources/typesoul-m1-npc-skills]] — Market Research: Type Soul M1 NPC Skills — reverse-engineered skill names, cooldowns, VFX keys from competitor.
- [[sources/typesoul-skill-architecture]] — Reverse-engineered from a client-only Type Soul dump: three skill name spaces (SkillReqs display names / MoveVFX PascalCase / keybind letters), `ClientSkills` registry-and-closure pattern with `(character, phaseString, ...)` contract, `PlayerManager`'s two server→client channels (`Replicate` table dispatch vs `ClientEffects` range-gated `pathData`), key-only `ServerCombatHandler` input path. Server side absent; inferences flagged.
- [[sources/viewport-frame-always-on-top]] — Render-on-top full-color ghost research: why workspace clones are depth-tested, the four fakes, and the ViewportFrame architectures (per-ghost billboard vs single camera-synced overlay) with gotchas for this codebase.
- [[sources/wuwa-gamescope-isolation]] — WuWa Gamescope Isolation via Native GameMode: external Linux gaming setup, not project code.