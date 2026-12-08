---
title: ByteNet 0.4.6 API pin (static spike results)
tags: [networking, bytenet, spike, api-reference, gotchas]
sourceRefs:
  - src/ReplicatedStorage/Modules/Packages/_Index/ffrostflame_bytenet@0.4.6/bytenet/src/init.luau
  - src/ReplicatedStorage/Modules/Net/Spike.lua
  - src/ServerScriptService/Spike/ByteNetSpike.server.lua
  - src/StarterPlayer/StarterPlayerScripts/ByteNetSpike.client.lua
  - Vault/Documentation/Networking Bridge - Design Option.md
lastReviewed: 2026-11-15
---

# ByteNet 0.4.6 API pin (static spike results)

Answers pinned by reading the shipped 0.4.6 source (installed under
`Modules/Packages/_Index/ffrostflame_bytenet@0.4.6/`) and confirmed by
the 2026-11-15 F5 runtime gate. See
[[concepts/networking-bridge-bytenet-options]] for why ByteNet was chosen.

## Flat API (not `dataTypes.*()`)

`init.luau` exports values, not factories, for scalars:

- Values: `struct`, `string`, `float32`, `float64`, `uint8/16/32`,
  `int8/16/32`, `cframe`, `vec2`, `vec3`, `buff`, `inst`, `unknown`,
  `nothing`, `bool`.
- Functions: `array(t)`, `optional(t)`, `map(keyT, valT)`,
  `definePacket`, `defineNamespace`.
- **No Color3 in the export table** — `color3.luau` exists but is absent
  from `init.luau`'s exports. **Wired anyway (2026-11-15)**: the file is a
  complete `dataTypeInterface` (u8-per-channel, factory shape identical to
  `vec3`) — `Net/VFX.lua` requires + instantiates it directly
  (`require(Packages._Index["ffrostflame_bytenet@0.4.6"].bytenet.dataTypes.color3)()`),
  vendored source untouched, giving native Color3 struct fields (3 bytes
  each, no conversion at send sites). Use this pattern for new color-bearing
  namespaces; `vec3` fallback remains for ad-hoc use.
- **DataModel path ≠ filesystem path** (hit live 2026-11-15, `Net/VFX:28`:
  "src is not a valid member of ModuleScript ...bytenet"). The package's
  `default.project.json` maps its root to `$path: src`, so in-game
  `_Index["ffrostflame_bytenet@0.4.6"].bytenet` IS the `src` folder
  (`src/init.luau` → a ModuleScript named `bytenet`; subfolders become its
  children). There is NO `.src` member. Reach internals at
  `.bytenet.dataTypes.color3`, `.bytenet.process.bufferWriter`, etc.
  Never copy filesystem paths into requires for this package.

## Send/listen signatures (payload first)

- Server: `sendTo(data, player)`, `sendToAll(data)`,
  `sendToAllExcept(data, except)`, `sendToList(data, players)`.
- Client: `send(data)`.
- `listen(cb)`: server cb gets `(data, player)`; client cb gets `(data)`.
- Wrong-side call (`send` on server, `sendTo*` on client) errors via a
  metatable `__index` guard.

## Gotchas

1. **Init order**: server must `require` every Net namespace module at
   boot (creates `BytenetStorage` Folder + per-namespace StringValue,
   assigns packet IDs). Client `values.access()` uses `FindFirstChild`,
   not `WaitForChild` — a client requiring its namespace before the
   server errors. **Guard**: `ReplicatedStorage:WaitForChild("BytenetStorage")
   :WaitForChild("<ns>")` before the require (in `Net/Spike.lua`).
2. **`sendTo` is payload-first `(data, player)`** — calling it
   `(player, data)` uses the data table as the Player key: nil channel →
   `bufferWriter:148 attempt to index nil with 'size'`. Hit live in the
   spike (directed hello never arrived); fixed 2026-11-15. Same order for
   `sendToAllExcept`/`sendToList`.
3. **Malformed buffers don't crash**: `onServerEvent` silently drops
   non-buffer payloads. `read()` has no pcall — garbage packet ID →
   `read:41 attempt to index nil with 'reader'`; truncated payload →
   `dataTypes/string:13 buffer access out of bounds`. Both surface as
   Roblox error logs; connection and server survive; listeners are
   `task.spawn`-isolated. Policy wrappers pcall-guard for error-spam
   hygiene, not safety. (All confirmed at runtime 2026-11-15.)
4. **Wrong-type sends throw at the call site** (raw `buffer.write*`) —
   confirmed both sides (`bufferWriter:99 writeu32 ... got string`).
   Exception: string fields coerce numbers (`string.len(12345)` works) —
   test wrong-types against numeric fields.
5. **NaN passes with no validation** anywhere in the write path —
   confirmed both directions (`v ~= v` true on each peer, including over
   the unreliable channel). The semantic policy layer is mandatory.
6. **`inst` fields serialize client-supplied references as-is** (via a
   u8-indexed references array) — every server handler needs a
   descendance check (runtime probe: `descendsIntoCharacter=false` for a
   Workspace character reference).
7. Remotes `ByteNetReliable` (RemoteEvent) + `ByteNetUnreliable`
   (UnreliableRemoteEvent) are created in ReplicatedStorage on require;
   batches flush on Heartbeat.
8. **PlayerAdded ordering race**: a `sendTo` from your *own*
   `PlayerAdded` handler can fire before ByteNet's internal handler has
   created that player's channel — same `bufferWriter:148 nil 'size'`
   failure, even when ByteNet was required first (our entry 47.912 vs
   ByteNet channel creation 47.913, identical module state — duplicate
   module instances ruled out; connection order did not predict firing
   order). **Rule: `task.defer` sends from `PlayerAdded`** — verified
   2026-11-15 16:23 run (retry `ok=true`, client received
   `"directed hello"`).

## Runtime gate results (2026-11-15 F5)

- Hello round trip both directions; NaN survived both ways.
- Wrong-type throws both sides (pcall caught; script survived).
- Garbage ID 200 + truncated payload → error logs only; server survived;
  non-buffer payload silently dropped (no log).
- 60-ping burst all delivered; 10 unreliable packets all delivered
  (Studio localhost shows no loss).
- Directed `sendTo` confirmed on the confirm run (16:23): first attempt
  inside our `PlayerAdded` failed (nil channel, gotcha 8), `task.defer`
  retry succeeded, client received `"directed hello"` tick=5717.39.
- Only failures: payload-first arg swap (gotcha 2) + PlayerAdded race
  (gotcha 8) — both diagnosed and fixed in the spike.

## Spike files (deleted 2026-11-15)

- `src/ReplicatedStorage/Modules/Net/Spike.lua` — namespace `Spike` with
  packets `hello` (s→c), `ping` (c→s, NaN field), `probe` (c→s, inst),
  `cosmo` (c→s, unreliable).
- `src/ServerScriptService/Spike/ByteNetSpike.server.lua` — requires the
  namespace first, listens all four, sends hellos, tests wrong-type.
- `src/StarterPlayer/StarterPlayerScripts/ByteNetSpike.client.lua` —
  round trip, NaN ping, wrong-type, garbage-ID + truncated buffer at
  `ByteNetReliable`, 60-ping burst, 10 unreliable packets.

*Runtime answers recorded above (2026-11-15 F5 gate; confirm runs 16:23
directed hello green — PlayerAdded race documented as gotcha 8 — and
16:51 post-strip run green with pristine vendored source). Spike files
deleted 2026-11-15.*

## Related

- [[concepts/networking-bridge-bytenet-options]] — decision + landscape.
- `Vault/Documentation/Networking Bridge - Design Option.md` § Spike
  checklist — authoritative status per item.
