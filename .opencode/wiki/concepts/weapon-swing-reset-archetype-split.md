# Decision: Weapon Swing Reset — Archetype Split and Ratio Model

## Date

2026-10-31

## Context

`WeaponStats.lua` handed every weapon an absolute `SwingReset` stacked on top of its swing
animation. CombatHelper re-arms M1 with `task.wait(swingReset / attackSpeed)` after the anim
(+0.7s on the final combo hit), so weight was paid twice: the anim length/windup already
carried it, then the reset added more. MED sat at 0.20–0.23 and HVY at 0.28 — Wyvern
(0.6s anim) clocked a 0.83s cycle against the kunai's (0.5s) 0.66s and felt clunky. Stats
were split only by weight band (Light/Med/Heavy/Fist), so every weapon inside a band was
byte-identical in feel.

## Decisions

### 1. Swing reset derived from anim length by ratio — ADOPTED

`SwingReset = weapon.SwingAnimBase * archetype.SwingRatio`. Anchor: the kunai's
0.16 / 0.50s anim = 0.32. `SwingAnimBase` mirrors what CombatHelper already reads as
`base` (HitEnd marker time, else track Length, at 1x speed).

### 2. Ratio FALLS as weight rises — ADOPTED

- Rejected: **flat ratio across weights** — 0.32 on a 0.8s heavy yields 0.256, barely an
  improvement over the current 0.28; the compounding stays.
- Rejected: **absolute retune only** (just lower the flat numbers) — it does not scale when
  an anim length changes and keeps weight encoded twice.
- Adopted: bands Light 0.28–0.36, Med 0.24–0.34, Heavy 0.22–0.30 (Fist 0.26–0.34). With
  anim bases Light 0.45–0.55 / Med 0.55–0.65 / Heavy 0.75–0.85 the absolute resets land at
  ~0.13–0.19 / ~0.14–0.21 / ~0.17–0.24 versus the old 0.14–0.16 / 0.20–0.23 / 0.28. The
  anim carries the weight; the dead-time gap compresses to nearly nothing.

### 3. Second axis: Archetype (weapon family) above weight — ADOPTED

Archetypes `Fists / Dagger / Sword / Spear / Scythe`, mirroring the WeaponModule base
inheritance (Kunai→Dagger, TwinSpears→Spear, ShootingStar→Scythe, DrakeFang/Wyvern→Sword).
Each archetype owns its `Weight` (the LevelDmg row) plus the whole feel block — BlockDmg,
Knockback, SwingFade, StunTime, BlockingWalkSpeed — plus its own `SwingRatio` with
Min/Max hand-tune bands. Weapon entries keep only identity and genuinely per-weapon fields
(Damage, Scaling, ChipDamage, hitbox) and may override any archetype default. This is what
lets same-weight weapons differ (Spear 0.31 vs Sword 0.27 at Med) and future fast heavies
exist. Open naming collision: WeaponBases' `Config.Archetype` currently stores the WEIGHT
string (`LevelDmg[Config.Archetype]`) — settle that name at bake-in.

### 4. Resolution at load, `getStats` contract unchanged — ADOPTED

Archetype defaults ← per-weapon fields ← computed SwingReset, flattened once at require
time, so all existing combat call sites keep reading the same flat table. Floor: keep
SwingReset ≥ 0.12 (CombatHelper warns below `swingReset/attackSpeed < 0.08`, i.e. under
1.5x attack speed). Outstanding: `SwingAnimBase` for Bare_Fists (0.45), DrakeFang (0.6) and
TwinSpears (0.55) are estimates pending Studio verification of HitEnd/Length; kunai 0.5,
Wyvern 0.6, ShootingStar 0.8 came from playtest measurements. `Katana` exists in
WeaponModule but has no WeaponStats entry — `getStats("Katana")` returns nil (pre-existing
gap).
