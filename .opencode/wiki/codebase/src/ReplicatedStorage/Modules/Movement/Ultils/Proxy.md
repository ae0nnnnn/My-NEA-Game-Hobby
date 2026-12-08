---
title: Proxy
tags: [movement, shared, module, proxy, attribute-replication, state-sync]
sourceRefs: [src/ReplicatedStorage/Modules/Movement/Ultils/Proxy.lua]
lastReviewed: 2026-11-23
---

# Proxy

**Path:** `src/ReplicatedStorage/Modules/Movement/Ultils/Proxy.lua`

## Overview

Proxy is a **generic table wrapper** that fires signals when fields change. It recursively wraps nested tables and maps each leaf key to a full path (e.g., `"IsActing.Dodging"`). Used by `MovementObj` to wrap `IsActing`, `States`, and `InfoTable` so writes replicate as character attributes for server/client sync.

**Role:** Attribute replication primitive. Zero dependencies, pure Lua.

**Systems interacted with:**
- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]] — wraps `IsActing`, `States`, `InfoTable`; `_attributeSignals` + `_attributePaths` drive replication.
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]] — wraps `Flow` table; "Momentum" signal repaints StaminaBars.

---

## Dependencies

None (pure Lua, no Roblox services or external modules).

---

## Functions

### IsPlainTable(v) → boolean (Local)

Returns `type(v) == "table"`.

---

### WrapTable(self, tbl, path?) → proxyTable

**Purpose:** Wrap a table in a proxy that fires `self._attributeSignals[key]` on actual value changes. Recurses into nested tables.

**Parameters:**
- `self` (table) — Owner object (must have `_attributeSignals` and `_attributePaths` tables).
- `tbl` (table) — Table to wrap.
- `path` (string?) — Dot-path prefix for nested keys (e.g., `"IsActing"`).

**Execution Flow:**
1. Creates `raw = {}`.
2. For each `k, v` in `tbl`:
   - If `IsPlainTable(v)` → `raw[k] = WrapTable(self, v, path .. "." .. k)` (recursive).
   - Else → `raw[k] = v`.
3. Creates proxy metatable:
   - `__index = raw` (reads pass through).
   - `__newindex = function(_, key, value)`:
     - `old = raw[key]`.
     - `fullPath = path ? path .. "." .. key : key`.
     - `self._attributePaths[key] = fullPath` (maps leaf key → full path).
     - If `value` is plain table and `old` was not → wraps `value` recursively with `fullPath`.
     - `raw[key] = value`.
     - If `old ~= value`:
       - `sig = self._attributeSignals[key]`.
       - If `sig` exists → `sig:Fire(value, old)`.
4. Returns proxy.

**Returns:** Proxy table (metatable with `__index`/`__newindex`).

---

## Important Behaviour & Maintenance Notes

1. **Leaf Key Collision by Design:** Keys like `Stop` repeat under every state path (`IsActing.Dodge.Stop`, `IsActing.Wallrun.Stop`, etc.). These closures are invoked directly, never via bare-key `GetAttributeChangedSignal("Stop")` subscription. The sole proxy subscriber is `"Momentum"` (in FlowManager). Overlap is harmless.

2. **Path Mapping:** `self._attributePaths[key] = fullPath` allows external code to map leaf key → full attribute path for replication.

3. **Signal Firing:** Only fires if `old ~= value`. Uses `self._attributeSignals[key]` (Signal object from `MovementObj`).

4. **Recursive Wrapping:** Nested tables automatically wrapped with extended path. Supports arbitrary depth.

5. **Owner Requirements:** `self` must have:
   - `_attributeSignals: table<string, Signal>` — created by `MovementObj` / FlowManager.
   - `_attributePaths: table<string, string>` — populated by proxy.

6. **No Deep Equality:** Only checks `old ~= value` (reference equality for tables, value equality for primitives). Mutating a nested table in-place won't fire (must replace the table reference).

7. **Signal Usage:** `MovementObj` creates `_attributeSignals[key] = Signal.new()` on demand via `GetAttributeChangedSignal`. FlowManager subscribes to "Momentum" for StaminaBar repaint.

8. **Attribute Replication Pattern:**
   - Client writes `MovementObj.IsActing.Dodging = true`.
   - Proxy `__newindex` fires `_attributeSignals["Dodging"]`.
   - `MovementObj` listener fires `MovementEvent:FireServer("SetAttribute", "IsActing.Dodging", true)`.
   - Server sets `char:SetAttribute("IsActing.Dodging", true)`.
   - Other clients receive attribute change → update their mirrors.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Modules/Movement/Objects/Movement|MovementObj]]
- [[codebase/src/ReplicatedStorage/Modules/Movement/Ultils/Flow|FlowManager]]
- [[codebase/src/ReplicatedStorage/Modules/Packages/Signal|Signal]] (Package)