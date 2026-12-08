`# Settings UI — Prereqs (Keybinds + Slots + CAS)

Source of truth for building the two-tab Settings UI (Global / Current Slot).
Covers: Template schema, DataManager contract, hybrid CAS+UIS input layer, slot factory, remotes, verification.

Related code:
- `src/StarterPlayer/StarterCharacterScripts/Combat/Keybinds.client.lua` (current 12x InputBegan sprawl)
- `src/StarterPlayer/StarterPlayerScripts/Promp_Handler/init.client.lua:196-212` (E race)
- `src/ServerScriptService/Data/Template.lua:20-22,52,199` (SettingsData, SLOT_1)
- `src/ServerScriptService/Data/Modules/DataManager.lua:269-275` (data rules)
- `src/ServerScriptService/Pre-Loading/Data_Innit.server.lua:32` (EnsureBaseKit hardcoded SLOT_1)
- `src/ServerStorage/Modules/Objects/plr.lua:210,253-255,281` (generic Slot param, CurrentSlot attribute)

## 1. Goal

Two tabs in the future Settings UI:

- **Global tab** <-> `GENERAL.Settings.Keybinds` (always full table, shipped from Template).
- **Current Slot tab** <-> `SLOT_<n>.Settings.Keybinds` (sparse override, nil = inherit Global).

Client never branches on missing binds. Server resolves effective binds, client just binds them.

## 2. Why CAS + why hybrid (not UIS-only, not naive CAS port)

- CAS = bind by **verb** (`BindAction("Dodge", fn, touch, Q)`), handler `(actionName, inputState, inputObject)`, return `Sink` / `Pass`.
- `gameProcessedEvent` filtering (chat ate it?) is free — deletes the inconsistent `isTyping / gp / GetFocusedTextBox` triple-guard in Keybinds.
- Stack: last-bound wins, `BindActionAtPriority` overrides (PlayerModule claims WASD at 2000 — do not fight it).
- `Cancel` fires on steal/unbind mid-hold — current F-block ignores this.
- Touch buttons free (`createTouchButton`, max 7, `GetButton/SetTitle/SetImage`), F9 Action Bindings + `GetAllBoundActionInfo()` for debug.
- **Stay on UIS:** WASD held-set (`heldKeys/lastSentKey/updateMovementAttribute`) + `RenderStepped MouseCast` hover highlight. Continuous/per-frame — wrong tool for CAS.
- **Move to CAS:** all discrete — Dodge, BlockHold (Begin/End/Cancel), Transform, Skills R/Z/X/C/V, Equip/Dive, Swing/Blink, Feint/Cancel, DropTool.

Rejected: UIS-only cleanup (still hand-rolls mobile/gamepad/filtering), naive 1:1 CAS port (keeps sprawl, blows 7-button cap, fights movement/RMB camera).

## 3. E key pilot (build this first)

Current E does 4 jobs across 2 scripts racing on `CanInteract` (Keybinds:448-480 + Promp_Handler:196-212).

New shape — stacked, not if-else'd:

- Always-bound `CombatE` (low): CanAct? -> Dive (air) -> Mode2 block -> Mode1 Revert -> else Equip/UnEquip -> Sink.
- Prompt-only `InteractE @3000` (high): bound on `ProxService.PromptShown`, unbound on `PromptHidden`. Sinks, so CombatE never fires while a prompt is up.
- `F` becomes one `BlockHold` action: `Begin` = Parry + Blocking, `End/Cancel` = UnBlocking. Delete `task.wait(1)` from the input thread, move cooldown to attribute/CooldownManager.
- Central `CanAct()` gate (IsTransforming/Stunned/Dead + FocusedTextBox) replaces 8 copies of the same `if`.

Flow:

```text
[E Begin]
  |
[InteractE bound?] --yes--> Sink, CombatE never fires
  |
  no -> [CombatE] -> CanAct? -> Dive? -> Revert? -> Equip? -> Sink
```

## 4. Template schema (one author of defaults)

```lua
SettingsData.Keybinds: {[string]: {string}}?  -- KeyCode NAMES ("E","ButtonY"), never enums (DataStore-safe)
GENERAL.Settings.Keybinds = { CombatE={"E"}, Dodge={"Q"}, BlockHold={"F"}, Transform={"G"}, ... } -- full
SLOT.Settings.Keybinds = nil | { Dodge={"T"}, ... } -- sparse override only
```

- New players get binds day one via Template copy. Old profiles healed by `Reconcile()`.
- Reset = clone Template back in. Only place defaults are authored.

## 5. GENERAL vs SLOT merge (per-action, server-resolved)

```text
GENERAL full + SLOT sparse -> Effective = clone(GENERAL); for k,v in SLOT do Effective[k]=v
```

- Server owns `GetEffectiveBinds(plr, slotId)` keyed by `CurrentSlot` attribute. Client receives final table, zero branching.
- Save routing: Global tab -> GENERAL; Current Slot tab -> `SLOT_<CurrentSlot>` only.
- Reset Global = restore Template clone. Reset Slot = `SLOT.Settings.Keybinds = {}` (re-inherit, do NOT copy Global values in or inheritance freezes).
- Conflict check against **effective**, not one tab, or Slot can double-bind a key Global still uses.

## 6. Slot factory (no SLOT_2 in Template)

Template is schema, not a save file. Adding `SLOT_2` means maintaining N copies and `Reconcile()` resurrecting deleted slots.

- Extract one `SlotTemplate`, keep `SLOT_1 = SlotTemplate` alias for old profiles + `typeof()`.
- `DataManager.CreateSlot(plr, "SLOT_2")` = `DeepCopy(SlotTemplate)` + base kit + `Settings.Keybinds = nil` + bump `GENERAL.Number_of_Slots`.
- Generalise `EnsureBaseKit(profile, slotId)` off the hardcoded `SLOT_1` version. `plr.new(Player, Slot)` already generic — un-hardcode `PlayerInit` caller. Fix `InventoryManager` `SLOT_..tostring` concat fallback to plain `profile.Data[CurrentSlot]`.
- Slot switcher lists keys matching `^SLOT_`, capped (e.g. 5) for DataStore size.

## 7. Settings UI tabs spec

- **Global tab:** raw GENERAL, every row live. Save -> GENERAL. Reset -> Template clone.
- **Current Slot tab:** effective for active slot. Per-row badge: `Overridden (T)` with X to clear back to inherit, vs `Inherited (Q)` dimmed. Editing an inherited row creates the slot override.
- On slot switch / respawn: server re-pushes effective, client `UnbindAll + BindAll`, clears `heldKeys/lastSentKey/enemy`, rebinds `Blocking` attribute signal (fixes stale-char bug at Keybinds:27-32,228).

## 8. Remotes / wiring

- Initial effective push in `PlayerInit` / `Data_Innit`, re-push on slot switch.
- `GetBinds(scope)`, `SaveBind(scope, action, keys)`, `ClearOverride(action)`, `ResetScope(scope)` — all through DataManager, all storing KeyCode name strings. Client converts via `Enum.KeyCode[name]` once at bind time, drops unknown names (protects old saves).
- Rebind core: conflict-check vs effective -> `UnbindAction` -> `BindAction` (or `BindActionAtPriority` for InteractE) -> update local table -> FireServer.

## 9. Verify

1. `Reconcile` heals a pre-keybind profile (GENERAL filled, SLOT stays nil).
2. F9 Action Bindings shows `InteractE` appear/disappear with prompts, no collision with `moveForwardAction`.
3. Spam E/Q/F in chat, mid-stun, mid-transform: Sink holds, `Cancel` releases block.
4. `analyze_scripts` clean, play-solo server+client `get_errors` clean.
5. New slot starts 100% inherited; slot reset falls back to Global instantly.

## Build order

1. Template: add `Keybinds` to SettingsData + GENERAL defaults + extract SlotTemplate.
2. DataManager: `GetEffectiveBinds`, `SaveBind`, `ClearOverride`, `ResetScope`, `CreateSlot`; generalise `EnsureBaseKit`.
3. Wire effective push in PlayerInit/Data_Innit + slot-switch re-push.
4. E pilot (InteractE @3000 / CombatE) reading from effective table.
5. Roll Q/F/G/R/Z/X/C/V through same registry, leave WASD + hover on UIS.
6. Settings UI tabs as editor over the two tables.
