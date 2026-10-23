local AccessoriesManager = {}
local RS = game:GetService("ReplicatedStorage")
local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local SS = game:GetService("ServerStorage")
local ServerStorage = game:GetService("ServerStorage")
local ServerTypes = require(SS.Modules.ServerTypes)
local ItemInfo = require(SS.Modules.Dictionaries.ItemInfo)
local RaceInfo = require(SS.Modules.Dictionaries.RaceInfo)
local Models = RS.Models
local Welds = RS.Welds
local Events = RS.Events
local Tool_Folder = RS.Tools

local AccessoriesFolder: Folder = Models.Items.Accessories
local AccessoriesTools = Tool_Folder.Items.Accessories
local AccessoryAnimations = RS.Animations.Accessories
local WeldsFolder = Welds.Accessories

local AcessoryWelds = {}
local AccessoryAnims = {}

-- Race-accessory problems (missing model / missing weld / malformed slot /
-- slot with no body part) are reported ONCE per item per session. Without this
-- a missing asset warns on every character load, which buries the log.
local warnedRaceIssues: { [string]: true } = {}

local function warnRaceIssueOnce(key: string, message: string)
	if warnedRaceIssues[key] then
		return
	end
	warnedRaceIssues[key] = true
	warn(message)
end

local AccessoryEvent = Events.AccessoryEvent

--[local Functions]--
local function GetAccessory(accessoryName)
	if not accessoryName then
		return nil
	end
	local accessory = AccessoriesFolder:FindFirstChild(accessoryName) --- This gets the accessory from ReplicatedStorage
	if accessory then
		return accessory:Clone() -- Clone the accessory to give each player their own copy
	else
		warn("Accessory not found:", accessoryName) -- Just incase I forgot to add it to the folder
		return nil
	end
end

local function RequestHair(ID: number): number?
	local model: Accessory = InsertService:LoadAsset(ID)
	local MeshID: number = nil

	if model then
		if
			model.AccessoryType ~= Enum.AccessoryType.Hair
			and model.AccessoryType ~= Enum.AccessoryType.Hat
			and model.AccessoryType ~= Enum.AccessoryType.Face
		then
			-- Then i would add a remote event to the client to nottify them that the asset they want is not a vaild hair
			model:Destroy()
			return nil
		end

		for _, v in pairs(model:GetChildren()) do
			if v:IsA("SpecialMesh") then
				MeshID = v.MeshId
				model:Destroy()
				return MeshID
			end
		end
	end

	return nil
end

local function ReturnAccessory(char, plr: Player, OldAccessory)
	if not OldAccessory then
		return
	end
	local accssoryType = ItemInfo.getStats(OldAccessory.Name).EquipSlot or OldAccessory:GetAttribute("AccessoryType") -- This checks what type of accessory it is (Hat, face, torso , Legs, Rings Artefacts etc)
	OldAccessory:Destroy()

	if AcessoryWelds[plr] and AcessoryWelds[plr][accssoryType] then
		AcessoryWelds[plr][accssoryType].Part1 = nil
	end
end

local function DestoryAccessory(char: Model, name)
	local target = char:FindFirstChild(name)

	if not target then
		return
	end

	target:Destroy()
end

local function Part0Finder(char, accessoryType) -- This function finds the base part to weld the accessory to based on the accessory type
	if accessoryType == "Hat" then
		return char:FindFirstChild("Head")
	elseif accessoryType == "Face" then
		return char:FindFirstChild("Head")
	elseif accessoryType == "Torso" then
		return char:FindFirstChild("Torso")
	elseif accessoryType == "Legs" then
		return char:FindFirstChild("Right Leg")
	elseif accessoryType == "Rings" then
		return char:FindFirstChild("Left Arm")
	elseif accessoryType == "Artefacts" then
		return char:FindFirstChild("Torso")
	elseif accessoryType == "Collar" then
		return char:FindFirstChild("Torso")
	else
		return nil
	end
end

--[Actual Module functions]--

function AccessoriesManager.LoadHairMesh(ID: number, colour: Color3)
	local MeshID = RequestHair(ID)
	local Mesh = Instance.new("SpecialMesh")
	Mesh.MeshId = MeshID
	Mesh.BrickColor = colour
end

function AccessoriesManager.EquipAccessory(char, accessoryName) -- This is the equiping function
	local plr = game.Players:GetPlayerFromCharacter(char)
	local hum = char:WaitForChild("Humanoid")
	local LeftLeg = char:FindFirstChild("Left Leg")

	local accessory = GetAccessory(accessoryName)
	local accssoryType = ItemInfo.getStats(accessoryName).EquipSlot or accessory:GetAttribute("AccessoryType") -- This checks what type of accessory it is (Hat, face, torso , Legs, Rings Artefacts etc)
	accessory.Parent = char.Accessories

	if not AcessoryWelds[plr] then
		AcessoryWelds[plr] = {}
	end

	if not AcessoryWelds[plr][accssoryType] then
		AcessoryWelds[plr][accssoryType] = WeldsFolder:FindFirstChild(accessoryName):Clone()
	end
	-- This gets the corresponding weld from ReplicatedStorage
	AcessoryWelds[plr][accssoryType].Parent = char.Accessories.Welds

	if AcessoryWelds[plr][accssoryType].Part1 then
		-- If there is already an accessory of this type equipped, return it to the player's backpack

		local existingAccessory = AcessoryWelds[plr][accssoryType].Part1
		if existingAccessory then
			ReturnAccessory(char, plr, existingAccessory)
		end
	end

	AcessoryWelds[plr][accssoryType].Part0 = Part0Finder(char, accssoryType) -- This sets Part0 of the weld to the correct body part
	if accessoryName == "Legs" then -- This is a special case for the legs and torso accessory as it needs to weld to both legs and Arms
		local AcessoryPair = accessory:FindFirstChild("AcessoryPair")
		local AcessoryPairWeld = AcessoryPair.Weld
		AcessoryPairWeld.Part0 = LeftLeg
		AcessoryPairWeld.Part1 = AcessoryPair
	elseif accessoryName == "Torso" then
		local sides = { ["LeftSeleve"] = "Left Arm", ["RightSeleve"] = "Right Arm" }
		for modelName, bodyPart in pairs(sides) do
			local part = accessory:FindFirstChild(modelName)
			if part and part:FindFirstChild("ExtraWeld") then
				part.Weld.Part0 = char:FindFirstChild(bodyPart)
				part.Weld.Part1 = part
			end
		end
	end

	AcessoryWelds[plr][accssoryType].Part1 = accessory -- This sets Part1 of the weld to the correct Accessory
	AcessoryWelds[plr][accssoryType].C0 = Welds.Accessories[accessoryName].C0 -- Enables the weld to attach the accessory to the character
	AccessoryEvent:FireClient(plr, "RefreshAnimations") --- This fires to the client script handling walk cycles to refresh their animations
	if AccessoryAnimations:FindFirstChild(accessoryName) then
		AccessoryAnims[plr] = hum.Animator:LoadAnimation(AccessoryAnimations[accessoryName]) -- This gets the corresponding animation for the accessory if it has one
		AccessoryAnims[plr]:Play() -- This plays the animation
	end

	DestoryAccessory(char, accessoryName)
end

function AccessoriesManager.UnequipAccessory(char, accessoryName) -- This is the unequiping function
	local plr = game.Players:GetPlayerFromCharacter(char)
	local accessory = char.Accessories:FindFirstChild(accessoryName)
	if accessory then
		ReturnAccessory(char, plr, accessory)
	end
	AccessoryEvent:FireClient(plr, "RefreshAnimations") -- Same thing as before
end

-- Race accessories are cosmetic body geometry (horns, ears, tail) and are bare
-- MeshParts, not Accessory instances. They live in their own folder so the
-- equipped-accessory system - which expects Accessory instances under
-- char.Accessories - never sees them.
--
-- Physics is left at the asset's defaults, exactly like the equipped-accessory
-- path in this module. Stripping mass off the parts bought nothing: the
-- wallrun force budget is already mass-normalised (MaxAxesForce scales with
-- AssemblyMass, so the acceleration cap is constant) and the knockback impulse
-- is already mass-scaled, so assembly mass does not change how the character
-- moves.

function AccessoriesManager.LoadRaceAcessories(PLR: ServerTypes.PLR)
	if not PLR then
		return
	end
	local char = PLR.Character
	local plr = Players:GetPlayerFromCharacter(char)
	local Race = PLR.Data.Sub_Race
	if not Race or Race == "..." or Race == "" or not char then
		return
	end

	-- RaceInfo is keyed by SPECIES; the anomaly overlay is resolved by base
	-- race when the character carries the IsAnomaly flag.
	local info = RaceInfo.GetRaceInfo(Race, PLR.Data.IsAnomaly)
	if not info then
		warnRaceIssueOnce(
			"norace:" .. tostring(Race),
			string.format(
				"[Accessories] no RaceInfo entry for species %q - skipping race accessories",
				tostring(Race)
			)
		)
		return
	end

	if not AcessoryWelds[plr] then
		AcessoryWelds[plr] = {}
	end
	if not AcessoryWelds[plr].Race then
		AcessoryWelds[plr].Race = {}
	end

	for PartName in pairs(info.PhysicalTraits) do
		if not AcessoryWelds[plr].Race[PartName] then
			AcessoryWelds[plr].Race[PartName] = {}
		end
	end

	-- Race cosmetics live in their own folder so the equipped-accessory system
	-- (which expects Accessory instances under char.Accessories) stays clean.
	local raceFolder = char:FindFirstChild("RaceAccessories")
	if not raceFolder then
		raceFolder = Instance.new("Folder")
		raceFolder.Name = "RaceAccessories"
		raceFolder.Parent = char
	end
	local raceWelds = raceFolder:FindFirstChild("Welds")
	if not raceWelds then
		raceWelds = Instance.new("Folder")
		raceWelds.Name = "Welds"
		raceWelds.Parent = raceFolder
	end

	for PartName, Items in pairs(info.PhysicalTraits) do
		-- A malformed race entry (e.g. PhysicalTraits = { "None" }) used to make
		-- pairs() below receive a string and throw mid-character-load.
		if type(Items) ~= "table" then
			warnRaceIssueOnce(
				"malformed:" .. tostring(Race) .. ":" .. tostring(PartName),
				string.format(
					"[Accessories] race %q has a malformed PhysicalTraits.%s (expected a table, got %s) - skipping",
					tostring(Race), tostring(PartName), typeof(Items)
				)
			)
			continue
		end

		for _, Item in pairs(Items) do
			if Item == "None" then
				continue
			end

			local modelTemplate = AccessoriesFolder:FindFirstChild(Item, true)
			if not modelTemplate then
				warnRaceIssueOnce(
					"model:" .. tostring(Item),
					string.format(
						"[Accessories] race %q references accessory %q but RS.Models.Items.Accessories has no such model - skipping",
						tostring(Race), tostring(Item)
					)
				)
				continue
			end

			local weldTemplate = WeldsFolder:FindFirstChild(Item, true)
			if not weldTemplate then
				warnRaceIssueOnce(
					"weld:" .. tostring(Item),
					string.format(
						"[Accessories] accessory %q has no matching weld in RS.Welds.Accessories - skipping",
						tostring(Item)
					)
				)
				continue
			end

			-- Body part slots are the R6 part names ("Head", "Torso"). A slot with
			-- no matching part on the character (e.g. "Extras") cannot be welded.
			local bodyPart = char[PartName]
			if not bodyPart then
				warnRaceIssueOnce(
					"part:" .. tostring(PartName) .. ":" .. tostring(Item),
					string.format(
						"[Accessories] character has no body part %q to attach %q to - skipping",
						tostring(PartName), tostring(Item)
					)
				)
				continue
			end

			local model = modelTemplate:Clone()

			-- Motor6D.Part1 is a BasePart property, so the engine rejects an
			-- assignment of anything else ("Unable to cast to BasePart"). The
			-- race assets are bare MeshParts: the template can BE the part to
			-- weld - there is no Handle and no child to search for.
			local attachPart: BasePart? = nil
			if model:IsA("BasePart") then
				attachPart = model :: BasePart
			else
				attachPart = model:FindFirstChildWhichIsA("BasePart")
				local handle = model:FindFirstChild("Handle")
				if handle and handle:IsA("BasePart") then
					attachPart = handle :: BasePart
				end
			end
			if not attachPart then
				warnRaceIssueOnce(
					"nobasepart:" .. tostring(Item),
					string.format(
						"[Accessories] accessory %q has no BasePart to weld to - skipping",
						tostring(Item)
					)
				)
				continue
			end

			local weld: Motor6D = weldTemplate:Clone()

			model.Parent = raceFolder
			weld.Parent = raceWelds
			weld.Part0 = bodyPart
			weld.Part1 = attachPart
			weld.C0 = weldTemplate.C0

			table.insert(AcessoryWelds[plr].Race[PartName], weld)
		end
	end
end

function AccessoriesManager.cleanup(plr) -- Cleans up the welds when the player leaves
	if AcessoryWelds[plr] then
		AcessoryWelds[plr] = nil
	end
end

function AccessoriesManager.CleanupForPlayer(plr)
	if AcessoryWelds[plr] then
		AcessoryWelds[plr] = nil
	end
	if AccessoryAnims[plr] then
		pcall(function()
			AccessoryAnims[plr]:Stop()
		end)
		AccessoryAnims[plr] = nil
	end
end

--[[
    AccessoriesManager Module Yap
    Reminders: 
    When adding new accessories,remember to create corresponding welds in ReplicatedStorage.Welds.Accessories
    Also rememeber to as an Atrribute "AccessoryType" to the accessory in ReplicatedStorage.Models.Accessories

    Make sure the welds have the correct C0 values to position the accessories properly.
    Also make sure special accessories like "Legs" and "Torso" that may require additional handling that within the base accessory model that the AcessoryPair or Left/Right Seleve parts have welds set up to attach to the correct body parts.

    I may or not add to a check that checks that for the legs accessory and makes a secondary weld to the right leg.

    Also i would need to add a race function that loads accesoires based on the char's race species 


    Functions:
    - EquipAccessory(char, accessoryName): Equips the specified accessory to the character.
    - UnequipAccessory(char, accessoryName): Unequips the specified accessory from the character and returns it to the player's backpack.
    
    Usage:
    AccessoriesManager.EquipAccessory(char, "hat")


    Welds Structure Idea:
    AccessoriesWelds{
        [player] = {
            ["Hat"] = WeldObject,
            ["Face"] = WeldObject,
            ["Torso"] = WeldObject,
            ["Legs"] = WeldObject,
            ["Artefacts"] = WeldObject,
            ["Rings"] = WeldObject
            ["Collar"] = WeldObject
			[Race]
        }
    }
]]

return AccessoriesManager
