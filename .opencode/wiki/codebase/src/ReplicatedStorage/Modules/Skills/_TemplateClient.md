---
title: _TemplateClient
tags: [combat, client, module, skill, vfx, template]
sourceRefs: [src/ReplicatedStorage/Modules/Skills/_TemplateClient.lua]
lastReviewed: 2026-11-23
---

# _TemplateClient

**Path:** `src/ReplicatedStorage/Modules/Skills/_TemplateClient.lua`

## Overview

_TemplateClient is the **template for per-skill client VFX modules** (Plan A0 client skill master). Each skill gets its own client module (e.g., `Skills/Stats/WPN/SlashStormClient.lua`) that implements the three phase hooks. The dispatcher only scans `Stats/` and `Movesets/` trees, so this template at the Skills root is never dispatched.

**Role:** Skill VFX contract. Defines the three-phase hook interface for skill visual effects.

**Server Wire Format (SkillMasterController.FireSkillPhase):**
```
Net/VFX.Skill.sendToAll {
    skillName = string,
    phase = "Windup" | "Fire" | "End",
    char = Model,
    part = number?  -- multi-part index
}
```

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `EffectsModule` | Module | `RS.Modules.Combat.EffectsModule` | Shared VFX primitives (compose only) |

---

## Rules

1. **Location:** Place skill client module in `Skills/Stats/<STAT>/<SkillName>Client.lua` or `Skills/Movesets/<Element>/<SkillName>Client.lua`.
2. **Dispatcher:** Only scans `Stats/` and `Movesets/` trees — this template at root is ignored.
3. **VFX Primitives Only:** NO raw `TweenService` / `Debris` — compose from `EffectsModule` (`EmitEffect`, `GlassPulse`, `Flicker`, `Highlight`, etc.).
4. **Phase Contract:** Implement the three hooks below; delete unused phases.

---

## Phase Hooks

### Windup(char, part?)

**When:** Windup animation marker reached (telegraph/indicator/swell).

**Parameters:**
- `char` (Model) — Skill caster's character.
- `part` (number?) — Multi-part skill index (nil for single-part).

**Purpose:** Telegraph/indicator/swell VFX before the hit.

**Example:** Charge particle swell, screen flash, sound buildup.

---

### Fire(char, part?, hitInfo?)

**When:** HitStart marker reached (the hit moment VFX).

**Parameters:**
- `char` (Model) — Skill caster's character.
- `part` (number?) — Multi-part index.
- `hitInfo` (any?) — Hit data (target, position, etc.).

**Purpose:** Hit moment VFX — impact, damage numbers, hit particles.

**Example:** Impact burst, hit sound, damage number, screen shake.

---

### End(char, part?)

**When:** HitEnd marker reached (cleanup/release).

**Parameters:**
- `char` (Model) — Skill caster's character.
- `part` (number?) — Multi-part index.

**Purpose:** Cleanup/release — fade out particles, stop sounds, release resources.

**Example:** Particle fade, sound stop, trail end.

---

## Usage Example (SlashStormClient.lua)

```lua
local SlashStormClient = {}
local EffectsModule = require(RS.Modules.Combat.EffectsModule)

function SlashStormClient.Windup(char, part)
    -- Windup telegraph: charge particles, screen glow
    EffectsModule.GlassPulse(char.HumanoidRootPart.CFrame, {
        startSize = 2,
        endSize = 8,
        duration = 0.5,
        stretch = "Uniform"
    })
end

function SlashStormClient.Fire(char, part, hitInfo)
    -- Hit impact: burst, slash lines, screen shake
    EffectsModule.EmitEffect(RS.Effects.Skills.SlashStorm.Hit, hitInfo.cframe, 2)
    EffectsModule.Highlight(hitInfo.target, 0.3, Color3.new(1,0,0), Color3.new(1,0.5,0))
end

function SlashStormClient.End(char, part)
    -- Cleanup: fade trails, stop sounds
    -- (handled by EffectModule primitives' auto-cleanup)
end

return SlashStormClient
```

---

## Important Behaviour & Maintenance Notes

1. **Dispatcher Scans:** Only `Stats/` and `Movesets/` subtrees — template at root is safe.

2. **No Raw TweenService/Debris:** Use `EffectsModule` primitives (`EmitEffect`, `GlassPulse`, `Flicker`, `Highlight`, `FadeViewportGhost`, `triggerEffects`). They handle cleanup, pooling, and safety.

3. **Multi-Part Skills:** `part` parameter distinguishes phases per hit (e.g., SlashStorm part 1-40). Single-part skills receive `nil`.

4. **Server Wire:** `Net/VFX.Skill` packet with `skillName`, `phase`, `char`, `part`. Client dispatcher routes to skill's phase hook.

5. **hitInfo:** Passed to `Fire` — contains hit data (target, position, damage, etc.) from server.

6. **Template Location:** Deliberately at Skills root (not in Stats/Movesets) so dispatcher ignores it.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Combat/EffectsModule|EffectsModule]]
- [[codebase/src/ReplicatedStorage/Modules/Net/VFX|VFX (ByteNet)]]
- [[codebase/src/ServerStorage/Modules/Combat/SkillMasterController|SkillMasterController]]
- [[codebase/src/ReplicatedStorage/Modules/Skills/ClientSkillMasterController|ClientSkillMasterController]]