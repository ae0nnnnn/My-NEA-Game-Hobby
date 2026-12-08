# Decision: Race Accessory Physics and Mass Policy

## Date

2026-10-19

## Context

Race cosmetics (Horns, Pointed_Ears, Tail) are **bare `MeshPart`s** —
not `Accessory` instances, not Models with a `Handle`. They are welded to the
character's `Head` / `Torso` on load by
`AccessoriesManager.LoadRaceAcessories`.

Two questions came out of wiring that pipeline up:

1. **Does a welded accessory's mass change how the character moves?**
2. If it does, should race mass be a deliberate per-race stat, or should
   cosmetics stay out of the movement budget?

The first question was answered wrong on the way in, so the record here
carries the corrected analysis.

## The corrected analysis — mass does *not* change movement here

**Wallrun.** `Wallrun.lua:238-239`:

```lua
local mass = HRP.AssemblyMass * 1500
vel.MaxAxesForce = Vector3.new(mass, mass, mass)
```

A `LinearVelocity` constraint applies force toward its target velocity, capped
by `MaxAxesForce`. The acceleration cap is therefore `F / m = (m · 1500) / m =
1500` studs/s² — **the budget is proportional to mass, so the acceleration is
mass-independent**. The `× 1500` *is* the normalisation; a heavier character
gets proportionally more force and accelerates identically. Adding mass does
not make the wallrun stronger.

**Knockback.** `velocity.client.lua:39` and `BlockModule.lua:145`:

```lua
HRP:ApplyImpulse(impulseVector * HRP:GetMass())
```

The impulse is already mass-scaled, which is a deliberate normalisation
attempt. The residual sensitivity is the *denominator*: the assembly's
resulting velocity is `J / M_assembly`, and `J` tracks the HRP's fixed part
mass while `M_assembly` grows with accessories. So displacement scales as
`1 / M_assembly` — a hat's worth of mass against a character assembly of tens
of kilograms is a couple of percent. Imperceptible, which is exactly why
equipped accessories and weapons (all welded *without* `Massless`) have never
caused a problem.

**Conclusion:** assembly mass is not a movement stat in this codebase. The
earlier claim that "mass leaks into wallrun strength" was wrong — it read
`AssemblyMass × 1500` as a raw budget rather than as the normalisation it is.
The proposed "decouple the wallrun budget to a reference mass" change was
therefore unnecessary: at the base rig it is a no-op, and it would have had
us tune a constant for nothing. The earlier framing this record replaces
("make race accessories massless so races feel identical to move") is retired
for the same reason: it was arguing for a normalisation that was already there.

**One qualifier worth keeping.** The knockback term is not zero, it is
`1 / M_assembly`. "A couple of percent" is a property of *cosmetic-scale*
accessory mass against a body of tens of mass — not a property of the system
in general. A heavy accessory (armour at mass 10 against a ~20-mass assembly)
would cut knockback displacement by roughly a third. So the operative
constraint is that race parts are **cosmetic**; anything that is not cosmetic
needs the knockback sites normalised (`HRP:AssemblyMass` instead of
`HRP:GetMass()`) so displacement stops tracking the loadout.

## Decisions

### 1. Race cosmetics use the asset's default physics (reversed 2026-10-19)

The first version of this decision stripped physics from the race parts:
`Massless = true`, `CanCollide = false`, `CanQuery = false`, `Anchored = false`
on the race part and every BasePart descendant, behind a
`RACE_ACCESSORIES_PHYSICAL` constant.

**All of that was reverted on 2026-10-19 at the user's instruction.** The mass
argument rested on the wrong premise (see the corrected analysis above), and
the equipped-accessory path in the same module sets **no** physics properties
at all — so the race parts now behave identically to every other welded
accessory in the game. The constant and the `applyRaceAccessoryPhysics`
helper were removed with the revert.

The lesson worth keeping: the "massless" instinct came from reading
`AssemblyMass * 1500` as a raw force budget when it is a normalisation.
Before changing a movement formula because of a physics term, check whether
that term is already normalising.

Two things survive as **live concerns rather than code changes**:

- **Collision is a separate axis from mass.** A horn sticking out sideways can
  clip a wall during a wallrun even though the character gained no mass. The
  wallrun's own rays filter the character out (`WallChecker` excludes
  `char`), so *detection* is not confused by it — but physical clipping is
  possible. If it is ever observed, `CanCollide = false` on the race parts is
  the one-line fix, and it should be made then, on evidence.
- **Knockback tracks the loadout** as `1 / M_assembly` (see the qualifier
  above). Cosmetic-scale mass is a couple of percent and imperceptible;
  anything heavier needs the knockback sites normalised instead.

**The knob moved from the code to the asset.** The loader never overrides
physics properties, so whatever the MeshPart carries in
`RS.Models.Items.Accessories` is what the character gets. If a horn should not
collide, `CanCollide = false` (and `Massless = true`) is set **on the asset in
Studio** — the same end state as the reverted code, with no code at all. That
is the cheapest place for the decision to live, and it is where the user
wants it: no speculative machinery, one authored property, changed only on
evidence.

### 2. The attach rule for MeshPart templates

`Motor6D.Part1` is a BasePart-typed property; the engine rejects anything
else with "Unable to cast to BasePart". The rule:

> **If the template itself is a BasePart, use it directly. Otherwise look for
> `Handle`, then the first BasePart inside a Model.**

A Handle-first-only lookup returns nil for a bare MeshPart (no children to
search) and silently skipped every race accessory with a misleading "no
BasePart to weld to" warning. That version was superseded, not shipped.

### 3. Race parts live in their own folder

`char.RaceAccessories` with a `Welds` subfolder — **not** `char.Accessories`.
The equipped-accessory system expects `Accessory` instances under
`char.Accessories`; keeping cosmetic geometry out of that folder means the two
systems never see each other's contents. The custom `Animate.client.lua` uses
an `AccessoryEvent` rather than scanning the folder, so nothing else assumed
the folder's contents.

### 4. No mass policy knob

There is no physics-policy constant in the race path — the assets decide.
`AccessoriesManager` does not touch `Massless`, `CanCollide`, `CanQuery` or
`Anchored` on race parts, exactly as it does not for equipped accessories.

## Known issue left open (not part of this decision)

The **regular** accessory path (`EquipAccessory`) still assigns the
`Accessory` *instance* to `Part1`, which the engine rejects. It is only
reachable once a player wears a hat (all accessory slots default to `nil` in
`Template.SLOT_1`, so it has never run), and `ReturnAccessory` couples to the
old `Part1` semantics (it calls `Destroy()` on `Part1`), so the unequip path
has to be reworked alongside it. The race path is separate and unaffected.

## Related

- Vault/Documentation/Race Accessories.md
- Vault/Documentation/Movement - Rig Rotation Authority.md
- Vault/Documentation/NPC Rig Lifecycle.md
