# Decision: Adopt Fusion for Client-Side UI

## Date
2026-07-19

## Context
The game had Fusion v0.2.0 vendored in `ReplicatedStorage/Fusion/` but completely unused. All client-side UI scripts used manual signal connections, `TweenService:Create`, and `:Clone()` patterns for dynamic UI updates. This led to:
- Repetitive boilerplate across 5+ UI scripts
- Manual lifecycle management for cloned instances (status effect icons)
- Duplicated signal connections on character respawn
- Bugs from imperative tween/visibility coordination

## Decision
Convert the three core UI scripts to use Fusion's reactive primitives:
1. `HealthbarScript.client.lua` - Health/karma bars
2. `BlockinhUiHandler.client.lua` - Blocking durability bar
3. `StaminaBars.client.lua` - MF bar, status effect icons, momentum bar

Created `FusionUtils.luau` as an attribute bridge module to connect Roblox character attributes to Fusion state objects.

## Rationale
- Fusion was already in the codebase - no new dependency
- Attribute bridge pattern (`useAttribute`) makes integration trivial for any attribute-driven UI
- `ForValues`/`ForPairs` eliminates manual instance lifecycle management
- `Tween` state object eliminates manual `TweenService:Create` calls
- `Computed` eliminates manual recalculation on every signal

## Consequences
- Three UI scripts reduced from ~79/48/126 lines to ~40/15/75 lines respectively
- Status effect icon lifecycle is now automatic (no more manual `:Destroy()`)
- Future UI scripts can follow the same attribute bridge pattern
- Server-side code remains completely untouched
- Fusion's dependency tracking prevents stale reads and duplicate updates
