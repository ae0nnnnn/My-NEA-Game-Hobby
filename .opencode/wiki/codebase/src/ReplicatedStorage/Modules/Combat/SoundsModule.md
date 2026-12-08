---
title: SoundsModule
tags: [combat, shared, module, audio, sound]
sourceRefs: [src/ReplicatedStorage/Modules/Combat/SoundsModule.lua]
lastReviewed: 2026-11-23
---

# SoundsModule

**Path:** `src/ReplicatedStorage/Modules/Combat/SoundsModule.lua`

## Overview

SoundsModule is a **minimal sound playback helper**. It clones a Sound object, parents it, plays it, and schedules cleanup via Debris (5 seconds).

**Role:** Simple sound utility. Used by both server (HitService, BlockModule, CombatHelper) and potentially client.

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `Debris` | Service | `game:GetService("Debris")` | Auto-cleanup after 5s |

---

## Functions

### PlaySound(TargetSound, Parent)

**Purpose:** Play a sound once with auto-cleanup.

**Parameters:**
- `TargetSound` (Sound) — Sound object to clone and play.
- `Parent` (Instance) — Parent for the cloned sound (usually character Torso/HRP).

**Execution Flow:**
1. `Sound = TargetSound:Clone()`
2. `Sound.Parent = Parent`
3. `Sound:Play()`
4. `Debris:AddItem(Sound, 5)` — destroys after 5 seconds.

**Returns:** `nil`.

---

## Usage Examples

```lua
-- Hit sound on victim torso
SoundsModule.PlaySound(WeaponSounds[weapon].Combat.Hit, eChar.Torso)

-- Parry sound on defender torso
SoundsModule.PlaySound(WeaponSounds[char:GetAttribute("CurrentWeapon")].Blocking.Parry, char.Torso)

-- Swing sound on attacker torso
SoundsModule.PlaySound(WeaponSounds[currentWeapon].Combat.Swing, torso)

-- Blink sound (commented out)
-- SoundsModule.PlaySound(WeaponSounds[currentWeapon].Combat.Blink, HRP)
```

---

## Important Behaviour & Maintenance Notes

1. **Fire-and-Forget:** No return value, no callback, no volume/pitch control. Pure one-shot.

2. **5-Second Cleanup:** `Debris:AddItem(Sound, 5)` — assumes sounds finish within 5s. Long sounds may be cut off.

3. **Cloning:** Clones the source Sound each call — ensures independent playback but creates garbage. OK for combat frequency.

4. **No Spatial Control:** Parents to given instance — relies on Roblox's default 3D sound behavior (RollOffMode, MaxDistance from source Sound).

5. **Shared Module:** In `ReplicatedStorage` — usable by both server and client.

5. **Extensibility:** Could be extended with volume/pitch/loop parameters, SoundGroups, or pooling for performance.

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX]] (visual counterpart)