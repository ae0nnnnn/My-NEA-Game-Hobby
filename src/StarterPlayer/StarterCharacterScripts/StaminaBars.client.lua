
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules
local RunService = game:GetService("RunService")

local MovementClass = require(RSModules.Movement.Objects.Movement)
local TS = game:GetService("TweenService")
local plr = game.Players.LocalPlayer
local PlayerGui = plr:WaitForChild("PlayerGui")
-- Timeout-guarded: these GUIs are Studio-authored with no runtime factory,
-- so a missing one must warn and bail instead of hanging this script forever.
local StatusBars = PlayerGui:WaitForChild("StatusBars", 10)
local MomentumUI = PlayerGui:WaitForChild("Momentum", 10) :: BillboardGui
if not StatusBars or not MomentumUI then
	warn("[StaminaBars] StatusBars/Momentum missing, skipping bar mount")
	return
end

local MomentumFrame = MomentumUI:FindFirstChild("Momentum")
local UI_Grad = MomentumFrame.Fill.Grad

-- This script re-runs every spawn with fresh locals, but the previous run's
-- RenderStepped loop keeps running and fights the new one over the same
-- PlayerGui GUIs (old loop reads a destroyed torso). Run token: stale loops
-- exit on their next frame. Stored on the script object, which persists
-- across runs; worst case (fresh clone) the guard never triggers = today.
local runId = (script:GetAttribute("RunId") or 0) + 1
script:SetAttribute("RunId", runId)



local obj = MovementClass.GetMovementObj(plr)

while not obj do
    obj = MovementClass.GetMovementObj(plr)
    print(obj)
    task.wait(0.1)
end







local MDBar = StatusBars.Frame.MFBar.Mental_Fill

local UIFolder = RS.UI.StatusBar

local Events = RS.Events
local UI_Update_Event = Events.UI_Update


local CONFIG = {
    IconText = {
        [1] = "I",
        [2] = "II",
        [3] = "III",
        [4] = "IV",
        [5] = "V",
    },

    Offsets = {
        StatusBars = Vector3.new(-4.5, 0, 0),
        Momentum = Vector3.new(3.5, 0, 0),
    },

    Lag = {
        SettleRate = 8,       -- lerp rate at rest (higher = snaps back faster)
        TrailRate = 3,        -- lerp rate at full speed (lower = lags more)
        SpeedForMaxLag = 45,  -- horizontal studs/s that maxes the lag (ExSprint)
        MaxLagDistance = 8,   -- hard cap, studs behind the target offset
    },

}


UI_Update_Event.OnClientEvent:Connect(function(action,...)
    if action == "StatusEffectAdded" then
        local effectName, stacks = ...

        local icon = StatusBars.Frame.StatusEffectsFRame:FindFirstChild(effectName)

        if icon then
            icon.Stacks.Text = stacks
        else
            local newIcon = UIFolder:FindFirstChild(effectName)
            if newIcon then
                local clonedIconGroup = newIcon:Clone()
                clonedIconGroup.Parent = StatusBars.Frame.StatusEffectsFRame
                local IconFrame = clonedIconGroup[effectName]
                IconFrame.Stacks.Text = CONFIG.IconText[stacks] or tostring(stacks)
                IconFrame.Name = effectName
            else
                warn("No icon found in UIFolder for effect:", effectName)
            end
        end
        
       
    elseif action == "StatusEffectRemoved" then
        local effectName = ...
        local icon = StatusBars.Frame.StatusEffectsFRame:FindFirstChild(effectName)
        if icon then
            print("removing",icon)
            local TweenInfo = TweenInfo.new(0.5,Enum.EasingStyle.Quint,Enum.EasingDirection.Out,0,false,0)
            local tween = TS:Create(icon, TweenInfo, {GroupTransparency = 1})
            tween:Play()

            tween.Completed:Connect(function()
                icon:Destroy()

            end)
        
          
        end
    end
end)


local char = plr.Character or plr.CharacterAdded:Wait()
local torso = char:WaitForChild("HumanoidRootPart")
print(char,torso,StatusBars)

char:GetAttributeChangedSignal("MF"):Connect(function()
  MDBar:TweenSize(
    UDim2.new(1,0,char:GetAttribute("MF")/char:GetAttribute("MaxMF"),0),
     "Out", 
     "Quint", 
     1, 
     true
    )
end)



obj:GetAttributeChangedSignal("Momentum"):Connect(function(newMomentum)
    UI_Grad.Offset = Vector2.new(0, 1 - (newMomentum / obj.Flow.MaxMomentum))
end)

-- Fighting Momentum (§4): tween the momentum bar red while active.
-- TweenService can't tween ColorSequence, so the mix is eased by hand in the
-- existing RenderStepped loop below (same exponential-damp style as the lag
-- trail). Keypoints are preserved; each stop lerps toward fighting red.
local FIGHT_RED = Color3.fromRGB(255, 60, 60)
-- The GUI persists across spawns now, so a previous life can leave the
-- gradient tinted red. ColorSequence can't live in attributes, so the
-- untinted base (captured on the very first life, pre-fight) round-trips
-- through a string attribute and is restored every spawn after.
local function seqToString(seq: ColorSequence): string
	local parts: { string } = {}
	for _, kp in ipairs(seq.Keypoints) do
		table.insert(parts, string.format("%.3f,%.3f,%.3f,%.3f", kp.Time, kp.Value.R, kp.Value.G, kp.Value.B))
	end
	return table.concat(parts, ";")
end
local function stringToSeq(s: string): ColorSequence?
	local points: { ColorSequenceKeypoint } = {}
	for chunk in string.gmatch(s, "[^;]+") do
		local t, r, g, b = chunk:match("([^,]+),([^,]+),([^,]+),([^,]+)")
		if t and r and g and b then
			table.insert(points, ColorSequenceKeypoint.new(tonumber(t) or 0, Color3.new(tonumber(r) or 0, tonumber(g) or 0, tonumber(b) or 0)))
		end
	end
	if #points == 0 then
		return nil
	end
	return ColorSequence.new(points)
end
do
	local saved = UI_Grad:GetAttribute("BaseGrad")
	if typeof(saved) == "string" and saved ~= "" then
		local restored = stringToSeq(saved)
		if restored then
			UI_Grad.Color = restored
		end
	else
		UI_Grad:SetAttribute("BaseGrad", seqToString(UI_Grad.Color))
	end
end
local baseSeq = UI_Grad.Color
local fightMix, fightGoal = 0, 0

local function mixedSeq(seq, mix)
    local points = {}
    for i, kp in ipairs(seq.Keypoints) do
        points[i] = ColorSequenceKeypoint.new(kp.Time, kp.Value:Lerp(FIGHT_RED, mix))
    end
    return ColorSequence.new(points)
end

char:GetAttributeChangedSignal("FightingMomentum"):Connect(function()
fightGoal = if char:GetAttribute("FightingMomentum") == true then 1 else 0
end)

-- Fresh-life reset, every spawn (was nested inside the FightingMomentum
-- handler above, so it only ran when that attribute changed — stale icons,
-- MF fill and red tint survived respawns).
-- Icons are the clones pushed by StatusEffectAdded (signature: a "Stacks"
-- descendant); static layout objects are UIComponents, never GuiObjects.
do
	local fxFrame = StatusBars.Frame:FindFirstChild("StatusEffectsFRame")
	if fxFrame then
		for _, child in ipairs(fxFrame:GetChildren()) do
			if child:IsA("GuiObject") and child:FindFirstChild("Stacks", true) then
				child:Destroy()
			end
		end
	end
	local mf = char:GetAttribute("MF") or 0
	local maxMF = char:GetAttribute("MaxMF") or 1
	MDBar.Size = UDim2.new(1, 0, math.clamp(mf / math.max(maxMF, 1), 0, 1), 0)
	UI_Grad.Offset = Vector2.new(0, 1)
	fightMix = 0
end
fightGoal = if char:GetAttribute("FightingMomentum") == true then 1 else 0

    -- Adornee-only mount: parenting these GUIs under the torso meant death
    -- destroyed them (the respawn infinite yield). They live in PlayerGui and
    -- track the torso via Adornee + StudsOffset.
    StatusBars.Adornee = torso
    MomentumUI.Adornee = torso

    local GUIS = {
        { gui = StatusBars, offset = CONFIG.Offsets.StatusBars },
        { gui = MomentumUI, offset = CONFIG.Offsets.Momentum },
    }

    local currentPos = {}
    for _, entry in GUIS do
        currentPos[entry.gui] = torso.Position + torso.CFrame:VectorToWorldSpace(entry.offset)
    end

    local renderConn: RBXScriptConnection? = nil
    renderConn = RunService.RenderStepped:Connect(function(dt)
        -- Superseded run: a newer spawn owns the GUIs now. Disconnect and die.
        if script:GetAttribute("RunId") ~= runId then
            if renderConn then
                renderConn:Disconnect()
                renderConn = nil
            end
            return
        end
        -- Fighting-momentum tint easing (~6/s settle, matches trail feel).
        if fightMix ~= fightGoal then
            local dir = if fightGoal == 1 then 1 else -1
            fightMix = math.clamp(fightMix + dir * dt * 6, 0, 1)
            UI_Grad.Color = mixedSeq(baseSeq, fightMix)
        end

        local velocity = torso.AssemblyLinearVelocity
        local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
        local lagFactor = math.clamp(speed / CONFIG.Lag.SpeedForMaxLag, 0, 1)
        local rate = math.lerp(CONFIG.Lag.SettleRate, CONFIG.Lag.TrailRate, lagFactor)
        local alpha = 1 - math.exp(-rate * dt)

        for _, entry in GUIS do
            local target = torso.Position + torso.CFrame:VectorToWorldSpace(entry.offset)
            local pos = currentPos[entry.gui]:Lerp(target, alpha)

            local delta = pos - target
            if delta.Magnitude > CONFIG.Lag.MaxLagDistance then
                pos = target + delta.Unit * CONFIG.Lag.MaxLagDistance
            end

            currentPos[entry.gui] = pos
            entry.gui.StudsOffset = torso.CFrame:PointToObjectSpace(pos)
        end
    end)





