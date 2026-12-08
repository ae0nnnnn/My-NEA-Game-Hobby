---
title: ReplicatedStorage Events & Remotes
tags: [remotes, events, networking, replicatedstorage]
sourceRefs: [src/ReplicatedStorage/Events]
lastReviewed: 2026-11-23
---

# ReplicatedStorage Events & Remotes

Centralised reference for RemoteEvents, RemoteFunctions, BindableEvents, and BindableFunctions under `ReplicatedStorage.Events`.

## Stamina

**Type:** `RemoteEvent`

**Purpose:** Client notification for insufficient stamina. Fired from server when a player attempts an action without enough stamina. The server still processes the charge logic; this remote only triggers a client-side warning UI.

**Usage:** Server → Client (one-way notification). Payload: a number (appears to be a warning code/type, e.g., `10` for "not enough stamina").

**Callers:**
- `src/ServerStorage/Modules/Other/Helpful` — `ManageStamina` on failure (Dodge, Swing, Skill, Sprint, EXSprint, Block, Parry, DodgeRoll, WallRun, DoubleJump, GroundBounce, Dive)

**Directionality:** Server → Client

**Behaviour:**
- Fired via `StaminaEvent:FireClient(plr, 10)` where `plr` is the Player from the character
- A missing fire is a missing client warning only — the server charge still runs (or fails)
- Client handler likely in `ClientHelpfull` or a UI LocalScript

**Location:** `ReplicatedStorage.Events.Stamina`

---

## MovementEvent

**Type:** `RemoteEvent`

**Purpose:** Movement state commands from server to client. Used for forced movement actions (stop sprint, hypr parry knockback, dodge success/landed signals) and potentially client→server movement input.

**Usage:** Primarily Server → Client for forced actions. Payload: `(action: string, ...args)` where action determines the command.

**Callers:**
- `src/ServerStorage/Modules/BlockModule` — `ActivateBlocking` (player): `FireClient(plr, "ForceAction", "StopSprint")`; `HyprParrying` (player attacker): `FireClient(plr, "HyprParry", eChar)`; `Dodging` (spot): `FireClient(ePlr, "DodgeSuccessCancel")`; `Dodging` (directional): `FireClient(dodgerPlr, "DodgeLanded")`

**Directionality:** Server → Client (command), potentially Client → Server (input)

**Known Actions:**
| Action | Payload | Purpose |
|--------|---------|---------|
| `"ForceAction", "StopSprint"` | — | Forces client to exit sprint (used on block start) |
| `"HyprParry"` | `eChar: Model` | Triggers client-side hypr parry knockback/recovery anim |
| `"DodgeSuccessCancel"` | — | Spot dodge success — mints client stamina pool, ends recovery early |
| `"DodgeLanded"` | — | Directional dodge success — mints client stamina pool |

**Behaviour:**
- Player-only (NPCs use server-side `GlobalSpeedMult`/`HyprKnockback` instead)
- `StopSprint` replaces legacy hard `WalkSpeed=6` slow; just kills sprint + locks jump
- `HyprParry` fires on attacker (not defender) to trigger their knockback recovery
- `DodgeSuccessCancel` / `DodgeLanded` mint the dodger's client-side predicted stamina pool

**Location:** `ReplicatedStorage.Events.Movement`

---

## CombatEvent

**Type:** `RemoteEvent` (inferred — not yet fully documented)

**Purpose:** General combat networking (hit registration, skill activation, etc.)

**Callers:** CombatServer, SkillCastServer, various skill modules

**Directionality:** Bidirectional (Client ↔ Server)

**Location:** `ReplicatedStorage.Events.CombatEvent`

---

## VFXEvent / Net.VFX Packets

**Type:** `RemoteEvent` (legacy string) → **ByteNet packets** via `ReplicatedStorage.Modules.Net.VFX` (current)

**Purpose:** Visual effect replication (particles, impacts, trails, highlights, camera shake, afterimages). Migrated from string-based `VFXEvent:FireAllClients("action", ...)` to typed ByteNet packets.

**Callers:**
- `src/ServerStorage/Modules/BlockModule` — `VFX.HyprParry.sendToAll`, `VFX.CombatEffects.sendToAll`, `VFX.CustomShake.sendTo`, `VFX.Highlight.sendToAll`, `VFX.AfterImage.sendToAll`
- Various combat/skill/VFX modules

**Directionality:** Server → Client (broadcast or targeted)

**Known Packet Types (via Net.VFX):**
| Packet | Purpose |
|--------|---------|
| `HyprParry` | Hypr parry impact visuals (both characters) |
| `CombatEffects` | Parry/Block/GuardBreak effects at cframe |
| `CustomShake` | Camera shake (magnitude, roughness, fadeIn, fadeOut) |
| `Highlight` | Character outline/fill highlight (duration, colors) |
| `AfterImage` | Dodge afterimage trail (char, anim) |

**Location:** `ReplicatedStorage.Modules.Net.VFX` (ByteNet definitions), legacy `ReplicatedStorage.Events.VFX`

---

## SkillEvent

**Type:** `RemoteEvent` (inferred — not yet fully documented)

**Purpose:** Skill casting/activation networking

**Callers:** Skills_Manger, ClientSkillMasterController, individual skill modules

**Directionality:** Bidirectional

**Location:** `ReplicatedStorage.Events.SkillEvent`

---

## InventoryEvent

**Type:** `RemoteEvent` (inferred — not yet fully documented)

**Purpose:** Inventory management (equip, unequip, use item)

**Callers:** InventoryServer, InventoryClient

**Directionality:** Bidirectional

**Location:** `ReplicatedStorage.Events.InventoryEvent`

---

## DialogueEvent

**Type:** `RemoteEvent` (inferred — not yet fully documented)

**Purpose:** Dialogue system networking

**Callers:** DialogueServer, DialogueHandler

**Directionality:** Bidirectional

**Location:** `ReplicatedStorage.Events.DialogueEvent`

---

## PartyEvent

**Type:** `RemoteEvent` (inferred — not yet fully documented)

**Purpose:** Party system networking (invite, join, leave)

**Callers:** PartyService

**Directionality:** Bidirectional

**Location:** `ReplicatedStorage.Events.PartyEvent`

---

## DataEvent

**Type:** `RemoteEvent` (inferred — not yet fully documented)

**Purpose:** Player data synchronization (stats, progression, settings)

**Callers:** DataManager, ProfileStore

**Directionality:** Server → Client

**Location:** `ReplicatedStorage.Events.DataEvent`

---

## Notes

- Events marked "inferred" need source verification from the actual instance hierarchy
- This file should be updated as each remote is documented from its callers
- Use `[[codebase/src/ReplicatedStorage/Events/Remotes#Stamina|Stamina]]` to link from script documentation
- VFX system migrated to ByteNet (`ReplicatedStorage.Modules.Net.VFX`); legacy string remote may still exist but is deprecated