# Networking Bridge - Design Option

**Status:** Option / not implemented/ User wants to do it my hand
**Date:** 2026-08-06
**Updated:** 2026-09-15 — range param (VFX/SFX only), rate limiting, honeypots, inbound vs outbound validation, new Anticheat violation table, deceptive kick codes
**Context:** Drafted after a silent-arg-drop bug in `Parrying.lua:59` (`VFX_Event:FireAllClients("HighlightBlink", ..., 0.1, 2, 0.1)` — extra `0.1` silently dropped by the client's 4-arg destructure in `CombatVFXHandler.client.lua:52`).

## What it solves

Raw `RemoteEvent:FireAllClients("ActionName", ...)` is a loose string protocol — Lua doesn't validate arg count/types, so wrong calls get silently swallowed. A bridge wraps each remote in a module with named methods + per-action **schemas** that validate before firing and `warn()` loudly on mismatch. That's the "parameter autofill" for remotes.

## Core concept

One bridge object per RemoteEvent. Both server and client require the same module. Server calls named `Fire` methods, client subscribes with `On()`. A bridge is also the pattern used (e.g. BridgeNet2) for client→server requests — client asks server to do something (like play VFX), server replies.

## Design notes

- Sits **on top of** the existing `RS.Events` folder — doesn't replace it.
- Current string protocol still works because dispatch happens on the first arg, so it's drop-in, not a rewrite.
- Real projects: BridgeNet2 (original "bridge" lib), Knit, Net.

## Engine draft — `ReplicatedStorage/Modules/Net/Bridge.lua`

```lua
local Bridge = {}
Bridge.__index = Bridge

local RS = game:GetService("ReplicatedStorage")
local Events = RS.Events

local TYPES = {
	Instance = "Instance", Model = "Model", string = "string", number = "number",
	Color3 = "Color3", boolean = "boolean", CFrame = "CFrame", table = "table",
}

function Bridge.new(remoteName)
	local remote = Events:FindFirstChild(remoteName)
	assert(remote, ("No remote named '%s' in Events"):format(remoteName))

	local self = setmetatable({
		remote = remote,
		schemas = {},       -- action -> { [param] = type }
		clientHandlers = {},-- action -> function(...)   (server fired)
		serverHandlers = {},-- action -> function(plr, ...) (client fired)
	}, Bridge)

	remote.OnClientEvent:Connect(function(action, ...)
		local h = self.clientHandlers[action]
		if h then h(...) end
	end)
	remote.OnServerEvent:Connect(function(plr, action, ...)
		local h = self.serverHandlers[action]
		if h then h(plr, ...) end
	end)

	return self
end

-- THE AUTOFILL: declare an action's exact signature once
function Bridge:Define(action, schema)
	assert(type(action) == "string")
	self.schemas[action] = schema or {}
end

function Bridge:_validate(action, args)
	local schema = self.schemas[action]
	if not schema then
		warn(("[Bridge:%s] fired unregistered action '%s'"):format(self.remote.Name, action))
		return
	end
	local names = {}
	for name, typ in pairs(schema) do names[#names+1] = name end
	table.sort(names) -- deterministic order

	if #args ~= #names then
		warn(("[Bridge:%s] '%s' expected %d args (%s), got %d"):format(
			self.remote.Name, action, #names, table.concat(names, ", "), #args))
		return
	end
	for i, name in ipairs(names) do
		local want = schema[name]
		local got = typeof(args[i])
		if TYPES[want] and got ~= want then
			warn(("[Bridge:%s] '%s' param %d '%s' expected %s, got %s")
				:format(self.remote.Name, action, i, name, want, got))
		end
	end
end

-- Server -> all clients (replaces FireAllClients protocol)
function Bridge:FireAllClients(action, ...)
	self:_validate(action, { ... })
	self.remote:FireAllClients(action, ...)
end
function Bridge:FireClient(player, action, ...)
	self:_validate(action, { ... })
	self.remote:FireClient(player, action, ...)
end
-- Client -> server (one-way)
function Bridge:FireServer(action, ...)
	self:_validate(action, { ... })
	self.remote:FireServer(action, ...)
end
-- Subscribers
function Bridge:On(action, handler)  -- client side: "server told me"
	self.clientHandlers[action] = handler
end
function Bridge:OnServer(action, handler) -- server side: "client asked me"
	self.serverHandlers[action] = handler
end

return Bridge
```

## Wrapper draft — `ReplicatedStorage/Modules/Net/VFX.lua`

```lua
local Bridge = require(script.Parent.Bridge)
local VFX = Bridge.new("VFX")

VFX:Define("HighlightBlink", {
	target = "Instance",
	fillcolor = "Color3",
	duration = "number",
	blinkSpeed = "number",
})

-- migrate every current string action here, e.g.:
VFX:Define("Highlight", { char = "Instance", duration = "number", FillColor = "Color3", OutlineColor = "Color3" })
VFX:Define("HyprParry", { char = "Instance", echar = "Instance" })
VFX:Define("CombatEffects", { effect = "Instance", cframe = "CFrame", destroytime = "number" })

return VFX
```

## Usage after migration

**Server (Parrying.lua):**
```lua
local VFX = require(SSModule.Net.VFX)
VFX:FireAllClients("HighlightBlink", WeaponModel, Color3.new(...), 0.1, 2)
```
Stray arg → `warn("expected 4 args, got 5")` instead of silent break.

**Client (CombatVFXHandler.client.lua):**
```lua
VFX:On("HighlightBlink", function(target, fillcolor, duration, blinkSpeed)
	CombatEffectsModule.HighlightBlink(target, fillcolor, duration, blinkSpeed)
end)
```

## Client → server request half

BridgeNet2 does this over one remote with correlation IDs; simple version uses a RemoteFunction per action:

```lua
function Bridge:Request(action, ...) -- client side
	local func = Events["__" .. action]
	local result = func:InvokeServer(action, ...)
	return result
end
function Bridge:OnRequest(action, handler) -- server side
	local func = Events["__" .. action]
	func.OnServerInvoke = function(plr, action_, ...)
		return handler(plr, ...)
	end
end
```

```lua
-- client asks server to play a sound
local didPlay = VFX:Request("PlaySound", "swoosh", soundPos)
-- server handles it
VFX:OnRequest("PlaySound", function(plr, soundName, pos)
	SoundsModule.Play(soundName, pos)
	return true
end)
```

## Range-filtered broadcast (VFX / SFX only)

Clients are always connected to the Remote — there is no per-fight disconnect. Range param means server-side filtering: skip `FireClient` for players whose character pivot is farther than `radius` from `origin`.

```lua
-- New bridge method (server -> client only)
function Bridge:FireClientsInRange(origin: Vector3, radius: number, action, ...)
  self:_validateOut(action, { ... })
  for _, plr in ipairs(Players:GetPlayers()) do
    local char = plr.Character
    local pivot = char and char:GetPivot()
    if pivot and (pivot.Position - origin).Magnitude <= radius then
      self.remote:FireClient(plr, action, ...)
    end
  end
end
```

Rules:
- Scope is VFX + SFX only. Never range-filter gameplay remotes (`Movement`, `Combat`, `InventoryEvent`, `StatsEvent`, `SkillEvent`) — those must reach their owner at any distance.
- `origin` is server-resolved (Hitbox position, weapon model pivot, sound pos). Never accept it from a client arg — exploiters will lie about it.
- Default radius per-action in schema opts so callers don't remember: `VFX:Define("HighlightBlink", schema, { radius = 300 })`.
- Client-side cull alone still costs bandwidth, so server filter is the correct layer. Cost is one player-loop per VFX fire — cheap unless firing 60/sec.

## Outbound vs inbound validation

The original `_validate` is outbound/dev-only: it warns *us* when *we* fire with wrong args. An exploiter bypasses it by calling `remote:FireServer("whatever", garbage)` directly, never touching the wrapper.

So the bridge needs two paths:
- `_validateOut(action, args)` — dev nicety, `warn()` on mismatch, used by `FireAllClients / FireClient / FireServer`.
- `_validateIn(action, args, plr)` — security, used by every `OnServer` handler. Strict `typeof()` + range + NaN/inf reject + Instance sanity (`IsDescendantOf(workspace)`, not nil) + magnitude clamps + UID/data existence checks (e.g. against `DataManager` / `ItemInfo` per Inventory Location Contract). On fail: drop + `Anticheat.AddViolation`, kick only on provable/high-confidence per kick policy below.

## Rate limiting (inbound)

Same pattern as `MovementValidator` `RATES` (see `Movement Speed Scaling, AGL and Anti-Cheat.md` §5).

```lua
VFX:Define("PlaySound", schema, { rate = { max = 5, window = 1 }, kickCode = 2344 })
```

- Token bucket / sliding window per-player per-action inside the `OnServer` wrapper.
- Exceed -> silently drop + `warn`. Kick only via `Anticheat` when threshold / weight trips.
- `MovementValidator` stays drop-only for iffy heuristics (airborne races, latency). Bridge rate limits feed the new Anticheat so they *can* kick.

## Honeypots (server-only)

A fake action legit code never fires. If it ever triggers inbound, that's 100% an exploiter scanning remotes.

```lua
-- SERVER ONLY, never in shared Net/VFX.lua (client bundle is decompilable)
VFX:DefineHoneypot("Debug_GiveVFX")
VFX:OnServer("Debug_GiveVFX", function(plr, ...)
  Anticheat.FlagHoneypot(plr, 1324)
end)
```

- Honeypot names must not ship to the client. Shared module = readable trap. Register honeypots on the server after `require`.
- Honeypot trip = instant-kick eligible (unlike movement heuristics) — physically impossible without exploiting.

## New Anticheat — violation table (separate from MovementValidator)

Inspo: violation/strikes pattern (firing-history + `VIOLATION_EXPIRY` + `MAX_VIOLATIONS -> Kick`, fire-rate + origin + token + invalid-instance checks).

Proposed: `src/ServerStorage/Modules/Anticheat/Anticheat.lua` (new, in-memory only for now, no DataStore bans yet)

```lua
Anticheat.AddViolation(plr, code, weight)
Anticheat.FlagHoneypot(plr, code) -- instant kick path
-- internal: violations[plr] = { strikes = {{code, time}} }, expiry 10-15s, MAX 3 soft strikes -> Kick
```

- `MovementValidator` untouched — stays lenient/drop-only except its 3 existing provable `spoof` kicks (`DoubleJump` count, `FlowUpdate` range, `Dodge` mirror).
- Bridge `OnServer` inbound failures (rate, malformed, invalid origin/vector/token/parent) call `AddViolation`.
- Every strike logs server-side replay data: `plr, code, args snapshot, timestamp, char pos` — we keep our own evidence, don't rely on player video.
- `PlayerRemoving` clears table. Soft strikes expire; hard (honeypot, NaN, invalid Instance) kick immediately.

## Deceptive kick codes

Kick the exploiter without revealing which bridge tripped it. Public message shows a misleading reason + a secret code only we can map to truth.

- Server map (single source of truth, never reuse a code): `CODES = { [2344] = "InventoryEvent item spoof (real)", [1324] = "VFX honeypot Debug_GiveVFX (real)", ... }`
- `Player:Kick("You have been kicked for Item Spoofing - Code 2344")` — public lie + code.
- Internal: `warn(("[AC] %s | code %d | real=%s"):format(plr.Name, code, CODES[code]))`.
- False-report handling: player reports "false Item Spoof 1324" -> we look up 1324 = honeypot, treat as honeypot, reply "mod request failed" (or equivalent deflection). No disclosure of trap.
- Policy warning: don't claim "anticheat makes no mistakes, bring video" yet. Past false-kicks (`WallRunJump` ordering, `SprintStart` airborne) prove bugs happen. Keep internal replay log until Anticheat is proven, then tighten policy.

## Migration plan (if adopted)

1. Create `Net/Bridge.lua` + `Net/VFX.lua` (+ `Net/SFX.lua`, then `Net/Combat.lua`, `Net/Movement.lua` as needed). Add `Define(action, schema, opts)` with `opts = { radius, rate, kickCode }`, plus `FireClientsInRange`, `DefineHoneypot` (server-only), `_validateOut` / `_validateIn`.
2. Swap the 2 client string-dispatch listeners — `CombatVFXHandler.client.lua:12` and `VFXclient.client.lua:15` — to `:On()`.
3. Migrate VFX callers — `Parrying.lua:59`, `HitService.lua`, `BlockModule.lua`, `StatusEffectsModule.lua:96` — to bridge `FireAllClients` / `FireClientsInRange`.
4. Create `Anticheat.lua` with violation table + deceptive `Kick(plr, code)`. Wire `OnServer` rate + `_validateIn` -> `Anticheat` for `InventoryEvent`, `SkillEvent`, `MovementEvent`. VFX/SFX inbound only if `Request`/`OnRequest` is added.
5. Add 1–2 server-only honeypots, verify kick + code mapping in Studio with an alt.
6. Only add `Request`/`OnRequest` if client→server VFX calls exist (currently VFX is all server→client broadcast).

## Current event inventory (for migration)

`RS.Events` remotes in use: `VFX`, `Combat`, `Movement`, `UI_Update`, `StatsEvent`, `WeaponsEvent`, `Blocking`, `Tranform`, `Dodge`, `UpdateMovement`, `SkillEvent`, `InventoryEvent`, `AccessoryEvent`, `Stamina`, `DialogueRemote`, `RerollElement`. Plus standalone `DialogueRemote`/`InfoRequest` (RemoteFunction) in `RS`.
