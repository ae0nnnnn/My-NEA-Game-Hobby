# Decision: Sound Audit Triage — D-01 Fix, D-02 Accepted Risk, D-04 Deferred

## Date
2026-10-21

## Context
A full sound audit was run over every movement and combat action in the project.
Result: `Vault/Documentation/Sound Audit - Movement and Combat Coverage.md`.

Three findings came out of it that needed an owner decision rather than a patch:

- **D-01** — `SoundsModule.PlaySound` was called with no `Parent` argument for the
  wall-climb sound, so the clone was never parented and never played. Climbing has
  been completely silent. A real bug, one argument.
- **D-02** — every combat sound is a `WeaponSounds[weapon].<Group>.<Asset>` lookup
  against the place-file folder tree, with no nil-guard. A weapon folder missing a
  sub-table raises a runtime error *inside* the handler, aborting the rest of that
  function, not just the sound line.
- **D-04** — all combat audio is triggered on the **server**. The sound is created
  server-side and replicated, so the player's own swing sound arrives one network
  round-trip late and lands visibly behind the swing animation.

## Decision

### 1. D-01 — fix the climb sound (approved and applied 2026-10-22)

Pass `HRP` as the `Parent` argument, with a liveness guard:

```lua
task.delay(0.2, function()
    if HRP.Parent then
        SoundsModule.PlaySound(SFX.SFX.Movement.ClimbSound, HRP)
    end
end)
```

Why `HRP` and not `char.Torso`: `HRP` is already a module-level local in
`Animate.client.lua`, and it is the same anchor `MovementServer.server.lua` uses
for `Movement.LeapSound`. The climb cue is a body-level sound, not a torso-level
one, and `Torso` is R6-specific for no gain.

Why the `if HRP.Parent` guard: the call sits in a `task.delay(0.2, …)` closure, and
dying on a wall during the delay destroys the `HumanoidRootPart`. Parenting a sound
to a destroyed instance is not safe.

Why the fix stays **client-side** rather than moving to the server: see
decision 3 — the playback model is explicitly out of scope right now.

### 2. D-02 — no guard. The owner guarantees asset completeness (accepted risk)

The owner confirmed that every weapon's folder in the place carries the full
`Main` / `Combat` / `Blocking` sub-tree, so the nil-lookup path is not reachable
in practice. **No code change.** The risk is accepted and recorded here so that
the next person to add or rename a weapon knows the invariant they are
responsible for keeping.

**Invariant to uphold:** when adding a weapon to `SoundService.SFX.Weapons`, that
weapon's folder must contain `Main.Equip`, `Main.UnEquip`, `Combat.Swing`,
`Combat.Hit`, `Blocking.Blocked`, `Blocking.Parry`, `Blocking.HyprParrySFX`,
`Blocking.GuardBreak`, `Blocking.BlockingStart`, `Blocking.BlockingStop`.

Note this also applies to `Combat.Blink` (currently a commented-out placeholder at
`CombatHelper.lua:658`) — if it is ever uncommented, the weapon folder needs it too.

### 3. D-04 — client vs server playback model: deferred, not ignored

The owner judged the server-side playback latency **negligible** and chose to leave
the playback model alone for now. No code change.

This is a **deferral, not a rejection**. The findings stay live in
`Vault/Documentation/Sound Audit - Movement and Combat Coverage.md` (D-04) so the
trade-off is not lost. It should be revisited if combat feel ever reads as
"my swing sounds late".

### 4. The 2026-10-22 wiring sweep — GetUp, Dodge and AirDodge

The Studio `SoundService.SFX.Movement` tree was inspected directly and turned out
to hold three assets the audit had recorded as "no sound": `GetUp`, `Dodge` and
`AirDodge`. They existed; nothing called them. All three are now wired.

**`GetUp` → the `CrouchEnd` branch** (`MovementServer.server.lua`), parented to
`Torso`, immediately before `MovementObj.States.IsCrouching = false`. It mirrors
the `Crouch` sound on `CrouchStart` exactly — same branch shape, same parent,
same server-side call — so crouching down and standing back up read as one pair
instead of a one-sided stutter.

**`Dodge` / `AirDodge` → the server `Dodge` branch** (`MovementServer.server.lua`),
parented to `HRP`, split on the server-resolved `isAir` flag:

```lua
local isAir = Validator.IsAirborne(plr)
if isAir then
    Config.DashDur = MovementData.Data.DodgeCruiseEnd
        + (MovementData.Data.AirDodgeDuration - MovementData.Data.DodgeAccelTime - 0.07)
    -- Air dodges get their own whoosh asset; ground and spot share the ground one.
    SoundsModule.PlaySound(SFX.SFX.Movement.AirDodge, HRP)
else
    SoundsModule.PlaySound(SFX.SFX.Movement.Dodge, HRP)
end
```

Three placement decisions inside that snippet, each deliberate:

1. **After the stamina and attribute gates.** A spoofed or stamina-denied dodge
   must not make a whoosh. The sound is feedback for an *accepted* action.
2. **After `isAir` resolves server-side.** The variant is chosen from the
   server's authoritative airborne state, never from a client claim — the same
   reason the rest of the branch uses `Validator.IsAirborne` instead of trusting
   the client.
3. **Server-side, not client-side.** This makes the dodge audible to everyone
   nearby rather than only to the dodger — the same reasoning that keeps
   `Crouch` and `LeapSound` server-side. The cost is one round-trip of latency
   on the dodger's own whoosh, which the owner has judged negligible (decision
   3). The client-side alternative is a two-line change in `Dodge.lua` at the
   point where `Dodge.Type` is set, and it would be instant but exclusive to the
   dodger.

Ground and spot dodges share the `Dodge` asset because no separate spot asset
exists; a spot dodge is a dodge in place, so the same whoosh reads correctly.

## Consequences

- Climbing gains audio on the next playtest — the first time that action has ever
  made a sound.
- Crouch down/up, ground dodge, air dodge and the wall climb now all have audio
  (2026-10-22). Movement sound coverage went from an effective **2 actions** to
  **6 of 20**.
- The three assets that were wired (M-01, M-10, M-18) were all *silent* or
  *unwired* rather than *missing*. A sound audit that only reads the repo cannot
  tell those apart — it needs one look at the Studio tree. Treat any "no sound"
  row in the audit as "unverified" until Studio has been checked.
- A new invariant exists (decision 2) with no automated enforcement. It lives only
  in this log and in the owner's head. A future weapon without the full sound
  sub-tree will crash the handler that plays the sound, not just skip it.
- The client/server audio model stays inconsistent, because the climb sound is the
  one client-side sound in the project. This is accepted for now, but it has a
  concrete side effect worth remembering:

  **The climb sound is only heard by the player climbing.** Every other sound in
  the project is server-played and therefore audible to everyone in earshot. A
  bystander watching a teammate scale a wall hears nothing. If that ever needs
  fixing, it is a one-line move of the sound into the server's `Climb` branch in
  `MovementServer.server.lua:537` (with a matching `task.delay(0.2, …)` to preserve
  the animation sync) — not a rewrite.

## Open items carried forward

- Footsteps (M-08) — the largest hole in the whole audit. Zero footstep code
  exists in the project.
- Dodge **landed** (M-11) — the whoosh is wired, but the successful-evade cue at
  `BlockModule.lua:600` is still waiting on an asset.
- Jump / double jump (M-04, M-05) — the most-used actions in the game, both silent.
- Skill audio (C-20, D-06) — the `DEX` / `STR` / `AGL` / `SPT` skill folders are
  empty and `SlashStorm` borrows the generic `Combat.Hit`.
