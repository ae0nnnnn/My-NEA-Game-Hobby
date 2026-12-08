---
title: DialogueModule
tags: [server, module, dialogue, npc, conversation, iframes]
sourceRefs: [src/ServerStorage/Modules/Other/DialogueModule/init.lua, src/ServerStorage/Modules/Other/DialogueModule/Dialogueinfo.lua]
lastReviewed: 2026-11-23
---

# DialogueModule

**Path:** `src/ServerStorage/Modules/Other/DialogueModule/init.lua` + `Dialogueinfo.lua`

## Overview

DialogueModule handles **server-side dialogue initiation and cleanup** for NPC conversations. It validates the player/NPC, checks range and "ImportantFlag", grants Iframes + InDialogue state, and fires the dialogue tree + parameters to the client via `DialogueRemote`. Includes a 120-second version-guarded backstop to prevent stuck dialogue locks.

**Role:** Dialogue gatekeeper. Validates, grants state, delegates tree rendering to client.

**Systems interacted with:**
- `Dialogueinfo` — NPC metadata (Font, Sound, Tree, Title, IsAPerson)
- `Events.DialogueRemote` — client receives tree + params
- Character attributes — `InDialogue`, `Iframes`, `DialogueVer`

---

## Dependencies

| Dependency | Type | Path | Notes |
|------------|------|------|-------|
| `ReplicatedStorage` | Service | `game:GetService("ReplicatedStorage")` | DialogueEvents, Dialogue_Configs |
| `DialogueRemote` | RemoteEvent | `RS.Dialogues.DialogueEvents.DialogueRemote` | Client ← Server |
| `InfoTable` | Module | `script.Dialogueinfo` | NPC metadata |
| `SoundService` | Service | (via Dialogueinfo) | NPC sound bytes |

---

## Data Structures

### DialogueInfo (from Dialogueinfo.lua)

```lua
export type DialogueInfo = {
    IsAPerson: boolean,      -- true = show NPC in viewport
    Sound: Sound,            -- Voice/bleep sound
    Tree: Configuration,     -- Dialogue tree (from RS.Dialogues.Dialogue_Configs)
    Font: string,            -- Font name (e.g., "MinecraftFont")
    Title: string,           -- Display title (rich text supported)
}
```

### NPC Data Table (Dialogueinfo.lua)

```lua
local data = {
    ["Æon"] = { IsAPerson=true, Sound=..., Tree=Tutorial, Font="MinecraftFont", Title="<corrupt:1> The Start of the End </corrupt>" },
    ["Shadow_master0989"] = { IsAPerson=true, Sound=..., Tree=Tutorial, Font="MinecraftFont", Title="<shake>The Niall Gazer</shake>" },
    ["Box"] = { IsAPerson=false, Sound=..., Title="Its just a box..." },
    ["Campfire"] = { IsAPerson=false, Sound=..., Title="Campfire" },
}
```

**Current NPCs:** Æon, Shadow_master0989 (persons), Box, Campfire (objects).

---

## Functions (DialogueModule/init.lua)

### EndDialogue(plr)

**Purpose:** Clean up dialogue state when conversation ends.

**Parameters:** `plr` (Player)

**Execution Flow:**
1. Validates player + character.
2. Reads `wasInDialogue = char:GetAttribute("InDialogue") == true`.
3. Sets `InDialogue = false`.
4. **Only releases Iframes if dialogue granted them:** If `wasInDialogue` → `Iframes = false`.
   - Prevents releasing dodge/parry Iframes from other systems.

**Returns:** `nil`.

---

### StartDialogue(NPC, plr)

**Purpose:** Initiate dialogue with an NPC. Validates, grants state, fires tree to client.

**Parameters:**
- `NPC` (Model) — Target NPC model.
- `plr` (Player) — Player initiating dialogue.

**Execution Flow:**

1. **Validation:**
   - `plr`, `NPC`, `plr.Character` must exist.
   - `NPC` must be a `Model` with parent.
   - **Range Check:** Player HRP to NPC pivot ≤ 20 studs.

2. **State Grant (Convo Lock):**
   - `InDialogue = true`, `Iframes = true`.
   - **Version Guard:** `DialogueVer = (old or 0) + 1`.
   - **120s Backstop:** `task.delay(120)` → if same `DialogueVer` and still `InDialogue` → clears both.
     - Handles case where client never reports end (Studio-side end may never fire).

3. **NPC Info Lookup:**
   - Checks `NPC:FindFirstChild("ImportantFlag")` (BoolValue).
   - If true + `Value == true` → `InfoTable.GetInfo(NPC.Name)`.
   - If no info → prints "Info missing", clears state, returns.

4. **Params Build:**
   - `speakerDisplay = NPC.Name` + `", " + info.Title` (if Title exists).
   - `Parrams = { Font=info.Font, Speaker=speakerDisplay, Sound=info.Sound, ViewportModel=NPC (if IsAPerson) }`.

5. **Fire Client:**
   - `DialogueRemote:FireClient(plr, info.Tree, Parrams)`.

**Returns:** `nil`.

**Side Effects:**
- Sets `InDialogue=true`, `Iframes=true`, `DialogueVer`.
- Fires dialogue tree + params to client.

---

## Functions (Dialogueinfo.lua)

### GetInfo(NPCName) → DialogueInfo?

**Purpose:** Lookup NPC dialogue metadata by name.

**Parameters:** `NPCName` (string)

**Returns:** `DialogueInfo` table or `nil`.

**Data Source:** `data` table keyed by exact NPC name.

---

## Important Behaviour & Maintenance Notes

1. **ImportantFlag Gate:** Only NPCs with `ImportantFlag` BoolValue = true can have dialogue. Others get "Info missing" and state cleared.

2. **Version-Guarded Backstop:** 120-second timeout ensures `InDialogue`/`Iframes` never stuck forever. Only clears if same version still active.

3. **Iframes Ownership:** `EndDialogue` only releases Iframes if `InDialogue` was true — prevents stealing Iframes from dodge/parry systems.

4. **Range Check:** 20-stud maximum from player HRP to NPC pivot.

4. **Rich Text Titles:** `Title` supports `<corrupt:1>`, `<shake>`, etc. — client must parse.

5. **ViewportModel:** Only sent for `IsAPerson=true` NPCs (shows NPC model in dialogue UI).

6. **Dialogue Trees:** Stored in `ReplicatedStorage.Dialogues.Dialogue_Configs` as Configuration objects. Client renders tree.

7. **Current NPCs:** Æon, Shadow_master0989 (persons, Tutorial tree), Box, Campfire (objects, no tree?).

8. **Plan (from comments):**
   - Non-important NPCs → type-based generic dialogue ("Civilian", "[Faction]Guard", "[NPCNAME]_RandomEncounter").
   - Condition nodes for locked responses.
   - `Followup` function to chain trees.

---

## Related Pages

- [[codebase/src/ReplicatedStorage/Events/DialogueRemote|DialogueRemote]]
- [[codebase/src/ServerStorage/Modules/Other/DialogueModule/Dialogueinfo|Dialogueinfo]]