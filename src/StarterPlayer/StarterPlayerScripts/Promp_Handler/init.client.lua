local RS = game:GetService("ReplicatedStorage")
local ProxService = game:GetService("ProximityPromptService")
local TS = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")

local RSModules = RS.Modules
local TextModule = require(RSModules.text)

local Inforequest: RemoteFunction = RS:FindFirstChild("InfoRequest", true)
local DialogueRemote: RemoteEvent = RS:FindFirstChild("DialogueRemote", true)

local tweeninfo = TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, 0, false)
local UI_TweenInfo = TweenInfo.new(0.2, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, 0, false)

local UI_Template: BillboardGui = RS.UI.InteractUI.DialogueUI

local cachefolder = Instance.new("Folder", script)
local Cache = {}

local plr = game:GetService("Players").LocalPlayer
local PlayerGui = plr:WaitForChild("PlayerGui")

local InteractionUI = PlayerGui:WaitForChild("Interaction")
local Group = InteractionUI:FindFirstChildOfClass("CanvasGroup")

local TargetNpc = nil
local Info = { Font = nil, Speaker = nil, Sound = nil, ViewportModel = nil , IsAPerson = nil}

local function getNpcAndAdornee(prompt: ProximityPrompt): (Instance?, Instance?)
	local parent = prompt.Parent
	if not parent then
		return nil, nil
	end

	if parent:IsA("BasePart") then
		local modelParent = parent.Parent
		if modelParent and modelParent:IsA("Model") and modelParent ~= workspace then
			return modelParent, parent
		end
		return parent, parent
	end

	if parent:IsA("Model") and parent ~= workspace then
		local adornee = parent:FindFirstChild("Torso")
			or parent:FindFirstChild("UpperTorso")
			or parent:FindFirstChild("HumanoidRootPart")
			or parent:FindFirstChildWhichIsA("BasePart")
			or parent
		return parent, adornee
	end

	return parent, parent
end

local function hideNpcUi(npc)
	if not npc then
		return
	end
	local ui = Cache[npc]
	local highlight = npc:FindFirstChild("Highlight")

	if highlight then
		TS:Create(highlight, tweeninfo, { FillTransparency = 1, OutlineTransparency = 1 }):Play()
	end

	if ui and ui.Parent ~= cachefolder then
		local sizeTween = TS:Create(ui, UI_TweenInfo, { Size = UDim2.new(0, 0, 1, 0) })
		sizeTween:Play()
		sizeTween.Completed:Connect(function()
			ui.Parent = cachefolder
			ui.Adornee = nil
		end)
	end
end

-- Convo reset-lock state. Server owns the decision (InDialogue attribute);
-- this side only enforces it + guarantees release on every exit path.
local dialogueActive = false

-- Reset lock via the ResetButtonCallback core swap (there is no
-- CoreGuiType.Reset — SetCoreGuiEnabled cannot touch the reset button).
-- Default callback is captured once core scripts register (GetCore throws
-- until then, hence the retry); lock swaps in the swallower, every exit path
-- restores the captured default.
local defaultResetCallback: BindableEvent? = nil
local swallowResetCallback: BindableEvent = Instance.new("BindableEvent")
swallowResetCallback.Event:Connect(function()
	-- Locked: swallow the press. The open convo UI is the hint.
end)

local function setResetEnabled(on: boolean)
	if on then
		local target = defaultResetCallback
		if target then
			pcall(function()
				StarterGui:SetCore("ResetButtonCallback", target)
			end)
		end
		-- Default not captured yet means nothing was ever swapped: no-op.
	else
		if defaultResetCallback then
			pcall(function()
				StarterGui:SetCore("ResetButtonCallback", swallowResetCallback)
			end)
		end
		-- Not captured yet: the capture thread below enforces the tracked
		-- dialogueActive state once registration lands.
	end
end

task.spawn(function()
	while defaultResetCallback == nil do
		local ok, bound = pcall(function()
			return StarterGui:GetCore("ResetButtonCallback")
		end)
		if ok and bound and typeof(bound) == "Instance" and (bound :: Instance):IsA("BindableEvent") then
			defaultResetCallback = bound :: BindableEvent
			break
		end
		task.wait(0.5)
	end
	if dialogueActive then
		pcall(function()
			StarterGui:SetCore("ResetButtonCallback", swallowResetCallback)
		end)
	end
end)

local function releaseDialogueLock()
	if not dialogueActive then
		return
	end
	dialogueActive = false
	setResetEnabled(true)
	-- Tell the server to drop its flags too (walk-away path). Fire-and-forget.
	pcall(function()
		DialogueRemote:FireServer("EndDialogue")
	end)
	-- Subtitle sweep: the typewriter UI has no respawn handling of its own.
	pcall(function()
		TextModule.ClearSubtitles(plr)
	end)
end

local function bindDialogueLock(char)
	if not char then
		return
	end
	-- Init from current value (covers late bind landing mid-conversation).
	dialogueActive = char:GetAttribute("InDialogue") == true
	setResetEnabled(not dialogueActive)
	char:GetAttributeChangedSignal("InDialogue"):Connect(function()
		-- Stale-char guard: only the current character drives the lock.
		if char ~= plr.Character then
			return
		end
		dialogueActive = char:GetAttribute("InDialogue") == true
		setResetEnabled(not dialogueActive)
	end)
end

local function clearConvoState()
	TargetNpc = nil
	Info = { Font = nil, Speaker = nil, Sound = nil, ViewportModel = nil , IsAPerson = nil}
	if plr.Character then
		plr.Character:SetAttribute("CanInteract", false)
	end
	releaseDialogueLock()
	TS:Create(Group, UI_TweenInfo, { GroupTransparency = 1 }):Play()
end

ProxService.PromptShown:Connect(function(prompt, inputType)
	if prompt.Name ~= "Interact" then
		return
	end

	local npc, adorneePart = getNpcAndAdornee(prompt)
	if not npc or not adorneePart then
		return
	end

	TargetNpc = npc

	local highlight = npc:FindFirstChild("Highlight") or Instance.new("Highlight", npc)
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillColor = Color3.fromRGB(255, 255, 255)
	highlight.OutlineColor = Color3.new(213, 231, 255)

	local UI: BillboardGui = Cache[npc]
	local isNewUI = false

	if not Cache[npc] then
		UI = UI_Template:Clone()
		Cache[npc] = UI
		isNewUI = true
	end

	if plr.Character then
		plr.Character:SetAttribute("CanInteract", true)
	end

	UI.Parent = npc
	UI.Adornee = adorneePart

	TS:Create(highlight, tweeninfo, { FillTransparency = 0.8, OutlineTransparency = 0.2 }):Play()
	TS:Create(Group, UI_TweenInfo, { GroupTransparency = 0 }):Play()

	local ok, data = pcall(function()
		return Inforequest:InvokeServer(npc)
	end)

	if not ok or not data then
		return
	end

	Info = data

	if isNewUI then
		local titleFrame = UI:FindFirstChild("Title", true)
		local Name_Frame = UI:FindFirstChild("Name", true)

		local function getAlignment(frame)
			local textObj = frame
				and (frame:FindFirstChildWhichIsA("TextLabel") or frame:FindFirstChildWhichIsA("TextBox"))
			if not textObj then
				return Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center
			end
			return Enum.HorizontalAlignment[textObj.TextXAlignment.Name],
				Enum.VerticalAlignment[textObj.TextYAlignment.Name]
		end

		if Name_Frame then
			local hAlign, vAlign = getAlignment(Name_Frame)
			TextModule.UI_inject(Name_Frame, npc.Name, nil, {
				letterDelay = 0,
				useScale = true,
				textScale = 3.3, -- was 3.3
				horizontalAlignment = hAlign,
				verticalAlignment = vAlign,
			})
		end

		if titleFrame and data.Title then
			local hAlign, vAlign = getAlignment(titleFrame)
			TextModule.UI_inject(titleFrame, data.Title, nil, {
				letterDelay = 0,
				useScale = true,
				textScale = 3.3,
				horizontalAlignment = hAlign,
				verticalAlignment = vAlign,
			})
		end
	end

	TS:Create(UI, UI_TweenInfo, { Size = UDim2.new(4.5, 0, 1.5, 0) }):Play()
end)

ProxService.PromptHidden:Connect(function(prompt)
	if prompt.Name ~= "Interact" then
		return
	end

	local npc = getNpcAndAdornee(prompt)
	if not npc then
		return
	end

	clearConvoState()
	hideNpcUi(npc)
end)

-- Reset teardown: prompts may never hide across a reset (respawn in range),
-- which used to leave the whole convo layer up like nothing happened. Full
-- sweep here is idempotent with PromptHidden above.
if plr.Character then
	bindDialogueLock(plr.Character)
end
plr.CharacterAdded:Connect(function(newChar)
	-- Failsafe first: a new life always gets its reset button back, no matter
	-- how the last conversation ended (or failed to).
	dialogueActive = false
	setResetEnabled(true)
	newChar:SetAttribute("CanInteract", false)
	bindDialogueLock(newChar)
	clearConvoState()
	-- Unconditional: clearConvoState funnels through releaseDialogueLock,
	-- which early-returns now that dialogueActive is already false above.
	-- Subtitles must die regardless of lock state.
	pcall(function()
		TextModule.ClearSubtitles(plr)
	end)
	for npc in pairs(Cache) do
		hideNpcUi(npc)
	end
end)

UIS.InputBegan:Connect(function(input, gp)
	if
		input.KeyCode == Enum.KeyCode.E
		and TargetNpc
		and plr.Character
		and plr.Character:GetAttribute("CanInteract")
	then
		if Info.IsAPerson then
			DialogueRemote:FireServer(TargetNpc)
		else
			local hook = script:FindFirstChild(TargetNpc.Name)
			if hook and hook:IsA("ModuleScript") then
				require(hook).OnInteract(TargetNpc, plr)
			end
		end
	end
end)
