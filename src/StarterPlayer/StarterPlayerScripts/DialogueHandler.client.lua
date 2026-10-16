-- Rojo port (2026-10-14): lived place-only as StarterGui.DialogueUI.DialogueHandler.
-- The DialogueUI tree stays in the place; this script indexes it at runtime.
-- Instance moves done alongside (place ops): the Animations folder moved from
-- inside this script to the DialogueUI root.
local ContentProvider = game:GetService("ContentProvider")

local Player = game.Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")
local UI = PlayerGui:WaitForChild("DialogueUI", 10)
if not UI then
	warn("[DialogueHandler] DialogueUI missing, dialogue disabled")
	return
end
local AnimationsFolder = UI:WaitForChild("Animations")
-- This yields the loading sequence until the assets are fully downloaded and cached by the engine
task.spawn(function()
	local success, err = pcall(function()
		ContentProvider:PreloadAsync(AnimationsFolder:GetChildren())
	end)
	if success then
		print("Dialogue animations pre-cached successfully!")
	else
		warn("Failed to pre-cache dialogue animations: " .. tostring(err))
	end
end)

-- =============================================
-- TUNEABLE CONSTANTS
-- =============================================

local PROMPT_LETTER_DELAY = 0.05  -- seconds between each character (0 = instant)
local PROMPT_WAIT_TIME    = 1     -- seconds after text finishes before auto-advancing
local RESPONSE_SCALE      = 0.9   -- font size multiplier for prompts and choices

-- =============================================
-- REFERENCES
-- =============================================

local UserInputService  = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Debris            = game:GetService("Debris")

local PromptFrame         = UI:FindFirstChild("PromptFrame",         true) -- TextButton (click to skip)
local PromptTextContainer = UI:FindFirstChild("PromptTextContainer", true) -- Frame (contains PromptText)
local SpeakerFrame        = UI:FindFirstChild("SpeakerFrame",             true) -- ViewportFrame
local ResponseScrollFrame = UI:FindFirstChild("ResponseScrollFrame", true) -- ScrollingFrame
local SpeakerLabel        = UI:FindFirstChild("Speaker",             true) -- TextLabel / Frame
local SampleResponse      = ResponseScrollFrame:FindFirstChild("SampleResponse")

local FontModule       = require(ReplicatedStorage.Modules.text)
local DialogueRemote   = ReplicatedStorage:FindFirstChild("DialogueRemote",   true)
local DialogueBindable = ReplicatedStorage:FindFirstChild("DialogueBindable", true)

-- The SpeakerDummy's Stuff
local worldModel = SpeakerFrame:FindFirstChild("SpeakerRig")
local AlginConnection :RBXScriptConnection= nil
local StoredCframe : CFrame= nil




--- Type Checking for the parrams to make my life easier :P


export type DialogueInfo = {
	Speaker: string,
	ViewportModel: Model,
	Font: string,
	Sound: Sound,
}




-- =============================================
-- STATE
-- =============================================

local CurrentParams   :DialogueInfo     = nil
local CanSkip              = false
local CurrentCancel        = nil
local CurrentPromptNode    = nil
local IsTextFullyDisplayed = false
local ActiveChoices        = {}  -- { Button, Callback }

-- =============================================
-- NODE TREE HELPERS
-- =============================================

local function GetRootNode(Tree)
	for _, Node in pairs(Tree:GetChildren()) do
		if Node:GetAttribute("Type") == "DialogueRoot" then return Node end
	end
end

local function GetNodeFromValue(Value)
	return Value:FindFirstAncestorWhichIsA("Configuration")
end

local function GetOutputNodes(InputNode)
	local Nodes = {}
	for _, Output in pairs(InputNode:GetDescendants()) do
		if Output.Parent.Name == "Outputs" and Output.Value ~= nil then
			local Node = GetNodeFromValue(Output.Value)
			if not table.find(Nodes, Node) then table.insert(Nodes, Node) end
		end
	end
	return Nodes
end

local function GetInputNodes(InputNode)
	local Nodes = {}
	for _, Input in pairs(InputNode:GetDescendants()) do
		if Input.Parent.Name == "Inputs" and Input.Value ~= nil then
			table.insert(Nodes, Input)
		end
	end
	return Nodes
end

local function GetInputs(Node)
	local Inputs = {}
	for _, Input in pairs(Node:GetDescendants()) do
		if Input.Parent.Name == "Inputs" and Input.Value ~= nil then
			table.insert(Inputs, Input)
		end
	end
	return Inputs
end

local function FindNodeType(Nodes, Type)
	for _, Node in pairs(Nodes) do
		if Node:GetAttribute("Type") == Type then return Node end
	end
end

-- =============================================
-- LOCK / CONDITION / EVENT HELPERS
-- =============================================

local function IsLocked(Node)
	local LockNode = FindNodeType(GetInputNodes(Node), "Lock")
	if LockNode and LockNode.Toggle.Value == true then
		for _, Input in pairs(GetInputs(Node)) do
			if Input.Value.Name == "MainPathway" and Input.Value.Parent == LockNode then
				return true
			end
		end
	end
	return false
end

local function CheckForCondition(Node)
	for _, InputNode in pairs(GetInputNodes(Node)) do
		if InputNode:GetAttribute("Type") == "Condition"
			and InputNode:FindFirstChildWhichIsA("ModuleScript")
		then
			if #GetInputs(InputNode) <= 0 then
				local fn = require(InputNode:FindFirstChildWhichIsA("ModuleScript"))
				if fn.Run and fn.Run() ~= Node:GetAttribute("Priority") then return true end
			end
		end
	end
	return false
end

local function ToggleLock(Node)
	for _, Input in pairs(GetInputs(Node)) do
		if Input.Value.Name == "Toggle" then Input.Value.Value = not Input.Value.Value end
	end
end

local function FireEvents(Node)
	for _, Event in pairs(Node:GetChildren()) do
		if Event:IsA("RemoteEvent") then Event:FireServer(Node)
		elseif Event:IsA("BindableEvent") then Event:Fire(Node) end
	end
end

local function RunCommands(Node)
	for _, InputNode in pairs(GetInputNodes(Node)) do
		if InputNode:GetAttribute("Type") ~= "Condition"
			and InputNode:FindFirstChildWhichIsA("ModuleScript")
		then
			if #GetInputs(InputNode) <= 0 then
				local fn = require(InputNode:FindFirstChildWhichIsA("ModuleScript"))
				if fn.Run then fn.Run() end
			end
		end
	end
end

local function RunInternalCommands(Node)
	local ms = Node:FindFirstChildWhichIsA("ModuleScript")
	if ms then
		local fn = require(ms)
		if fn.Run then fn.Run()
		else error("ModuleScript inside node '" .. Node.Name .. "' has no .Run function") end
	end
end

local function CommonNodeFunctions(Node)
	RunCommands(Node)
	ToggleLock(Node)
	FireEvents(Node)
	RunInternalCommands(Node)
end

-- =============================================
-- UI MANAGEMENT HELPERS
-- =============================================

local function ClearResponses()
	ActiveChoices = {}
	for _, child in pairs(ResponseScrollFrame:GetChildren()) do
		if child:IsA("TextButton") and child ~= SampleResponse then
			child:Destroy()
		end
	end
	ResponseScrollFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
end

local function ClearPrompt()
	for _, child in ipairs(PromptTextContainer:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end
end

local function UpdateScrollCanvasSize()
	local layout = ResponseScrollFrame:FindFirstChildWhichIsA("UIListLayout")
	if layout then
		ResponseScrollFrame.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 15)
	end
end

-- =============================================
-- NODE LOADING ENGINE
-- =============================================

local LoadNodes

local function LoadNode(Node, choiceCounter)
	local Type = Node:GetAttribute("Type")

	if IsLocked(Node) or not UI.Enabled then return end
	if CheckForCondition(Node) then return end

	local targetFont = (CurrentParams and CurrentParams.Font) or "MinecraftFont"

	-- ── RESPONSE ──────────────────────────────────────────────────────────
	if Type == "Response" then

		local index = choiceCounter.Value
		choiceCounter.Value += 1

		local btn = SampleResponse:Clone()
		btn.AutomaticSize = Enum.AutomaticSize.Y
		btn.Parent        = ResponseScrollFrame
		btn.Text          = ""
		btn.Name          = "ResponseOption_" .. index
		btn.LayoutOrder   = Node:GetAttribute("Priority") or index
		btn.Visible       = true

		local function triggerChoice()
			CommonNodeFunctions(Node)
			LoadNodes(GetOutputNodes(Node))
		end

		table.insert(ActiveChoices, { Button = btn, Callback = triggerChoice })

		local displayText = string.format("%d. %s", index, Node.Text.Value)

		FontModule.UI_inject(btn, displayText, targetFont, {
			letterDelay = 0,
			fadeInTime  = 0.04,
			clearFirst  = true,
			textScale   = RESPONSE_SCALE,
			onComplete  = function()
				task.defer(UpdateScrollCanvasSize)
			end,
		})

		btn.Activated:Connect(triggerChoice)

		-- ── PROMPT ────────────────────────────────────────────────────────────
	elseif Type == "Prompt" then

		CommonNodeFunctions(Node)

		-- Speaker label — only re-inject if the speaker changed
		local speakerName = CurrentParams.Speaker or "?"
		if SpeakerLabel:GetAttribute("CurrentSpeaker") ~= speakerName then
			SpeakerLabel:SetAttribute("CurrentSpeaker", speakerName)
			if SpeakerLabel:IsA("TextLabel") or SpeakerLabel:IsA("TextButton") then
				SpeakerLabel.Text = ""
			end
			FontModule.UI_inject(SpeakerLabel, speakerName, targetFont, {
				letterDelay = 0,
				fadeInTime  = 0.05,
				clearFirst  = true,
				textScale   = 0.75,
			})
		end

		if CurrentCancel then
			CurrentCancel()
			CurrentCancel = nil
		end

		ClearPrompt()

		CanSkip              = Node.Skippable.Value
		CurrentPromptNode    = Node
		IsTextFullyDisplayed = false

		-- Prepare global parameter sound if available
		local sound = CurrentParams and CurrentParams.Sound

		CurrentCancel = FontModule.UI_inject(
			PromptTextContainer,
			Node.Text.Value,
			targetFont,
			{
				letterDelay = PROMPT_LETTER_DELAY,
				fadeInTime  = 0.08,
				clearFirst  = false,
				textScale   = RESPONSE_SCALE,
				onCharacter = function(char)
					if sound then
						local snd = sound:Clone()
						snd.Parent = workspace.CurrentCamera
						snd:Play()
						Debris:AddItem(snd, 1)
					end
				end,
				onComplete  = function()
					IsTextFullyDisplayed = true
					task.wait(PROMPT_WAIT_TIME)
					if CurrentPromptNode == Node then
						CurrentCancel     = nil
						CurrentPromptNode = nil
						LoadNodes(GetOutputNodes(Node))
					end
				end,
			}
		)


		-- ── COMMAND / PASS-THROUGH NODE ───────────────────────────────────────
	elseif Node:FindFirstChildWhichIsA("ModuleScript") then
		CommonNodeFunctions(Node)
		FireEvents(Node)
		LoadNodes(GetOutputNodes(Node))
	end
end

LoadNodes = function(Nodes)
	if #Nodes <= 0 then
		if CurrentCancel then
			CurrentCancel()
			CurrentCancel = nil
		end
		CurrentPromptNode = nil
		ClearPrompt()
		ClearResponses()
		SpeakerLabel:SetAttribute("CurrentSpeaker", nil)
		UI.Enabled    = false
		if AlginConnection then
			AlginConnection:Disconnect()
			local target = CurrentParams.ViewportModel
			local HRP : BasePart = target:FindFirstChild("HumanoidRootPart")
			if not target  or not HRP then return end
			HRP.CFrame = StoredCframe

		end
		CurrentParams = nil
	else
		ClearResponses()

		local SortedNodes = table.clone(Nodes)
		table.sort(SortedNodes, function(a, b)
			local priorityA = a:GetAttribute("Priority") or 0
			local priorityB = b:GetAttribute("Priority") or 0

			if priorityA ~= priorityB then
				return priorityA < priorityB
			end
			return a.Name < b.Name
		end)

		local choiceCounter = { Value = 1 }
		for _, Node in ipairs(SortedNodes) do
			LoadNode(Node, choiceCounter)
		end
	end
end

-- =============================================
-- SKIP INPUT
-- =============================================

PromptFrame.Activated:Connect(function()
	if not CanSkip or not CurrentPromptNode then return end

	if not IsTextFullyDisplayed and CurrentCancel then
		IsTextFullyDisplayed = true
		CurrentCancel()
		CurrentCancel = nil
		return
	end

	local node        = CurrentPromptNode
	CurrentCancel     = nil
	CurrentPromptNode = nil
	LoadNodes(GetOutputNodes(node))
end)

-- =============================================
-- KEYBOARD SHORTCUTS
-- =============================================

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or #ActiveChoices == 0 then return end

	local code        = input.KeyCode.Value
	local targetIndex = nil

	if code >= Enum.KeyCode.One.Value and code <= Enum.KeyCode.Nine.Value then
		targetIndex = code - Enum.KeyCode.One.Value + 1
	elseif code >= Enum.KeyCode.KeypadOne.Value and code <= Enum.KeyCode.KeypadNine.Value then
		targetIndex = code - Enum.KeyCode.KeypadOne.Value + 1
	end

	if targetIndex and ActiveChoices[targetIndex] then
		ActiveChoices[targetIndex].Callback()
	end
end)

-- =============================================
-- ENTRY POINTS
-- =============================================

-- =============================================
-- BULLETPROOF DUMMY FUNCTION
-- =============================================
local function ApplyNPCAppearanceToDummy(NPCModel: Model)
	worldModel:ClearAllChildren()
	worldModel.PrimaryPart = nil

	local NPCClone = NPCModel:Clone()

	-- Anchor it so gravity doesn't pull it down inside the WorldModel
	local primaryPart = NPCClone:FindFirstChild("HumanoidRootPart")
	if primaryPart then
		primaryPart.Anchored = true
	end

	for i,v in pairs(NPCClone:GetDescendants()) do
		if v:IsA("Script") or v:IsA("BoolValue") then
			v:Destroy()
		end
	end

	-- 3. Parent it to the WorldModel so it compiles and animates
	NPCClone.Parent = worldModel

	NPCClone:PivotTo(CFrame.new(-31, 9, -51) * CFrame.Angles(0, 0, 0))

	local humanoid = NPCClone:FindFirstChildWhichIsA("Humanoid")
	if humanoid then
		local animator = humanoid:FindFirstChildWhichIsA("Animator") or Instance.new("Animator", humanoid)
		local animTrack = animator:LoadAnimation(AnimationsFolder.Idle)
		animTrack:Play(0,1,1)
	end
end


local function AlignNPCToPLR(NPCModel: Model)
	local char = game.Players.LocalPlayer.Character
	if not char then return end

	local HRP = char:FindFirstChild("HumanoidRootPart")
	local NHRP = NPCModel and NPCModel:FindFirstChild("HumanoidRootPart")

	if not HRP or not NHRP then
		return
	end

	local connection
	StoredCframe = NHRP.CFrame

	connection = RunService.Heartbeat:Connect(function()
		if not NPCModel.Parent or not HRP.Parent then
			connection:Disconnect()
			return
		end

		local target = Vector3.new(
			HRP.Position.X,
			NHRP.Position.Y,
			HRP.Position.Z
		)

		NHRP.CFrame = CFrame.lookAt(NHRP.Position, target)
	end)

	return connection
end


local function OnEvent(DialogueTree, Params: DialogueInfo)
	if UI.Enabled then return end
	print("help")

	local RootNode = GetRootNode(DialogueTree)
	UI.Enabled    = true
	CurrentParams = Params or {}

	local target = Params.ViewportModel

	if target then
		local success, err = pcall(function()
			ApplyNPCAppearanceToDummy(target)
			AlginConnection = AlignNPCToPLR(target)
		end)
		if not success then
			warn("Failed to apply NPC appearance to Viewport: " .. tostring(err))
		end
	end





	for _, Condition in pairs(DialogueTree:GetChildren()) do
		if Condition:GetAttribute("Type") == "Condition" then
			Condition:SetAttribute("ReturnedValue", nil)
		end
	end

	LoadNodes(GetOutputNodes(RootNode))
end

DialogueRemote.OnClientEvent:Connect(OnEvent)
DialogueBindable.Event:Connect(OnEvent)

-- Respawn teardown (2026-10-14): a reset mid-conversation left prompt text,
-- choices and UI.Enabled stuck on (ClearSubtitles only covers the typewriter
-- layer, and OnEvent early-returns while UI.Enabled). A new life always
-- starts with a dead dialogue UI.
Player.CharacterAdded:Connect(function()
	if CurrentCancel then
		pcall(function() CurrentCancel() end)
		CurrentCancel = nil
	end
	CurrentPromptNode = nil
	CanSkip = false
	IsTextFullyDisplayed = false
	pcall(ClearPrompt)
	pcall(ClearResponses)
	if SpeakerLabel then
		pcall(function() SpeakerLabel:SetAttribute("CurrentSpeaker", nil) end)
	end
	if AlginConnection then
		pcall(function() AlginConnection:Disconnect() end)
		AlginConnection = nil
	end
	CurrentParams = nil
	UI.Enabled = false
end)
