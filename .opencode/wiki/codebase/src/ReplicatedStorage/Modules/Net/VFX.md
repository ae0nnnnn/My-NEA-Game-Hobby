---
title: VFX (ByteNet)
tags: [networking, client, module, bytenet, vfx, packets]
sourceRefs: [src/ReplicatedStorage/Modules/Net/VFX.lua]
lastReviewed: 2026-11-23
---

# VFX (ByteNet)

**Path:** `src/ReplicatedStorage/Modules/Net/VFX.lua`

## Overview

VFX is the **ByteNet namespace definition** for all visual effect packets. It defines the packet schemas for server→client (and client→server) VFX communication, replacing the legacy `Events.VFX` string-based remote. Each packet uses named struct fields for type safety and version tolerance.

**Role:** VFX packet schema registry. Single source of truth for all VFX network traffic.

**Systems interacted with:**
- [[codebase/src/ReplicatedStorage/Modules/Packages/ByteNet|ByteNet]] — networking library (v0.4.6)
- `Packages._Index["ffrostflame_bytenet@0.4.6"].bytenet.dataTypes.color3` — custom Color3 data type (3 bytes, u8-per-channel)
- All combat/movement modules — send VFX packets via `VFX.PacketName.sendToAll/sendTo`

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | Packages, BytenetStorage |
| `RunService` | Service | `game:GetService("RunService")` | Client init check |
| `ByteNet` | Module | `Packages.ByteNet` | Networking library (v0.4.6) |
| `color3` | Module | Vendored from ByteNet | Custom Color3 data type (3 bytes, u8/channel) |

---

## Color3 Data Type

**Note:** ByteNet v0.4.6 includes `color3` in `dataTypes/color3.luau` but **does not export it** in `init.luau`. This module directly requires the vendored source:
```lua
local color3 = require(Packages._Index["ffrostflame_bytenet@0.4.6"].bytenet.dataTypes.color3)()
```
**Wire Layout:** 3 bytes per color (u8 per channel: R, G, B). Native Color3 fields — no Vec3 conversion at 18 send sites.

---

## Packets (ByteNet Namespace: "VFX")

### CombatEffects
**Purpose:** Generic combat particle effect (blood, sparks, etc.).
```lua
struct {
    effect = inst,        -- ParticleEmitter-bearing model to clone
    cframe = cframe,      -- Spawn CFrame
    destroytime = float32 -- Auto-destroy delay
}
```
**Used By:** `HitService` (blood), `BlockModule` (parry/block effects).

---

### Ex_Sprint
**Purpose:** Extended sprint visual (trail/aura).
```lua
struct {
    char = inst           -- Character to apply to
}
```
**Used By:** `MovementServer` (ExSprint anim "Emit" marker).

---

### AfterImage
**Purpose:** After-image trail (dodge, blink, wallrun).
```lua
struct {
    char = inst,          -- Character
    anim = optional(inst) -- Animation to sync (optional)
}
```
**Used By:** `BlockModule` (dodge), `CombatHelper` (Blink), `CombatHelper` (Revenge).

---

### SwingEffect
**Purpose:** M1 swing particle effect.
```lua
struct {
    effect = inst,  -- ParticleEmitter model
    char = inst     -- Character (for positioning)
}
```
**Used By:** `CombatHelper` (M1 swing start).

---

### DestroyVFX
**Purpose:** Remove a VFX effect (feint cancel).
```lua
struct {
    char = inst,
    effect = inst
}
```
**Note:** Field order `char` first (vs `SwingEffect`'s `effect` first) — named fields prevent swap errors.
**Used By:** `CombatHelper.CancelAttack` (feint).

---

### Trail / TrailStop
**Purpose:** Movement trail (sprint, dodge, wallrun, jump).
```lua
Trail:      { char = inst, duration = optional(float32) }
TrailStop:  { char = inst }
```
**Used By:** `MovementServer` (sprint/dodge/wallrun/jump), `CombatHelper` (Blink/WallRunJump).

---

### HyprParry
**Purpose:** HyprParry visual (both characters).
```lua
struct {
    char = inst,  -- Attacker
    echar = inst  -- Defender (parrier)
}
```
**Used By:** `BlockModule.HyprParrying`.

---

### Highlight / HighlightBlink
**Purpose:** Character highlight (hit, crit, parry, guardbreak).
```lua
Highlight:     { char = inst, duration = float32, fill = color3, outline = color3 }
HighlightBlink: { target = inst, fill = color3, duration = float32, blinkSpeed = float32 }
```
**Used By:** `HitService` (hit/crit), `BlockModule` (parry), `Parrying` (HyprParry gold blink), `CombatHelper` (Blink/Revenge).

---

### HyprIndicator
**Purpose:** Revenge counter indicator.
```lua
struct {
    char = inst,
    cframe = cframe
}
```
**Used By:** `CombatHelper.RevengeCounter`.

---

### Windup
**Purpose:** Weapon windup telegraph (marker-based).
```lua
struct {
    char = inst,
    weaponTarget = string  -- Animation marker value (falls back to currentWeapon)
}
```
**Used By:** `CombatHelper` (M1 Windup marker).

---

### Flicker
**Purpose:** Brief character flicker (parry/feint).
```lua
struct { char = inst }
```
**Used By:** (Unused? Reserved).

---

### CustomShake
**Purpose:** Camera shake (client-only, `FireClient` → `sendTo`).
```lua
struct {
    magnitude = float32,
    roughness = float32,
    fadeIn = float32,
    fadeOut = float32
}
```
**Used By:** `BlockModule` (parry/hypr shakes), `CombatHelper` (M1 swing shake), `CombatHelper.RevengeCounter`.

---

### Skill
**Purpose:** Skill phase telegraph (multi-part skills).
```lua
struct {
    skillName = string,
    phase = string,
    char = inst,
    part = optional(uint32)  -- Multi-part index
}
```
**Used By:** (Future) multi-part skill telegraphs.

---

## Usage Patterns

### Server → All Clients
```lua
VFX.PacketName.sendToAll({ ... })
```

### Server → Specific Client
```lua
VFX.PacketName.sendTo({ ... }, player)
```

### Client → Server (rare)
```lua
VFX.PacketName.sendToServer({ ... })
```

---

## Migration Notes (Stage 1: Events.VFX → Net/VFX)

| Legacy | ByteNet | Notes |
|--------|---------|-------|
| `Events.VFX:FireAllClients("CombatEffects", effect, cframe, destroytime)` | `VFX.CombatEffects.sendToAll({effect, cframe, destroytime})` | Named fields |
| `Events.VFX:FireAllClients("Highlight", char, duration, fill, outline)` | `VFX.Highlight.sendToAll({char, duration, fill, outline})` | Color3 native |
| `Events.VFX:FireClient(plr, "CustomShake", mag, rough, fadeIn, fadeOut)` | `VFX.CustomShake.sendTo({magnitude, roughness, fadeIn, fadeOut}, plr)` | Client-only |

**Legacy `LevelUp` string call** commented out — no effect asset exists.

---

## Important Behaviour & Maintenance Notes

1. **Named Struct Fields:** All packets use named fields — prevents positional argument swap bugs (e.g., `SwingEffect` vs `DestroyVFX` field order).

2. **Color3 Native:** Custom `color3` data type (3 bytes) — no Vec3 conversion overhead at 18 send sites.

3. **Optional Fields:** `Trail.duration`, `Skill.part` — `ByteNet.optional()` for backward compatibility.

4. **Inst Serialization:** `ByteNet.inst` serializes Instance references (Character, Model, ParticleEmitter) via Roblox's reference system.

5. **Client Init:** `if RunService:IsClient() then RS:WaitForChild("BytenetStorage"):WaitForChild("VFX") end` — ensures namespace registered before client sends.

6. **Packet Versioning:** Adding fields = backward compatible (optional). Removing/reordering = breaking.

7. **Wire Layout:** Color3 = 3 bytes (R/G/B u8). Inst = Roblox reference. CFrame = 12 floats (CFrame components).

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Packages/ByteNet|ByteNet]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]
- [[codebase/src/ServerStorage/Modules/HitService|HitService]]
- [[codebase/src/ServerStorage/Modules/BlockModule|BlockModule]]
- [[codebase/src/ServerScriptService/Combat/MovementServer.server|MovementServer.server]]
- [[codebase/src/ServerStorage/Modules/Combat/CombatHelper|CombatHelper]]