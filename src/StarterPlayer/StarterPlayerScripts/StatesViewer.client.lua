-- StatesViewer.client.lua
-- Debug-only combat state billboards. Reads the StatesViewer *Expire
-- attributes stamped server-side (all tick() base, comparable across the
-- replication boundary) and renders remaining time as frames + seconds.
--
-- Deliberately NOT using the text module: that is a per-letter typewriter
-- (one Frame+ImageLabel per glyph at LETTER_DELAY 0.1) and cannot do 10Hz
-- numeric refresh. These are plain TextLabels, instant set.
-- Logic everywhere stays in seconds; frames are display-only @ FPS_BASIS.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer

local CONFIG = {
	Enabled = true, -- master toggle: false = zero billboards, zero connections
	RefreshHz = 10,
	MaxDistance = 120,
	FPS_BASIS = 60, -- nominal 60fps frames (fighting-game standard, not real fps)
	DisplayMode = "Both", -- "Both" | "Frames" | "Seconds"
	HeightOffset = Vector3.new(0, 3, 0),
	ShowMovement = true,
	ShowStatuses = true,
}

local STATUS_NAMES = { "Burn", "Bleed", "Poison", "Shock", "Void", "Flash_Freeze", "Blood_Poison", "Overload" }

local COLORS = {
	Stun = Color3.fromRGB(255, 90, 90),
	Parry = Color3.fromRGB(255, 220, 90),
	Hypr = Color3.fromRGB(255, 180, 40),
	Punish = Color3.fromRGB(120, 220, 255),
	Block = Color3.fromRGB(120, 160, 255),
	Movement = Color3.fromRGB(140, 255, 220),
	Status = Color3.fromRGB(255, 160, 60),
	Idle = Color3.fromRGB(200, 200, 200),
	Armour = Color3.fromRGB(190, 140, 255),
}

local boards: { [Model]: BillboardGui } = {}
local loop: RBXScriptConnection? = nil
local acc = 0

local function fmt(remaining: number): string
	local frames = math.ceil(math.max(remaining, 0) * CONFIG.FPS_BASIS - 1e-6)
	if CONFIG.DisplayMode == "Frames" then
		return string.format("%df", frames)
	elseif CONFIG.DisplayMode == "Seconds" then
		return string.format("%.2f", math.max(remaining, 0))
	else
		return string.format("%df (%.2f)", frames, math.max(remaining, 0))
	end
end

local function left(expire: number?): number?
	if expire == nil then
		return nil
	end
	local r = (expire :: number) - tick()
	if r <= 0 then
		return nil
	end
	return r
end

-- One row per active group; rows collapse when empty (no gaps).
local function buildLines(char: Model): { { text: string, color: Color3 } }
	local lines: { { text: string, color: Color3 } } = {}

	-- Row 1: stun family (StunKind set by StunHandler, Down/Ragdoll stamped).
	if char:GetAttribute("Stunned") then
		local r = left(char:GetAttribute("StunExpire") :: number?)
		local kind = char:GetAttribute("StunKind") or "Reg"
		if r then
			table.insert(lines, { text = string.format("Stun:%s %s", tostring(kind), fmt(r)), color = COLORS.Stun })
		else
			table.insert(lines, { text = string.format("Stun:%s ?", tostring(kind)), color = COLORS.Stun })
		end
	end
	if char:GetAttribute("Downed") then
		local r = left(char:GetAttribute("DownExpire") :: number?)
		table.insert(lines, { text = if r then "Downed " .. fmt(r) else "Downed", color = COLORS.Stun })
	end
	if char:GetAttribute("IsRagdoll") then
		local r = left(char:GetAttribute("RagdollExpire") :: number?)
		table.insert(lines, { text = if r then "Ragdoll " .. fmt(r) else "Ragdoll", color = COLORS.Stun })
	end

	-- Row 2: parry / block / revenge.
	if char:GetAttribute("Parrying") then
		local r = left(char:GetAttribute("ParryExpire") :: number?)
		table.insert(lines, { text = if r then "Parry " .. fmt(r) else "Parrying", color = COLORS.Parry })
	end
	if char:GetAttribute("HyprParry") then
		local r = left(char:GetAttribute("HyprExpire") :: number?)
		table.insert(lines, { text = if r then "Hypr " .. fmt(r) else "Hypr", color = COLORS.Hypr })
	end
	do
		local r = left(char:GetAttribute("APExpire") :: number?)
		if r then
			table.insert(lines, { text = "AP " .. fmt(r), color = COLORS.Parry })
		end
	end
	if char:GetAttribute("CanRevenge") then
		local r = left(char:GetAttribute("RevengeExpire") :: number?)
		table.insert(lines, { text = if r then "Revenge " .. fmt(r) else "Revenge", color = COLORS.Hypr })
	end
	if char:GetAttribute("IsBlocking") or (char:GetAttribute("Blocking") or 0) > 0 then
		table.insert(lines, { text = string.format("Block %d", math.round((char:GetAttribute("Blocking") or 0) :: number)), color = COLORS.Block })
	end
	do
		local breakMeter = char:GetAttribute("BreakMeter")
		if typeof(breakMeter) == "number" and (breakMeter :: number) > 0 then
			table.insert(lines, { text = string.format("Break %d", math.round(breakMeter :: number)), color = COLORS.Block })
		end
	end
	if char:GetAttribute("Iframes") then
		table.insert(lines, { text = "Iframes", color = COLORS.Parry })
	end

	-- Row 2b: casting + armour window + lockouts (boolean holds, no Expire stamps).
	if char:GetAttribute("Casting") then
		local intent = char:GetAttribute("Intent")
		local txt = if typeof(intent) == "string" and (intent :: string) ~= ""
			then "Casting:" .. (intent :: string)
			else "Casting"
		table.insert(lines, { text = txt, color = COLORS.Armour })
	end
	if char:GetAttribute("HyprArmour") then
		table.insert(lines, { text = "Armour:Hypr", color = COLORS.Armour })
	end
	if char:GetAttribute("SuperArmour") then
		table.insert(lines, { text = "Armour:Super", color = COLORS.Armour })
	end
	if char:GetAttribute("HoldingBlock") and not char:GetAttribute("IsBlocking") then
		table.insert(lines, { text = "HoldingBlock...", color = COLORS.Block })
	end
	if char:GetAttribute("IsTransforming") then
		table.insert(lines, { text = "Transforming", color = COLORS.Movement })
	end

	-- Row 3: swing / punish marks.
	if char:GetAttribute("Swing") then
		local r = left(char:GetAttribute("SwingExpire") :: number?)
		table.insert(lines, { text = if r then "Swing " .. fmt(r) else "Swing", color = COLORS.Idle })
	end
	if char:GetAttribute("Attacking") and not char:GetAttribute("Swing") then
		local r = left(char:GetAttribute("AttackExpire") :: number?)
		table.insert(lines, { text = if r then "Recovery " .. fmt(r) else "Attacking", color = COLORS.Idle })
	end
	do
		local mark = char:GetAttribute("PostDodgeMark")
		if mark == "Spot" or mark == "Manual" then
			local r = left(char:GetAttribute("PostDodgeExpire") :: number?)
			table.insert(lines, { text = if r then string.format("PD:%s %s", tostring(mark), fmt(r)) else string.format("PD:%s", tostring(mark)), color = COLORS.Punish })
		end
		local swing = char:GetAttribute("PostDodgeSwing")
		if swing == "Spot" or swing == "Manual" then
			table.insert(lines, { text = string.format("PD-Swing:%s", tostring(swing)), color = COLORS.Punish })
		end
	end

	-- Row 4: dodge / movement (CONFIG-gated).
	if CONFIG.ShowMovement then
		if char:GetAttribute("Dodging") then
			local r = left(char:GetAttribute("DodgeExpire") :: number?)
			-- A dive shares the "Dodging" combat attribute with the dash, so
			-- the server stamps a separate flag to tell the two apart.
			local diving = char:GetAttribute("Diving") == true
			local text = if diving then "Diving" elseif r then "Dodge " .. fmt(r) else "Dodging"
			table.insert(lines, { text = text, color = COLORS.Movement })
		end
		if char:GetAttribute("Sprinting") then
			table.insert(lines, { text = "Sprint", color = COLORS.Idle })
		end
		if char:GetAttribute("IsEXSprinting") then
			table.insert(lines, { text = "EXSprint", color = COLORS.Idle })
		end
		if char:GetAttribute("IsClimbing") then
			local r = left(char:GetAttribute("ClimbExpire") :: number?)
			table.insert(lines, { text = if r then "Climb " .. fmt(r) else "Climbing", color = COLORS.Movement })
		end
		if char:GetAttribute("IsWallRunning") then
			table.insert(lines, { text = "WallRun", color = COLORS.Movement })
		end
		if char:GetAttribute("IsCrouching") then
			table.insert(lines, { text = "Crouch", color = COLORS.Idle })
		end
		if char:GetAttribute("IsLow") then
			table.insert(lines, { text = "IsLow", color = COLORS.Stun })
		end
		if char:GetAttribute("InCombat") then
			local expire = char:GetAttribute("CombatExpire")
			local last = char:GetAttribute("LastCombatTime")
			local txt = "InCombat"
			local ctype = char:GetAttribute("CombatType")
			if ctype == "Player" or ctype == "PVE" then
				txt = "InCombat[" .. ctype .. "]"
			end
			local r: number? = nil
			if typeof(expire) == "number" and (expire :: number) > 0 then
				r = (expire :: number) - tick()
			elseif typeof(last) == "number" then
				-- Legacy fallback (pre-CombatTagService tags had no expiry).
				r = 8 - (tick() - (last :: number))
			end
			if r and r > 0 then
				txt ..= " " .. fmt(r)
			end
			table.insert(lines, { text = txt, color = COLORS.Idle })
		end
	end

	-- Row 5: statuses (CONFIG-gated, mirrored attrs from StatusEffectsModule).
	if CONFIG.ShowStatuses then
		for _, name in STATUS_NAMES do
			local stacks = char:GetAttribute("Status_" .. name)
			if typeof(stacks) == "number" then
				local r = left(char:GetAttribute(("Status_" .. name .. "Expire")) :: number?)
				local label = string.format("%s x%d", name, stacks :: number)
				if r then
					label ..= " " .. fmt(r)
				end
				table.insert(lines, { text = label, color = COLORS.Status })
			end
		end
	end

	return lines
end

local function getBoard(char: Model): BillboardGui
	local b = boards[char]
	if b and b.Parent then
		return b
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local gui = Instance.new("BillboardGui")
	gui.Name = "StatesViewer"
	gui.Size = UDim2.fromOffset(260, 14)
	gui.StudsOffsetWorldSpace = CONFIG.HeightOffset
	gui.AlwaysOnTop = true
	gui.MaxDistance = CONFIG.MaxDistance
	gui.Adornee = (hrp :: BasePart?)
	gui.Parent = char
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = gui
	boards[char] = gui
	return gui
end

local function clearBoards()
	for char, gui in boards do
		if gui then
			gui:Destroy()
		end
		boards[char] = nil
	end
end

local function refresh()
	local myChar = LocalPlayer.Character
	local myHrp = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local myPos = myHrp and (myHrp :: BasePart).Position
	local vfxFolder = workspace:FindFirstChild("VFX")
	for _, desc in workspace:GetDescendants() do
		if desc:IsA("Model") and desc:FindFirstChildOfClass("Humanoid") and desc:FindFirstChild("HumanoidRootPart") then
			-- VFX clones (AfterImage etc. under workspace.VFX) are shaped
			-- like characters — stamping state boards on them replicates UI
			-- across every afterimage. Skip the whole folder + name prefix.
			if (vfxFolder and desc:IsDescendantOf(vfxFolder)) or string.sub(desc.Name, 1, 10) == "AfterImage" then
				continue
			end
			local hrp = desc:FindFirstChild("HumanoidRootPart") :: BasePart
			if myPos and (hrp.Position - myPos).Magnitude > CONFIG.MaxDistance then
				local old = boards[desc]
				if old then
					old:Destroy()
					boards[desc] = nil
				end
				continue
			end
			local lines = buildLines(desc)
			if #lines == 0 then
				local old = boards[desc]
				if old then
					old:Destroy()
					boards[desc] = nil
				end
			else
				local gui = getBoard(desc)
				-- Rebuild labels (cheap at 10Hz, row count tiny).
				for _, child in gui:GetChildren() do
					if child:IsA("TextLabel") then
						child:Destroy()
					end
				end
				for _, row in lines do
					local label = Instance.new("TextLabel")
					label.BackgroundTransparency = 0.4
					label.BackgroundColor3 = Color3.new(0, 0, 0)
					label.TextColor3 = row.color
					label.Font = Enum.Font.Code
					label.TextSize = 13
					label.Size = UDim2.new(1, 0, 0, 14)
					label.Text = row.text
					label.Parent = gui
				end
				gui.Size = UDim2.fromOffset(260, 14 * #lines)
			end
		end
	end
end

local function setEnabled(on: boolean)
	CONFIG.Enabled = on
	if on and not loop then
		loop = RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc >= 1 / CONFIG.RefreshHz then
				acc = 0
				refresh()
			end
		end)
	elseif not on and loop then
		loop:Disconnect()
		loop = nil
		clearBoards()
	end
end

-- Boot: honors CONFIG.Enabled so true means active from launch, no console
-- flip needed. Toggle live with SetEnabled(false) / SetEnabled(true).
local module = {
	CONFIG = CONFIG,
	SetEnabled = setEnabled,
}

if CONFIG.Enabled then
	setEnabled(true)
end

return module
