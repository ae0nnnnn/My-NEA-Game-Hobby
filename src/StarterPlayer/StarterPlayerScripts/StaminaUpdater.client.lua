-- Rojo port (2026-10-14): lived place-only as
-- StarterGui.StatusBars.Frame.StaminaBar.Percentage.StaminaUpdater.
-- The StatusBars tree stays in the place; this script indexes it at runtime.
-- Config Value objects moved (place op) from inside this script to the
-- Percentage frame next to it.
-- Services
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")


-- Player / Character
local player = Players.LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()

-- UI references (place-authored tree, indexed at runtime)
local PlayerGui = player:WaitForChild("PlayerGui")
local statusBars = PlayerGui:WaitForChild("StatusBars", 10)
if not statusBars then
	warn("[StaminaUpdater] StatusBars missing, stamina dial disabled")
	return
end
local frame = statusBars:WaitForChild("Frame", 10)
local staminaBar = frame and frame:WaitForChild("StaminaBar", 10)
local percentage = staminaBar and staminaBar:WaitForChild("Percentage", 10)
if not percentage then
	warn("[StaminaUpdater] StaminaBar/Percentage missing, stamina dial disabled")
	return
end
local F1 = staminaBar:WaitForChild("Frame1").ImageLabel
local F2 = staminaBar:WaitForChild("Frame2").ImageLabel

-- Config values (moved from this script's children to the Percentage frame)
local FlipProgress = percentage:WaitForChild("FlipProgress")
local ImageColor = percentage:WaitForChild("ImageColor")
local ImageTrans = percentage:WaitForChild("ImageTrans")
local ImageId = percentage:WaitForChild("ImageId")
local MissingPartType = percentage:WaitForChild("MissingPartType")
local ColorOfPercentPart = percentage:WaitForChild("ColorOfPercentPart")
local TransOfPercentPart = percentage:WaitForChild("TransOfPercentPart")
local ColorOfMissingPart = percentage:WaitForChild("ColorOfMissingPart")
local TransOfMissingPart = percentage:WaitForChild("TransOfMissingPart")

-- Tween setup
local tweenInfo = TweenInfo.new(
	0.25,
	Enum.EasingStyle.Quad,
	Enum.EasingDirection.Out
)

local f1Tween, f2Tween
local lastPercent = -1

-- Respawn fix (2026-10-14): char was captured once, so after respawn the loop
-- read a dead character's frozen attributes and the bar never moved again.
-- (Connected here, after lastPercent exists, so the reset hits the local.)
player.CharacterAdded:Connect(function(newChar)
	char = newChar
	lastPercent = -1 -- force an immediate retween on the new pools
end)

-- =========================
-- Helper: Tween rotations
-- =========================
local function tweenRotation(f1Target, f2Target)
	if f1Tween then f1Tween:Cancel() end
	if f2Tween then f2Tween:Cancel() end

	f1Tween = TweenService:Create(
		F1.UIGradient,
		tweenInfo,
		{ Rotation = f1Target }
	)

	f2Tween = TweenService:Create(
		F2.UIGradient,
		tweenInfo,
		{ Rotation = f2Target }
	)

	f1Tween:Play()
	f2Tween:Play()
end


-- Optional manual clear
local function ClearRequiredHighlight()
	F1.UIGradient.Color = ColorSequence.new(Color3.new(1, 1, 1))
	F2.UIGradient.Color = ColorSequence.new(Color3.new(1, 1, 1))
end

-- =========================
-- MAIN UPDATE LOOP
-- =========================
RunService.RenderStepped:Connect(function()
	local currentStamina = char:GetAttribute("Stamina")
	local maxStamina = char:GetAttribute("MaxStamina")

	if not currentStamina or not maxStamina or maxStamina <= 0 then
		return
	end

	-- Percent
	local percent = math.clamp(currentStamina / maxStamina, 0, 1)

	-- Only tween when value changes
	if percent ~= lastPercent then
		lastPercent = percent
		local PercentNumber = percent * 360

		local f1Rot =
			FlipProgress.Value == false
			and math.clamp(PercentNumber, 180, 360)
			or 180 - math.clamp(PercentNumber, 0, 180)

		local f2Rot =
			FlipProgress.Value == false
			and math.clamp(PercentNumber, 0, 180)
			or 180 - math.clamp(PercentNumber, 180, 360)

		tweenRotation(f1Rot, f2Rot)
	end

	-- Image settings
	F1.ImageColor3 = ImageColor.Value
	F2.ImageColor3 = ImageColor.Value
	F1.ImageTransparency = ImageTrans.Value
	F2.ImageTransparency = ImageTrans.Value
	F1.Image = "rbxassetid://" .. ImageId.Value
	F2.Image = "rbxassetid://" .. ImageId.Value

	-- =========================
	-- Missing-part logic
	-- =========================
	if MissingPartType.Value == "Color" then
		local seq = ColorSequence.new({
			ColorSequenceKeypoint.new(0, ColorOfPercentPart.Value),
			ColorSequenceKeypoint.new(0.5, ColorOfPercentPart.Value),
			ColorSequenceKeypoint.new(0.501, ColorOfMissingPart.Value),
			ColorSequenceKeypoint.new(1, ColorOfMissingPart.Value),
		})
		F1.UIGradient.Color = seq
		F2.UIGradient.Color = seq
		F1.UIGradient.Transparency = NumberSequence.new(0)
		F2.UIGradient.Transparency = NumberSequence.new(0)

	elseif MissingPartType.Value == "Trans" then
		local seq = NumberSequence.new({
			NumberSequenceKeypoint.new(0, TransOfPercentPart.Value),
			NumberSequenceKeypoint.new(0.5, TransOfPercentPart.Value),
			NumberSequenceKeypoint.new(0.501, TransOfMissingPart.Value),
			NumberSequenceKeypoint.new(1, TransOfMissingPart.Value),
		})
		F1.UIGradient.Transparency = seq
		F2.UIGradient.Transparency = seq
		F1.UIGradient.Color = ColorSequence.new(Color3.new(1, 1, 1))
		F2.UIGradient.Color = ColorSequence.new(Color3.new(1, 1, 1))

	elseif MissingPartType.Value == "TransAndColor" then
		local transSeq = NumberSequence.new({
			NumberSequenceKeypoint.new(0, TransOfPercentPart.Value),
			NumberSequenceKeypoint.new(0.5, TransOfPercentPart.Value),
			NumberSequenceKeypoint.new(0.501, TransOfMissingPart.Value),
			NumberSequenceKeypoint.new(1, TransOfMissingPart.Value),
		})
		local colorSeq = ColorSequence.new({
			ColorSequenceKeypoint.new(0, ColorOfPercentPart.Value),
			ColorSequenceKeypoint.new(0.5, ColorOfPercentPart.Value),
			ColorSequenceKeypoint.new(0.501, ColorOfMissingPart.Value),
			ColorSequenceKeypoint.new(1, ColorOfMissingPart.Value),
		})
		F1.UIGradient.Transparency = transSeq
		F2.UIGradient.Transparency = transSeq
		F1.UIGradient.Color = colorSeq
		F2.UIGradient.Color = colorSeq
	else
		MissingPartType.Value = "Trans"
		warn("Unknown MissingPartType, defaulting to 'Trans'")
	end
end)
