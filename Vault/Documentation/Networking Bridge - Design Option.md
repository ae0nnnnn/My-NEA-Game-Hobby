# Networking Bridge — ByteNet Design (Option B)

**Status:** DECIDED 2026-11-15 — Option B: **ByteNet transport + hand-built policy layer**. Spike runtime gate PASSED 2026-11-15 (F5): all checklist items answered; two bugs found + fixed (`sendTo` arg-order; PlayerAdded ordering race → `task.defer` retry — directed hello confirmed on the 16:23 run). Spike files deleted after the 16:51 post-strip confirm F5 (green with pristine vendored source). **Stage 1 CODE COMPLETE 2026-11-15** — all 12 sender files + 3 listeners migrated to `Net/VFX` packets (18 files, selene 0 errors, zero live `Events.VFX` traffic); awaiting the F5 parity gate (identical visuals), then cleanup step 6 (delete the `Events.VFX` remote).
**Date:** 2026-08-06 (original hand-rolled Bridge draft)
**Updated:** 2026-11-15 — ByteNet decision (supersedes the old "user wants to do it by hand" status and the `Bridge.lua` engine draft); staleness audit applied (line refs → symbol names, event inventory refreshed, motivating-bug status recorded, old draft's validation bugs mooted); policy layer carried over from the 2026-09-15 revision.
**Context:** Drafted after a silent-arg-drop bug in `Parrying.lua` (`VFX_Event:FireAllClients("HighlightBlink", ..., 0.1, 2, 0.1)` — extra `0.1` silently dropped by the client's positional destructure in `CombatVFXHandler`). That specific bug has since been fixed (the call now passes exactly 4 args); the *class* of bug — zero validation on a loose string+vararg protocol — remains everywhere and is what this design kills.

## Decision (2026-11-15)

The plan splits into two layers; only one of them a library provides:

1. **Transport/protocol layer** — typed schemas, arity/type checking, serialization. **→ ByteNet.**
2. **Policy layer** — range-filtered broadcast, inbound rate limiting, honeypots, anticheat violation table, deceptive kick codes, semantic validation. **→ hand-built, exactly as specced below. No library provides any of this.**

ByteNet replaces roughly the first third of the old draft (the `Bridge.lua` core). Everything from "Range-filtered broadcast" downward survives unchanged in intent and is rewritten below to sit on ByteNet's API.

### Library landscape (audited 2026-11-15)

| Library | State | Verdict |
|---|---|---|
| **ByteNet** (ffrostflame on Wally, MIT) | v0.4.6 installed; no release since Mar 2024, not archived | **CHOSEN** — strict struct packets, buffer serialization, managed remotes, reliable+unreliable channels |
| ByteNet Max (fork) | v0.2.1 Nov 2024 | deferred — only needed for typed request/response (`queries`); no such need today |
| BridgeNet2 (same author) | v1.0.0 2023, rewrite rc 2024 | rejected — author himself recommends ByteNet over it; no request/response |
| Zap | maintained | rejected — requires a Rust CLI codegen step; poor fit for this Rojo/selene workflow |
| Red | archived Dec 2025 | rejected — dead |
| Knit | archived Jul 2024 | rejected — dead, and was a framework not a transport |
| Hand-rolled Bridge (old draft) | never implemented | rejected for now — see rationale |

### Why ByteNet over the hand-rolled bridge

- **Kills the silent-arg-drop class at the wire.** A packet is a fixed struct: wrong arity or wrong type fails serialization/deserialization loudly instead of a positional destructure silently swallowing extras.
- **Named fields kill positional bugs entirely.** The old draft validated positional varargs against an alphabetically-sorted schema dictionary — broken by design. With structs there is no positional layer to get wrong.
- **No manual remote plumbing** — ByteNet creates/manages its remotes (no more find-or-create in `PassiveManger`, etc.).
- **Unreliable channel** available for future high-frequency cosmetic traffic (opt-in per packet, default reliable).
- **Bandwidth**: buffer binary serialization vs vararg Luau tables. Modest for this game's bursty gameplay traffic today, free upside later.
- **Pure Luau, MIT, zero dependencies** — vendorable into the existing `Modules/Packages` pattern; if ByteNet ever rots, we own the copy and the migration off it is mechanical (schemas are ours).

### What ByteNet does NOT provide (why the rest of this doc exists)

- Semantic inbound validation: NaN/inf, magnitude clamps, Instance descendance, trusted origins, UID/data existence — a struct accepts a perfectly-typed NaN.
- Rate limiting, range-filtered broadcast, honeypots, anticheat violations, kick codes.
- Request/response — only via the ByteNet Max fork; deferred (today's two RemoteFunctions, `GetInventory` and `InfoRequest`, stay vanilla).

### Risks / mitigations

- **Soft maintenance** (no release since Mar 2024): mitigated by vendoring — we pin a known-good copy; no runtime dependency on upstream activity.
- **Not drop-in**: ByteNet owns its remotes, so migration is staged per remote (plan below); `RS.Events` keeps unmigrated remotes alongside ByteNet's with no conflict.
- **Both-sides init**: server must initialize first (creates the remotes; client resolves them). **Spike-answered**: server requires all Net modules at boot; client modules guard with `WaitForChild` (see `Net/Spike.lua`).
- **Exploit-facing unknown**: what the server does when a client pushes a malformed buffer onto a ByteNet remote. **Spike-answered (static)**: no crash, no disconnect — just per-packet Roblox error logs; policy listeners get pcall-guarded for spam hygiene.

## What replaces what (old draft → ByteNet)

| Old draft (hand Bridge) | Option B |
|---|---|
| `Bridge.lua` core module | ByteNet itself (vendored) |
| `Bridge:Define(action, schema)` | `ByteNet.defineNamespace` + `definePacket({ value = struct })` in `Net/*.lua` |
| `Bridge:FireAllClients(action, ...)` | `packets.X.sendToAll(struct)` |
| `Bridge:FireClient(plr, action, ...)` | `packets.X.sendTo(struct, plr)` (payload first) |
| `Bridge:FireServer(action, ...)` | `packets.X.send(struct)` |
| `Bridge:On(action, handler)` | `packets.X.listen(handler)` |
| `_validateOut` (warn nicety) | gone — serialization fails loudly at the call site (spike: confirm it throws, not silently drops) |
| `_validateIn` (semantic) | **kept** — policy-layer wrapper around every server `listen` (see Inbound validation) |
| `Bridge:Request / OnRequest` | deferred — ByteNet Max `queries` if a real need appears |
| Honeypot as a bridge action | **revised** — raw trap RemoteEvent, never a shared packet (see Honeypots) |

## Packet definition design

Shared packet modules live at `ReplicatedStorage/Modules/Net/` (same require surface as every other module). One file per migrated remote namespace. Both server and client require the same file.

```lua
-- ReplicatedStorage/Modules/Net/VFX.lua
local ByteNet = require(ReplicatedStorage.Modules.Packages.ByteNet)

return ByteNet.defineNamespace("VFX", function()
	return {
		HighlightBlink = ByteNet.definePacket({
			value = ByteNet.struct({
				target     = ByteNet.inst,
				rgb        = ByteNet.vec3,  -- Color3 has NO native type in 0.4.6 (see note)
				duration   = ByteNet.float32,
				blinkSpeed = ByteNet.float32,
			}),
		}),
		CombatEffects = ByteNet.definePacket({
			value = ByteNet.struct({
				effect      = ByteNet.inst,
				cframe      = ByteNet.cframe,
				destroytime = ByteNet.float32,
			}),
		}),
		-- ... one packet per current string action
	}
end)
```

> **API pinned from shipped 0.4.6 source (2026-11-15 static spike).** The
> flat style above is correct: `ByteNet.struct/string/float32/float64/uint32/
> inst/cframe/vec3/bool/...` as values, `array/optional/map` as functions.
> The website's `dataTypes.x()` call style does not exist in 0.4.6.
> **No Color3 in the export table** — `color3.luau` exists in the package
> but is absent from `init.luau`'s export table. It is nevertheless a
> complete `dataTypeInterface`, so `Net/VFX.lua` requires + instantiates it
> directly for native Color3 fields (pinned/wired 2026-11-15); `vec3`
> remains the fallback for ad-hoc use.
> `inst` (not `instance`) is the reference type and serializes via a
> references array — client-supplied instances arrive as-is, so every
> server-side handler must run a descendance check (policy layer).
> **Send signatures are payload-first**: `sendTo(data, player)`,
> `sendToAllExcept(data, except)`, `sendToAll(data)`; client `send(data)`;
> `listen(cb)` gets `(data, player)` on the server, `(data)` on the client.
> Wrong-side calls error via a metatable guard.

**Server sender (replaces `FireAllClients("HighlightBlink", ...)`):**

```lua
local VFX = require(Net.VFX)
VFX.HighlightBlink.sendToAll({
	target = WeaponModel,
	fillcolor = Color3.new(0.98, 0.57, 0.0),
	duration = 0.1,
	blinkSpeed = 0.1,
})
```

**Client listener (replaces the if-chain in `CombatVFXHandler`):**

```lua
VFX.HighlightBlink.listen(function(d)
	CombatEffectsModule.HighlightBlink(d.target, d.fillcolor, d.duration, d.blinkSpeed)
end)
```

**Server listener (client→server, with policy wrapper):**

```lua
Movement.FlowUpdate.listen(function(d, player)
	if not Policy.inbound(player, "FlowUpdate", d) then return end
	-- existing handler body
end)
```

**Per-packet policy opts** (rate limit, range radius, kick code) live in a
side-table next to the definitions — ByteNet's `definePacket` only takes the
wire schema:

```lua
-- Net/PolicyOpts.lua (server-only)
return {
	["Movement.FlowUpdate"] = { rate = { max = 5, window = 1 }, kickCode = 2344 },
	["VFX.HighlightBlink"]  = { radius = 300 },  -- default range for sendToAllInRange
}
```

## Wire mapping per existing remote

| Today | Migrated form | Stage |
|---|---|---|
| `Events.VFX` (string actions, **3 client listeners**) | `Net/VFX` namespace, per-packet listens | **Stage 1 — the original motivation** |
| `Events.Skill` (moveset, fn, char, kind) | `Net/Skill` — one generic typed dispatch packet (values typed; moveset/fn stay strings) | Stage 2 (tiny, fresh wire) |
| `Events.SkillCast` (skillName) | `Net/SkillCast` — one packet | Stage 2 |
| `Events.Movement` + `Events.UpdateMovement` (~30 actions, big dispatcher) | `Net/Movement` namespace | Stage 3 (fold `MovementValidator.RATES` in) |
| `Events.Combat`, `Blocking`, `Tranform`, `WeaponsEvent`, `SkillEvent`, `StatsEvent` | one namespace each | Stage 4 |
| `Events.InventoryEvent`, `AccessoryEvent`, `Stamina`, `UI_Update`, `RerollElement`, `DialogueRemote` | one namespace each | Stage 5 |
| `GetInventory`, `InfoRequest` (RemoteFunctions) | stay vanilla (rare request/response) | not scheduled |

Unmigrated remotes keep working on `RS.Events` throughout; the string protocol
and ByteNet coexist until each remote's stage completes.

## Policy layer (hand-built — carried over from 2026-09-15)

### Range-filtered broadcast (server → client, VFX/SFX only)

ByteNet has no range concept; the wrapper loops players and calls `sendTo`:

```lua
function FireInRange(origin: Vector3, radius: number, packet, payload: table)
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local pivot = char and char:GetPivot()
		if pivot and (pivot.Position - origin).Magnitude <= radius then
			packet.sendTo(payload, plr)
		end
	end
end
```

Rules (unchanged):
- Scope is VFX + SFX only. **Never** range-filter gameplay remotes (`Movement`, `Combat`, `InventoryEvent`, `StatsEvent`, `SkillEvent`) — those must reach their owner at any distance.
- `origin` is server-resolved (hitbox position, weapon pivot). Never accept it from a client arg — exploiters will lie about it.
- Default radius per action in `Net/PolicyOpts.lua` so callers don't remember.
- Client-side cull alone still costs bandwidth, so the server filter is the correct layer. Cost is one player-loop per VFX fire — cheap unless firing 60/sec.

### Inbound validation (semantic — the `_validateIn` survivor)

ByteNet guarantees *shape and types*. The policy wrapper checks *meaning*, on
every server `listen`, before the handler runs:

- Reject NaN/inf on every numeric field (structs accept them).
- `typeof(x) == "Instance"` sanity + `x:IsDescendantOf(workspace)` (or an explicit allow-list root) — note `typeof` returns the concrete class (`"Model"`, `"Part"`), never compare against the string `"Instance"`.
- Magnitude clamps on vectors/positions; sensible bounds on counts/durations.
- Origin always server-derived (see range rules).
- UID/data existence checks against `DataManager` / `ItemInfo` (per Inventory Location Contract).

On fail: **drop** (never just warn) + `Anticheat.AddViolation`. Kick only on
provable/high-confidence per kick policy below.

### Rate limiting (inbound)

Same pattern as `MovementValidator` `RATES` (see `Movement Speed Scaling, AGL and Anti-Cheat.md` §5):

- Token bucket / sliding window per player per action, configured in `Net/PolicyOpts.lua` (`rate = { max, window }`).
- Exceed → silently drop + warn. Kick only via `Anticheat` when threshold/weight trips.
- `MovementValidator` stays drop-only for iffy heuristics (airborne races, latency). Bridge rate limits feed the new Anticheat so they *can* kick.

### Honeypots (server-only) — REVISED for ByteNet

The old design registered a fake action on the shared bridge — but shared
modules ship to the client, and under ByteNet packet definitions *must* be
shared to exist. A shared trap is a readable trap.

**Revised: honeypots are raw trap RemoteEvents, never ByteNet packets.**

```lua
-- SERVER ONLY. Not required, not referenced, not named, by ANY shared module.
local trap = Instance.new("RemoteEvent")
trap.Name = "AnalyticsSync"   -- plausible, boring, never used by legit code
trap.Parent = Events
trap.OnServerEvent:Connect(function(plr)
	Anticheat.FlagHoneypot(plr, 1324)   -- instant-kick path
end)
```

- Exploiters scanning `ReplicatedStorage.Events` see a plausible remote and fire it; legit code never does → 100% confidence, same as the original design.
- Optionally more than one trap with boring names (`MetricsSync`, `SettingsPoll`).
- Fallback considered and rejected: a ByteNet packet defined server-only — viable only if packet IDs are name-derived and guessable; needs spike evidence, and the raw trap is strictly simpler and independent of ByteNet internals.

### New Anticheat — violation table (separate from MovementValidator)

Inspo: violation/strikes pattern (firing-history + `VIOLATION_EXPIRY` +
`MAX_VIOLATIONS -> Kick`, fire-rate + origin + token + invalid-instance checks).

Proposed: `src/ServerStorage/Modules/Anticheat/Anticheat.lua` (new, in-memory only for now, no DataStore bans yet)

```lua
Anticheat.AddViolation(plr, code, weight)
Anticheat.FlagHoneypot(plr, code) -- instant kick path
-- internal: violations[plr] = { strikes = {{code, time}} }, expiry 10-15s, MAX 3 soft strikes -> Kick
```

- `MovementValidator` untouched — stays lenient/drop-only except its 3 existing provable `spoof` kicks (`DoubleJump` count, `FlowUpdate` range, `Dodge` mirror).
- Policy inbound failures (rate, malformed, NaN, invalid origin/instance) call `AddViolation`.
- Every strike logs server-side replay data: `plr, code, args snapshot, timestamp, char pos` — we keep our own evidence, don't rely on player video.
- `PlayerRemoving` clears table. Soft strikes expire; hard (honeypot, NaN, invalid Instance) kick immediately.

### Deceptive kick codes

Kick the exploiter without revealing which check tripped it. Public message shows a misleading reason + a secret code only we can map to truth.

- Server map (single source of truth, never reuse a code): `CODES = { [2344] = "InventoryEvent item spoof (real)", [1324] = "honeypot AnalyticsSync (real)", ... }`
- `Player:Kick("You have been kicked for Item Spoofing - Code 2344")` — public lie + code.
- Internal: `warn("[AC] %s | code %d | real=%s"):format(plr.Name, code, CODES[code])`.
- False-report handling: player reports "false Item Spoof 1324" -> look up 1324 = honeypot, treat as honeypot, reply "mod request failed" (or equivalent deflection). No disclosure of trap.
- Policy warning: don't claim "anticheat makes no mistakes, bring video" yet. Past false-kicks (`WallRunJump` ordering, `SprintStart` airborne) prove bugs happen. Keep internal replay log until Anticheat is proven, then tighten policy.

## Spike checklist (step 0 — before migrating anything)

**Status 2026-11-15: all items ANSWERED (static analysis + F5 runtime gate).** Spike files `Net/Spike.lua`, `ServerScriptService/Spike/ByteNetSpike.server.lua`, `StarterPlayer/StarterPlayerScripts/ByteNetSpike.client.lua` — deleted 2026-11-15 after two green confirm F5s (16:23 directed hello + race fix; 16:51 post-strip run with pristine vendored source).

1. **Vendor ByteNet** — **DONE, via Wally not a manual copy**: `ByteNet = "ffrostflame/bytenet@0.4.6"` in `wally.toml` (scope `ffrostflame`, not `ffrostfall`; 0.5.0 unpublished). `~/.aftman/bin/wally install` at repo root → collapsed into `src/ReplicatedStorage/Modules/Packages/` (`ByteNet.lua` shim + `_Index/ffrostflame_bytenet@0.4.6/`), root `Packages/` removed, `wally.lock` at root. Require: `require(RS.Modules.Packages.ByteNet)`.
2. **Pin the API** — **ANSWERED (static)**: flat exports `struct/string/float32/float64/uint8-32/int8-32/cframe/vec2/vec3/buff/inst/unknown/nothing/bool` + functions `array/optional/map`; **no Color3** (color3.luau not exported) → rgb as vec3; `definePacket({ value, reliabilityType = "unreliable" })`; dot-call closure style; `sendTo(data, player)` payload-first; `listen(cb)` = `(data, player)` server / `(data)` client; wrong-side call errors via metatable. **Init order**: server must require every Net namespace module at boot (creates `BytenetStorage` StringValues + assigns packet IDs); client `values.access()` uses `FindFirstChild` not `WaitForChild` → guard client-side with `ReplicatedStorage:WaitForChild("BytenetStorage"):WaitForChild("<ns>")` before the require (written into `Net/Spike.lua`). Remotes `ByteNetReliable` (RemoteEvent) + `ByteNetUnreliable` (UnreliableRemoteEvent) created in ReplicatedStorage at require; client resolves via WaitForChild; batches flush on Heartbeat.
3. **Malformed-buffer behavior** (THE exploit question) — **ANSWERED (static + runtime, 2026-11-15 F5)**: `onServerEvent` silently drops non-buffer data (`typeof` check) — runtime confirmed, no log. `read()` has **no pcall**: garbage packet ID → `read:41 attempt to index nil with 'reader'` logged, connection survives; truncated payload → `dataTypes/string:13 buffer access out of bounds` logged, server kept running. Listeners run via `task.spawn` (isolated from each other). **Conclusion: policy wrapper must pcall-guard** — not for safety, for error-spam hygiene.
4. **Wrong-type send from our own code** — **ANSWERED (static + runtime, 2026-11-15 F5)**: writer path does raw `buffer.write*` → wrong type throws at the call site, loud — confirmed both sides (`bufferWriter:99 writeu32 ... number expected, got string`), pcall caught it and the script kept running. Caveat: string fields coerce numbers (`string.len(12345)`) — test wrong-types against numeric fields (spike uses `cosmo.sendToAll({ n = "not-a-number" })`).
5. **NaN through a float field** — **ANSWERED (static + runtime, 2026-11-15 F5)**: no validation anywhere in the write path; NaN passes — confirmed both directions (`tick=nan NaN=true` client-side, `fval=nan NaN=true` server-side; NaN survives an UnreliableRemoteEvent too). Semantic layer mandatory.
6. **Unreliable channel** drop pattern (for future cosmetics) — **ANSWERED (runtime, 2026-11-15 F5)**: 10 `cosmo` packets over `ByteNetUnreliable` all arrived in order in Studio (localhost shows no loss — the channel is fire-and-forget, no resend).
7. **Burst sanity** — **ANSWERED (runtime, 2026-11-15 F5)**: 60-ping burst all delivered (`count=1001..1060`), no throttle, no visible frame drop. Not yet extended to thousands.
8. **Hello-world packet** — **ANSWERED (runtime, 2026-11-15 F5 ×2)**: server `sendToAll` → client `listen` received `"hello from server" tick=nan`; client `send` → server `listen` received ping + probe + cosmo. Two bugs found: (a) `sendTo` was called `(player, data)` — **0.4.6 is payload-first `sendTo(data, player)`**; the swap used the data table as the Player key → nil channel → `bufferWriter:148 attempt to index nil with 'size'`. (b) **PlayerAdded ordering race**: even with correct args, our own `PlayerAdded` handler fired *before* ByteNet's internal handler created the player's channel (47.912 vs 47.913, despite ByteNet being required first — connection order did not predict firing order in this run); first send failed the same `bufferWriter:148`, a `task.defer` retry succeeded (`ok=true`) and the client received `"directed hello"` (16:23 run). **Production rule: never `sendTo` synchronously inside your own `PlayerAdded` — `task.defer` it.**

## Migration plan (revised)

0. **Spike** — everything above. Gate: hello-world green in Studio.
1. **Stage 1 — `Events.VFX` end-to-end** (the original motivation). Enumerate every string action and every sender/listener first (senders include HitService, BlockModule, PassiveManger, Parrying, StatusEffectsModule, CombatHelper, SkillMasterController + SlashStorm/Time Ultils; listeners are CombatVFXHandler, VFXclient `CustomShake`, ClientSkillManager's `Skill` phases). Define the namespace → migrate senders → migrate the three listeners to per-packet `listen` → delete the string if-chains → playtest gate.
2. **Stage 2 — `Events.Skill` + `Events.SkillCast`** (small, fresh wires; quick win).
3. **Stage 3 — Movement** (`Movement` + `UpdateMovement`): biggest dispatcher; fold `MovementValidator.RATES` into `PolicyOpts` as it lands.
4. **Stage 4/5** — remaining remotes per the wire-mapping table, client→server ones getting the full policy wrapper (semantic validation + rate + Anticheat wiring) as they migrate.
5. **Honeypot traps** + `Anticheat.lua` + kick codes land with the first client→server remote; verify kick + code mapping in Studio with an alt.
6. **Cleanup**: remove emptied `Events` remotes and dead find-or-create code as stages complete; update this doc's status line per stage.

Per-stage discipline: one remote fully migrated (defs + senders + listeners + policy) before the next; selene from repo root; playtest gate each stage.

## Stage 1 inventory — `Events.VFX` (enumerated 2026-11-15)

14 string actions, 12 sender files (11 active — `StatsManger.server.lua` holds a dead `VFXEvent` local that is never called), 3 client listeners (`CombatVFXHandler` 12 actions, `VFXclient` `CustomShake`, `ClientSkillManager` `Skill`). Enumerated from `Events.VFX`/`VFX_Event`/`VFXEvent` greps + full listener reads.

### Packets (`Net/VFX.lua`, one per action)

| Packet | Fields | Senders (count) | Listener side-effect |
|---|---|---|---|
| `CombatEffects` | `effect: inst, cframe: cframe, destroytime: float32` | BlockModule 4, HitService 3, SlashStorm Ultils 1, plr 1 (**broken — see notes**) | `EmitEffect` |
| `AfterImage` | `char: inst, anim: optional(inst)` | BlockModule 1, PassiveManger 1, HitService 4 | `AfterImage(char, anim, nil, nil)` — 3rd wire arg (`type`) **dropped**, every sender passes nil |
| `SwingEffect` | `effect: inst, char: inst` | CombatHelper 1 | `triggerEffects` |
| `DestroyVFX` | `char: inst, effect: inst` (order reversed vs SwingEffect — named fields kill this) | CombatHelper 1 | `DestroyEffects` |
| `Trail` | `char: inst, duration: optional(float32)` | MovementServer 5 (2 sites omit duration) | `Trail` |
| `TrailStop` | `char: inst` | MovementServer 1 | `StopTrails` |
| `HyprParry` | `char: inst, echar: inst` | BlockModule 1 | `HyprVfx` ×2 |
| `Highlight` | `char: inst, duration: float32, fill: color3, outline: color3` | MovementServer 5, BlockModule 5, HitService 5, CombatHelper 1 | `Highlight` |
| `HighlightBlink` | `target: inst, fill: color3, duration: float32, blinkSpeed: float32` | StatusEffectsModule 1, Parrying 1 | `HighlightBlink` (this is the motivating-bug action — named fields end the extra-arg drop) |
| `HyprIndicator` | `char: inst, cframe: cframe` | CombatHelper 1 | `Highlight` (buggedver) + `EmitEffect` |
| `Windup` | `char: inst, weaponTarget: string` | CombatHelper 1 | `WindupVFX` — **weaponTarget is a string** (animation-marker value, falls back to `currentWeapon`), not an Instance |
| `Flicker` | `char: inst` | Time Ultils 1 | `Flicker` |
| `CustomShake` | `magnitude: float32, roughness: float32, fadeIn: float32, fadeOut: float32` | BlockModule 5 + CombatHelper 1 (all `FireClient` → `sendTo`) | `camShake:ShakeOnce` |
| `Skill` | `skillName: string, phase: string, char: inst, part: optional(uint32)` | SkillMasterController 1 (`FireSkillPhase`) | `Dispatch(skillName, phase, char, part)` — **vararg dropped**: `FireSkillPhase` has zero callers today, so nothing loses data; when a skill needs extras they become typed fields |

### Wiring notes

- **Native Color3 on the wire**: `dataTypes/color3.luau` ships in the package but `init.luau` does not export it (u8-per-channel, complete `dataTypeInterface`, same factory shape as `vec3`). `Net/VFX.lua` requires + instantiates it directly (`require(...dataTypes.color3)()`) — vendored source untouched, **zero conversion at the 18 color send sites**; listeners pass Color3 straight to EffectsModule. Supersedes the earlier "rgb as vec3" fallback for this namespace.
- **plr:LevelUp is broken today**: fires `FireClient(plr, "CombatEffects", "LevelUp", cframe, 2)` — a *string* effect into `EmitEffect`, which does `Targeteffect:Clone()` → client error on every level-up (no LevelUp effect asset exists anywhere in src). Migration: comment the call out with a note (an `inst`-typed packet would throw server-side instead — must not ship that call as-is).
- **Parity-first**: Stage 1 reproduces today's exact behavior (`sendToAll` everywhere `FireAllClients` was, `sendTo` for `FireClient`). Range-filtered broadcast (`FireInRange`) and inbound policy are Stage 1b/follow-up — they change who receives VFX and must not share a gate with the parity migration.
- `AfterImage.anim` typed `optional(inst)` (some senders may pass nil); every other inst field is required — a wrong type throws at the sender, which is the point.
- All packets reliable (default) — matches RemoteEvent semantics; `reliabilityType = "unreliable"` stays available for future cosmetic churn.

### Stage 1 gate (F5)

1. selene 0 errors on all touched files.
2. Every action fires in playtest with **identical visuals** to pre-migration (CombatEffects on hit/parry, Highlight on crit/dash, Trail/TrailStop on dash, HighlightBlink on status/parry, CustomShake on block, Windup/SwingEffect/DestroyVFX on swing, HyprParry/HyprIndicator/HyprVfx on guard break, AfterImage on hit/dodge, Flicker on Time skill, Skill phases if any fire).
3. No `Events.VFX` traffic remains (grep: zero `FireAllClients`/`FireClient`/`OnClientEvent` on VFX); the three listeners' if-chains deleted.
4. `Events.VFX` remote itself deleted only after gate 3 (cleanup step 6).

## Current event inventory (audited 2026-11-15)

Live remotes in `RS.Events` (17): `AccessoryEvent`, `Blocking`, `Combat`, `DialogueRemote`, `InventoryEvent`, `Movement`, `RerollElement`, `Skill`, `SkillCast`, `SkillEvent`, `Stamina`, `StatsEvent`, `Tranform`, `UI_Update`, `UpdateMovement`, `VFX`, `WeaponsEvent`.
RemoteFunctions: `GetInventory`, `InfoRequest` (found via `FindFirstChild` in `RS`).
- **Added since 2026-09-15**: `Skill` (skill-event wire, 2026-11-14 — see `.opencode/wiki/concepts/skill-event-routing.md`), `SkillCast`.
- **Removed**: `Dodge` (zero references anywhere — the old draft's inventory listed it).
- `Events.VFX` has **three** client `OnClientEvent` connections: `CombatVFXHandler` (main if-chain), `VFXclient` (`CustomShake`), `ClientSkillManager` (`"Skill"` phase branch). Stage 1 must migrate all three.

## Migration cost inventory (2026-11-15)

~47 `FireAllClients` matches across 13 files, 43 `FireClient`, ~50 `FireServer`, 18 server `OnServerEvent` listeners, 12 client `OnClientEvent` listeners, 2 RemoteFunctions. Staged per remote; VFX first.

## History

- **2026-08-06**: drafted as a hand-rolled `Bridge.lua` over `RS.Events` (status: "user wants to do it by hand").
- **2026-09-15**: range param, rate limiting, honeypots, inbound-vs-outbound validation, anticheat table, deceptive kick codes added.
- **2026-11-11**: skill-event refactor created `Events.Skill` (inventory drift noted above).
- **2026-11-15**: staleness audit (line refs → symbols: Parrying 59→83, CombatVFXHandler 52→84 / 12→31, StatusEffectsModule 96→103, VFXclient 15→17; motivating bug confirmed fixed; old draft's three code bugs — alphabetical positional validation, `typeof` `"Instance"` comparison, unguarded dual-side event connect — recorded). **Decision: Option B (ByteNet + hand-built policy)** after evaluating ByteNet / BridgeNet2 / Zap / hand-rolled; supersedes "by hand" status. The old `Bridge.lua` engine draft is removed from this doc (recoverable in git history).
- **2026-11-15 (later)**: ByteNet 0.4.6 installed via Wally (collapsed into `Modules/Packages`); static spike over shipped source pinned the flat API, no-Color3, payload-first sends, init-order guard, malformed-buffer behavior (no crash, error-log only), wrong-type throw, NaN pass. Spike files written; API examples in this doc corrected; runtime items (hello round trip, error-spam confirm, NaN, burst, unreliable) await an F5 gate.
- **2026-11-15 (runtime gate)**: F5 playtest answered every runtime checklist item — hello round trip (both directions), NaN both directions (`v ~= v`), wrong-type throws both sides, garbage ID 200 → `read:41` error log, truncated → `string:13` out-of-bounds log, non-buffer payload silently dropped, 60-ping burst all delivered, 10 unreliable all delivered, server survived all malformed packets. **One bug found**: `sendTo(player, data)` crashed `bufferWriter:148 attempt to index nil with 'size'` — 0.4.6 `sendTo` is payload-first `(data, player)`; swapped args used the data table as the Player key (nil channel). Fixed in the spike server (arg order + comment). `inst` probe confirmed references arrive client-supplied (`descendsIntoCharacter=false` for a Workspace character — descendance check required, as pinned). Glass `endSize` reverted 40 → 16 same day (user: ball fix failed, researching new approach).
- **2026-11-15 (confirm run 16:23)**: directed `sendTo` delivered — client received `"directed hello"` tick=5717.39. **Second bug found: PlayerAdded ordering race** — our `PlayerAdded` handler fired *before* ByteNet's internal handler created the player's channel (47.912 vs 47.913) despite ByteNet being required first; first send failed the same `bufferWriter:148` (nil channel), a `task.defer` retry succeeded. Production rule: never `sendTo` synchronously inside your own `PlayerAdded` — defer it. Gate now fully green; spike files ready for deletion.

## Related

- `Movement Speed Scaling, AGL and Anti-Cheat.md` §5 — `MovementValidator.RATES` pattern the rate limits mirror.
- `.opencode/wiki/concepts/networking-bridge-bytenet-options.md` — full analysis synthesis (landscape table, two-layer framing, options A/B/C).
- `.opencode/wiki/concepts/skill-event-routing.md` — `Events.Skill`, one of the wires Stage 2 migrates.
