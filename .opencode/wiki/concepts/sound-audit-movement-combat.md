# Sound Audit — Movement and Combat Coverage

Date: 2026-10-22
Status: reference (audit complete; D-01 fixed + GetUp and dodge sounds wired 2026-10-22; D-02 accepted risk; D-04 deferred)
Source docs: Vault/Documentation/Code Abbreviations and Module Headers.md, Vault/Documentation/Movement - Rig Rotation Authority.md, Vault/Decision Logs/Sound Audit Triage - D-01 Fix, D-02 Accepted Risk, D-04 Deferred.md

## Triage outcome (2026-10-21)

The owner triaged the three defects that needed a decision rather than a patch.
Full reasoning in `Vault/Decision Logs/Sound Audit Triage - D-01 Fix, D-02
Accepted Risk, D-04 Deferred.md`.

| Finding | Outcome |
|---|---|
| **D-01** climb sound silent | **FIXED 2026-10-22.** The clone is now parented to `HRP` behind an `if HRP.Parent` guard, in `Animate.client.lua`. Climb makes a sound for the first time. |
| **D-02** unguarded weapon sound lookups | **Accepted risk — no code change.** The owner guarantees every weapon folder in the place carries the full `Main` / `Combat` / `Blocking` sub-tree. The invariant is now written down in the Decision Log so the next weapon addition knows the contract. |
| **D-04** all combat audio is server-played | **Deferred — no code change.** Latency judged negligible. Treated as a deferral, not a rejection: the finding stays live below. |

One consequence of leaving D-04 alone is worth keeping in view: the climb sound
is the only **client-side** sound in the project, so it is heard only by the player
climbing. Every other sound is server-played and audible to everyone nearby.

## Scope

Every player-initiated **movement** action and **combat** action in the repo, audited
for whether it produces a sound, which asset it uses, and where the trigger fires.

Audit basis: every `PlaySound` call site in `src/` plus every raw `Sound:Play()`
that is not routed through `SoundsModule`. 17 active call sites, 2 commented-out
placeholders, 1 disabled subsystem, 1 template-borne path.

## The two things you must know first

### 1. The audio asset tree is NOT in the repo

`SoundService.SFX.*` lives only in the `.rbxl` place file. `default.project.json`
does not map `SoundService` at all, and `graphify-out/graph.json` contains zero
`SoundService` nodes. Every sound *path* below is therefore a **code-referenced
name**, not a verified asset. Whether `SFX.SFX.Movement.Crouch` actually exists as
a `Sound` instance in the place is unverified from the repo alone.

Same story for `RS.Effects.*` — `EffectsModule` plays any `Sound` descendant found
inside a VFX template, and those templates are place-only. **Some combat audio may
already be shipping via VFX templates and is invisible to this audit.**

### 2. There are exactly two playback paths

| Path | Mechanism | Where it runs |
|---|---|---|
| `SoundsModule.PlaySound(TargetSound, Parent)` | clones the sound, parents it, plays, `Debris:AddItem(sound, 5)` | mostly **server** |
| `EffectsModule` | finds `Sound` descendants in a VFX template, honours `EmitDelay`, plays in place | client |

`SoundsModule.PlaySound` signature is `(TargetSound, Parent)` — **`Parent` is
mandatory**. `Sound.Parent = nil` puts the sound outside the DataModel, so it is
silent. This is the root cause of finding M-01 below.

## Movement audit

Server action handler: `src/ServerScriptService/Combat/MovementServer.server.lua`
(`MovementEvent.OnServerEvent`). Actions are dispatched as a flat `if action == "…"`
chain.

| # | Action | Sound | Asset path | Trigger site |
|---|---|---|---|---|
| M-01 | Climb (wall climb push) | YES | `SFX.SFX.Movement.ClimbSound` | `Animate.client.lua:290` — parented to `HRP` behind an `if HRP.Parent` guard. **Was silently broken** (no Parent argument → parentless clone → no audio); fixed 2026-10-22 |
| M-02 | Crouch start | YES | `SFX.SFX.Movement.Crouch` | `MovementServer.server.lua:170`, parented to `Torso` |
| M-03 | Vault (release ledge with vault) | YES | `SFX.SFX.Movement.LeapSound` | `MovementServer.server.lua:151`, parented to `HRP` |
| M-04 | Ground jump | NO | — | Roblox default `Humanoid` jump; no hook in `MovementServer` |
| M-05 | Double jump | NO | — | `MovementServer.server.lua:502` fires `Trail` VFX only |
| M-06 | Sprint start / end | NO | — | `MovementServer.server.lua:57` / `:64` — attributes + Flow only |
| M-07 | EX-sprint start / end | NO | — | `MovementServer.server.lua:563` / `:583` — attributes only |
| M-08 | Walking / running (footsteps) | NO | — | **zero** footstep code in the entire repo |
| M-09 | Slide start / end | NO | — | `MovementServer.server.lua:183` / `:192` — `Trail` VFX only |
| M-10 | Dodge (ground / air / spot) | YES | `SFX.SFX.Movement.Dodge` (ground + spot), `SFX.SFX.Movement.AirDodge` (air) | `MovementServer.server.lua` Dodge branch — fired after the stamina/attribute gates and after `isAir` resolves, parented to `HRP`. Wired 2026-10-22 |
| M-11 | Dodge landed (successful evade) | **PLACEHOLDER** | — | `BlockModule.lua:600` — commented out, waiting on a dodge-landed sound |
| M-12 | Dodge cancel | NO | — | `MovementServer.server.lua:377` |
| M-13 | Dive | NO | — | `MovementServer.server.lua:412` — `Trail`/Flow only |
| M-14 | Wallrun start / end | NO | — | `MovementServer.server.lua:73` / `:86` — `Highlight` VFX only |
| M-15 | Wallrun jump | NO | — | `MovementServer.server.lua:489` — `Highlight` + `Trail` VFX only |
| M-16 | Wall bounce | NO | — | `MovementServer.server.lua:495` |
| M-17 | Ledge grab / ledge hold | NO | — | `MovementServer.server.lua:92` — animation only |
| M-18 | Crouch end (stand up) | YES | `SFX.SFX.Movement.GetUp` | `MovementServer.server.lua` CrouchEnd branch, parented to `Torso` — mirrors M-02 exactly. Wired 2026-10-22 |
| M-19 | Resting / AFK | NO | — | `Resting.lua` is client-local, never reaches the server |
| M-20 | Fall damage / hard landing | NO | — | `FallDamageServer.server.lua` has no audio |

**Movement coverage: 6 of 20 actions have audio** (M-01, M-02, M-03, M-10, M-18,
and the disabled ragdoll impact set). Up from an effective **2** before
2026-10-22 — M-01 existed as a call site but was silent at runtime, and M-10 /
M-18 had assets in the place that were never wired to a call site.

The crouch asymmetry (M-02 vs M-18) is **resolved** — `Crouch` on the way down,
`GetUp` on the way up, same branch shape, same `Torso` parent, same server-side
call, so they read as one pair.

## Combat audit

| # | Action | Sound | Asset path | Trigger site |
|---|---|---|---|---|
| C-01 | Attack swing | YES | `WeaponSounds[weapon].Combat.Swing` | `CombatHelper.lua:313` — server, parented to `torso` |
| C-02 | Hit landed (normal) | YES | `WeaponSounds[weapon].Combat.Hit` | `HitService.lua:204` — on the **victim's** `Torso` |
| C-03 | Hit landed (revenge) | YES | `WeaponSounds[weapon].Combat.Hit` | `HitService.lua:289` |
| C-04 | Hit landed (blink) | YES | `WeaponSounds[weapon].Combat.Hit` | `HitService.lua:351` |
| C-05 | Hit landed (skill: SlashStorm) | YES | `WeaponSounds[weapon].Combat.Hit` | `SlashStorm.lua:83` — only implemented skill |
| C-06 | Blocked (chip damage taken) | YES | `WeaponSounds[weapon].Blocking.Blocked` | `BlockModule.lua:630` — on defender's `Torso` |
| C-07 | Block start | YES | `WeaponSounds[weapon].Blocking.BlockingStart` | `BlockModule.lua:469` |
| C-08 | Block stop | YES | `WeaponSounds[weapon].Blocking.BlockingStop` | `BlockModule.lua:497` |
| C-09 | Parry (standard) | YES | `WeaponSounds[weapon].Blocking.Parry` | `BlockModule.lua:352` |
| C-10 | Parry (AP variant) | YES | `WeaponSounds[weapon].Blocking.Parry` | `BlockModule.lua:404` — **same asset as C-09** |
| C-11 | Hypr parry | YES | `WeaponSounds[weapon].Blocking.HyprParrySFX` | `BlockModule.lua:285` — on `EHRP` |
| C-12 | Guard break | YES | `WeaponSounds[weapon].Blocking.GuardBreak` | `BlockModule.lua:449` |
| C-13 | Weapon equip | YES | `WeaponSounds[weapon].Main.Equip` | `EquipModule.lua:39` |
| C-14 | Weapon unequip | YES | `WeaponSounds[weapon].Main.UnEquip` | `EquipModule.lua:85` |
| C-15 | Blink (teleport) | **PLACEHOLDER** | `Combat.Blink` | `CombatHelper.lua:658` — commented out, no asset yet |
| C-16 | Feint (attack cancel) | NO | — | `CombatServer.server.lua:44` → `CancelAttack` |
| C-17 | Uppercut | NO | — | `CombatHelper.lua:686` → `IntentService` |
| C-18 | Damage taken (no weapon) | NO | — | no hook on the damage path |
| C-19 | Death | NO | — | no hook |
| C-20 | Skill cast (all skills) | NO | — | `SkillCastServer` → `SkillMasterController` — no per-skill cast sound; `DEX`/`STR`/`AGL`/`SPT` skill folders are **empty** |
| C-21 | Mode transform (Mode 1 / Mode 2 / Revert) | NO | — | `WeaponsServer.server.lua:70` |
| C-22 | Block stamina depletion | NO | — | `BlockingDecrease.server.lua` — no audio |
| C-23 | Ragdoll body impact | **DISABLED** | `SoundService.SFX.Impact["Impact"..n]` | `ImpactSound.server.lua` — live code, but gated behind `RagdollSounds = false` in `R6RagdollServer/init.server.lua:30` |

**Combat coverage: 14 of 23 actions have audio, but C-01…C-05 and C-06…C-14 are
all *per-weapon* and they only work if every weapon folder in the place carries the
full `Main` / `Combat` / `Blocking` sub-tree.** One missing folder in one weapon
breaks that weapon's entire audio kit, silently.

## Defects

### D-01 — `ClimbSound` is called with no parent (M-01)

`Animate.client.lua:291`

```lua
SoundsModule.PlaySound(SFX.SFX.Movement.ClimbSound)  -- no Parent
```

`SoundsModule.PlaySound` does `Sound.Parent = Parent`. With `Parent` nil the clone
never enters the DataModel, `Play()` produces no audible output. **Climbing is
completely silent today.** Fix: pass the character part (the climb code already
has `HRP` in scope).

**Status: FIXED 2026-10-22.** The patch is applied in `Animate.client.lua`:

```lua
task.delay(0.2, function()
    if HRP.Parent then
        SoundsModule.PlaySound(SFX.SFX.Movement.ClimbSound, HRP)
    end
end)
```

The `if HRP.Parent` guard is not decoration — the call is inside a
`task.delay(0.2, …)` closure and dying on a wall during that window destroys
the `HumanoidRootPart`.

### D-01a — two more unwired assets found on 2026-10-22

The Studio `SoundService.SFX.Movement` tree turned out to hold two assets the
audit had listed as "no sound" because no *call site* existed for them:

- `SFX.Movement.GetUp` — the crouch stand-up (M-18). Now wired to the
  `CrouchEnd` branch, parented to `Torso`, mirroring the `Crouch` sound.
- `SFX.Movement.Dodge` and `SFX.Movement.AirDodge` — the dodge whoosh (M-10).
  Now wired to the server `Dodge` branch, parented to `HRP`, split on the
  server-resolved `isAir` flag so a client can never claim the wrong variant.

Lesson for the next audit: **"no sound" in this repo can mean "no call site"
or "no asset" — and only Studio can tell you which.** The repo cannot.

### D-02 — weapon sound lookups are unguarded

Every `WeaponSounds[weapon].…` chain indexes a place-file folder with a
runtime-supplied key. If `CurrentWeapon` is nil, or names a weapon whose folder
lacks the sub-table, the expression evaluates to `nil` and the **next** index
errors:

```lua
WeaponSounds[char:GetAttribute("CurrentWeapon")].Blocking.BlockingStart
--                          ^nil                     ^ errors here
```

The error is raised *inside* the handler, so it aborts the rest of that function —
not just the sound. `BlockModule.ActivateBlocking` and `HitService.Normal_Hitbox`
are the highest-risk call sites because the error would skip gameplay logic that
follows the sound line. This is a live crash risk every time a weapon is added,
renamed, or temporarily unset.

**Status: accepted risk, no code change (owner triage, 2026-10-21).** The owner
guarantees every weapon folder carries the full sound sub-tree, so the nil path
is unreachable in practice. The invariant that makes this safe is recorded in
`Vault/Decision Logs/Sound Audit Triage - D-01 Fix, D-02 Accepted Risk, D-04 Deferred.md`
— anyone adding a weapon must uphold it.

### D-03 — R6-only body-part assumption

Every combat sound is parented to `eChar.Torso` / `char.Torso` / `torso`. The
project is R6 (the ragdoll system, `char.Torso`, `HitService` all assume it), so
this is consistent — but on an R15 avatar `Torso` is `nil`, `Sound.Parent = nil`,
and the sound is silently dropped while the rest of the hit still resolves. It
will not throw, so it fails as "no audio" rather than as an error.

### D-04 — all combat audio is server-played

Every combat sound is triggered by a **server** script. The sound is created on the
server and replicated to clients. Consequences:

- The swing sound for *your own* attack arrives one network round-trip late, so it
  lands visibly late against the swing animation.
- Pitch/rolloff is whatever the template says; there is no per-listener
  distance rolloff, because the parent is the character part, not the listener.
- Anything that must be frame-accurate to a client animation (swing, parry,
  hitstop) will desync by the ping.

The one exception is M-01 (climb), which is client-side — and is broken.

**Status: deferred, no code change (owner triage, 2026-10-21).** The latency was
judged negligible for now. Treated as a **deferral, not a rejection** — revisit if
combat feel ever reads as "my swing sounds late".

One consequence of leaving this alone, since the climb sound is the only
client-side sound in the project: **only the climbing player hears it.** Every
other sound is server-played and audible to everyone nearby. A bystander watching
a teammate scale a wall hears nothing. The one-line remedy, if it ever matters,
is moving the sound into the server's `Climb` branch at
`MovementServer.server.lua:537` with a matching `task.delay(0.2, …)` to preserve
the animation sync.

### D-05 — `Parry` and `APParry` share one asset

C-09 and C-10 both play `Blocking.Parry`. If AP-parry is meant to read as a
different, more committed parry, it needs its own asset. Hypr-parry (C-11) already
has its own; AP-parry does not.

### D-06 — no sound distinguishes the skill

`SlashStorm` (C-05) reuses the generic `Combat.Hit`. A skill landing should sound
like a skill. Combined with C-20 (no cast sound) and the empty `DEX`/`STR`/`AGL`/
`SPT` folders, the entire skill system is currently audio-silent except for a
borrowed hit thud.

## Priority list

| Priority | Item | Effort |
|---|---|---|
| P0 | D-01 fix the climb sound | trivial — **DONE 2026-10-22** |
| P0 | D-02 guard the `WeaponSounds` lookups (a `safeGet` helper) | small — **dropped, accepted risk** |
| P1 | Footsteps (M-08) — the single biggest hole in the whole audit | medium |
| P1 | Dodge landed (M-11) — the whoosh is wired, the evade cue is still a placeholder | small |
| P1 | Jump / double jump (M-04, M-05) — the most-used actions in the game | small |
| P2 | Skill cast + skill-specific landing audio (C-20, D-06) | medium |
| P2 | Blink (C-15) — placeholder already exists | small |
| P2 | Sprint / EX-sprint (M-06, M-07) | trivial |
| P2 | Slide / wallrun / dive (M-09, M-14, M-13) | medium |
| P3 | Fall damage / hard landing (M-20) | small |
| P3 | Damage taken / death (C-18, C-19) | small |
| P3 | Re-enable ragdoll impact sounds (C-23) | trivial (flip a flag) |
| P3 | D-05 give AP-parry its own asset | trivial (asset work) |

## Open questions for the owner

1. **Do the assets actually exist?** — **STILL OPEN.** The audit can only prove
   *which code path* plays a sound, never whether the named asset is present in
   the place. A pass through `SoundService.SFX` in Studio is required to close
   this out. This is the one thing the repo cannot answer.
2. **Client or server playback?** — **DEFERRED 2026-10-21.** D-04 is the biggest
   structural finding, but the latency was judged negligible. Moving combat audio
   to the client (fire the VFX remote, play the sound locally) would fix the
   desync but changes who hears what — a server-played sound is currently heard by
   everyone within earshot of the server event, not everyone in range. Revisit if
   combat feel reads as "my swing sounds late".
3. **Should every weapon carry the full sound sub-tree?** — **ANSWERED 2026-10-21:**
   yes, and it is the owner's job to guarantee it. No shared fallback, no
   `safeGet` helper. The invariant is written down in the Decision Log rather than
   enforced in code.
