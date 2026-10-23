# NPC Rig Lifecycle

Date: 2026-10-19
Status: reference
Source docs: Vault/Decision Logs/NPC Render Distance — StreamingEnabled over Manual Culling.md

How a rig enters the world, who animates it, and what has to survive a
streaming round-trip.

## Spawn (server)

`npc.new(NpcName, char?)` in `src/ServerStorage/Modules/Objects/npc.lua`:

- `CreateModel` clones the template from `RS.Models.NPC` (by NPC name, with a
  warn-and-fallback to `TestNPC`/first model when missing). All rigs are R6.
- `npc.new` parents the model into `workspace.NPC` (`NPCFolder`), sets
  `Humanoid.MaxHealth/Health` from `NPC_Info`, attaches a cloned `Brain`
  script, sets `STAT_POINTS` attributes, equips the default weapon
  (`Fractured_Kunai` hard-set), and attaches the Element module for
  `Humanoid`/`Boss` tiers.
- The default Roblox `Animate` script is **destroyed** and replaced with a
  per-instance clone of `ServerStorage/Brains/Animate.server.lua`.

## Animation (server-driven)

`Animate.server.lua` drives locomotion from `MovementObj`:
`UpdateWalkTracks()` on `Equipped`/`CurrentWeapon`/`IsLow`/`InCombat` signals
and a `Heartbeat` calling `WalkCycle()`. Sprint is range-gated
(`dist <= Aggro*0.25` → walk, else sprint); flankers force-walk. Facing uses
`Humanoid.AutoRotate = false` + yaw-only `AlignOrientation` (Responsiveness
200, MaxTorque 500k) so `MoveTo` velocity is not jammed — the same technique
the planned combat face-lock reuses.

Consequence: there is **no client-side `Animate`** on NPC rigs. Any change to
how rigs are streamed in or out must account for a server-owned animator
(see the StreamingEnabled decision log, caveat 3).

## Streaming (client-side culling)

`StreamingEnabled` is the mechanism that hides rigs that are too far — see the
decision log for why the hand-rolled alternatives were rejected. Operational
facts:

- **It is a place-level setting.** The `.rbxl` is not in the Rojo source
  (`default.project.json` maps only the seven standard containers), so it is
  toggled in Studio (Game Settings → Security) and cannot be changed at
  runtime — `Workspace.StreamingEnabled` is read-only. The radius knobs are
  place settings too; defaults are `StreamingTargetRadius` 64 studs and
  `StreamingMinDistance` 16, already inside the 50-80 stud band the design
  doc asked for.
- **Set `ModelStreamingMode = Atomic` on the `RS.Models.NPC` templates.** With
  the default integrity mode a model can stream in *partially* — head without
  torso, weapon without arm. The rigs are R6 + Humanoid, so atomic is the
  correct unit of streaming.
- **Animation must survive a stream round-trip.** NPC locomotion is
  server-driven (no client `Animate`), so when a rig streams back in it needs
  to animate again. Verify that the server `Animator` state re-replicates to
  the fresh client copy; if it does not, the fix is the split the design doc
  wanted anyway — server owns AI + physics, a client `LocalScript` in the rig
  owns the visual animation via replicated attributes.
- **`ReplicatedStorage` is not streamed.** Every client holds the rig
  *templates* in `RS.Models.NPC` whether or not an NPC is nearby, plus the
  spawned copy once it streams in — two copies of the mesh data per template.
- **Server memory and server AI are unaffected.** Streaming is client-side
  only. Culling server work (FSM tick rate, `SimplePath` recompute,
  defensive checks) is a separate manual pass.

## Destruction

`npc:Destroy()` clears `CharToNPC`, removes the NPC from its pack group
(re-promoting a Leader), destroys the Character model, and cleans
`Combat_Data` entries. The `Brain` script also tears down its own
`SimplePath` instance on `Died` / parent-loss.

## Client observers

- `StatesViewer.client.lua` (debug) scans `workspace:GetDescendants()` for
  Model + Humanoid + HRP at 10 Hz and draws combat-state billboards. Its
  `boards` map is keyed by Model instance — a streamed-out/in cycle produces a
  new client Model, so keys go stale.
- `Animate.client.lua`, `Dodge.lua`, `Wallrun.lua`, `Crouch.lua` reference
  `workspace.NPC` as a raycast filter instance; the folder persists on the
  client regardless of which children streamed in.

## Related

- Vault/Decision Logs/NPC Render Distance — StreamingEnabled over Manual Culling.md
- Vault/Documentation/Race Accessories.md
- Vault/Documentation/Movement - Rig Rotation Authority.md
