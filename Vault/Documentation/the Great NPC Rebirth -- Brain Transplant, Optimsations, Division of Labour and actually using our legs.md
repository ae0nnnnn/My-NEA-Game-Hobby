# the Great NPC Rebirth -- Brain Transplant, Optimsations, Division of Labour and actually using our legs

> **Status:** Partially executed — audited 2026-09-03; parry-demon pass 2026-10-07 (shared DefensiveReact, all brains wired, HitType); boss phases re-decided 2026-10-07 (separate entities, see Update 2026-10-07 at bottom); re-audited 2026-10-10 (BTree deleted but 3 brains broken, NPC_Info drift, combat face-lock planned); render-distance question settled 2026-10-19 (StreamingEnabled already does the culling — see Update 2026-10-19 at bottom)
> **Date:** 2026-08-21
> **Last updated:** 2026-10-19 by Anaïs + Aeon (render distance / streaming verdict)
> **Supersedes:** [[Enemy AI System - Full Design]] (the behavior-tree era design)
> **Repo:** `~/Documents/Work/Stuff/My-NEA-Game-Hobby`

## Why we're doing this

The NPC brains run on BTrees built with the visual editor plugin
(`ReplicatedStorage/BehaviorTreeCreator`, a BehaviorTree5 fork). The fatal flaw:

- **The trees only exist inside the .rbxl place file.** `RS.AI_Trees.BasicEnemy`
  and `NasicEnemy_Test` are Instance folders created in Studio -- they appear in
  neither Rojo source nor `sourcemap.json`. No version control, no diffing, no
  porting. The task modules they call live in the place file too.
- Every brain script is a near-identical copy-paste that boots a tree and calls
  `AI_TREE:Run(Object)` on `Stepped` (with a pointless `task.wait()` inside the
  connection).
- Decision-making we actually care about (parry/block/dodge reads on enemy
  intents) was going to be crammed into tree tasks anyway.

So: clean rebuild, not a migration. There is no tree logic to preserve -- only
behaviour to re-express.

**Decision:** pure finite state machine, defined entirely in Luau source under
Rojo. Rationale: combat here is a small, known set of states (idle / chase /
fight / retreat); BTs bought us nothing but an opaque place-file blob and a
plugin dependency. Full rationale lives in the Decision Log entry once written.

## What survives untouched

- `NPC_Info.lua` -- mob stats + `AIParams` per Difficulty tier (AggroRange,
  AttackRange, ReactionTime, LowHealthThreshold, RetreatDuration, BlockChance,
  ParryChance, HyprParryChance, DodgeChance, StaminaCost)
- `ThreatTable.lua` -- threat scoring, top-threat targeting
- `IntentService.lua` -- the combat-intent buffer. Intent values in play:
  `"None"`, `"Swing"` (CombatHelper.Attack), `"Block"` (BlockModule),
  `"Parry"` (Parrying), `"RevengeCounter"`, `"Blink"`, `"LightSkill"` /
  `"HeavySkill"` (Skills_Manger), raw skill names (`SlashStorm`).
  Falls back to the char attribute `"Intent"` when the combat object can't be
  resolved (see [[AP Frames - Multihit Parrying]]).
- `SkillInfo.lua` -- `getSkill()`, `Type` (Light/Heavy), `ParryInterupt`,
  `Costs.Stamina`. The commented-out `SkillInfo.NPCs` section gets filled so
  mob kits drive attack choice.
- `npc.lua` action verbs -- `Attack`, `Block`, `Unblock`, `Dodge`, `Parry`,
  `Phase2`, `Idle`, `EquipWeapon`. Brains only decide *when* to call these.
- `SimplePath.luau` -- sitting unused in ReplicatedStorage until now.

## Architecture

### 1. `src/ServerStorage/Modules/AI/StateMachine.lua` (new, shared)

The *only* shared module. Generic FSM:

```lua
local sm = StateMachine.new({
    Idle   = { Enter = fn, Update = fn, Exit = fn },  -- Update returns next state name or nil
    Chase  = { ... },
    Combat = { ... },
}, "Idle")

sm:Update(dt)   -- ticks current state; returned name triggers Exit -> Enter
```

- Context is the brain's existing `Object` blackboard, so ThreatTable and
  NPC_Info params keep flowing through unchanged.
- Tracks `TimeInState` for cooldowns/pacing.
- Transition logging for debugging (state changes print with reason).

### 2. Brains (rewritten, custom per-brain states)

One script per Difficulty stays (npc.lua clones `Brain_Folder[self.Difficulty]`),
but each now defines its own states inline:

| State               | Behaviour                                                                                                                                                                                                          |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Idle**            | Poll `ThreatTable.GetTopThreat()` / nearest alive player within `AggroRange` -> Chase                                                                                                                              |
| **Chase**           | SimplePath to Target; inline defensive check; within `AttackRange` -> Combat; no threat for a few seconds -> Idle                                                                                                  |
| **Combat**          | Attack cadence paced by `ReactionTime`; same inline defensive check; HP < `LowHealthThreshold * MaxHealth` -> Retreat (Boss skips: `RetreatDuration = 0`)                                                          |
| **Retreat**         | Back away for `RetreatDuration`, then re-enter Chase                                                                                                                                                               |
| **PhaseTransition** | One-shot second-wind at per-tier HP threshold (`Object.PhaseDone` guard); calls `npc:Phase2()`, holds while `IsTransforming`, swaps in `Phase2Params`, returns to Combat upgraded. **MiniBoss + Boss brains only** — **SUPERSEDED for Bosses 2026-10-07:** boss phases are now entirely different entities (see Update 2026-10-07). MiniBoss second-wind TBD (keeps in-place `Phase2` until Aeon says otherwise). |

Files: `SmallFry`, `MiniBoss`, `Elite`, `SuperEnemy`, `Bosses/{Lunaris, Lunara,
Asmondaios, Naill}`. **SlashStormSpammer stays as-is** (30-line dumb loop,
works, untouchable until the FSM proves itself).

### 3. Defensive reactions (inline in Chase & Combat updates)

Not a separate state -- checked on a `ReactionTime` cooldown while chasing/fighting:

1. For each nearby attacker, read `IntentService.GetIntent(attackerChar, attackerNpc)`
2. `"Swing"` -> roll `DodgeChance` / `BlockChance`/ `ParryChance`
3. Any named skill where `SkillInfo.getSkill(name).CanParry = True or killInfo.getSkill(name).CanHyprParry
   -> roll `ParryChance` / `HyprParryChance` --> This has been done in the hit service module tho at a very basic level
4. Fire the matching `npc:` verb -- which sets the NPC's own Intent, leaving
   combat resolution (block/parry/AP frames) completely unchanged

### 4. Movement ("actually using our legs")

Chase wires up SimplePath (agent radius/height params per mob). Recompute
throttled -- not every frame. This is the first time NPCs navigate around
obstacles instead of ghost-walking in straight lines.

> **Expanded by Addendum A** -- wallrun chase-shortcut detection, NPC-safe
> movement refactor, and combat cancellation. Written by Luna #2; intersects
> this FSM plan exactly where Chase state decides to grow legs.

### 5. Phase Transition (MiniBoss + Boss brains only)

> **SUPERSEDED for Boss brains 2026-10-07** — boss phases are now entirely
> different entities (see Update 2026-10-07 at bottom). The below stays live
> **only** for a possible MiniBoss second-wind (TBD). Do not build new boss
> content on `npc:Phase2()` / `IsTransforming`-hold.

One-shot second-wind, checked inside Combat's update:

- **Trigger:** HP ratio drops below `PhaseTransition.HPThreshold` from
  `NPC_Info.AIParams` -> state's Update returns `"PhaseTransition"`, once,
  guarded by an `Object.PhaseDone` flag.
- **Enter:** call the existing `npc:Phase2()` (`npc.lua` -- already guarded by
  the `IsTransforming` attribute, plays transform anims via ModeModule), then
  overlay a `Phase2Params` table onto the brain's params: lower `ReactionTime`,
  higher `BlockChance` / aggression. Tuned per tier in `NPC_Info`.
- **Update:** hold until `IsTransforming` clears -- anim length drives the
  duration, no hardcoded sleeps.
- **Exit:** back to Combat with upgraded params live; defensive rolls
  immediately benefit from the better chances.

Scope decision (Aeon, signed off): MiniBoss + the four Boss brains only.
Elite and SuperEnemy stay single-phase; SmallFry stays food.

**Handoff note for Luna #2:** while `IsTransforming` is set, movement-parity
work (wallrun / slide / climb) must not initiate mid-transform. Respect the
attribute gate the same way combat verbs do, or the transform anim fights the
movement system and everyone loses.

## Optimisations bundled in

- Kill the `task.wait()` inside the `Stepped` connection nonsense; brains run
  their own paced loops (`Heartbeat` + dt, ReactionTime-gated work)
- Trees were rebuilt/cached per tree folder but debug folders were parented
  under camera each run -- whole class of noise gone with the plugin
- Defensive scans throttled to ReactionTime instead of per-frame rolls
- Path recomputation throttled to target displacement, not wall-clock

## Deletions

- `src/ReplicatedStorage/BehaviorTreeCreator/` -- entire folder
- BTree requires stripped from all 8 tree-using brains
- **Manual (Studio-side):** delete the orphaned `AI_Trees` instance folders from
  the place file. Rojo won't remove them ($ignoreUnknownInstances), they just rot.

## Incidental fixes

- `ThreatTable.Reset` guards `Object.Threatzs` (typo) -- function is currently
  dead code; fixed in passing
- `SmallFry.InitAI` sets `ParryChance` and `DodgeChance` twice; harmless, tidy up

## Division of Labour


**Luna :**
- Owns the design: StateMachine module API, state definitions, reaction logic
- Writes/edits repo files when given the word, otherwise walks Aeon through
  each change step by step (one step per message, verify after every step)
- Runs verification: `selene` lint, `rojo build default.project.json`
- Reviews diffs before anything gets committed; commits only on explicit ask

- Nowhere near the brains. Their turf is making NPCs move like players:
  wallrun, slide, climb, movement-mechanic parity through `MovementObj`
- The `npc:Climb()` / `npc:WallRun()` stubs in `npc.lua` are theirs to fill,
  along with wiring NPC usage of the Movement Overhaul systems
- Intersects this plan only where Chase meets fancy movement (e.g. SimplePath
  vs slide/wallrun momentum conflicts) -- resolve together when it comes up
- Owns **Addendum A** (wallrun chase-shortcut) and **Addendum B** (pack
  tactics / `ActiveGroups`) end to end. Note for both Lunas: Addendum B puts
  a module-level table + one function in `npc.lua`, which also carries
  Luna #1's action verbs -- additive edits only, coordinate before touching
  that file simultaneously (two instances, one file, last-save-wins)

**Aeon (Studio side + testing + tuning):**
- Deletes the orphaned `AI_Trees` folders in Studio (Rojo can't reach them)
- In-game testing: spawn `TestNPC` / `TestNPC2`, confirm Idle->Chase->Combat->
  Retreat transitions, confirm parry/block/dodge rolls fire against incoming
  `"HeavySkill"` / `"Swing"` intents, confirm Boss never retreats
- Tuning authority: numbers in `NPC_Info.AIParams` are Aeon's to tweak;
  Lunas adjust structure, Aeon adjusts feel
- Decides when SlashStormSpammer finally migrates (not today)

## Work order

1. [x] `StateMachine.lua` -- generic FSM module
2. [x] Rewrite `SmallFry.server.lua` as the reference brain (Idle/Chase/Combat/Retreat + inline defense)
3. [x] Wire SimplePath into Chase
4. [x] Verify in Studio (transitions + defensive rolls)
5. [ ] Port remaining brains: MiniBoss, Elite, SuperEnemy
6. [ ] Port Bosses (skip Retreat)
7. [ ] Fill `SkillInfo.NPCs` kits; drive Combat-state attack choice from kit
8. [x] Delete `BehaviorTreeCreator/`, strip old requires
9. [x] Aeon: Studio cleanup of `AI_Trees` + full playtest
10. [x] Fix ThreatTable typo + InitAI dupes in passing

---

## Addendum A -- Movement Integration: Wallrun Chase-Shortcut 

> **Status:** Approved by Aeon, ready to execute after `StateMachine.lua` lands

### Locked decisions

1. **Trigger = chase shortcut.** NPCs wallrun when it demonstrably shortens a
   chase -- no per-frame probing.
2. **Every NPC is capable**, gated by a per-tier `WallRunChance` roll in
   `NPC_Info.getAIParams` (same pattern as `BlockChance` / `DodgeChance`).
3. **Combat cancels.** Getting hit mid-wallrun cancels it cleanly.
4. **All raycasts go through `Cast.Ray`** (`{ char, targetChar, workspace.VFX }`
   filters) -- never raw `workspace:Raycast`. House style; `WallChecker` in
   `Wallrun.lua:34` already does this.
5. **Wiring lives in Rojo source** (`npc.lua` + modules), never in place-file
   tree nodes. FSM states merely *call* the wrappers.
6. **`IsTransforming` gate honored** everywhere movement initiates (per Luna #1's
   handoff note above).

### Detection funnel (cheapest first)

Runs only on path-recompute ticks and `Path.Blocked` events -- never per-frame.

- **Layer 1 -- LOS probe:** one `Cast.Ray`, NPC HRP -> target HRP, excluding both
  characters + VFX. No hit = clear path, evaluation over. Kills ~90% of checks.
- **Layer 2 -- geometry classification:** hit `Normal.Y < 0.2` (vertical surface);
  upward ray along the wall face -- clears within normal jump height means
  SimplePath's Jump waypoint already solves it (bail); must exceed jump height and
  sit within `WallRunCheckRange`.
- **Layer 3 -- payoff test:** `D_path / D_straight > tierThreshold` (start ~1.6,
  tunable per Difficulty). D_path = summed gaps of last computed waypoints;
  D_straight = direct distance. High ratio = pathfinder doing an embarrassing lap.
  Pass -> roll `WallRunChance` -> shared `WallChecker` confirms facing/side -> commit.

### Free signals (zero standing cost)

- `Path.Blocked` (SimplePath.luau:228) reroutes into Layer 2/3 instead of the
  default pathetic hop.
- Player **mimicry**: players broadcast `IsWallRunning` as an attribute
  (`Wallrun.lua:159`). Chasing NPC reads it, rolls chance, follows the shortcut.

### Execution phases

1. **NPC-safe refactor** (`Wallrun.lua`, `Movement/init.lua`):
   `typeof(x) == "Instance"` guards before every `identifer:IsA("Player")` call
   (~4 spots -- `Wallrun.lua:151`, `Movement/init.lua:244`, `266`; raw table
   identifers throw today). Extract `WallChecker` into a shared util. NPC entry
   point applies a jump impulse first (SimplePath's `setJumpState` trick) to clear
   the grounded-player gate at `Wallrun.lua:342`.
2. **Wrappers:** fill `npc:WallRun()` / `npc:Climb()` stubs (`npc.lua:391-403`)
   using the refactored module. Server-side LinearVelocity/AlignOrientation is safe
   -- NPCs are always server-owned physics.
3. **Generic combat cancel:** one hook on damage landing -- scan `IsActing`, call
   `InfoTable[key].Stop()` for whichever flag is true (same iteration pattern as
   `Movement:Destroy`, init.lua:546). Every future mechanic inherits cancellation.
4. **Chase wiring (FSM-aware):** Chase state evaluates the funnel as a transition
   condition; SimplePath objects are long-lived per-NPC state created at spawn,
   destroyed at death -- NOT per-state (connection leak otherwise).

### Sequencing & verification

- Luna #2 owns `Wallrun.lua`, `Movement/init.lua`, shared util; `npc.lua` stubs are
  also Luna #2's per Division of Labour. No dependency on FSM internals -- only on
  the Chase state existing to call wrappers.
- Verify: test lane split by a tall wall; SmallFry chases, takes the shortcut,
  resumes pathing post-run. Smack it mid-run: clean cancel, no orphaned
  LinearVelocity, no stuck `IsWallRunning` attribute.

---

## Addendum B -- Pack Tactics: `ActiveGroups` & role-based hunting 

> **Status:** Answers resolved (Aeon 2026-08-21) -- ready for Aeon's final integration sign-off
> **Owner:** Luna #2

### The point

Today every NPC pays full price: nearest-player search + its own
`ComputeAsync` + its own path. In a pack of N that's N identical navmesh queries
for the same target. Instead: **one brain does the math, the pack shares the
answer** -- and they behave like a pack while they're at it (aggressor pressure +
encirclement instead of a conga line).

### Data & API (all in `npc.lua`, additive)

```lua
-- module level, next to CharToNPC
local ActiveGroups = {} :: {[string]: GroupData}

-- GroupData = {
--     Leader: NPC?,            -- currently holds compute duty
--     Aggressor: NPC?,         -- last-hit member; attacks + takes pathfinding
--     Members: {[NPC]: true},
--     TargetPlayer: Model?,    -- shared chase target (nearest player, found once)
--     SharedWaypoints: {PathWaypoint}?,  -- leader's computed route, reused by all
--     LastHitTimes: {[NPC]: number},     -- aggressor election data
-- }

function npc.AssignGroup(self: NPC, Group: string, Role: string) end
-- Role: "Leader" | "Subordinate". If the group has no Leader yet, first member
-- becomes Leader regardless of requested role (a group without a brain is just
-- a queue).
```

Cleanup: `npc:Destroy()` removes the NPC from its group and triggers
re-promotion (below).

### Role dynamics

- **Leader** -- runs the detection funnel + the single `ComputeAsync` per recompute
  tick; writes `SharedWaypoints`. Attacks opportunistically when in range.
- **Subordinates** -- traverse `SharedWaypoints` behind the leader with small
  formation offsets. Zero navmesh work; plain `Humanoid:MoveTo`.
- **Aggressor** (elected) -- the member hit most recently stops following and
  *takes over*: owns pathfinding compute toward the target AND attacks it. Former
  Leader drops back into the follower pool.
- **Flankers** (everyone else while an Aggressor exists) -- orbit the targeted
  player: each flanker gets an angle slot around a fixed radius, alternating
  CW/CCW, moving via tangent-point `MoveTo`. Encirclement with zero computes.

**Key refinement:** SimplePath instances stay per-NPC (MoveTo drives one humanoid),
but the expensive part -- `ComputeAsync` -- is computed once by whoever holds
compute duty (Leader or Aggressor) and stored as `SharedWaypoints` for everyone.
That's where the perf win actually lives.

### Elections, deaths, anti-jank

- **Hit received:** update `LastHitTimes[hitNpc]`; elect Aggressor if none, or if
  challenger wins.
- **Anti-flicker hysteresis:** minimum tenure (~2s, tune later) before an
  Aggressor can be replaced -- otherwise focus fire makes roles strobe.
- **Leader dies:** promote most recent hitter (they've proven engagement).
- **Aggressor dies:** revert to Leader-led follow; flank dissolves.
- **Simultaneous hits:** deterministic tiebreak (character name compare).
- **Target dies/leaves:** group returns members to their base states; keeps
  membership for the next aggro.

### FSM coordination points 

- Roles map cleanly onto states: `Follow` / `Flank` become member-level states;
  Aggressor takeover is a forced transition, not a vote.
- Group brain sits ABOVE individual StateMachines: a thin coordinator mutates
  `GroupData`, then each member's own FSM reacts to its role field. No new shared
  module needed -- `ActiveGroups` is plain data read by brains.
- ThreatTable interplay: Aggressor attacks the *group's* target; personal threat
  from other attackers still flows through the existing defensive-check pipeline.

### Open questions (resolved, Aeon 2026-08-21)

1. **Aggressor tenure** — lasts until another member out‑hits the current aggressor. No fixed timer; the role flips organically based on recent damage.
2. **Max group size** — confirmed at 5. Orbit slots grow crowded past this; beyond 5 the pack tacitly dissolves into a loose swarm.
3. **Leader becomes Aggressor** — **No for now**. The Leader does not auto‑default to Aggressor; the role is earned by being the most recently hit member.
4. **Hit‑sufficient election** — **Yes if hit enough for it to take over the aggressor**. A member who sustains sufficient damage can usurp the current Aggressor. Additionally, the design should eventually include a default Aggressor assignment (deferred to a later pass).
5. **Where it belongs** — the aggression‑roll parameter belongs in `NPC_Info.AIParams` when the system is fully fleshed out; it is already referenced in code comments as the tunable that drives the chance roll. When fleshed out, grouped mobs (e.g., SmallFry packs) would pull these settings from there.


 
## Notes for future 


Also need to make sure that npcs are able to parry multi hits becuase multiple parry inputs would be required for some (AP-Frames would be too short)

> **RESOLVED 2026-10-19 — render distance / rig culling.** The musing below is
> kept for the audit trail. The plan it proposed — client-side `ActiveRigs`
> folder + 1x1x1 placeholder part + "transparency 1" deload — is **dead, do not
> build it.** Roblox `StreamingEnabled` already does the "hide NPCs that are
> too far" job natively, per client, and better (instances are *removed* from
> the client tree, not cosmetically hidden). The "pathfinding math only inside
> 50-80 studs" half is **not** covered by streaming (streaming is client-side
> only) and stays open as a separate manual AI-LOD pass. Full verdict:
> **Update 2026-10-19 — Render distance** at the bottom of this doc. Original
> note follows.

I am thinking would it be possible to reduce the npc model into just just three parts one for the head, torso and HRP on the server and have the cleints load the meshes, tempoaltes, appearance and animations of the npc? Within a render distance of of around 50 -80 studs around the npc --> also while i am here this should also bethe zone that the "Leader"/"Agressor" do their pathfinding math inside as anything outside it doesnt really matter for them --> hence we save on some compute

I left the three parts in on the server becuase last time i checked the requires to have a hummanoid was a head,torso and HRP and the reason why we stil want one on the serve rbecause as of right know our path finding using Humanoid:MoveTo()

All the rigs are R6



Basically the server does all the AI calculations and the clients would handle of the visuals

But the only problem right now is that all the animation work is done on the server for the current build so migration might prove to be diffcult 
but for now lets do it but rather than a stripped rig on the server we keep the full rig and now the only thing the cleint would do is to deload the rig when outside the "render distance" --> however i not even sure if items with 1 as trnasperncy reduce the load --> if not we place a basic 1,1,1 size part in place of the rig with all the info we need such as the rig's name and current health (for when the health reaches 0 we can use the healthchanged signal to delete any unrednered rigs) then we create a new folder in RS called ActiveRigs and place the rigs that are too far to render there only in that client not the server--> since they arent in workspace it should not render (hopefully) 
## Updates Log — 2026-08-30 (Luna + Aeon)

> **Status:** SmallFry reference brain complete, Pack Tactics MVP live, NPC Animate strafe live

### 1. StateMachine — done
- `src/ServerStorage/Modules/AI/StateMachine.lua` (84L) — generic FSM `new/states/Current/TimeInState/Object`, `Update(dt)` returns next state name, `TransitionTo` with Exit→Enter. Debug print `prev -> next` left for Studio testing.

### 2. SmallFry reference brain — BT → FSM
- `src/ServerStorage/Brains/SmallFry.server.lua` (was 91L BT clone, now 385L FSM) — stripped `BehaviorTreeCreator`/`RS.AI_Trees.NasicEnemy_Test`, replaced `Stepped+task.wait()` with `Heartbeat:Connect(dt)→sm:Update(dt)`.
- `InitAI` pulls `NPC_Info.getAIParams(Difficulty)` (Aggro 30, Attack 8, Reaction 0.5, LowHealth 0.25, Retreat 1.5, Block 0.25 / Parry 0.15 / HyprParry 0.03 / Dodge 0.15) + `ThreatTable.Init`.
- States: `Idle` (nearest player within AggroRange → Chase), `Chase` (throttled `SimplePath`, `AttackRange` → Combat, `3s` no target → Idle), `Combat` (ReactionTime cadence `npc:Attack()`, `<LowHealth` → Retreat, `>1.2*AttackRange` → Chase), `Retreat` (`RetreatDuration`, MoveTo away).
- `DefensiveReact` inline in `Chase`+`Combat` throttled to `ReactionTime`: `IntentService.GetIntent(player, nil)` → `Swing` rolls **Parry > Block > Dodge**, skill rolls `HyprParry or Parry`. Checks `IsBlocking` → `Unblock` before `Parry`/`Dodge` (fixed `npc:Parry` wrapper `blocking:true`).
- `SimplePath` long-lived per-NPC (`AgentRadius 3/Height 5`), throttled `>4 studs || >0.5s`, `Visualize=true` (leader spheres `0.3 Neon` green/red/orange), `Destroy` on `Heartbeat` parent check + `Died`.
- `ThreatTable` dead-code typo `Threatzs` fixed, `InitAI` duplicate `ParryChance` tidied.

### 3. Pack Tactics — Addendum B MVP (pack-only)
- `src/ServerStorage/Modules/Objects/npc.lua` — added `GroupData {Leader, Aggressor, Members, TargetPlayer, SharedWaypoints, LastHitTimes, lastAggressorChange}`, `ActiveGroups`, `GetActiveGroups()`, `NotifyHit(group, hitNpc, attackerChar)` (2s anti-flicker, `LastHitTimes` + `Name` tiebreak, `TargetPlayer` only if attacker is player), `AssignGroup(group, role)` (first → Leader+Aggressor immediately, max 5), `GetGroupName()`, `Destroy()` re-promotes Leader (`most recent hitter`) and nulls empty groups, `newGroup(templateName, spawnCFrame)` (unique `GUID` instance, scatters Leader at `spawnCFrame` + Goons on circle).
- `src/ServerStorage/Modules/Dictionaries/NPC_Info.lua` — added `Groups {BanditGroup={Leader="Bandit", Goons="TestNPC", NumberOfGoons=2}}`, `getGroup`/`getAllGroups` types.
- `src/ServerStorage/Modules/HitService.lua` — removed top-level `require(npc)` (cycle `npc→CombatHelper→HitService→npc`), lazy `pcall(require, npc)` inside `NotifyHit`; pack-only friendly fire early `return "FriendlyFire"` if `victimGroup==attackerGroup`; `TargetPlayer` only on player hit.
- `src/ServerStorage/Modules/Combat/CombatHelper.lua:146` — `OverlapParams` now excludes same-group `Character` Models (pack-only, other packs still hit).
- `src/ServerStorage/Brains/SmallFry.server.lua` pack-aware `Chase`/`Combat`: `Leader/Aggressor` does sole `ComputeAsync` + writes `SharedWaypoints`+`TargetPlayer`; `Subordinates` offset `MoveTo(sharedPos+4/-4)`; `Flankers` (`Aggressor~=me`) continuous orbit `radius 14`, `angle = 360/N*(idx-1) + os.clock()*30 * dir(±1)`, throttled `>2 studs || >0.2s`, stable sorted by `Character.Name` (no jitter), throttled debug blue `0.5` part if `_G.DEBUG_PACK_VISUALIZE`.
- `src/ServerScriptService/script.server.lua:6` debug: `pain=npc.new("TestNPC")` + `debugBanditPackMembers=npc.newGroup("BanditGroup", HRP+15)` → `pain:AssignGroup(packGuid, Subordinate)` (4/5), `Start()` all, printed GUID.

### 4. NPC Animate — replaces R6 default Animate
- **Created** `src/ServerStorage/Brains/Animate.server.lua` (195L) — cloned per NPC in `npc.new` (deletes template `Animate` first). Uses `Movement/Animations` (no extra instances).
- `movementObject:UpdateWalkTracks()` on `Equipped/CurrentWeapon/IsLow/InCombat` signals; `Heartbeat: movementObject:WalkCycle()` (server, not `RenderStepped`).
- Range-gated sprint: walk if `dist <= Aggro*0.25` (SmallFry 7.5) else sprint via `Sprinting.NormalToggle`; **flankers walk while orbiting** (`isFlankerForSprint` → `ForceStopAllSprinting`).
- Face-player strafe: `Humanoid.AutoRotate=false` + `AlignOrientation` (`Responsiveness 200`, `MaxTorque 500k`) yaw-only to `targetHRP` (no `CFrame` jam, so `MoveTo` keeps velocity). `WalkLeft/Right` blend works via `VectorToObjectSpace(velocity).X`.

### 5. Type sync
- `src/ServerStorage/Modules/ServerTypes.lua:101` `NPCMethods` added `AssignGroup`, `GetGroupName`; `npc.lua` GroupData exported.

### Verification
- `selene 0 errors`, `rojo build 0`, `.rbxl` builds. Studio: spawn pack, single `ComputeAsync`, orbit at `14` facing you with strafe, no same-pack brawl, sprint outside `7.5` / walk inside.

## Audit 2026-09-03 — What the doc claims vs what the repo actually does

> **Auditor:** Luna (code) + Aeon (decisions)
> **Scope:** `StateMachine.lua`, `SmallFry.server.lua`, `npc.lua`, `NPC_Info.lua`, `HitService.lua`, `CombatHelper.lua`, `IntentService.lua`, `ThreatTable.lua`, `Helpful.lua`, all `Brains/*`, `BehaviorTreeCreator/`, git status

### Verdict: SmallFry FSM is real and good; everything else is still BTree-era debt with free parries papering over a reaction gap

#### 1. What the doc gets right (confirmed in repo)

| Claim | File:Line | Status |
|-------|-----------|--------|
| `StateMachine.lua` generic FSM (84L, `new`/`Update`/`TransitionTo`, `TimeInState`, debug `print`) | `src/ServerStorage/Modules/AI/StateMachine.lua:1-84` | Done, untracked `??` but present, API matches §1 |
| SmallFry reference brain (Idle/Chase/Combat/Retreat, `Heartbeat->sm:Update`, `InitAI` from `NPC_Info.AIParams`, ThreatTable fallback) | `src/ServerStorage/Brains/SmallFry.server.lua:1-408` | Done, 385L per log -> actually 408L now, matches §2 |
| Throttle wins: path `>4 studs || >0.5s`, defensive throttle, long-lived `SimplePath` per NPC, `Destroy` on Died/Heartbeat parent check | `SmallFry:94-102,292-298,399-407` | Done |
| `ThreatTable` dead-code typo `Threatzs` + duplicate `ParryChance` in `InitAI` | `src/ServerStorage/Modules/AI/ThreatTable.lua:91-96`, `SmallFry:80-85` | Fixed (no typo found, `Reset` is clean) |
| Pack Tactics MVP (Addendum B): `ActiveGroups`, `NotifyHit` w/ 2s anti-flicker + name tiebreak, `AssignGroup` max 5, `newGroup` GUID scatter, lazy `require(npc)` to break cycle, pack-only friendly fire + OverlapParams exclude | `src/ServerStorage/Modules/Objects/npc.lua:74-365`, `HitService.lua:114-155`, `CombatHelper.lua:145-159`, `NPC_Info.lua:219-225`, `CombatData.lua:13` | Done, matches Updates Log 2026-08-30 §3 |
| NPC Animate strafe (walks `<= Aggro*0.25`, flankers force-walk, `AlignOrientation` yaw) | `src/ServerStorage/Brains/Animate.server.lua` `??` untracked | Done but **untracked** — `git status` shows `??` not `M`, so doc overstates "created+verified" — it exists, just not committed |
| SimplePath wired into Chase, Visualize=true | `SmallFry:94,102` | Done |

#### 2. What the doc claims is done but isn't (or has drifted)

| Claim | Reality | Impact |
|-------|---------|--------|
| § Deletions: `src/ReplicatedStorage/BehaviorTreeCreator/` — entire folder | **Still exists**: `src/ReplicatedStorage/BehaviorTreeCreator/init.luau` + `Dependencies/BehaviorTree5.luau` present, `git status` clean (tracked) | Place-file blob still in Rojo source; old brains still `require(RS.BehaviorTreeCreator)` |
| Work order 5-6: Port `MiniBoss, Elite, SuperEnemy, Bosses` to FSM | **Not ported**: `Elite.server.lua:18` still `BehaviourTreeCreator:_createTree(RS.AI_Trees.BasicEnemy)` + `RunService.Stepped:Connect(Update)` with `task.wait()` inside (the exact anti-pattern the doc bans). Same for `MiniBoss`, `SuperEnemy`, `Bosses/*`. Only `SmallFry` is FSM. | Two AI architectures live side-by-side; tuning `NPC_Info.AIParams` for Elite/Boss has no FSM to consume it on those brains |
| `SkillInfo.NPCs` kits drive attack choice | `src/ServerStorage/Modules/Dictionaries/SkillInfo.lua` — `NPCs` section still commented out / empty; Combat state just does `npc:Attack()` on `ReactionTime` cadence, no kit | No per-mob kit variance |
| Doc §3: "intent values in play: None/Swing/Block/Parry/RevengeCounter/Blink/LightSkill/HeavySkill/SlashStorm" | `CombatHelper.CancelAttack:251` sets `Intent` to `None` on feint, not a distinct `Feint` value. Skills set raw name *or* Light/Heavy depending on caller — inconsistent. | Feint is invisible to FSM (see §4) |

#### 3. New findings from 2026-09-03 deep dives (FSM vs HitService vs Feints)

These were not in the original plan but are now load-bearing for "actually using our legs *and brains*":

**A. FSM cannot react on time — HitService hands out free parries**

*   `SmallFry.DefensiveReact:123-126` throttles to `ReactionTime` (`SmallFry 0.5s`, `MiniBoss 0.35s`, `Elite 0.2s`, `Boss 0.15s` — `NPC_Info.lua:156-216`). Hitbox lifetime is `HitStart->HitEnd` (~0.1-0.2s windup + `SwingReset 0.08-0.25s` per `WeaponStats.lua`). Poll interval > hit window, so ~60-80% of `Swing` intents are missed (`now - lastDefenseCheck < 0.5` bails before `IntentService.GetIntent(player, nil)` at `SmallFry:132`).
*   `HitService.Normal_Hitbox:99-112` compensates *outside* the FSM: if defender `not Swing and not Attacking`, roll `HyprParryChance (0.03 SmallFry -> 0.12 SuperEnemy)` / `ParryChance (0.15 -> 0.5)` with no facing/stamina/FSM-state check. Most "smart" NPC parries observed in playtests are this RNG, not `DefensiveReact` calling `npc:Parry()` (`SmallFry:141`).
*   `Helpful.CheckForStatus:237-243` + `BlockModule:23-24` compounds with player-side free parry `APFrames 0.3s + 0.18s chain` — zero-input parry after one success, no `CheckInFront`. Doc correctly left AP as intentional (Aeon 2026-09-03 #2: "AP is intentional dont worry"), but NPC-side RNG is *not* intentional per Aeon #1 ("Yes just a little").
*   Decision locked 2026-09-03: keep AP as-is, keep *tiny* NPC RNG (reduce `SmallFry Parry 0.15 -> ~0.08`, `Hypr 0.03 -> 0.02`), delete `HitService:99-112` RNG block or gate to `sm.Current=="Combat" && dist < 1.2*AttackRange`. RNG belongs in FSM roll, not HitService injection. Verified with Aeon: #1 little RNG yes, #2 AP intentional, #3 yes to interrupt states.

**B. Feints hard-counter the current FSM (no Feint awareness)**

*   Feint window is windup-only: `CombatHelper:FeintFlags` only `true` after `HitStart` (`178`); `CancelAttack:233` bails `if FeintFlags or Swing==false then return` — so you can only cancel *before* hitbox exists (`226-251` refunds stamina, `SetIntent("None")`, destroys VFX).
*   Timeline split: **Fast feint (<0.5s)** — `Swing -> None` between two `DefensiveReact` polls, FSM sees `None`, does nothing (wasted feint). **Slow feint (>0.5s)** — FSM already fired `pcall(npc:Parry()):141` / `Block():144` / `Dodge():150` as fire-and-forget before you cancelled. `Chase:201` and `Combat:319` ignore the `DefensiveReact` return value, so FSM doesn't transition — NPC whiffs a full `Parrying.lua:33` anim (`1.2s Reg CD, 2s Hypr window`) while `lastDefenseCheck` is on cooldown, giving a free punish window, but `ParryChance` doesn't adapt. Next identical `Swing` rolls the same odds.
*   Flankers (`SmallFry:235,328` `Aggressor~=me` orbit `r=14, 30°/s`) call `DefensiveReact` first but then `return nil` after `MoveTo(flankPos)` — whiff is less punishable because they're already orbiting, not hugging.
*   Scan is `for _, playerInstance in Players:GetPlayers()` within `30` studs (`127-131`), not `obj.Target` — you can feint on player A to bait NPC fighting player B.
*   No `Baited`/`Feinted` state, no memory counter, no `ParryChance` decay — doc never covered this. Other session's correct fix: `CancelAttack` sets `Intent="Feint"` for `0.35s` then `None`; `DefensiveReact` returns `"Baited"` -> FSM transitions to `Baited` (hesitate `0.6s`, halve `ParryChance` for `2s`).

**C. FSM has no interrupt states (fire-and-forget)**

*   `Combat:359-366` does `pcall(npc:Attack())` on `ReactionTime` cadence even if `DefensiveReact` just triggered a parry. `Parrying.lua:38` + `BlockModule:389` set `Parrying/IsBlocking/Stunned` attributes, but `StateMachine.Current` stays `Combat`/`Chase`. Need explicit `Parrying/Blocking/Dodging/Baited` states with `Enter: npc:Verb()` / `Update: if not GetAttribute("Parrying") then return "Combat"` / `Exit` cleanup — Aeon approved 2026-09-03 #3 yes.
*   Verified blocked by `HelpfullModule.CheckForAttributes` guards in `npc:Block/Unblock/Parry:468-516`, plus `IsTransforming` gate — states must respect those, otherwise `TransitionTo` will hit `assert` on failed verb.

**D. Doc hygiene**

*   Status header said "Approved plan, execution starting" since 2026-08-21 — stale after 2026-08-30 log; now bumped to "Partially executed — audited 2026-09-03".
*   `Movement Plan — Ground Bounce and Roll` overlap? No, separate. `Addendum A` (wallrun chase-shortcut) is approved but **no code yet** — wallrun wrappers `npc:Climb/WallRun:546-558` are still stubs, funnel not wired into Chase `as transition condition`. Keep as approved TODO.
*   `Notes for future` at doc bottom (AP multihit, 3-part NPC render distance 50-80 studs, full-rig keep + client deload via `ActiveRigs`) — **updated 2026-10-19**: the render-distance half is now settled. `StreamingEnabled` does the culling natively; the `ActiveRigs` + 1x1x1 + transparency-1 plan is **dead** (the "1 transparency reduces load" question is answered: no). Only the server-side AI-LOD half (pathfinding math only within 50-80 studs) remains open, and it is a manual pass, not a streaming feature. See **Update 2026-10-19 — Render distance** at the bottom.

### Revised Work Order (post-audit, 2026-09-03)

1.  [x] `StateMachine.lua` — generic FSM module
2.  [x] Rewrite `SmallFry.server.lua` as reference brain
3.  [x] Wire SimplePath into Chase
4.  [x] Verify in Studio — **partial**: pack tactics + Animate verified, but FSM reaction vs free parry not measured
5.  [ ] **Audit fix — delete or gate `HitService:99-112` RNG injection** (Aeon #1 little RNG only in FSM)
6.  [ ] **Add Feint intent + Baited/memory** (`CombatHelper.CancelAttack -> "Feint" 0.35s`, `DefensiveReact` Baited path, `memory.feintsSeen` decay)
7.  [ ] **Add interrupt states** `Parrying/Blocking/Dodging/Baited` to `SmallFry` (and later all FSM brains) — respect `IsTransforming` + `CheckForAttributes` guards, confirm `ClientTypes.lua: NPCMethods` / `ServerTypes.lua` type sync per project convention
8.  [ ] **Make DefensiveReact target-aware + event-driven** (subscribe to `Intent` change or `HitStart`, keep `ReactionTime` as *execution delay* via `task.delay`, not poll throttle; scan `obj.Target` not all players within 30)
9.  [ ] Port remaining brains: `MiniBoss, Elite, SuperEnemy, Bosses/*` to FSM (drop `BehaviorTreeCreator` requires, replace `Stepped+task.wait()` with `Heartbeat: sm:Update(dt)`)
10. [ ] Fill `SkillInfo.NPCs` kits; drive Combat-state attack choice from kit
11. [ ] Delete `ReplicatedStorage/BehaviorTreeCreator/` + place-file `AI_Trees` folders (Aeon Studio side, Rojo can't)
12. [ ] Addendum A wallrun chase-shortcut + Addendum B default Aggressor assignment (both deferred, approved but unwired)
13. [ ] ThreatTable tuning + **AI-LOD spike** (render-distance culling: the client half is now just "enable `StreamingEnabled` + `ModelStreamingMode = Atomic`", Studio-side; the server half — distance-gated FSM ticks / `SimplePath` recompute / defensive work — is a manual pass. See Update 2026-10-19)

### Risks if not addressed

*   Two AI runtimes (`StateMachine` + `BehaviorTree5`) shipping together doubles brain bug surface and makes `NPC_Info.AIParams` tuning split-brained.
*   Without gating the HitService RNG, every `ReactionTime` buff is placebo — observed parry rate won't move.
*   Without Feint/Baited, feint gameplay is a coin-flip (poll timing) not a mind-game; good players can't learn the NPC and NPC can't learn the player.

## Update 2026-09-03 — SmallFry tuning + Hypr clarification

> **Decisions locked with Aeon (2026-09-03):**
> 1. SmallFry buff: **options 2 + 3** — faster reaction / more defensive + more aggressive / less cowardly. No health/damage bump.
> 2. HyprParry: **done ages ago, leave as-is** — no new Hypr work in this plan. `HyprChance` stays per current `Parrying.lua` CDN logic.

### SmallFry buff — approved numbers (to be applied to `NPC_Info.lua:156`)

| Stat | Before | After | Rationale |
|------|--------|-------|-----------|
| `ReactionTime` | `0.5` | **`0.40`** | Still slowest tier (`MiniBoss 0.35 < Elite 0.2 < Boss 0.15`) but now as *execution delay* (`task.delay(0.40, roll)`) not poll throttle, so it actually lands before `HitStart` (~0.15s). `0.35` would erase gap to MiniBoss. |
| `BlockChance` | `0.25` | **`0.32`** | Compensates for deleting `HitService:99-112` free RNG; keeps `SmallFry < MiniBoss 0.40`. |
| `ParryChance` | `0.15` | **`0.20`** | Same — little RNG flavor (Aeon #1) now in FSM only. |
| `HyprParryChance` | `0.03` | **`0.03`** (unchanged) | Hypr done, leave per Aeon. No bump. |
| `DodgeChance` | `0.15` | **`0.18`** | Touch up so defense mix isn't just block/parry. |
| `AggroRange` | `30` | **`36`** | More aggressive acquisition; `30/40/50/60` ladder -> `36` still < MiniBoss `40`. |
| `AttackRange` | `8` | **`10`** | Matches MiniBoss `10`; hysteresis `1.2*10=12` keeps him in `Combat` longer vs kiting. |
| `LowHealthThreshold` | `0.25` | **`0.18`** | Less cowardly — retreat at 18% not 25%, more time pressuring in Combat. Boss `0.4` never retreats, hierarchy intact. |
| `RetreatDuration` | `1.5` | **`1.0`** | Short hop away `16` (`SmallFry:376`), not a 1.5s vacation. |

*Not touched:* `Health`/`STAT_POINTS` (10k / 100k), `Groups BanditGroup 2 goons`, flank `r=14, 30°/s`, `APFrames 0.3+0.18` (intentional), `SkillInfo.NPCs` kits.

**Sequencing note:** apply this tune *with* audit steps 5 + 8 (delete `HitService` free RNG + make `DefensiveReact` event-driven). Buffing before deleting the free roll double-buffs observed rate and you'll nerf incorrectly.

### Hypr clarification

HyprParry pipeline (`Parrying.lua:72` 2s CDN decides `HyprParry=true` + `BlockModule.HyprParrying` hitstop/revenge) and its current use vs heavy skills is considered **done** per Aeon 2026-09-03. Earlier analysis that `HyprChance` + `ParryChance` both call `npc:Parry()` (so `HyprChance` = extra skill parry chance) is accurate to current code but **out of scope** for this update. No changes to `DefensiveReact` Hypr vs Parry split, `IntentService` intent age, or `npc:HyprParry` verb are planned in this revision. If revisit, see prior draft (2026-09-03 Option A/B/C) archived in conversation.

### Revised Work Order (post-update, 2026-09-03)

Items 1-4 remain [x] done; remaining order now:

5. [ ] **SmallFry buff** — apply table above to `NPC_Info.lua:156` + keep `ServerTypes.AI_info` in sync (auto via `typeof`).
6. [ ] **Audit fix — delete or gate `HitService:99-112` RNG injection** (little RNG only in FSM).
7. [ ] **Add Feint intent + Baited/memory** (`CombatHelper.CancelAttack -> "Feint" 0.35s`, `DefensiveReact` Baited path, `memory.feintsSeen` decay).
8. [ ] **Add interrupt states** `Parrying/Blocking/Dodging/Baited` to `SmallFry` (and later all FSM brains) — respect `IsTransforming` + `CheckForAttributes`, type sync `ClientTypes NPCMethods` / `ServerTypes`.
9. [ ] **Make DefensiveReact target-aware + event-driven** (subscribe to `Intent` change, `ReactionTime` as execution delay via `task.delay`, scan `obj.Target` not all Players within 30).
10. [ ] Port remaining brains: `MiniBoss, Elite, SuperEnemy, Bosses/*` to FSM.
11. [ ] Fill `SkillInfo.NPCs` kits; drive Combat-state attack choice from kit.
12. [ ] Delete `ReplicatedStorage/BehaviorTreeCreator/` + place-file `AI_Trees` folders (Aeon Studio side).
13. [ ] Addendum A wallrun chase-shortcut + Addendum B default Aggressor assignment (deferred, approved but unwired).
14. [ ] ThreatTable tuning + render-distance culling spike (notes-for-future).

## Update 2026-09-03 (later) — Event-driven 0.2215, HitService delete, Feint/Baited, Solo debug, A+B suppress/cancel

> **Executed 2026-09-03:** SmallFry buff applied (`Aggro 36, Attack 10, Reaction 0.2215, LowHealth 0.18, Retreat 1.0, Block 0.32, Parry 0.20, Dodge 0.18, Hypr 0.03` — `0.2215` per Aeon "trust the numbers"), stamina gated to players (`Helpful.lua:341 if not plr then return false`), HitService free RNG deleted (`HitService.lua:99-112` + dead `DEF_AIObj`), Feint made visible (`CombatHelper CancelAttack -> "Feint" 0.35s delay revert`), SmallFry memory (`feintsSeen/lastFeintTick/baitedUntil`) + `Baited (0.6s hesitate)` / `Parrying` interrupt states, DefensiveReact target-aware (`obj.Target` first, then nearby) with `effectiveParry *=0.5` while baited and 5s decay.

> **Newly executed 2026-09-03 (event-driven A 0.2215):** 
> *IntentService.lua* added `IntentChanged: BindableEvent` + `IntentTick` fired on every `SetIntent` (only Instances/strings — `npc` table is cyclic, so not passed, fix for `tables cannot be cyclic` at IntentService:34). 
> *SmallFry.server.lua* switched from poll (`now - lastDefenseCheck < ReactionTime`) to **event-driven A**: `IntentChanged.Event:Connect` per NPC, `task.delay(ReactionTime)` human delay (`0.2215` for SmallFry, `0.35/0.2/0.15` for other tiers), `pendingReact` anti-stack, `lastBaitedAt` debounce `0.8s`, `Chase`/`Combat` `DefensiveReact` polls removed (subscription does `TransitionTo`), `Object._intentConn` + `_sm` stored, cleanup on `Heartbeat`/`Died` disconnects, `empty if` baited placeholder removed.

> **Debug solo (Aeon request):** `src/ServerScriptService/script.server.lua` pack disabled — `newGroup` commented, solo `TestNPC` only, `DEBUG solo` print, `_G.DEBUG_PACK_VISUALIZE = false` (was `true`).

> **Next (A+B "if I hit them first" fix) — executed 2026-09-03:** 
> * **A — Suppress attack into Swing:** `SmallFry Combat:468` early `if Object._pendingReact or sm.Current=="Baited"/"Parrying" then return nil end` (hotfixed 2026-09-03 from unconditional `Swing/Feint` check which froze him for whole `Swing` duration). Now only suppresses while `0.2215` `pendingReact` window or already reacting, not whole `Swing` Intent lifetime.
> * **B — Cancel windup to parry:** added `npc:CancelAttack()` at `npc.lua:412` (`if Swing==false then return; CombatHelper.CancelAttack`), type sync `ServerTypes.lua:113` `CancelAttack` (ClientTypes has no NPCMethods), `DefensiveReact` now `if npcChar Attacking/Swing then pcall(CancelAttack) end` before `Parry` for both `Swing` and skill branches (windup-only via `FeintFlags` guard).
> * Fixes for `tables cannot be cyclic` (IntentService Fire self), `BlockChance 0.35->0.32` typo, self-trigger loop (`changedChar==char` + `GetPlayerFromCharacter` filter), `Block` permanent freeze (auto-unblock `0.8s`), and pendingReact scope (`Object._pendingReact`).

> **Parry > Block flip (Aeon 2026-09-03):** `NPC_Info.lua:155` flipped every tier to `Parry > Block` (was `Block > Parry`): `SmallFry 0.20/0.32 -> 0.32/0.20`, `MiniBoss 0.25/0.40 -> 0.40/0.25`, `Elite 0.40/0.60 -> 0.60/0.40`, `Super 0.50/0.70 -> 0.70/0.50`, `Boss 0.40/0.60 -> 0.60/0.40`. Effective `Block` now `(1-Parry)*Block`.

> **Shutdown after couple M1 trans — root caused 2026-09-03 15:01 log:** `Combat->Parrying` at `10.004` then frozen — `Parrying.lua:75` `HyprParry=true` (`true true`) but `HyprParryOver` marker missing in new `TryParry` anim (Aeon: "forgot to update the animation to have the hyprOver flag"), so `Parrying` state's `if HyprParry or Parrying then stay` never cleared. **Decision:** no code failsafe added per Aeon ("nah its fine") — fix is Studio-side add `HyprParryOver` + `ParryOver` markers to `Blocking.TryParry` anim. Log confirms `HitLanded` while in `Parrying` should have been `Hypr-Parried`.

> **Status after this update (mostly done):** `NPC_Info` `0.2215` + `Parry>Block` + stamina gate + HitService delete + Feint `0.35` + `Baited 0.6`/`Parrying` + target-aware `effectiveParry*0.5` + event-driven `0.2215` + self-filter + auto-unblock + `CancelAttack` + hotfixed suppress are **done and verified (selene 0, solo debug)**. Freeze was animation markers, not logic.

## Update 2026-09-03 (final) — Progress and Next Action

> **Progress (what's actually in repo now):**
> * **Done & live:** `StateMachine.lua` FSM, `SmallFry` reference brain (Idle/Chase/Combat/Retreat/Baited/Parrying), `IntentService` event, `Helpful` stamina gate, `HitService` free RNG deleted, `Feint` intent, `Baited` memory, `Parrying` interrupt, solo `script.server.lua`, `Parry>Block` tuning.
> * **Verified:** `selene 0` on touched files, `IntentService:34` cyclic fixed, `Combat` suppress hotfixed to `pendingReact` only, `Block` auto-unblock `0.8`.
> * **Known gap (Studio):** `TryParry` `HyprParryOver`/`ParryOver` markers missing — add in Studio to unfreeze `Parrying` (no code fallback per Aeon decision).

> **Next action when done (when you return from Studio/debug):**
> 1. **Studio:** Add `HyprParryOver` + `ParryOver` markers to `TryParry` anim, re-test solo `TestNPC` `M1` `Swing` -> `Parrying` -> `Combat` cycle (log should show `Parrying -> Combat` after `~0.6s`, not frozen). Confirm `HyprParry` `0.03` vs `Parry` `0.32` feel.
> 2. **Re-enable pack:** uncomment `script.server.lua:9` `newGroup("BanditGroup")` + `_G.DEBUG_PACK_VISUALIZE = true`, spawn `4/5` pack, confirm `SharedWaypoints` single `ComputeAsync` + `orbit 14` + `Baited` still works with `Aggressor` logic.
> 3. **Port other brains:** clone `SmallFry` FSM to `MiniBoss, Elite, SuperEnemy, Bosses/*` (drop `BehaviorTreeCreator`, `Stepped+task.wait`, replace `Heartbeat->sm:Update`), keep tier `Reaction 0.35/0.2/0.15/0.15` distinct. This removes the two-AI-runtime debt noted in Audit 2026-09-03.
> 4. **Delete BTree debt:** `src/ReplicatedStorage/BehaviorTreeCreator/` + place-file `AI_Trees` folders (Aeon Studio side, Rojo can't).
> 5. **Fill `SkillInfo.NPCs` kits** to drive `Combat` attack choice, then tune `NPC_Info` `Parry>Block` numbers from playtest (Aeon tuning authority).
> 6. **Optional:** if `TryParry` markers keep getting forgotten, add code failsafe `task.delay 0.6` clear `HyprParry` + `Parrying` `Update` timeout `1.5s` (currently rejected, but keep in back pocket).
> 7. **Then:** Addendum A wallrun chase-shortcut + Addendum B default Aggressor assignment (both approved, deferred) and ThreatTable/render-distance culling from Notes for future.

## Update 2026-10-07 — Boss phases are separate entities

> **Decision (Aeon):** boss phases will use entirely different entities — each
> phase is its own NPC entry/brain, not an in-place `Phase2` transform of the
> same character.

### What this supersedes

- § Architecture-2 `PhaseTransition` row and §5 Phase Transition, **for Boss
  brains only** (banners added above, original text kept for the audit trail).
- Any work-order item about wiring `PhaseTransition` / `npc:Phase2()` into
  bosses (Revised Work Order items 7, 9-portion, and the 2026-09-03 "Next
  action" item 3's boss portion).
- The "Boss skips Retreat (`RetreatDuration = 0`)" framing stays true, but the
  "returns to Combat upgraded" lifecycle does not apply to bosses anymore —
  there is no return, there is a replacement.

### What stays (do not delete)

- `npc:Phase2()`, the `IsTransforming` attribute gate, and ModeModule
  transform anims stay live until the MiniBoss second-wind decision lands.
  No code deletion follows from this doc decision alone.
- `IsTransforming` remains a general guard (parry/verbs/movement respect it)
  regardless of who uses transforms.
- Parry-demon wiring (2026-10-07 shared `DefensiveReact`) is unaffected:
  each phase entity runs its own brain, subscribes its own reactor, reads its
  own tier chances. Per-phase demon tuning falls out for free via `AIParams`.

### Open mechanics (Aeon to decide, in rough build order)

1. **Trigger + watcher:** HP threshold on the old entity — who watches it, and
   where (brain `Combat` update, `HealthChanged` signal, or a phase director)?
2. **Swap mechanics:** despawn + spawn vs seamless replace at the same CFrame?
   Seamless needs spawn-protection Iframes so the swap frame isn't a free hit.
3. **Continuity:** fresh HP bar per phase or carryover %? ThreatTable + group
   roles (Leader/Aggressor) transfer or reset? Buffs/talents reset?
4. **Client bridge:** transform-flash VFX to mask the pop (HyprVfx-style
   cinematic is overkill; a `Highlight` + `EmitEffect` burst should cover it).
5. **Data shape:** separate `NPC_Info` entries per phase (own Difficulty tier →
   own `AIParams`) vs one entry with per-phase overlays? Separate entries is
   the current recommendation — no overlay machinery to build.
6. **MiniBoss:** keep in-place `Phase2` second-wind, or follow bosses to split
   entities? Default: keep until Aeon says.

### Test consequences

- Test Log group for boss phases needs new entries when the first phased boss
  lands: swap timing, continuity answers, no stuck `InDialogue`-style flags on
  the corpse entity, StatesViewer follows the new entity.
- StatesViewer needs nothing: new entity = new billboard automatically.

## Update 2026-10-10 — Re-audit + combat face-lock plan (SmallFry only)

> **Auditor:** Luna (code) + Aeon (decisions)
> **Scope:** `Brains/*`, `Modules/AI/*`, `Modules/Combat/DefensiveReact.lua`,
> `Modules/Combat/IntentService.lua`, `Modules/Combat/CombatHelper.lua:36-282`,
> `Modules/HitService.lua:45-159`, `Modules/Dictionaries/NPC_Info.lua:143-200`,
> `Modules/Dictionaries/SkillInfo.lua:113-121`, `Brains/Animate.server.lua`

### 1. What changed since 2026-10-07 (confirmed in repo)

- `BehaviorTreeCreator/` is gone from Rojo source (`**/*Behavior*` glob =
  nothing). Deletions § half-done — but in the wrong order (see §2).
- `DefensiveReact.lua` (206L) is real: `Evaluate` / `React`, skill-entry reads
  (`CanParry` / `CanHyprParry` / `HitType`), Multi re-roll loop (0.4s cadence,
  5s cap), baited 0.5x parry cut. SmallFry uses it via adapter.
- Parry-demon dice wired into `Elite` / `MiniBoss` / `SuperEnemy` (event-driven
  `IntentChanged` block at each file bottom). "All brains wired" is true for
  the dice only, not the FSM.
- `HitService` free RNG stays deleted — `Normal_Hitbox` goes straight to
  `CheckForStatus`, no injected roll.

### 2. Where the doc was lying (corrected)

| Claim | Reality | Impact |
|-------|---------|--------|
| Elite / MiniBoss / SuperEnemy are BTree-era legacy | **Crash-era:** each still `require(RS.BehaviorTreeCreator)` + `RS.AI_Trees.BasicEnemy` + `Stepped:Connect(Update)` with `task.wait()` inside, but the required module no longer exists | They error on spawn, not just "unported". Port or stub before any playtest with them |
| `Bosses/` brains pending port | **`Brains/Bosses/` exists (Asmondaios, Lunara, Lunaris, Naill) but same shape as Elite: BTree require + demon dice, no FSM** (correction 2026-10-10: earlier audit wrongly said no folder — glob missed the subdir) | 2026-10-07 separate-entities decision has zero new-entity code yet — expected, now stated |
| `NPC_Info` locked tune (SmallFry `Reaction 0.2215, Parry 0.32 / Block 0.20, Hypr 0.03`) | **Drifted, intentional:** SmallFry `0.17 / 0.55 / 0.30 / 0.08`, Elite `0.17 / 0.75`, Super `0.13 / 0.85`, Boss `0.13 / 0.80` | Aeon 2026-10-10: "thats just hypr buffing the parries". Doc no longer the tune authority — `NPC_Info.lua` is. Do not "fix" back without Aeon sign-off |
| `SkillInfo.NPCs` kits drive attack choice | Still commented out (`SkillInfo.lua:113-121`). Combat is `npc:Attack()` on cadence everywhere | No per-mob kit variance, unchanged |
| Addendum A / B progress | `npc:Climb()` / `npc:WallRun()` still stubs; default Aggressor not in | Still deferred, unchanged |

### 3. NPC miss root cause (Aeon report 2026-10-10: "tendency to miss")

- `CombatHelper.Attack` (M1 path, lines 36-282) does **zero facing**: hitbox
  spawns at `HitBoxes[Identifier].CFrame = HRP` (line 184). Only the Revenge
  path does `CFrame.lookAt` (line 428).
- In `Combat` state SmallFry stands still, so `Humanoid.AutoRotate` has no
  movement direction to follow. Strafing players walk out of the frontal box.
- Defensive side too: `Helpful.CheckInFront` gates blocks on defender HRP
  `LookVector` 90° cone — unfaced NPCs also fail blocks they rolled fairly.

### 4. Decision: combat face-lock via AlignOrientation (SmallFry only)

> **Aeon 2026-10-10:** (1) SmallFry only as usual, (2) Align only, no
> `CFrame.lookAt` snap at HitStart, (3) parry drift stays.

- **Yes, AlignOrientation is the right tool** — proven by the flank lock in
  `Animate.server.lua:98-166` (yaw-only, `OneAttachment`,
  `RigidityEnabled false`, `Responsiveness 200`, `MaxTorque 500k`,
  `MaxAngularVelocity inf`, `AutoRotate = false` while locked). It steers
  without jamming `MoveTo` velocity, unlike per-frame CFrame writes.
- **Owner = `Animate.server.lua`, not the brain.** One Heartbeat loop already
  runs there; it reads `AIObject.Target` + `AIObject._sm.Current`. Brain stays
  untouched (SmallFry already exposes both). Rejected: brain-owned
  Enter/Exit facing (fires once, target moves every frame) and HitStart snap
  (Aeon veto — smooth Align only).
- **Behaviour:** `Combat` / `Parrying` + live target with HRP + not
  `IsTransforming` → `AutoRotate = false`, ensure `CombatAlign`, write
  yaw-only rotation when >0.5 studs apart. `Idle` / `Chase` / `Retreat` /
  `Baited`, dead target, `IsTransforming`, or death → destroy combat
  constraint, restore `AutoRotate = true` (unless flank lock still holds it).
  Separate `CombatAttachment` / `CombatAlign` instances so flank + combat never
  destroy each other; if flank lock active, combat lock skips (already facing).
  Skip while `MovementObj.IsActing` wallrun/slide flags (Addendum A future).
- **Files:** `Brains/Animate.server.lua` (new combat lock next to flank lock),
  `Brains/SmallFry.server.lua` (no logic change expected — exposes
  `_sm` + `Target` already). `NPC_Info` untouched per Aeon.
- **Verify:** `selene` + `rojo build`; Studio solo TestNPC strafe-orbit at
  ~8 studs in Combat (HRP yaw tracks, M1s land); kill mid-Combat (no orphaned
  `CombatAlign` under HRP); Chase sprint gating (`Aggro*0.25`) unchanged.

## Update 2026-10-10 (later) — revenge answers + parry-cancel punish (built)

> **Scope:** SmallFry-only brains; shared combat modules (additive). `NPC_Info` untouched.
> **Verify:** `selene 0 errors` on touched files, `rojo build` clean.

- `DefensiveReact.lua` — new `RevengeCounter` branch in `Evaluate`: revenge
  isn't a skill entry so no `SkillInfo` read; hypr-weighted by design (Hypr
  roll, then baited `effectiveParry`, then Block > Dodge cascade like Swing).
- `SmallFry.server.lua` — subscriber allow-list += `RevengeCounter`; Combat
  Update revenge fast-path (top, before `pendingReact` suppress): `CanRevenge`
  → immediate `npc:Attack()` (auto-becomes `RevengeCounter`), bypassing
  `nextAttackTime` cadence so the 1.2s window doesn't rot. `IsTransforming` respected.
- `Parrying.lua` — new `ClearParryState(char, npc)`: stops TryParry track,
  clears `Parrying`/`HyprParry`/`Stunned`, nils both CDs (chain-parry
  preserved), removes `parry` slow (NPCs), `ResetMobility`, `HoldingBlock`
  re-block. Explicit — no reliance on TryParry `.Ended` firing after manual
  `Stop()`. `.Ended` stays as whiff backstop.
- `BlockModule.lua` — lazy `clearParryState` (cycle-safe, same pattern as npc
  lazy require) called in all three success paths: reg `Parrying`,
  `APParrying`, `HyprParrying` (post-unanchor, `Hypr_Recover` flavor still
  plays until cancelled). Known wart left alone: `HyprParrying` receives
  `hitPos` in its `npc` slot (pre-existing arg shift), so NPC-defender CD keys
  junk-key there — fail-open, no crash, flagged not fixed.
- `CombatHelper.Attack` — post-guard punish-cancel: accepted swing runs the
  clearer (flavor dies, refused swings keep their window). `stopAnims` below
  already kills the `ParryLanded` track.
- `Skills_Manger.server.lua` — same post-guard cancel for skills (gains
  `stopAnims`, which skills lacked) + clearer. Player-only path, `nil` npc safe.
- Not built: combat face-lock (plan approved, pending), `NPC_Info` retune
  (Hypr's domain), client VFX/Highlight/shake (fire-and-forget, uncancelable).
- Studio checks for Aeon: parrier `Stunned` false within a frame of success
  (reg/AP/hypr); frame-1 M1 and Z punish kill `ParryLanded`; whiff lockouts
  unchanged; solo TestNPC revenge fires inside window.

## Update 2026-10-10 (later) — inverted parry dice, roll-to-whiff (built)

> **Decision (Aeon):** NPCs parry by default and roll a small WHIFF chance, so
> players must use rushdown pressure and/or feints. Whiffed parries still fall
> back to Block/Dodge (never stand frozen). Fatigue model approved as tabled.
> Tier-scaled base approved.
> **Scope:** SmallFry brains plumbed; shared dice serves every brain.
> **Verify:** `selene 0 errors` on touched files, `rojo build` clean.

- `DefensiveReact.lua` — `Chances` += optional `WhiffBase` (nil-safe default
  `0.10`, so unported brains keep working); `Reactor` += `ParryStamps`.
  Knobs: `WHIFF_FATIGUE 0.12` / `FATIGUE_WINDOW 4s` (stamps age out
  independently, no cliff) / `WHIFF_CAP 0.55` / `FEINT_WHIFF 0.10` (existing
  5s feint decay) / `MAX_STAMPS 8`. `attemptParry` stamps successes;
  `currentWhiff()` = base + fatigue + feint-shake, capped, prunes every roll.
  Swing + Revenge branches: whiff → today's Block/Dodge fallback, else
  unconditional attempt. Skills: unparryable still nil; else whiff-or-attempt
  (no fallback — same as old shape). Old `Parry`/`Hypr` chance rolls and the
  `BaitedUntil 0.5x` halving are dead in the dice (fields kept for compat);
  revenge stays hypr-weighted organically (successes nil both CDs via
  `ClearParryState`, so attempts near-always arm Hypr when off marker).
- `NPC_Info.lua` — **additive only, no existing numbers touched:**
  `WhiffBase` SmallFry 0.16 / MiniBoss 0.12 / Elite 0.09 / SuperEnemy 0.07 /
  Boss 0.05. Proposed defaults, Aeon/Hypr bless from feel. Flows into
  `AI_info` type automatically via `typeof`.
- `SmallFry.server.lua` — `InitAI` pulls `WhiffBase`; `makeReactor` passes it
  plus `ParryStamps` as a SHARED `obj.parryStamps` reference (fresh table per
  roll would amnesia fatigue). Subscriber refactored to latest-intent-wins:
  intents arriving mid-delay overwrite one queued slot; delay tail drains it
  (drops if older than 1s) — every rushdown swing reaches the dice.
- Unchanged on purpose: `ReactionTime` delays, eventing, AP frames, whiff
  lockouts (0.5 NPC / 1.2 player), `ParryInterupt`, player-side dice.
- Studio checks for Aeon: slow M1s ~5/6 parried at neutral; 5-swing string
  lands later swings more (log whiff value temporarily if needed); 2 feints
  → real swing lands far more; fast weapons still produce one dice roll per
  swing (queue keeps up); whiffs visibly block/dodge instead of freezing.

## Update 2026-10-19 — Render distance: StreamingEnabled, not ActiveRigs

> **Question (Aeon):** the "hide NPCs that are too far" bit in *Notes for
> future* — doesn't StreamingEnabled already do that?
> **Verdict (Anaïs, verified against the repo):** yes. The manual plan is
> dead. Scope: client-side culling only. No code written, no code deleted.
> **Supersedes:** the render-distance / rig-stripping paragraph in *Notes for
> future* (original kept there, banner'd as RESOLVED).

### What streaming gives us for free

With `Workspace.StreamingEnabled` on, the server keeps the full instance tree
and each client only receives `Workspace` descendants inside that client's
streaming radius. Instances outside it are **removed from the client's tree
entirely** — not made transparent. No client memory, no client physics, no
render. Come back into range, the client gets a fresh copy (scripts inside it
re-run from scratch on stream-in).

Defaults: `StreamingTargetRadius` 64 studs, `StreamingMinDistance` 16 — already
inside the 50-80 stud band this doc asked for.

### The old plan, item by item

| Old plan item | Verdict |
|---|---|
| "transparency 1 reduces the load?" | **No.** A transparent part still exists, still replicates, still costs client memory and physics. This was the doc's open question — it is now answered. |
| Client-side `ActiveRigs` folder in RS to park far rigs | **Dead.** RS isn't rendered, but the original rig is still in `workspace` on the server, so the client still holds it. To make it work you'd have to destroy the workspace copy client-side, which fights the streaming system (client destroys the instance, streaming re-creates it → churn). A worse re-implementation of a built-in. |
| 1x1x1 placeholder part carrying name + health | **Dead.** Streaming removes the instance; there is nothing to stand in for. |
| `HealthChanged` → delete unrendered rigs | **Dead.** Server destroys the NPC, the streamed client copy disappears on its own. |
| Keep full rig on the server (Humanoid + HRP + Torso) | **Confirmed correct.** `Humanoid:MoveTo` and `SimplePath` need the Humanoid; stripping meshes saves nothing meaningful — one rig copy per NPC is cheap, the cost driver is NPC *count*. |
| "pathfinding math only inside 50-80 studs" | **Still open** — streaming is client-side only. See AI-LOD below. |

### Actions

1. **Enable `StreamingEnabled`** in Studio (Game Settings → Security). This is a
   *place-level* setting: the `.rbxl` is not in the Rojo source
   (`default.project.json` maps only ReplicatedFirst / ReplicatedStorage /
   ServerScriptService / ServerStorage / StarterGui / StarterPlayer /
   Workspace), so it cannot be set from source, and `Workspace.StreamingEnabled`
   is read-only at runtime. The radius knobs are place settings too.
2. **Set `ModelStreamingMode = Atomic`** on the rig templates in
   `RS.Models.NPC`. Default integrity mode can stream a model in *partially* —
   head without torso, weapon without arm. The rigs are R6 + Humanoid; atomic
   is the correct unit of streaming.
3. **Verify rig animation after stream-in.** NPC animation is server-driven
   (`npc.new` destroys the default `Animate` and clones
   `ServerStorage/Brains/Animate.server.lua`; there is no client `Animate` on
   NPC rigs). If the server `Animator` state doesn't re-replicate to the
   freshly-streamed client copy, the fix is the split this doc wanted anyway:
   server owns AI + physics, a client `LocalScript` in the rig owns the visual
   animation via replicated attributes.
4. **Client code must tolerate a missing NPC.** `StatesViewer.client.lua`
   scans `workspace:GetDescendants()` for Model + Humanoid + HRP — far NPCs
   simply have no board (fine), but its `boards` table is keyed by Model
   instance, and a stream-out/in cycle produces a *new* client Model, so stale
   keys accumulate. Minor: guard the key with an `IsDescendantOf(workspace)`
   check. `Animate.client.lua` / `Dodge` / `Wallrun` / `Crouch` use
   `workspace.NPC` as a raycast filter — the folder persists on the client
   regardless of which children streamed in, so those are unaffected.
5. **`RS` is not streamed.** Every client receives the rig *templates* in
   `RS.Models.NPC` whether or not an NPC is nearby, plus the spawned copy once
   streamed in. Two copies of the mesh data per template — acceptable, but it
   means "clients load meshes from RS" is a second copy, not a replacement.

### Still open: server compute (AI LOD)

The "Leader/Aggressor do pathfinding math only within 50-80 studs" idea is
**server-side** and streaming does nothing for it. It needs a manual pass:

- distance-gated FSM tick rate (full rate near a player, e.g. 5 Hz far away),
- skip `SimplePath` recompute beyond a distance (currently throttled by
  `>4 studs || >0.5s` — add a distance cut),
- skip `DefensiveReact` / intent-subscription work for far NPCs,
- pack `ComputeAsync` duty is already amortised across the pack via
  `SharedWaypoints` (Addendum B) — that half is done.

Add to the work order as its own item when the other ports land.

## Related

- [[Enemy AI System - Full Design]] -- BT-era design, superseded by this plan (still says "behavior tree" in Phase A warm-start — needs FSM update)
- [[Method-2-Combat-AI-Luau]] -- future ML approach; its Phase A warm-start
  reference to "the BasicEnemy behavior tree" will need updating once the FSM
  lands (clone the FSM instead)
- [[AP Frames - Multihit Parrying]] -- IntentService attribute fallback origin (AP intentional per 2026-09-03, do not nerf)
- [[Decision Logs/Movement Anti-Cheat Kick Policy]] -- `IsLow` centralization referenced in Helpful.ResetMobility notes
