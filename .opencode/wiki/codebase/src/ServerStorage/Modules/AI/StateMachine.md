---
title: StateMachine
tags: [ai, server, module, state-machine, npc, behavior]
sourceRefs: [src/ServerStorage/Modules/AI/StateMachine.lua]
lastReviewed: 2026-11-24
---

# StateMachine

**Path:** `src/ServerStorage/Modules/AI/StateMachine.lua`

## Overview

StateMachine is a **lightweight finite state machine framework** for NPC AI behavior. It provides a simple class-based API for defining states with Enter/Update/Exit callbacks, managing transitions, and tracking time-in-state. Used by NPC Brain scripts for behavior trees.

**Role:** Generic state machine framework. NPC-specific logic lives in Brain scripts; this provides the transition machinery.

**Systems interacted with:**
- [[codebase/src/ServerStorage/Brains/Brain.server.lua|Brain.server.lua]] — NPC behavior trees using StateMachine
- [[codebase/src/ServerStorage/Modules/AI/ThreatTable|ThreatTable]] — used by Brain states for target selection
- NPC Object — passed as `obj` to state callbacks

---

## Dependencies

None (pure module — no external requires).

---

## Type Definitions

### StateDef

```lua
export type StateDef = {
    Enter: ((obj:any) -> ())?,      -- Called on state entry
    Update: ((obj:any, dt:number) -> string?)?,  -- Called each frame; return next state name to transition
    Exit: ((obj:any) -> ())?,       -- Called on state exit
}
```

- `Enter(obj)` — Called once on state entry. Setup logic here.
- `Update(obj, dt)` — Called every frame with delta time. Return a state name string to transition, or `nil`/`false` to stay.
- `Exit(obj)` — Called on state exit. Cleanup logic here.

---

### StateMachine (Type)

```lua
export type StateMachine = {
    States: {[string]: StateDef},  -- State name -> StateDef
    Current: string,                -- Current state name
    TimeInState: number,            -- Seconds since entering current state
    Object: any,                    -- Context object (usually NPC object)
    _new: boolean,                  -- True during first frame of state
    GetState: (self) -> string,
    Update: (self, dt) -> (),
    TransitionTo: (self, nextState) -> (),
}
```

---

## Functions

### new(states, initial, obj) → StateMachine

**Purpose:** Create a new StateMachine instance.

**Parameters:**
- `states` (table<string, StateDef>) — State name → StateDef map.
- `initial` (string) — Initial state name (must exist in `states`).
- `obj` (any) — Context object passed to all callbacks (typically NPC object).

**Execution Flow:**
1. Asserts `states[initial]` exists.
2. Creates instance with `States`, `Current=initial`, `TimeInState=0`, `Object=obj`, `_new=true`.
3. Calls `Enter` callback of initial state if defined.
5. Sets `_new = false`.
6. Returns instance.

**Returns:** `StateMachine` instance.

---

### GetState() → string

**Purpose:** Get current state name.

**Returns:** `string` — Current state name.

---

### TransitionTo(nextState)

**Purpose:** Transition to a new state.

**Parameters:** `nextState` (string) — Target state name (must exist in `States`).

**Execution Flow:**
1. Calls `Exit` callback of current state if defined.
2. Records `prev = self.Current`.
3. Sets `Current = nextState`, `TimeInState = 0`, `_new = true`.
3. **Debug:** If `StateMachine.DEBUG == true`, prints transition.
4. Asserts `nextDef` exists.
5. Calls `Enter` callback of new state if defined.
6. Sets `_new = false`.

**Returns:** `nil`.

---

### Update(deltaT)

**Purpose:** Per-frame update. Call every frame (e.g., from Heartbeat).

**Parameters:** `deltaT` (number) — Delta time in seconds.

**Execution Flow:**
1. `TimeInState += deltaT`.
2. Gets current state `def`.
3. If `def` or `def.Update` missing → returns.
4. Calls `def.Update(obj, deltaT)` → returns `nextState` (string or nil).
5. If `nextState` and `nextState ~= Current` → calls `TransitionTo(nextState)`.

**Returns:** `nil`.

---

## Debug Flag

```lua
StateMachine.DEBUG = false
```

Set to `true` to print every transition (`[StateMachine] OldState -> NewState`).

---

## Important Behaviour & Maintenance Notes

1. **`_new` Flag:** Set `true` during first frame of a state (after `Enter`, before first `Update`). Allows states to detect first frame vs subsequent frames. Reset to `false` after `Enter`.

2. **Transition Safety:**
   - `TransitionTo` asserts target state exists.
   - `Update` only transitions if `nextState` differs from current.
   - No protection against rapid oscillation — state logic must handle.

3. **`_new` Timing:** Set `true` *before* `Enter` call, reset *after*. `Enter` sees `_new == true`.

4. **No Built-in Timers:** States track time via `TimeInState` (updated in `Update`). States must read `TimeInState` for duration logic.

5. **Context Object:** `obj` passed to all callbacks. Typically NPC object with `Character`, `Threats`, `Element`, etc.

6. **No Parallel States:** Single active state only. For concurrent behaviors, use substates or parallel logic inside `Update`.

7. **Debug Flag:** `StateMachine.DEBUG = true` enables transition logging. Global flag — affects all instances.

---

## Usage Example (in Brain script)

```lua
local StateMachine = require(SSModules.AI.StateMachine)

local states = {
    Idle = {
        Enter = function(npc) npc:Idle() end,
        Update = function(npc, dt)
            local target = ThreatTable.GetTopThreat(npc)
            if target then return "Chase" end
        end,
    },
    Chase = {
        Enter = function(npc) npc:MoveTo(npc.Target) end,
        Update = function(npc, dt)
            if not npc.Target then return "Idle" end
            if (npc.Character.HumanoidRootPart.Position - npc.Target.HumanoidRootPart.Position).Magnitude < 5 then
                return "Attack"
            end
        end,
    },
    Attack = {
        Enter = function(npc) npc:Attack() end,
        Update = function(npc, dt)
            if not npc.Target then return "Idle" end
            if npc.StateMachine.TimeInState > 1 then return "Chase" end
        end,
    },
}

npc.StateMachine = StateMachine.new(states, "Idle", npc)

-- In Heartbeat:
npc.StateMachine:Update(dt)
```

---

## Related Pages

- [[codebase/src/ServerStorage/Modules/AI/ThreatTable|ThreatTable]]
- [[codebase/src/ServerStorage/Brains/Brain.server.lua|Brain.server.lua]]
- [[codebase/src/ServerStorage/Modules/Objects/npc|NPC Object]]