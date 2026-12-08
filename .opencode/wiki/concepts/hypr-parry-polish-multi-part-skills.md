# Hypr Parry Polish + Multi-Part Skills + Revenge/Blink Markers — Plan Log

Date: 2026-10-12
Updated: 2026-10-25 (line numbers refreshed; RevengeCounter stubbed on WeaponObj; CollapseSlash asset req confirmed)
Status: planned, build order: prereqs first (client skill mirrors + Collapse Slash), then Phase 1, then Phase 2 (open: Light Hypr numbers, Blink teleport timing; RevengeCounter migration deferred until base works)
Source: `src/ServerStorage/Modules/BlockModule.lua` comments (`HyprParrying`), Revenge/Blink polish pass

## Goal
Resolve the three Hypr comments in `BlockModule.lua:170-172` (Heavy-only, no `HyprInterrupt`, no multi-part), then retrofit Revenge and Blink onto the standard `Windup` (indicator) / `HitStart` (cast) / `HitEnd` (terminate) marker contract that swings already use in `CombatHelper.lua:212-452`.

## Locked decisions
- `Type` (`Light`/`Heavy`) in `SkillInfo` is the Light/Heavy Hypr switch. No new top-level switch.
- Parts live on the skill. Skill authors declare its own part list; code never hardcodes part counts.
- Multi-part casting goes `HitStart_0` -> `HitStart_N`, one hitbox per part. Each `HitStart_N` also updates intent so parry/Hypr lookups resolve to part N.
- Last part of a multi-parter is ALWAYS Heavy (per existing comment).
- Single-part actions (M1s, Revenge, Blink) keep plain `HitStart` / `HitEnd`, no suffix.
- `EcurrentWeapon` in `BlockModule.lua:183` is a bug: sourced from attacker `char`, drives defender-side assets (`HyprSound`, `Defenderhitstop`, `recover`). Fix to `eChar` in phase 1.
- Per-part telegraph ALWAYS fires (locked 2026-10-13): every part up to N plays `HyprIndicator` (same one Revenge uses) + the pending SFX on its windup — `ding, ding, ding` even for fast multis. New players get a per-part metronome until they learn the rhythm; vets tune it out. No throttling, no dedupe, no mastery fade-out. Deliberate.
- Intent format LOCKED (Option A, 2026-10-13): part rides in the intent string as `_P<N>` suffix (0-indexed, mirrors `HitStart_N`), e.g. `"SlashStorm_P2"`. Single value everywhere; `SkillInfo.getSkill` strips the suffix (base + `MultiPartTable[N]`, fallback to top-level). Reason: NPC brains can react per part (different punish timing, last-Heavy recognition) without a second synced attribute. All exact-match intent checks (e.g. SmallFry brain) go prefix-aware at build time.
- Spelling LOCKED (2026-10-13): proper spelling throughout (`HyprInterrupt`, `ParryInterrupt`). Existing `ParryInterupt` typo stays as a silent fallback alias in the resolver so old entries keep working; all new code/data use correct spelling.
- M1s NEVER trigger Hypr (locked 2026-10-14, shipped): the 6f Hypr window is an unreadable lottery on every M1 trade. Enforced per call site — `HitService.Normal_Hitbox` passes `CheckHyprParry = false`, M1s fall through to regular parry/AP. Revenge/Blink/skills keep nil opts (Hypr on). Rejected alternative: gating on `"Swing"` intent inside `CheckForStatus` — implicit magic-string coupling, and it would have silently stripped Hypr from the planned Evade Uptilt (intent `"SpotAttack"` per its plan, Hypr-able via nil opts). Future M1-likes opt out per call site.

## Prereqs (locked 2026-10-13, build FIRST)

### P0 — Client skill module collection (mirror of server)
Today server owns per-skill logic in `SkillMasterController/{WPN,DEX,STR,AGL,SPT}/<Skill>.lua` (`start`/`stop`, cf. `WPN/SlashStorm.lua:148-267`), but the client has no per-skill home — everything funnels into the monolith `RS.Modules.Combat.EffectsModule.lua`. That does not scale once every skill needs per-part windup/fire/end VFX.
- New mirror tree: `RS.Modules.Combat.Skills/<STAT>/<Skill>Client.lua` (locked: mirror server layout, not a flat folder). Each client module exposes `Windup(char, part)` / `Fire(char, part, hitInfo)` / `End(char, part)`.
- Dispatch: server fires the existing `VFX` remote with `(skillName, phase, part)`; a small client dispatcher requires `Skills/<STAT>/<Skill>Client` and calls the phase. Missing client module falls back to today's generic path so SlashStorm keeps working on day one.
- `EffectsModule` role change (user's words: it becomes "the Helpful.lua of VFX"): keeps its current public API, but all new work goes into shared primitives that every skill client module composes — emitter-at-point, `GlassPulse` distortion ball (see VFX section), `HyprIndicator` spawn/kill with shortened lifetime, tween + `Debris` cleanup helpers. Rule going forward: no raw `TweenService`/`Debris` in skill files; skills call primitives.

### P1 — Collapse Slash: first real multi-part skill (proves the whole design)
A new DEX hotbar skill that exercises every locked convention end-to-end before Phase 1 touches Hypr. User-authored; spec as stated:
- Identity: `CollapseSlash` under `SkillInfo.Stats.DEX`, hotbar skill at slot `-1` (locked), starter-equipped via `Template.lua` alongside SlashStorm (no mega-tree yet, so template is the unlock path).
- Fantasy/kit: three slashes baked into ONE animation, applies Bleed, scales with DEX and AGL (SlashStorm scales `WPN_Points` via `StatFormulas.WeaponPoints` — Collapse needs the DEX/AGL equivalent confirmed at build).
- Parts: `isMultiPart` with `MultiPartTable[0..2]` = Light, Light, Heavy (last-always-Heavy), per-part `Hitstop` 0.1/0.1/0.2, `HyprInterrupt` false/false/true, correct spelling with typo-alias resolver. Intents `CollapseSlash_P0`..`_P2`.
- Markers (indexed, locked — counter alternative REJECTED): anim carries `Windup_0`/`HitStart_0`/`HitEnd_0` … `_2`. `HitStart` = blade-about-to-make-contact, `HitEnd` = that part's hitbox cast ends. The counter idea (one bare `HitStart` name fired 3x, code counts 0→1→2) was considered and rejected: a missed/feinted/re-fired marker desyncs the count, and intent `_P<N>` + per-part telegraph both need to know WHICH part fired, not just THAT one fired.
- Server: `SkillMasterController/DEX/CollapseSlash.lua` with `start`/`stop` shaped like SlashStorm but discrete parts (one hitbox per `HitStart_N`, stopped at `HitEnd_N`), NOT a held `ConstantDetection` loop. `OnHit` per part: damage + `StatusEffectsModule.ApplyStatusEffect(eChar, Enpc, "Bleed", 1, nil)` — 1 stack per landed part (locked), default `BaseDuration` (Bleed = DoT 20s/2dps/Stack per `Effect_Info.lua:27-33`), 3 stacks max per full connect. Known trap recorded: victim holding Poison converts the Bleed into Blood_Poison via the combination check in `StatusEffectsModule.lua` — correct behavior, expect it in testing.
- Client: `Skills/DEX/CollapseSlashClient.lua` implementing `Windup` (per-part `HyprIndicator` + tick SFX + `GlassPulse` swell) / `Fire` (slash effect + blood) / `End` (cleanup). First consumer of the P0 primitives.
- Anim authoring (user): single 3-slash clip, `Windup_N` just before each slash's contact, `HitStart_N` at contact, `HitEnd_N` at that slash's follow-through end. Sequential, non-overlapping windows; part 2's window sized for its Heavy punish read.
- Proves before Phase 1: indexed markers, `_P<N>` intents, per-part telegraph, per-part hitstop, suffix-stripping `getSkill`, prefix-aware brains, client mirror dispatch. If Collapse lands clean, Hypr/Revenge/Blink are mechanical.

## Phase 1 — BlockModule comments
1. Fix `EcurrentWeapon`: read `eChar:GetAttribute("CurrentWeapon")`. Verifies defender anims/sound (`HyprParryLanded`, `Hypr_Recover`, `HyprParrySFX`) play the right weapon set.
2. Add Hypr interrupt check mirroring `Parrying` (`BlockModule.lua:351-353`): `local skillData = SkillInfo.getSkill(attackerIntent)`, `HyprInterrupt == false` parts don't cancel/stagger the attacker (hitbox keeps ticking), attacker still rooted + marked. Interruptible attackers eat the current full sequence.
3. Light vs Heavy branch on resolved part `Type`:
   - Heavy (current): parrier knocked back (`HyprKnockback` / `MovementEvent "HyprParry"`), parrier plays `Hypr_Recover`, attacker 0.8s Hypr stun.
   - Light (new): attacker knocked back lightly, parrier plays followthrough anim instead of knockback recover. Needs new anim asset (`Hypr_Followthrough` or per-weapon equivalent) + tuning numbers (knockback force, stun length TBD).
4. `HyprParrying` gains part context from the intent suffix (locked Option A): the hitbox caller passes the current intent (`"<skill>_P<N>"`), part `Type`/`HyprInterrupt`/`Hitstop` resolve from `skillData.MultiPartTable[N]` via the suffix-stripping `getSkill`.
5. Per-part hitstop (locked 2026-10-13): the hardcoded `FreezeAnims(hum, 0.2)` + `task.wait(0.2)` (`BlockModule.lua:228` / `:241`) is tuned for a single Heavy full-stop and would turn a 3-parter into a slideshow. Each `MultiPartTable[N]` carries its own `Hitstop` (Light parts `0.08–0.12`, final Heavy keeps `0.2`). Fallback chain: part value → skill-level `Hitstop` → `0.2` default so existing single-part skills don't change. Defender side scales too: the one-frame `Defenderhitstop` track plus the two cam-shake punches are timed around 0.2/0.45/0.6 — short parts get minimal stop + maybe only shake punch 1, final Heavy keeps full 0.2 + both punches so the sequence still ends with a bang.

## Phase 2 — Revenge/Blink marker retrofit
- Reference implementation: `CombatHelper.lua:212-452` (`Windup` -> client VFX, `HitStart` -> Muchacho create/start, `HitEnd` -> stop + end swing, `Connections` cleanup, StatesViewer stamps).
- Revenge (`CombatHelper.lua:488-715`): move `HyprIndicator` (currently immediate) to `Windup`; move hitbox create from legacy `CastHitBox` to `HitStart`; stop hitbox on `HitEnd` instead of fixed 0.35s delay. Keep `CastHitBox` + 0.12s + `Stopped` fallbacks until anims re-exported.
- **RevengeCounter migration to WeaponObj — STUBBED (2026-10-25):** Keep `CombatHelper.RevengeCounter(char, npc)` as the working implementation for now. Add `RevengeCounter: (self: Resonator, char: Model, target: Model) -> ()` to `ServerTypes.ResonatorMethods` as a type stub only (no impl on weapon base classes yet). Actual migration happens AFTER the base RevengeCounter works with the new marker system — deferred so we don't break the marker retrofit while moving code.
- Blink (`CombatHelper.lua:716-806`): no markers today — instant CFrame snap + instant hitbox + 0.5s fixed stop. Add `Windup` (indicator TBD — reuse `HyprIndicator` or dedicated Blink telegraph?), `HitStart` (cast), `HitEnd` (terminate). Decide whether the teleport snap stays immediate or moves to `Windup`/`HitStart`.
- `HitService.Revenge_Hitbox` (`HitService.lua:236`) / `Blink_Hitbox` (`HitService.lua:304`) unchanged except they become reachable during `HitStart`->`HitEnd` windows, so all three defenses (Parry/AP/Hypr) apply via existing `CheckForStatus`.

## SkillInfo schema (proposed)
```lua
SkillName = {
  Name = "SkillName",
  Type = "Light",            -- fallback / overall
  ParryInterrupt = true,     -- correct spelling; resolver also accepts legacy `ParryInterupt`
  isMultiPart = true,
  MultiPartTable = {
    [0] = { Type = "Light", HyprInterrupt = false, Hitstop = 0.1 },
    [1] = { Type = "Light", HyprInterrupt = false, Hitstop = 0.1 },
    [2] = { Type = "Heavy", HyprInterrupt = true, Hitstop = 0.2 },  -- last always Heavy
  },
}
```
- Non-multi skills omit `isMultiPart`/`MultiPartTable` entirely (same convention as `HitType` single-default in `SkillInfo.lua:74-78`).
- `SkillInfo.getSkill` needs a part-aware resolver: given intent for part N (`"<skill>_P<N>"`), strip the suffix, return `MultiPartTable[N]` with fallback to top-level entry. Resolver checks correct-spelling keys first (`HyprInterrupt`/`ParryInterrupt`), falls back to legacy `ParryInterupt` alias.

## Marker convention (multi-part)
- Anims carry `Windup_0` / `HitStart_0` / `HitEnd_0` … `Windup_N` / `HitStart_N` / `HitEnd_N` (per-part `Windup_N` required, not optional — drives the per-part telegraph).
- Each `Windup_N` handler: fire `HyprIndicator` + SFX with the part index (always, every part — see locked decision).
- Each `HitStart_N` handler: `IntentService.SetIntent(char, npc, "<skill>_P<N>")`, then create/start hitbox N. Each `HitEnd_N`: stop hitbox N. Cleanup writes plain `"None"` as today.
- Missing `HitEnd_N` = hitbox leak; missing `HitStart_N` = part silently does nothing. Same rule as swings.

## Anim spec for authoring
- **CollapseSlash (BLOCKED on asset req):** single 3-slash clip with markers `Windup_0`/`HitStart_0`/`HitEnd_0`, `Windup_1`/`HitStart_1`/`HitEnd_1`, `Windup_2`/`HitStart_2`/`HitEnd_2`. Sequential, non-overlapping windows; part 2's window sized for its Heavy punish read. **User must author this anim before P1 can start.**
- Revenge: add `Windup` (indicator timing), rename/duplicate `CastHitBox` to `HitStart`, add `HitEnd` (~0.35s after `HitStart` to match current fixed window until tuned).
- Blink: add all three (`Windup`, `HitStart`, `HitEnd`, ~0.5s `HitStart`->`HitEnd` to match current fixed window until tuned). `Windup` param = weapon name (swing convention, `CombatHelper.lua:365-369`).
- Multi-part skills: `Windup_N`/`HitStart_N`/`HitEnd_N` per part, sequential, non-overlapping. Last part's window sized for its Heavy punish read.

## VFX additions (locked 2026-10-13)
- Indicator lifetime must shrink BEFORE multi-part lands. Current `HyprIndicator` duration is already too long for single use; per-part `Windup_0…N` firing would smear into one unreadable blob. Shorten the effect lifetime and spawn independent per-part instances (not refresh-in-place) so fast 3-parters read as three distinct dings. SFX to match: short percussive tick per part, not a long swell.
- New general-purpose effect (NOT Hypr-specific): glass distortion ball, ref `https://www.youtube.com/watch?v=XBzaFzfYZMc` (first 1:50 only). Construction: sphere/ball part, `Material = Glass`, base transparency just under 1 (refract/zoom through it), child `Highlight` with fill + outline transparency at 1 so the ball renders regardless of occlusion. Anchored, `CanCollide` false, `VFX_Models` group, client-created + `Debris` cleanup like the rest of `EffectsModule`. Signature shape: `EffectsModule.GlassPulse(cframe, opts)` with `{ startSize, endSize, stretch, duration }`; stretch `Uniform` (all axes) or `Horizontal` (X/Z out, Y squashed). Motion: spawn small and relatively visible right before impact, tween size up over `duration` while tweening transparency back to 1, then destroy. First users: pre-`HitStart` windup ends and shortened Hypr light-part stops. Low-graphics accepted as-is: Glass degrades to plain transparency on low settings (locked — low-VFX players get their low VFX), effect must still read as an expanding/fading sphere with zero distortion.

## Verify
- P0: a skill with no client module still works via generic fallback (SlashStorm regression); a skill WITH one routes Windup/Fire/End correctly with part index.
- P1: full Collapse connect applies 3 Bleed stacks (1 per part); Poison-holder converts to Blood_Poison; `_P0..P2` intents resolve to the right part table; NPC brain distinguishes parts; per-part dings + short stops read as rhythm, final Heavy lands heavy.
- Heavy Hypr unchanged (knockback + recover + 0.8s stun); Light Hypr knocks attacker, parrier followthroughs.
- `HyprInterrupt=false` part: attacker anim/hitbox survives Hypr, defender must Hypr each part in turn; last (Heavy) resolves normally.
- Defender-weapon assets correct when weapons differ (EcurrentWeapon fix).
- Revenge indicator fires on `Windup`, hitbox lives exactly `HitStart`->`HitEnd`; Blink same; all three defenses can catch both.
- No hitbox leaks when anims lack markers (fallbacks hold) or when swings feint mid-windup.
- Fast 3-parter reads as three distinct dings (indicator + SFX per part, short lifetimes, no smear); rhythm survives (short per-part hitstop, full stop only on final Heavy).
- Glass ball reads at both high (distortion zoom) and low (plain expanding sphere) graphics settings.

## Open questions
1. Light Hypr numbers: attacker knockback force + stun length; followthrough anim asset name.
2. Blink teleport timing: immediate (current) vs on `Windup` vs on `HitStart`? Blink indicator asset: reuse `HyprIndicator` or new?
