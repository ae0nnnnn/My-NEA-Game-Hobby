local SkillMasterController = {}

local RS = game:GetService("ReplicatedStorage")

-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
local VFX = require(RS.Modules.Net.VFX)
local Net = require(RS.Modules.Net.NetworkModule)

-- Locked STAT folders -- the client dispatcher mirrors this exact list
-- (RS.Modules.Skills.ClientSkillMasterController.STAT_FOLDERS).
local STAT_FOLDERS = { "WPN", "DEX", "STR", "AGL", "SPT" }

local ActiveSkills = {}

local SkillLookup = {}

-- A0 restructure: skills moved one level deeper, to script.Stats/<STAT>/<Skill>
-- (folder triple per skill: init.meta.json + init.lua + Ultils.lua, so each
-- child is a ModuleScript named after the skill). Names starting with "_"
-- are templates and never dispatch. Movesets/ is deliberately NOT scanned
-- here: elements are required directly by plr/npc through their instance
-- path, and this controller only owns skill start/stop.
local StatsFolder = script:FindFirstChild("Stats")
if StatsFolder then
	for _, folderName in ipairs(STAT_FOLDERS) do
		local folder = StatsFolder:FindFirstChild(folderName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				if child:IsA("ModuleScript") and child.Name:sub(1, 1) ~= "_" then
					SkillLookup[child.Name] = require(child)
				end
			end
		end
	end
end

function SkillMasterController.OnSkillCalled(plr, skillName)
	if not plr or type(skillName) ~= "string" then
		return
	end

	local char = plr.Character
	if not char or not char:FindFirstChildOfClass("Humanoid") then
		return
	end

	local skillModule = SkillLookup[skillName]
	if not skillModule then
		warn("[SkillMasterController] Unknown skill:", skillName)
		return
	end

	local stopFn = skillModule.start(char, nil)
	if not stopFn and skillModule.stop then
		stopFn = function()
			skillModule.stop(char, nil)
		end
	end

	if stopFn then
		ActiveSkills[plr] = stopFn
	end
end

function SkillMasterController.CleanupForPlayer(identifier)
	if ActiveSkills[identifier] then
		pcall(ActiveSkills[identifier])
		ActiveSkills[identifier] = nil
	end
end

-- Wire format for the client skill master (client half:
-- RS.Modules.Skills.ClientSkillMasterController, routed by
-- ClientSkillManager's Skill listener on Net/VFX). Server skill modules
-- fire phases from their anim markers (Windup / HitStart / HitEnd)
-- instead of hand-rolling VFX actions. Skills with no client module fall
-- back silently to the generic path -- Dispatch returns false, nothing
-- breaks.
--   phase: "Windup" | "Fire" | "End"  (multi-part: part = index)
-- Vararg dropped (Stage 1): this had zero callers when the wire
-- migrated; future extras become typed fields on the Net/VFX.Skill
-- struct instead of riding an untyped ... (the silent-drop bug class).
function SkillMasterController.FireSkillPhase(skillName: string, phase: string, char: Model, part: number?)
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local origin = if hrp then hrp.CFrame else CFrame.new()
	Net.Skill({
		skillName = skillName,
		phase = phase,
		char = char,
		part = part,
	}, origin)
end

return SkillMasterController
