# Spot-Dodge Evade Uptilt (Kunai prototype) — Plan Log

Date: 2026-10-11
Status: planned, build pending (user authoring anims)
Source docs: Vault/Documentation/TODO - Combat Punish Pass (Parry-Dodge-Cancel).md (§Evasive), Vault/Documentation/Movement Plan - Ground Bounce and Roll.md (reference only)

## Goal
NieR:Automata-style evade attack off spot-dodge success: dedicated launcher uptilt into jump-chase air M1s. Not a buffed Hit1.

## Locked decisions
- Weapon: Fractured_Kunai only (only finished anims). Others fallback to Hit1 silently.
- Air confirm: yes. No iframes on the uptilt itself.
- Names frozen: PostDodgeMark / PostDodgeSwing / PostDodgeVer (no renames, no type changes).
- Parryable by all three: regular Parry (12f) + AP chain (0.18s) + Hypr (6f), via shared CheckForStatus defaults (own `Evade_Hitbox` passes nil opts — Hypr stays on). Intent is `"SpotAttack"`, NOT `"Swing"` (locked 2026-10-14): interruptible, no SlashStorm flag, but brains can distinguish uptilt timing from M1s. Requires at build: `SkillInfo` entry (or DefensiveReact unknown-intent handling) so NPCs actually react — unknown intents are currently ignored by `processIntent`/`React`; SmallFry exact-match checks go prefix-aware.
- Own mechanic: new HitService.Evade_Hitbox, not an if-branch in Normal_Hitbox.
- Air sustain shared: Juggle.Pop (victim) + AirSustain.Hover (attacker) in new own module RS.Modules.Combat.AirJuggle (not slaved to Helpful). Uppercut stub reuses both later.
- Spot active frames 0.40 (whiff tax). Success still early-releases via DodgeSuccessCancel.
- Landing gate (locked 2026-10-12): uptilt access requires a LANDED spot evade (PostDodgeMark="Spot" minted only on real evade, 1.0s life — whiffed Q gives a normal M1). Juggle.Pop runs only if the uptilt itself connects (Touched); a whiffed uptilt consumes the mark and eats recovery, launches nothing.
- Juggle/economy/scope (locked 2026-10-12 Q&A): 4 pops total (launcher + 3 air M1s, diminishing 45/30/25/20); uptilt is FREE (dodge paid the 20, whiff still eats recovery); players-only v1 (NPCs are victims only); +10% stam refund KEPT on connected uptilt (net-positive pressure engine, owned).
- Blocked launcher (locked 2026-10-12 Q&A): FORCED guardbreak regardless of meter (not big BlockDmg). Parry/dodge still beat it via check order; block always loses. Mid-juggle block is fictional (stun clears IsBlocking) — pop 1 landing makes all 4 a true string to cap.

## Changes
1. E2 cleanup (Movement) — PARTIAL 2026-10-18: ground stopDur retimed 0.44 -> 0.40 via `DodgeDecayTime 0.29 -> 0.25` (one shared expression re-times client mover, client stopDur, server DashDur/DodgeExpire AND the validator distance budget; spot's inherited server window follows too = 0.40). Spot stopDur is now its own const `SpotDodgeDuration = 0.40` in Movement Data.lua (no longer borrows DodgeDuration 0.25 — that stays the ground early-clear budget). STILL PENDING DECISION: delete Dodge.lua:375-382 early flag-clear (ground action-affordance unlock at 0.25 kept for now — user choice pending; flag clear vs unfolding mover is "recovery ends, momentum carries"). Air untouched: mover 0.49 / early clear at 0.45 (DodgeDuration-based budget) — flagged open vs this line's original "air 0.45" target. Linger E3 sits on top evade-only to 0.45 cap.
2. CombatHelper.Attack Spot branch (:81-88): after Mark->Swing copy+clear+ver bump, if dodgeMark=="Spot" skip ChangeCombo/getSwingAnims, run evade path. Anim RS.Animations.Weapons.Fractured_Kunai.Evade.EvadeUptilt. Own effect/hitbox (taller, less forward than 6,6,6). Own recovery 0.30-0.35s (not SwingReset 0.16). No combo advance. Shared cleanupSwing. Mark consumed either way; stun wipes it.
3. HitService.Evade_Hitbox (new): CheckForStatus(..., nil) first (all defenses), then own package — Kunai dmg base, vertical LV pop ~45/0.25s, stun 0.5-0.6s. Hitbox lifecycle mirrors normal (HitStart create, HitEnd destroy).
4. AirJuggle module (new, RS.Modules.Combat.AirJuggle): Pop(victim,strength) = up + stun refresh + JuggleCount+1 + FallDamage.ResetPeak (avoids 35-stud fall bill). Diminishing 45/30/25/20, cap 4 pops total (locked 2026-10-12). Hover(attacker,dur) = Gravity*0.85-0.9 LV for swing duration, slow-fall. Server originates Pop; owner-client predicts Hover, server mirrors ActiveAirCombo token. Validator reads server token only (blocked-not-spoof).
5. Data.lua: AirJuggle* knobs (pops, cap, hover scale) + EvadeUptilt recovery. No ClientTypes/ServerTypes changes.
6. EffectsModule (src/ReplicatedStorage/Modules/Combat/EffectsModule.lua): new dedicated function for the uptilt, called for BOTH phases — Startup (Windup marker, tight blade/ground flash) and Landed (Evade_Hitbox Touched, bigger vertical-biased pop). Signature shape: EffectsModule.EvadeUptilt(char, phase). Kunai authors one effect set; uppercut stub reuses the call sites.
- Caster vanish (locked 2026-10-12): while the Landed phase VFX is playing, the caster goes invisible client-side in EffectsModule (stash BasePart transparencies incl. weapon, skip nothing but restore all; hide nameplate Billboards + caster Highlight so no floating outline on nothing). Restore on tween Completed + dead-man task.delay failsafe (death/stun/packet loss). Hitbox already exists server-side so this is pure visual; ThreatTable/lock-ons untouched. Cap ~0.2-0.3s — longer stops being style and starts being a free mixup.
- Vanish/VFX cutoff (locked 2026-10-12): Landed VFX + invis end at the first air M1 — restore fires on jump-off / first air Swing start / Hover start, whichever first. Air M1s run normal visible swing VFX. Restore also fires on stun/parry so nobody gets stuck invisible.
- Air skills (locked 2026-10-12): whitelisted skills may cast mid-juggle to end it early (couple swings -> skill is the intended smart play). Any air-cast skill kills Hover + Juggle on startup — no pops after it, both drop when it resolves. May cancel air recovery only (post-HitEnd), never active frames. New SkillInfo key AirUsable, default nil = false (existing skills incl. SlashStorm stay ground-only untouched). Gate twice: client Keybinds refuses in air, server SkillCastServer re-checks its own IsInAir mirror (spoofed casts die blocked).
7. Spot-dodge success VFX rework: replace the single AfterImage on the dodger with 4 clones spawned at the dodger's CFrame, all playing the landed anim (playing, NOT frozen — plain Play(), no AdjustSpeed(0)/TimePosition pin), each offset outward along the four cardinal directions, each carrying a Highlight with negative fill (FillTransparency = -1 overbright read — was "same trick as the AstralDodge path", but AstralDodge moved to the viewport ghost overlay on 2026-11-09 and now uses a 0.6 wash; -1 has no live precedent in src anymore, so confirm the overbright read still behaves before relying on it) in WHITE NEUTRAL (locked 2026-10-12; afterimage read, not element). Lifetime ~0.3-0.4s matching the 0.40 lock, anchored + CanCollide false + CollisionGroup VFX_Models + Debris cleanup.
8. Spot-dodge base anim length (locked 2026-10-12): 0.40s / 24 frames @60fps, matching the new stopDur. POST-BUILD 2026-10-18: spot stopDur IS 0.40 now (SpotDodgeDuration) — the whiffing anim plays exactly to lock; no re-authoring needed, do NOT shrink to 15f. Whiffed spots play it in full (the punish window); successful spots cut it early via DodgeSuccessCancel -> Stop() into the uptilt. Linger to 0.45 stays invisible, no coverage needed. Do not author under 24f (freezes on last frame) or over (Stop() truncates anyway).

## Anim spec for authoring (Kunai)
- Total length: 0.60s, 36 frames @60fps (locked 2026-10-11; shortest M1 is 0.50s/30f, uptilt runs longer so whiffs lose).
- Marker split: Windup f2-3 (~0.04s, telegraph only), HitStart f5-7 (~0.08-0.12s, dodge-cancel snap), HitEnd f17-19 (~0.28-0.32s, ~10-12f active), tail f19-36 (~0.30s follow-through so idle doesn't freeze; real lock is code-timed recovery, next swing stopAnims cuts the tail).
- Math: swingDur = HitEnd / attackSpeed (~0.30s @1.0x, ~0.20s @1.5x cap); total lock ~0.62s base, ~0.41s capped — above the 0.08 warn floor, still punishable by the 0.40 dodge. Floor: never author under 33f or high-AGL turns it into a sub-0.35s confirm.
- Markers required: Windup (very early ~0.03-0.05s, VFX/sound telegraph + parry readability), HitStart (~0.08-0.12s, hitbox create), HitEnd (hitbox destroy). Missing HitStart/HitEnd = no hitbox or leak — not optional.
- Windup: keep it tight, not a held pose. NieR cancels dodge with near-instant startup; long windup kills the fantasy and makes hypr-free. If Windup omitted, code is safe (conn never fires) but you lose readability.
- Recovery markers: NOT needed for v1. M1s have none — recovery is timed (swingReset/attackSpeed +0.7 on combo4, CombatHelper:262-266; StatesViewer derives AttackExpire from HitEnd + recovery). Tune via WeaponStats without re-exporting. Add per-anim recovery markers later only if uptilt vs uppercut need different recoveries that stats can't express.
- Status: user authoring anims now; build resumes on return.

## NieR frame reference (estimates, no official tables)
- No published frame tables; game is offline 60fps, community video-analysis only.
- Rough community read: dodge dash ~0.4s mostly-iframed, perfect-evade trigger near impact, evade-attack cancels dodge almost immediately with light startup ~10f (~0.17s).
- Not directly portable: offline vs Roblox replication delay, meters vs studs, your 1.0s Spot window is deliberately generous vs NieR's immediate cancel, your AGL scaling + 20-stam economy have no NieR equivalent. Use as feel ref only.

## Verify
- Whiffed spot locked 0.40, no validator spam. Success -> uptilt inside 1.0s, whiff wastes, stun wipes.
- Uptilt caught by parry/AP/hypr. No iframes, trades go HitLanded. Blocked uptilt = forced guardbreak.
- Launch -> jump -> 3 air M1s (4 pops) at AGL10 and 99, then drop. No fall-damage bill. Other weapons fallback silent. NPC victims float; NPCs never throw it v1.

## Open knobs
- Hover 0.85v0.90, evade recovery 0.30v0.35. (Pops, cap, cost, refund, palette, guardbreak all locked 2026-10-12.)

## Spot-Dodge Attacker Stun (locked + built 2026-10-18)
Prep session finding: spot evade success gave the attacker NOTHING — no stun, no stopAnims, no hitreact. The NPC tester swap proved unwinnable: attacker re-initiates in ~swingReset/attackSpeed (~0.16s @1.0x) while the dodger (unlocked at touch) still eats full M1 startup. Parry works because `StunHandler.Stun(char, 0.35, ... "Parried")` buys the window. So spot buys the same.

- **Placement**: `BlockModule.Dodging` spot branch (`dir == "None"` or nil), AFTER the PostDodgeMark bank, BEFORE the `DodgeSuccessCancel` client fire. One insertion; directional branch untouched — directional dodges stun nothing (passive whiff, locked).
- **The package** (full parry-punish parity):
  - Interrupt gate first: `IntentService.GetIntent(attacker, nil)` -> `SkillInfo.getSkill` -> skip entire package when `ParryInterupt ~= false` fails (i.e. uninterruptible skills keep their action, same as they survive got-parried).
  - `ServerCombatModule.stopAnims(attacker.Humanoid)`
  - `GotParried` anim reuse for v1 (existence-guarded — weapon folder may lack the entry); dedicated "got-dodged" stagger anim later.
  - `StunHandler.Stun(attacker.Humanoid, 0.35, 0, 0, true, nil, "Spot")` — 0.35s (parry parity, locked), StunKind `"Spot"` (StatesViewer shows it), `pierceHypr = true` ("pierce since it's not an attack" — earned-punish parity with Parried/AP; HyprArmour does NOT eat it).
- **Ordering safety**: StunHandler's `PostDodgeMark = nil` wipe (stun checker, ~line 117) only clears the mark on the STUNNED character — the attacker. The dodger's "Spot" bank was already written by the lines above and keeps its full 1.0s life. No ordering hazard.
- **Free wins from StunHandler**: WalkSpeed/Jump zeroing + restore-on-expiry, `Attacking/Swing/IsBlocking` cleared, `StunKind`/`StunExpire` StatesViewer stamps, max-wins extension, punch-through armour cascade. No extra code.
- **Zero new interaction with server dodge flow**: spot's server window ("Dodging" attr / DodgeExpire) already inherits the ground `CruiseEnd + decay` expression in MovementServer, so the 0.40 retime covers spot server-side automatically — client `SpotDodgeDuration` and server window agree with no per-type branch added server-side (comment updated).
- **Frame reference post-build**: ground = spot = 0.40 full window (spot client stopDur is the ONLY spot consumer of SpotDodgeDuration; ground mover/stop/server all off `DodgeDecayTime = 0.25`); air 0.49 mover / 0.45 early clear, unchanged. Cooldown reads: `DodgeCooldown` 0.55 from Stop (spot: 0.40 + 0.55 now), `DodgeCancelCooldown` 0.5, cost 20 stam shared with Dive.
- **Status**: built 2026-10-18. In-game verify (NPC tester): evade -> staggers + GotParried plays -> 0.35s free counter inside the 1.0s mark window; whiffed spot locks full 0.40 no early gate drop; HyprArmour NPC still staggers; a `ParryInterupt == false` skill does not.
