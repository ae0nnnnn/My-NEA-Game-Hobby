-- SpeedViewer.client.lua
-- Debug-only runtime readout: speed, movement state, AGL, flow and combat
-- multipliers. Lives in StarterPlayerScripts (not StarterGui) so it is a
-- developer tool, never part of the shipped UI.
--
-- Deliberately NOT using the text module: that is a per-letter typewriter
-- (one Frame+ImageLabel per glyph at LETTER_DELAY 0.1) and cannot do 10Hz
-- numeric refresh. These are plain TextLabels, instant set.
--
-- Read-only. It observes; it never mutates movement state.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local Movement = require(RSModules.Movement.Objects.Movement)
local SpeedModule = require(RSModules.Movement.Ultils.Speed)

local LocalPlayer = Players.LocalPlayer

local CONFIG = {
	Enabled = true, -- master toggle: false = zero GUI, zero connections
	RefreshHz = 10,
	Position = UDim2.fromOffset(12, 12),
	Width = 280,
	ShowFlow = true,
	ShowCombat = true,
	ShowState = true,
}

local gui: ScreenGui? = nil
local label: TextLabel? = nil
local loop: RBXScriptConnection? = nil
local acc = 0

-- Frame rate, averaged over a quarter second. At the speeds a wallrun
-- reaches (100+ studs/s) a dropped frame is a couple of studs of travel, so
-- the frame rate is part of the movement's behaviour, not just a stat.
local fpsWindow = 0
local fpsFrames = 0
local fps = 0

-- The movement state table is typed, and the Dive split has not landed yet,
-- so IsActing.Diving / InfoTable.Dive are read through `any` to stay valid
-- under Luau's strict checking before and after the split.
local function describeState(movementObj: any): string
	local acting = movementObj.IsActing :: any
	local states = movementObj.States :: any
	local infoTable = movementObj.InfoTable :: any

	if acting.WallRunning then
		return "Wallrun"
	end
	if acting.Diving then
		return "Dive"
	end
	if acting.Dodging then
		local dodgeType = infoTable.Dodge and infoTable.Dodge.Type
		if dodgeType == "Dive" then
			return "Dive"
		end
		return dodgeType and ("Dodge:" .. tostring(dodgeType)) or "Dodge"
	end
	if states.ISSliding then
		return "Slide"
	end
	if acting.Climbing then
		return "Climb"
	end
	if states.IsInAir then
		return "Air"
	end
	return "Ground"
end

local function describe(char: Model, movementObj: any): string
	local HRP = char:FindFirstChild("HumanoidRootPart")
	if not HRP then
		return "no character"
	end

	local velocity = HRP.AssemblyLinearVelocity
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	local flatSpeed = flat.Magnitude
	local vertical = velocity.Y
	local total = velocity.Magnitude

	local agl = SpeedModule.GetAGL(char)
	local aglMult = SpeedModule.AGLMult(agl)
	local mobility = SpeedModule.GetMobilityFactor(char)

	local lines: { string } = {}

	lines[#lines + 1] = string.format(
		"Speed  %6.1f st/s   flat %6.1f   vert %+6.1f   %3.0f fps",
		total,
		flatSpeed,
		vertical,
		fps
	)

	if CONFIG.ShowState then
		lines[#lines + 1] = string.format("State  %s", describeState(movementObj))
	end

	lines[#lines + 1] = string.format(
		"AGL    %3d  (x%.3f)   Mobility x%.2f",
		agl,
		aglMult,
		mobility
	)

	if CONFIG.ShowFlow then
		local flow = movementObj.Flow
		if flow then
			lines[#lines + 1] = string.format(
				"Flow   %5.1f / %5.1f   (target %5.1f)",
				flow.Momentum or 0,
				flow.MaxMomentum or 0,
				flow.CurrentSpeed or 0
			)
		end
	end

	if CONFIG.ShowCombat then
		lines[#lines + 1] = string.format(
			"Combat InCombat=%s IsLow=%s",
			tostring(char:GetAttribute("InCombat") == true),
			tostring(char:GetAttribute("IsLow") == true)
		)
	end

	return table.concat(lines, "\n")
end

local function ensureGui()
	if gui then
		return
	end

	local newGui = Instance.new("ScreenGui")
	newGui.Name = "SpeedViewer"
	newGui.ResetOnSpawn = false
	newGui.IgnoreGuiInset = false
	newGui.DisplayOrder = 100
	newGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

	local newLabel = Instance.new("TextLabel")
	newLabel.Name = "Readout"
	newLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	newLabel.BackgroundTransparency = 0.25
	newLabel.BorderSizePixel = 0
	newLabel.Position = CONFIG.Position
	newLabel.Size = UDim2.fromOffset(CONFIG.Width, 120)
	newLabel.Font = Enum.Font.Code
	newLabel.TextSize = 13
	newLabel.TextColor3 = Color3.fromRGB(220, 255, 220)
	newLabel.TextStrokeTransparency = 0.65
	newLabel.TextXAlignment = Enum.TextXAlignment.Left
	newLabel.TextYAlignment = Enum.TextYAlignment.Top
	newLabel.TextWrapped = false
	newLabel.Parent = newGui

	gui = newGui
	label = newLabel
end

local function refresh()
	if not label then
		return
	end

	local char = LocalPlayer.Character
	if not char then
		label.Text = "no character"
		return
	end

	local movementObj = Movement.GetMovementObj(LocalPlayer)
	if not movementObj then
		label.Text = "no movement object"
		return
	end

	label.Text = describe(char, movementObj)
end

local function start()
	if loop then
		return
	end

	ensureGui()
	refresh()

	loop = RunService.Heartbeat:Connect(function(dt: number)
		fpsWindow += dt
		fpsFrames += 1
		if fpsWindow >= 0.25 then
			fps = fpsFrames / fpsWindow
			fpsWindow = 0
			fpsFrames = 0
		end

		acc += dt
		if acc < (1 / CONFIG.RefreshHz) then
			return
		end
		acc = 0
		refresh()
	end)
end

local function stop()
	if loop then
		loop:Disconnect()
		loop = nil
	end
	if gui then
		gui:Destroy()
		gui = nil
		label = nil
	end
	acc = 0
end

if CONFIG.Enabled then
	start()
end

return {
	Start = start,
	Stop = stop,
	SetEnabled = function(enabled: boolean)
		CONFIG.Enabled = enabled
		if enabled then
			start()
		else
			stop()
		end
	end,
}
