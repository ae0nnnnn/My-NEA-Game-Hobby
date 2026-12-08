# Decision: NPC Render Distance — StreamingEnabled over Manual Culling

## Date
2026-10-19

## Context
The Great NPC Rebirth doc's *Notes for future* carried an unresolved plan for
hiding NPCs that are too far from the player:

- strip the server rig down to three parts (head / torso / HRP) and let
  clients load meshes, templates, appearance and animations,
- keep the full rig on the server for now, and have the *client* deload the
  rig past a 50-80 stud "render distance",
- open question: "does transparency 1 reduce the load?" — if not, swap in a
  1x1x1 placeholder part carrying the rig's name and health, delete it via
  `HealthChanged`,
- park the far rigs in a new client-side `ReplicatedStorage` folder called
  `ActiveRigs` (not in workspace → presumably not rendered),
- and while at it: only run "Leader"/"Aggressor" pathfinding math inside that
  same 50-80 stud zone, to save server compute.

Aeon asked the obvious question: doesn't `StreamingEnabled` already do the
"hide distant NPCs" part?

## Decision

1. **The client-side culling is `StreamingEnabled`.** Enable it in Studio
   (Game Settings → Security). Instances outside a client's streaming radius
   are removed from that client's tree entirely — no memory, no physics, no
   render. The `ActiveRigs` folder, the 1x1x1 placeholder, the
   transparency-1 "deload", and the `HealthChanged` cleanup are all
   **rejected**.
2. **Set `ModelStreamingMode = Atomic`** on the `RS.Models.NPC` rig templates
   so a rig streams in whole rather than partially (head without torso).
3. **Keep the full rig on the server.** `Humanoid:MoveTo` and `SimplePath`
   need the Humanoid; stripping meshes saves nothing meaningful. The cost
   driver is NPC count, not rig complexity.
4. **The server-compute half is a separate, manual pass** (AI LOD): distance-
   gated FSM tick rate, skip `SimplePath` recompute and defensive work beyond
   a distance. Streaming is client-side only and does nothing for it.

## Rationale

- A transparent part still exists, still replicates, still costs client memory
  and physics — the doc's own open question, now answered: it does not
  reduce load. Only *removal* does.
- Parking a rig in `ReplicatedStorage` on the client does nothing on its own:
  the original rig is still in `workspace` on the server, so the client still
  holds it. To make that plan work you would have to destroy the workspace
  copy client-side, which fights the streaming system (client destroys the
  instance, streaming re-creates it → churn). It is a buggier
  re-implementation of a built-in.
- `HealthChanged` cleanup is redundant: when the server destroys the NPC, the
  streamed client copy disappears on its own.
- `StreamingEnabled` is a **place-level** setting — the `.rbxl` is not in the
  Rojo source (`default.project.json` maps only the seven standard
  containers), so it has to be set in Studio; `Workspace.StreamingEnabled` is
  read-only at runtime. Default radius (64 / 16 studs) already sits inside the
  50-80 stud band the doc wanted.
- Server memory is not the pain point that motivated the rig-stripping idea,
  so the plan was solving a problem that did not exist while creating a real
  one (client/streaming churn).

## Consequences

- Zero code written. The client half is a Studio setting plus one property on
  the rig templates.
- NPC animation is server-driven (`npc.new` destroys the default `Animate` and
  clones `Animate.server.lua`), so a rig that streams back in must animate
  again. To be verified in Studio: if the server `Animator` state does not
  re-replicate to the fresh client copy, the fix is the split the doc wanted
  anyway — server owns AI + physics, a client `LocalScript` in the rig owns the
  visual animation via replicated attributes.
- Client code must tolerate a missing NPC: `StatesViewer.client.lua` keys its
  board table by Model instance, and a stream-out/in cycle produces a *new*
  client Model, so stale keys accumulate (minor).
- `ReplicatedStorage` is not streamed: every client holds the rig templates
  whether or not an NPC is nearby, plus the spawned copy once streamed in.

## References

- `Vault/Documentation/the Great NPC Rebirth -- Brain Transplant, Optimsations, Division of Labour and actually using our legs.md`
  — *Update 2026-10-19 — Render distance: StreamingEnabled, not ActiveRigs*
- `Vault/Documentation/NPC Rig Lifecycle.md` — reference note for the rig's
  spawn / animation / streaming lifecycle (the operational half of this
  decision)
