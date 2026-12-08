local SkillMaster = {}
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local ClientTypes = require(RSModules.ClientTypes)

local Parent = script.Parent -- RS.Modules.Skills

-- Must match SkillMasterController.STAT_FOLDERS on the server.
local STAT_FOLDERS = { "WPN", "DEX", "STR", "AGL", "SPT" }

-- skillName (module name minus the "Client" suffix) -> ModuleScript
local SkillLookup: { [string]: ModuleScript } = {}

local StatsFolder = Parent:FindFirstChild("Stats")
if StatsFolder then
	for _, folderName in ipairs(STAT_FOLDERS) do
		local folder = StatsFolder:FindFirstChild(folderName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				if child:IsA("ModuleScript") and child.Name:sub(1, 1) ~= "_" then
					local skillName = (child.Name:gsub("Client$", ""))
					SkillLookup[skillName] = child
				end
			end
		end
	end
end

-- moveset name -> ModuleScript (one layer: Movesets/<Element>)
local MovesetLookup: { [string]: ModuleScript } = {}

local MovesetsFolder = Parent:FindFirstChild("Movesets")
if MovesetsFolder then
	for _, child in ipairs(MovesetsFolder:GetChildren()) do
		if child:IsA("ModuleScript") and child.Name:sub(1, 1) ~= "_" then
			MovesetLookup[child.Name] = child
		end
	end
end

-- name -> required module (lazy, cached)
local Loaded: { [string]: any } = {}
local LoadedMovesets: { [string]: any } = {}

-- Element moveset accessor for the movement system (plan A3: Dodge.lua's
-- spot path reads Astral.SpotDuration through here instead of hardcoding
-- the tree path). Lazy, cached, pcall-guarded like Dispatch; nil when the
-- element has no client moveset (or it failed to load).
function SkillMaster.GetMoveset(elementName: string): any?
	if type(elementName) ~= "string" then
		return nil
	end

	local moduleScript = MovesetLookup[elementName]
	if not moduleScript then
		return nil
	end

	local mod = LoadedMovesets[elementName]
	if not mod then
		local ok, result = pcall(require, moduleScript)
		if not ok then
			warn("[SkillMaster] failed to require moveset", elementName, "-", result)
			return nil
		end
		mod = result
		LoadedMovesets[elementName] = mod
	end

	return mod
end

-- Returns true when a client module handled the phase, false when the
-- skill has no module (generic-path fallback) or the phase is missing.
function SkillMaster.Dispatch(char, skillName: string, phase: string, Extras: ClientTypes.SkillInfo): boolean
	if type(skillName) ~= "string" or type(phase) ~= "string" then
		return false
	end


	local moduleScript = SkillLookup[skillName]
	if not moduleScript then
		return false
	end

	local mod = Loaded[skillName]
	if not mod then
		local ok, result = pcall(require, moduleScript)
		if not ok then
			warn("[SkillMaster] failed to require client module for", skillName, "-", result)
			return false
		end
		mod = result
		Loaded[skillName] = mod
	end

	local fn = mod[phase]
	if type(fn) ~= "function" then
		warn("[SkillMaster]", skillName, "client module has no phase function:", phase)
		return false
	end



	fn(char, Extras or {})
	return true
end





---// Current Plan for this each skill would have a global responce function to this funtion then based on Extras.Phase it would route to the current function within the skillmodule
function SkillMaster.DispatchMoveset(char, movesetName: string, SkillName: string, Extras: ClientTypes.SkillInfo): boolean
	if type(movesetName) ~= "string" or type(SkillName) ~= "string" then
		return false
	end

	local mod = SkillMaster.GetMoveset(movesetName)
	if not mod then
		return false
	end

	local fn = mod[SkillName]
	if type(fn) ~= "function" then
		warn("[SkillMaster]", movesetName, "moveset has no skill function:", SkillName)
		return false
	end

	fn(char, Extras or {})
	return true
end

return SkillMaster
