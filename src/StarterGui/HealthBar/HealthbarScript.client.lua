local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Ui_Update = ReplicatedStorage.Events.UI_Update

local player = game.Players.LocalPlayer
local char = player.Character or player.CharacterAdded:Wait()
local humanoid = char:WaitForChild("Humanoid")

local healthBarGui = script.Parent
local healthBar = healthBarGui.Frame.Background.HealthBar
local karmaBar = healthBarGui.Frame.Background.KarmaBar
local whiteLerp = healthBarGui.Frame.Background:FindFirstChild("WhiteLerp")

-------------------------------------------------
-- TWEENS
-------------------------------------------------
local tweenFast = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local tweenSlow = TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local tweenWhite = TweenInfo.new(1.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local tweenFade = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local lastHealth = humanoid.Health
local lastPending = 0

-------------------------------------------------
-- KARMA BAR FADE
--
-- The bar may be a Frame (BackgroundTransparency), an ImageLabel
-- (ImageTransparency) or a text object. Capture what each property rests
-- at and fade to 1 and back, so a reset always returns to the exact
-- original look instead of guessing which property is in use -- and an
-- opaque-at-rest background never flashes in.
-------------------------------------------------
local fadeProps: { [string]: number } = { BackgroundTransparency = karmaBar.BackgroundTransparency }
if karmaBar:IsA("ImageLabel") or karmaBar:IsA("ImageButton") then
	fadeProps.ImageTransparency = karmaBar.ImageTransparency
end
if karmaBar:IsA("TextLabel") or karmaBar:IsA("TextButton") then
	fadeProps.TextTransparency = karmaBar.TextTransparency
end

local function fadeKarmaBar(target: number)
	local props: { [string]: number } = {}
	for key in fadeProps do
		props[key] = target
	end
	TweenService:Create(karmaBar, tweenFade, props):Play()
end

-------------------------------------------------
-- CORE UPDATE FUNCTION
--
-- Two bars, two different numbers -- this is the whole point:
--
--   HEALTH BAR = projected = (Health - PendingKarma) / MaxHealth
--       where health lands once all pending Karma damage has been dealt.
--       Flat across a Karma tick (health -3 AND pending -3 cancel out) and
--       moves only on raw damage.
--   KARMA BAR  = live = Health / MaxHealth
--       the decaying value itself, ticking down as the DoT burns, starting
--       at or above the health bar and converging on it as pending drains.
--
-- PendingKarma is written by PassiveManger.bumpPendingKarma (an attribute,
-- not UI_Update -- the decay ticks inside that module's loop and never pass
-- through HitService, so a remote fired there would not cover them).
-------------------------------------------------
local function getPending(): number
	return char:GetAttribute("PendingKarma") or 0
end

-- Loop ended early (Karma wiped, bank emptied, target died): hide the
-- karma bar, re-seat it on the health bar's length WHILE invisible, then
-- bring it back -- so the size correction is never seen as a moving edge.
local function retireKarmaBar()
	fadeKarmaBar(1)
	-- Wait for both the fade AND the size tween kicked off above to settle;
	-- snapping mid-tween would just be overwritten by the running tween.
	task.delay(math.max(tweenFade.Time, tweenFast.Time), function()
		if not karmaBar or not healthBar then
			return
		end
		karmaBar.Size = healthBar.Size
		fadeKarmaBar(0)
	end)
end

local function applyBars(forceWhiteSnap: boolean?)
	local currentHealth = humanoid.Health
	local maxHealth = humanoid.MaxHealth
	if maxHealth <= 0 then
		return
	end

	local pending = getPending()
	local ending = lastPending > 0 and pending <= 0
	lastPending = pending

	-- Projected health: never below 0 even if pending overshoots.
	local projected = math.max(0, currentHealth - pending)
	local projectedPercent = math.clamp(projected / maxHealth, 0, 1)
	local currentPercent = math.clamp(currentHealth / maxHealth, 0, 1)

	-- WHITE TRAIL BAR: lags the bar it trails (projected), snaps on heal,
	-- untouched on no-change
	if whiteLerp then
		if forceWhiteSnap or projected > lastHealth then
			whiteLerp.Size = UDim2.fromScale(projectedPercent, whiteLerp.Size.Y.Scale)
		elseif projected < lastHealth then
			TweenService:Create(whiteLerp, tweenWhite, {
				Size = UDim2.fromScale(projectedPercent, whiteLerp.Size.Y.Scale),
			}):Play()
		end
	end
	lastHealth = projected

	-- HEALTH BAR: projected
	TweenService:Create(healthBar, tweenFast, {
		Size = UDim2.fromScale(projectedPercent, healthBar.Size.Y.Scale),
	}):Play()

	-- KARMA BAR: live health. Slow tween while it is actually decaying so
	-- the drift reads as a drain; snaps with the health bar otherwise.
	local karmaTween = pending > 0 and tweenSlow or tweenFast
	TweenService:Create(karmaBar, karmaTween, {
		Size = UDim2.fromScale(currentPercent, karmaBar.Size.Y.Scale),
	}):Play()

	if ending then
		retireKarmaBar()
	end
end

-------------------------------------------------
-- CONNECTIONS
-------------------------------------------------

-- Health changes: raw damage AND Karma ticks both land here.
humanoid.HealthChanged:Connect(function()
	applyBars(false)
end)

-- FIX: Listen for MaxHealth changes (important for level-ups/buffs)
humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(function()
	applyBars(true)
end)

-- UI EVENT (If triggered by server for specific damage effects)
Ui_Update.OnClientEvent:Connect(function()
	applyBars(false)
end)

-- KARMA: drives nothing on its own any longer (the split is PendingKarma's
-- job) but still needs a listener -- a Karma change with no accompanying
-- health change would otherwise be invisible. Attribute-driven; must rebind
-- on respawn because GetAttributeChangedSignal binds to the Model instance.
char:GetAttributeChangedSignal("Karma"):Connect(function()
	applyBars(false)
end)

-- PENDING KARMA: the projected bar's input, and the only signal that can
-- fire when the loop ends without a health change (a wipe clears the bank
-- with no damage dealt) -- which is exactly when retireKarmaBar must run.
char:GetAttributeChangedSignal("PendingKarma"):Connect(function()
	applyBars(false)
end)

-------------------------------------------------
-- RESPAWN SAFETY
-------------------------------------------------
player.CharacterAdded:Connect(function(newChar)
	char = newChar
	humanoid = char:WaitForChild("Humanoid")
	lastHealth = humanoid.Health
	lastPending = 0

	humanoid.HealthChanged:Connect(function()
		applyBars(false)
	end)

	humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(function()
		applyBars(true)
	end)

	char:GetAttributeChangedSignal("Karma"):Connect(function()
		applyBars(false)
	end)

	char:GetAttributeChangedSignal("PendingKarma"):Connect(function()
		applyBars(false)
	end)

	applyBars(true)
end)
