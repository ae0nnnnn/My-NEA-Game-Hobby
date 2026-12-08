local module = {}

local Debris = game:GetService("Debris")
local RS = game:GetService("ReplicatedStorage")
local TS = game:GetService("TweenService")
local PLayers = game:GetService("Players")
local RunService = game:GetService("RunService")
local uis = game:GetService("UserInputService")
local localplr = PLayers.LocalPlayer
local cam = workspace.CurrentCamera



local hiddenElements = {}
local TOP_HIDDEN = UDim2.new(-0.001, 0, -0.4, 0)
local BOTTOM_HIDDEN = UDim2.new(-0.034, 0, 1.1, 0)

local function Shiftoff(char)
	local hum = char.Humanoid
	uis.MouseBehavior = Enum.MouseBehavior.Default
	localplr.CameraMode = Enum.CameraMode.Classic
	hum.AutoRotate = false
end

function module.HideUI(char)
	local plr = PLayers:GetPlayerFromCharacter(char)

	if plr and plr == localplr then
		local playerGui = plr:FindFirstChild("PlayerGui")
		if playerGui then
			for _, gui in ipairs(playerGui:GetChildren()) do
				if gui:IsA("ScreenGui") and gui.Enabled and gui.Name ~= "MovementUI" then
					gui.Enabled = false
					table.insert(hiddenElements, gui)
				end
			end
		end
	end

	if char then
		for _, gui in ipairs(char:GetDescendants()) do
			if (gui:IsA("BillboardGui") or gui:IsA("SurfaceGui")) and gui.Enabled then
				gui.Enabled = false
				table.insert(hiddenElements, gui)
			end
		end
	end
end

function module.TweenBars(char)
	local plr = PLayers:GetPlayerFromCharacter(char)
	local Top = nil
	local Bottom = nil
	local TOP_Dest = UDim2.new(-0.001, 0, -0.187, 0)
	local BOTTOM_Dest = UDim2.new(-0.034, 0, 0.75, 0)
	local tweenSlide = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

	if plr and plr == localplr then
		local PlayerGui = plr:FindFirstChildOfClass("PlayerGui")
		local MovementUI = PlayerGui:FindFirstChild("MovementUI")

		if MovementUI then
			Top = MovementUI:FindFirstChild("Top") :: Frame
			Bottom = MovementUI:FindFirstChild("Bottom") :: Frame

			local tweenTop = TS:Create(Top, tweenSlide, { Position = TOP_Dest })
			local tweenBottom = TS:Create(Bottom, tweenSlide, { Position = BOTTOM_Dest })

			tweenTop:Play()
			tweenBottom:Play()
		end
	end
end

function module.ResetBars(char)
	local plr = PLayers:GetPlayerFromCharacter(char)
	local Top = nil
	local Bottom = nil

	local tweenSlide = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

	if plr and plr == localplr then
		local PlayerGui = plr:FindFirstChildOfClass("PlayerGui")
		local MovementUI = PlayerGui:FindFirstChild("MovementUI")

		if MovementUI then
			Top = MovementUI:FindFirstChild("Top")
			Bottom = MovementUI:FindFirstChild("Bottom")

			local tweenTop = TS:Create(Top, tweenSlide, { Position = TOP_HIDDEN })
			local tweenBottom = TS:Create(Bottom, tweenSlide, { Position = BOTTOM_HIDDEN })

			tweenTop:Play()
			tweenBottom:Play()
		end
	end
end

function module.ShowUI()
	for _, gui in ipairs(hiddenElements) do
		if gui and gui.Parent then
			gui.Enabled = true
		end
	end
	table.clear(hiddenElements)
end

function module.EmitEffect(Targeteffect, cframe, destroytime)
	local effect = Targeteffect:Clone()
	effect.Parent = workspace.VFX
	effect.CFrame = cframe

	for _, v in pairs(effect:GetDescendants()) do
		if v:isA("ParticleEmitter") then
			v:Emit(v:GetAttribute("EmitCount"))
		end
	end

	Debris:AddItem(effect, destroytime)
end

-- Glass distortion ball (Hypr Parry / Multi-Part Skills plan, "VFX
-- additions" 2026-10-13). General-purpose, NOT Hypr-specific: spawn
-- small right before impact, tween size up while fading to full
-- transparency, destroy. Signature and opts shape are LOCKED by the plan:
--   module.GlassPulse(cframe, { startSize, endSize, stretch, duration })
--   stretch = "Uniform" (all axes) | "Horizontal" (X/Z out, Y squashed)
-- Low-graphics accepted as-is (locked): Glass degrades to plain
-- transparency -- the effect must still read as an expanding/fading
-- sphere with zero distortion.
-- Occlusion: a Highlight child with DepthMode AlwaysOnTop forces the
-- engine to always render the ball regardless of occlusion (user
-- intent 2026-11-11). Both transparencies are held at 1 per user --
-- the Highlight is deliberately invisible (no fill wash, no outline);
-- it exists only for its render-forcing side effect. Kept in place for
-- the ball's whole life, never tweened -- but destroyed BEFORE the ball
-- when the tween completes (see the Completed handler): the forced
-- render keeps the glass sun-glare on screen even at Transparency = 1,
-- so ball + highlight dying on the same frame reads as the ball
-- "snapping out of existence" (user 2026-11-14).

local INVERSE_SPHERE = RS.Effects.InverseSphere

function module.GlassPulse(cframe: CFrame, opts: {
    startSize: number?,
    endSize: number?,
    stretch: ("Uniform" | "Horizontal")?,
    duration: number?,
    startTransparency: number?,
    fadePower: number?, -- 1 = linear, >1 holds lensing longer then drops, <1 drops early
    debugPrint: boolean?,
}?)
    opts = opts or {}
    local startSize = opts.startSize or 1.5
    local endSize = opts.endSize or 6
    local stretch = opts.stretch or "Uniform"
    local duration = opts.duration or 0.35 * 3
    -- User 2026-11-11: out-of-range transparency (>1) is deliberate
    -- engine-quirk abuse that increases the lensing of the glass ball at
    -- editor quality level 17 (our setting). Do NOT "fix" this to a legal
    -- 0-1 value -- the out-of-range value IS the effect.
    local startTransparency = opts.startTransparency or 3
    local startReflectance =  0
    local highlightKillFraction =  1
    local fadePower = opts.fadePower or 1

    local ball: BasePart = INVERSE_SPHERE:Clone()
    ball.Material = Enum.Material.Glass
    ball.Color = Color3.new(1, 1, 1)
    ball.Size = Vector3.one * startSize
    ball.Transparency = startTransparency
    ball.Reflectance = startReflectance or 0
    ball.Anchored = true
    ball.CanCollide = false
    ball.CanQuery = false
    ball.CanTouch = false
    ball.CFrame = cframe
    pcall(function()
        ball.CollisionGroup = "VFX_Models"
    end)

    local highlight = Instance.new("Highlight")
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillTransparency = 1
    highlight.OutlineTransparency = 1
    highlight.FillColor = Color3.new(1, 1, 1)
    highlight.OutlineColor = Color3.new(1, 1, 1)
    highlight.Parent = ball

    ball.Parent = workspace.VFX

    local targetSize = if stretch == "Horizontal"
        then Vector3.new(endSize, startSize, endSize)
        else Vector3.one * endSize

    -- Safety net
    task.delay(duration + 1, function()
        if ball.Parent then
            ball:Destroy()
        end
    end)

    TS:Create(
        ball,
        TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { Size = targetSize }
    ):Play()

    -- Transparency is driven manually so the curve is adjustable.
    local startReflect = ball.Reflectance
    local t0 = os.clock()
    local highlightKilled = false
    local lastTick = -1
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not ball.Parent then
            conn:Disconnect()
            return
        end

        local a = math.clamp((os.clock() - t0) / duration, 0, 1)
        local eased = a ^ fadePower
        ball.Transparency = startTransparency + (1 - startTransparency) * eased
        if startReflectance then
            ball.Reflectance = startReflect * (1 - eased)
        end

        if not highlightKilled and a >= highlightKillFraction then
            highlightKilled = true
            highlight:Destroy()
        end

        if opts.debugPrint then
            local tick = math.floor(a * 20)
            if tick ~= lastTick then
                lastTick = tick
                print(string.format("a=%.2f  transparency=%.3f", a, ball.Transparency))
            end
        end

        if a >= 1 then
            conn:Disconnect()
            if highlight.Parent then
                highlight:Destroy()
            end
            RunService.Heartbeat:Wait()
            if ball.Parent then
                ball:Destroy()
            end
        end
    end)

    return ball
end


function module.Highlight(char, duration, FillColor, OutlineColor, buggedver)
	buggedver = buggedver or false

	local Highlight = Instance.new("Highlight")
	Highlight.Parent = char
	Highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	Highlight.FillTransparency = not buggedver and 0 or -4
	Highlight.FillColor = FillColor
	Highlight.OutlineTransparency = 1
	Highlight.OutlineColor = OutlineColor
		if buggedver then
		-- proportional snap: 45% to pop out of -1 -> 0, 55% nice fade 0 -> 1 + outline
		local snapDuration = duration * 0.45
		local fadeDuration = duration - snapDuration
		local snapTween = TS:Create(Highlight, TweenInfo.new(snapDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FillTransparency = 0 })
		snapTween:Play()
		snapTween.Completed:Connect(function()
			if Highlight.Parent then
				TS:Create(Highlight, TweenInfo.new(fadeDuration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
			end
		end)
	else
		local TweenGoal = { FillTransparency = 1, OutlineTransparency = 1 }
		TS:Create(Highlight, TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), TweenGoal):Play()
	end
	Debris:AddItem(Highlight, duration)

end

function module.triggerEffects(parentObject, char, customOffset)
	local HRP = char:FindFirstChild("HumanoidRootPart")
	if not HRP then
		warn("No HRP found!")
		return
	end

	local EffectPart = parentObject:Clone()
	EffectPart.Parent = workspace.VFX
	EffectPart:SetAttribute("OwnerCharacter", char.Name)

	local offsetCFrame = customOffset or CFrame.new(0, 0, -0.894)
	EffectPart.CFrame = HRP.CFrame * offsetCFrame * (parentObject.CFrame - parentObject.Position)

	local cleanupTime = 0

	for _, instance in ipairs(EffectPart:GetDescendants()) do
		if instance:IsA("ParticleEmitter") or instance:IsA("Beam") or instance:IsA("Sound") then
			task.spawn(function()
				if not instance.Parent then
					return
				end

				local delay = instance:GetAttribute("EmitDelay") or 0
				local duration = instance:GetAttribute("EmitDuration")

				if delay + (duration or 0) > cleanupTime then
					cleanupTime = delay + (duration or 0)
				end

				if delay > 0 then
					task.wait(delay)
				end
				if not instance.Parent then
					return
				end

				if instance:IsA("Sound") then
					instance:Play()
					if instance.TimeLength > cleanupTime then
						cleanupTime = instance.TimeLength
					end
				elseif instance:IsA("ParticleEmitter") then
					local count = instance:GetAttribute("EmitCount")

					if duration and duration > 0 then
						instance.Enabled = true
						task.wait(duration)
						if instance.Parent then
							instance.Enabled = false
						end
					elseif count and count > 0 then
						instance:Emit(count)
					else
						instance:Emit(1)
					end
				elseif instance:IsA("Beam") then
					local beamClone = instance:Clone()
					beamClone.Parent = instance.Parent
					beamClone.Enabled = true

					local beamDuration = duration and duration > 0 and duration or 0.03
					task.wait(beamDuration)

					if beamClone then
						beamClone:Destroy()
					end
				end
			end)
		end
	end

	task.delay(cleanupTime + 1, function()
		if EffectPart then
			EffectPart:Destroy()
		end
	end)
	return EffectPart
end

-- ===== Ghost overlay (Option B: one fullscreen camera-synced ViewportFrame) =====
-- Astral dodge ghosts render inside a single ViewportFrame whose Camera copies
-- workspace.CurrentCamera.CFrame/FieldOfView every frame (bound at
-- RenderPriority.Camera + 1 so it tracks AFTER the camera resolves), so clones
-- parented at true world CFrames line up with the real world while drawing
-- ON TOP of it. The ScreenGui sits at DisplayOrder -1: over the 3D scene,
-- under every default-order GUI (HUD).
--
-- ViewportFrame rules that shaped this (wiki: sources/viewport-frame-always-on-top):
--   * lighting is LOCAL to the viewport -- Ambient/LightColor/LightDirection
--     are set once here (full-bright ambient; see EnsureGhostOverlay);
--     instance lights (PointLight etc.) do NOT render inside a viewport, so
--     the old astral PointLight was dropped.
--   * Highlight does NOT render inside a viewport either (engine limit,
--     devforum-confirmed) -- the astral wash is the viewport's LightColor
--     (#E87FD7), not a fill and not part.Color.
--   * per-ghost fade tweens part Transparency -- ImageTransparency would fade
--     the WHOLE viewport at once.
--   * content under PlayerGui is LocalScript-valid: clones MUST keep the
--     Script/LocalScript/ModuleScript strip or Animate runs inside ghosts.
-- Refcounted (Retain/Release): the last ghost out tears down the gui and the
-- render-step binding, so the overlay only exists while ghosts are alive.
local GHOST_OVERLAY_NAME = "AstralGhostOverlay"
local GHOST_RENDER_STEP = "AstralGhostOverlaySync"
local GHOST_MAX_LIFE = 2 -- hard expiry per ghost; the normal scatter-fade releases ~1s

type GhostOverlay = {
	gui: ScreenGui,
	viewport: ViewportFrame,
	camera: Camera,
	active: number,
}

local GhostOverlay: GhostOverlay? = nil

local function EnsureGhostOverlay(): GhostOverlay
	if GhostOverlay then
		-- Gui re-homed (PlayerGui clear) rather than recreated, so the
		-- refcount carried on this table stays valid for live ghosts.
		if not GhostOverlay.gui.Parent then
			GhostOverlay.gui.Parent = localplr:FindFirstChild("PlayerGui") or localplr:WaitForChild("PlayerGui")
		end
		return GhostOverlay
	end

	local playerGui = localplr:FindFirstChild("PlayerGui") or localplr:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = GHOST_OVERLAY_NAME
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false -- survives respawns; nothing else should clear it
	-- ScreenGui has NO BackgroundTransparency (LayerCollector, not a GuiObject)
	-- -- assigning one throws "not a valid member" at runtime. The see-through
	-- layer is the ViewportFrame below, which DOES own the property.
	gui.DisplayOrder = -1 -- under HUD, over the world

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "GhostViewport"
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundTransparency = 1
	-- Viewport lighting is local and can't reproduce the workspace's stack
	-- (Ambient + OutdoorAmbient + sun), so ghosts came out "a slightly
	-- darker colour of my model" (user 2026-11-09). Full-bright ambient
	-- renders parts at their exact albedo -- never darker than the source
	-- model -- and the directional term is the tint: user 2026-11-11 moved
	-- the astral wash off part.Color and onto LightColor (#E87FD7) so
	-- clones keep their real colors underneath. Only the Astral dodge
	-- (Astral.Dodge) renders into this viewport; generic AfterImage
	-- clones live in workspace.VFX under world Lighting and never see
	-- this.
	viewport.Ambient = Color3.new(1, 1, 1)
	viewport.LightColor = Color3.fromRGB(232, 127, 215)
	viewport.LightDirection = Vector3.new(-1, -1, -1)
	viewport.Parent = gui

	local liveCam = workspace.CurrentCamera
	local camera = Instance.new("Camera")
	camera.Name = "GhostCamera"
	camera.FieldOfView = liveCam and liveCam.FieldOfView or 70
	camera.CFrame = liveCam and liveCam.CFrame or CFrame.identity
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	gui.Parent = playerGui

	local overlay: GhostOverlay = { gui = gui, viewport = viewport, camera = camera, active = 0 }
	GhostOverlay = overlay

	RunService:BindToRenderStep(GHOST_RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, function()
		local camNow = workspace.CurrentCamera
		if not camNow or not overlay.gui.Parent then
			return
		end
		overlay.camera.CFrame = camNow.CFrame
		overlay.camera.FieldOfView = camNow.FieldOfView
	end)

	return overlay
end

local function RetainGhostOverlay(): GhostOverlay
	local overlay = EnsureGhostOverlay()
	overlay.active += 1
	return overlay
end

local function ReleaseGhostOverlay()
	local overlay = GhostOverlay
	if not overlay then
		return
	end
	overlay.active = math.max(0, overlay.active - 1)
	if overlay.active > 0 then
		return
	end
	RunService:UnbindFromRenderStep(GHOST_RENDER_STEP)
	overlay.gui:Destroy()
	GhostOverlay = nil
end

-- ===== Neutral viewport ghost primitive (public) =====
-- Spawn/hold/fade machinery extracted out of EffectsModule's old Astral
-- dodge choreography (skill-refactor step 1) so a viewport ghost is a
-- primitive ANY skill or mechanic can compose -- Astral uses it, it does
-- not own it.
-- It owns only the generic lifecycle:
--   * clone + strip: Script/LocalScript/ModuleScript/BillboardGui/Highlight
--     must not survive into a PlayerGui ViewportFrame (Animate would run
--     inside the ghost; Highlight cannot render in a viewport at all)
--   * overlay refcount, retained BEFORE the risky source reads, plus the
--     GHOST_MAX_LIFE backstop so a mid-spawn error cannot wedge the gui
--   * placement into the overlay viewport (optional lateral offset)
--   * optional frozen pose (LoadAnimation -> Play(0) -> AdjustSpeed(0))
--   * idempotent tween-out
-- Astral POLICY stays in Astral.Dodge: the clone schedule, the stagger
-- rules, the pink wash, the turn beats and the glass pulses.
export type GhostEntry = {
	clone: Model,
	release: () -> (),
	faded: boolean,
}

function module.SpawnViewportGhost(sourceChar: Model, opts: {
	-- 0 = full-opacity parts. 0.6 was playtested and rejected 2026-11-09
	-- ("0.6 doesnt work"); blink/restore paths keep it at 0.
	baseTransparency: number?,
	-- Frozen pose: play this animation on the clone and park it.
	pose: Animation?,
	poseTime: number?,
	-- Signed lateral shift applied after parenting (Astral's rung offset).
	offset: Vector3?,
	-- Per-ghost hard expiry; the normal fade releases well before this.
	lifetime: number?,
}?): GhostEntry
	local o = opts or {}

	-- Required for :Clone(); the branch used to set this once at its head.
	sourceChar.Archivable = true

	local clone = sourceChar:Clone() :: Model
	clone.Humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	clone.Name = "AfterImage" .. sourceChar.Name

	for _, part in pairs(clone:GetDescendants()) do
		-- Scripts MUST go: the clone lives under a PlayerGui ScreenGui, where
		-- LocalScripts are live and Animate would fight the frozen dodge
		-- track. An inherited Highlight (e.g. HyprVfx's, adornee'd to the
		-- source) goes too -- the tint is the viewport's LightColor. Everything
		-- else visual STAYS -- Decal/Texture/TextureID are the point of the
		-- overlay (full-color ghosts).
		if part:IsA("Script") or part:IsA("LocalScript") or part:IsA("ModuleScript") or part:IsA("BillboardGui") or part:IsA("Highlight") then
			part:Destroy()
		end
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.Transparency = o.baseTransparency or 0
			part.CollisionGroup = "VFX_Models"
			part.CanCollide = false
			part.Anchored = true
		end
	end

	-- Retain BEFORE the risky source reads below: if the source char dies
	-- mid-spawn, the safety delay still releases the overlay refcount
	-- instead of wedging the gui on screen.
	local overlay = RetainGhostOverlay()
	local released = false
	local function releaseGhost()
		if released then return end
		released = true
		ReleaseGhostOverlay()
	end
	task.delay(o.lifetime or GHOST_MAX_LIFE, function()
		if clone and clone.Parent then
			clone:Destroy()
		end
		releaseGhost()
	end)

	local sourceRoot = sourceChar:FindFirstChild("HumanoidRootPart") :: BasePart?
	clone.HumanoidRootPart.Transparency = 1
	if sourceRoot then
		clone.HumanoidRootPart.CFrame = sourceRoot.CFrame
	end
	clone.HumanoidRootPart.Anchored = true
	clone.Parent = overlay.viewport

	if o.offset then
		clone:PivotTo(clone:GetPivot() + o.offset)
	end

	if o.pose then
		local animTrack = clone.Humanoid.Animator:LoadAnimation(o.pose)
		animTrack:Play(0)
		animTrack:AdjustSpeed(0)
		animTrack.TimePosition = o.poseTime or 0.12
	end

	return { clone = clone, release = releaseGhost, faded = false }
end

-- Idempotent tween-out: the entry is flagged FIRST, so the stagger rule, the
-- shared end-fade loop and the GHOST_MAX_LIFE backstop all become no-ops for
-- an already-dissolved ghost (`release` guards its own double-call too).
-- `dur` defaults to the 0.2s shared end fade; the stagger rule passes the
-- much shorter CloneOutDur.
function module.FadeViewportGhost(entry: GhostEntry, dur: number?)
	if not entry or entry.faded then
		return
	end
	entry.faded = true
	local fadeDur = dur or 0.2
	local fadeClone = entry.clone
	if not fadeClone then
		entry.release()
		return
	end
	local fadeParts = {}
	for _, part in ipairs(fadeClone:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			table.insert(fadeParts, part)
		end
	end
	if #fadeParts == 0 then
		fadeClone:Destroy()
		entry.release()
		return
	end
	local tweensLeft = #fadeParts
	for _, part in ipairs(fadeParts) do
		local t = TS:Create(part, TweenInfo.new(fadeDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
		})
		t.Completed:Connect(function()
			tweensLeft -= 1
			if tweensLeft <= 0 then
				if fadeClone then fadeClone:Destroy() end
				entry.release()
			end
		end)
		t:Play()
	end
end

-- NEUTRAL-ONLY (skill-event refactor step 6, 2026-11-14): the old dodge
-- branch is gone -- Astral dodge VFX lives in
-- Astral.Dodge (Movesets/Astral/init.lua) and arrives on ByteNet
-- Net/Combat.InformClientSkill (PassiveManger -> ClientSkillManager ->
-- DispatchMoveset; migrated off Events.Skill 2026-11-26). type is the
-- append-only 3rd wire value: every remaining sender (HitService,
-- BlockModule, PassiveManger generic ghosts, CombatHelper) passes nil,
-- so this is the generic clone path only. The B5 dodge kind left this
-- signature with the branch -- it rides InformClientSkill now.
function module.AfterImage(char, anim, type, overrideCF)
	if type == nil then
		local clone = RS.Effects.AfterImage:Clone()
		clone.Parent = workspace.VFX
		clone.HumanoidRootPart.CFrame = overrideCF or char.HumanoidRootPart.CFrame

		task.delay(0.09, function()
			local humanoid = clone:FindFirstChildOfClass("Humanoid")
			if not humanoid or not humanoid.Animator then
				return
			end

			local animTrack = clone.Humanoid.Animator:LoadAnimation(anim)
			animTrack:Play()

			-- Fade out all parts
			local fadeInfo = TweenInfo.new(0.3, Enum.EasingStyle.Linear)
			local tweensLeft = 0

			for _, part in ipairs(clone:GetDescendants()) do
				if part:IsA("BasePart") then
					tweensLeft += 1
					local t = TS:Create(part, fadeInfo, { Transparency = 1 })
					t.Completed:Connect(function()
						tweensLeft -= 1
						if tweensLeft <= 0 then
							clone:Destroy()
						end
					end)
					t:Play()
				end
			end

			-- Fade highlight outline too
			local highlight = clone:FindFirstChildOfClass("Highlight")
			if highlight then
				TS:Create(highlight, fadeInfo, {
					FillTransparency = 1,
					OutlineTransparency = 1,
				}):Play()
			end
		end)
	end
end

function module.HighlightBlink(target, fillcolor, duration, blinkSpeed)
	if not target then return end
	print("Started highlight", target)
	local hl = Instance.new("Highlight")
	hl.FillColor = fillcolor
	hl.OutlineColor = fillcolor
	hl.FillTransparency = 0
	hl.OutlineTransparency = 0
	hl.Parent = target
	hl.DepthMode = Enum.HighlightDepthMode.Occluded

	-- True sync: duration-scaled tween so visual ends exactly when window ends (6f 0.10s hypr)
	-- For short durations (hypr 0.1) do single flash; for long durations (status 5s) loop with blinkSpeed
	if duration <= 0.3 then
		local half = duration / 2
		local outTween = TS:Create(hl, TweenInfo.new(half, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { FillTransparency = 0.5, OutlineTransparency = 0.5 })
		outTween:Play()
		task.wait(half)
		if hl.Parent then
			local inTween = TS:Create(hl, TweenInfo.new(half, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { FillTransparency = 0, OutlineTransparency = 0 })
			inTween:Play()
		end
		Debris:AddItem(hl, duration)
		task.delay(duration, function()
			print("Finished highlight")
		end)
		return
	end

	local elapsed = 0
	local blinkTime = blinkSpeed or 0.5
	local halfCycle = blinkTime / 2
	while elapsed < duration do
		if not hl.Parent then break end
		local blinkTween = TS:Create(hl, TweenInfo.new(halfCycle, Enum.EasingStyle.Linear), { FillTransparency = 0.5, OutlineTransparency = 0.5 })
		blinkTween:Play()
		blinkTween.Completed:Wait()
		if not hl.Parent then break end
		local resetTween = TS:Create(hl, TweenInfo.new(halfCycle, Enum.EasingStyle.Linear), { FillTransparency = 0, OutlineTransparency = 0 })
		resetTween:Play()
		resetTween.Completed:Wait()
		elapsed += blinkTime
	end
	if hl.Parent then hl:Destroy() end
	print("Finished highlight")
end

function module.HyprVfx(char, echar, isMainSource)
	if not char then
		return
	end
	local HRP: BasePart = char:FindFirstChild("HumanoidRootPart")
	if not HRP then
		return
	end

	local Middlepart
	if isMainSource then
		local VFXpart = RS.Effects.Combat.HyprParryVFX
		Middlepart = module.triggerEffects(VFXpart, char, CFrame.new(-0.861, -0.1, -1.948))
	end

	local hl = Instance.new("Highlight")
	hl.FillTransparency = 0.9
	hl.OutlineTransparency = 0.2
	hl.OutlineColor = Color3.fromRGB(216, 181, 55)
	hl.Parent = char

	Debris:AddItem(hl, 0.5)

	local plrflag = PLayers:GetPlayerFromCharacter(char)

	-- 4.7: parried person (isMainSource == false) gets highlight only — no cam/bars/UI so they can focus on hypr-parrying the revenge
	if not isMainSource then
		return
	end

	if plrflag ~= localplr then
		return
	end

	Shiftoff(char)

	local middlePosition: Vector3 = HRP.Position

	if Middlepart then
		local middleAttachment = Middlepart:FindFirstChild("Middle", true)
		if middleAttachment then
			middlePosition = middleAttachment.WorldPosition
		else
			middlePosition = Middlepart.Position
		end
	elseif echar and echar:FindFirstChild("HumanoidRootPart") then
		middlePosition = HRP.Position:Lerp(echar.HumanoidRootPart.Position, 0.5)
	end

	do
		localplr.CameraMode = Enum.CameraMode.Classic

		local PlayerScripts = localplr:FindFirstChild("PlayerScripts")
		local PlayerModule = PlayerScripts and PlayerScripts:FindFirstChild("PlayerModule")
		if PlayerModule then
			local CameraModule = require(PlayerModule):GetCameras()
			if CameraModule and CameraModule.activeMouseLockController then
				CameraModule.activeMouseLockController:EnableMouseLock(false)
			end
		end

		local baseOrientation = HRP.CFrame - HRP.CFrame.Position
		local camoffset = Vector3.new(8, -2.5, 13)
		local camworldpos = HRP.Position + baseOrientation:VectorToWorldSpace(camoffset)
		-- 4.7: +2 lift with -2.5 down cam restores low-angle "looking up at middle" (aggressive)
		local lookAtPos = middlePosition + Vector3.new(0, 2, 0)
		local TargetCframe = CFrame.lookAt(camworldpos, lookAtPos)
		module.TweenBars(char)

		cam.CameraType = Enum.CameraType.Scriptable
		-- 4.7: 0.1s tween into position rather than snap
		TS:Create(cam, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = TargetCframe }):Play()
		cam.FieldOfView = 55
		module.HideUI(char)

		task.wait(0.2)

		local trackingConnection
		local fovInfo = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local fovTween = TS:Create(cam, fovInfo, { FieldOfView = 70 })

		trackingConnection = RunService.RenderStepped:Connect(function()
			if char and char.Parent and echar and echar.Parent then
				local currentHRP = char.HumanoidRootPart
				local currentEHRP = echar.HumanoidRootPart

				local liveMiddle = currentHRP.Position:Lerp(currentEHRP.Position, 0.5) + Vector3.new(0, 2, 0)
				-- 4.7: re-derive orientation live (lost during loop update) instead of frozen baseOrientation
				local liveOrientation = currentHRP.CFrame - currentHRP.CFrame.Position
				local baseCamWorldPos = currentHRP.Position + liveOrientation:VectorToWorldSpace(camoffset)
				-- 4.7: glide back as defender slides from knockback — extra pull scales with separation
				local diff = currentEHRP.Position - currentHRP.Position
				local dist = diff.Magnitude
				local dir: Vector3 = if dist > 0 then diff.Unit else currentHRP.CFrame.LookVector
				local extraPull = math.clamp((dist - 3.5) * 0.15, 0, 6)
				local liveCamWorldPos = baseCamWorldPos - dir * extraPull

				cam.CFrame = CFrame.lookAt(liveCamWorldPos, liveMiddle)
			else
				trackingConnection:Disconnect()
			end
		end)

		fovTween:Play()
		

		fovTween.Completed:Connect(function()
			if trackingConnection then
				trackingConnection:Disconnect()
			end
			cam.CameraType = Enum.CameraType.Custom

			localplr.CameraMode = Enum.CameraMode.Classic

			local PlayerScripts = localplr:FindFirstChild("PlayerScripts")
			local PlayerModule = PlayerScripts and PlayerScripts:FindFirstChild("PlayerModule")
			if PlayerModule then
				local CameraModule = require(PlayerModule):GetCameras()
				if CameraModule and CameraModule.activeMouseLockController then
					CameraModule.activeMouseLockController:EnableMouseLock(true)
				end
			end

			char.Humanoid.AutoRotate = true
			module.ShowUI()
			module.ResetBars(char)
		end)
	end
end

function module.DestroyEffects (char, effect)
	for _, v in pairs(workspace.VFX:GetChildren()) do
		if v.Name == effect.Name and v:GetAttribute("OwnerCharacter") == char.Name then
			v:Destroy()
		end
	end
end

local ActiveTrails = setmetatable({}, { __mode = "k" })

function module.Trail(char: Model, duration: number?)
	local TrailFX = RS.Effects.Movement.Trail

	local Parts = {
		"Left Arm",
		"Right Arm",
		"Left Leg",
		"Right Leg",
	}

	local function Create(part)
		local Attachment0 = (TrailFX.Attachment1):Clone()
		local Attachment1 = (TrailFX.Attachment2):Clone()
		local TrailInstance = (TrailFX.Trail):Clone()

		Attachment0.Parent = part
		Attachment1.Parent = part

		TrailInstance.Attachment0 = Attachment0
		TrailInstance.Attachment1 = Attachment1

		TrailInstance.Parent = part

		return {
			Attachment0 = Attachment0,
			Attachment1 = Attachment1,
			Trail = TrailInstance,
		}
	end

	if not char then return end

	local HumanoidRootPart = char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not HumanoidRootPart then return end

	local Created = {}

	for _, part in Parts do
		local prt = char:FindFirstChild(part)
		if prt then
			table.insert(Created, Create(prt))
		end
	end

	local stopped = false
	local function Stop()
		if stopped then return end
		stopped = true
		for _, VFX in Created do
			VFX.Trail.Enabled = false
		end
		task.delay(0.4, function()
			for _, VFX in Created do
				VFX.Attachment0:Destroy()
				VFX.Attachment1:Destroy()
				VFX.Trail:Destroy()
			end
		end)
	end

	if duration then
		task.delay(duration, Stop)
	else
		local existing = ActiveTrails[char]
		if existing then
			existing()
		end
		ActiveTrails[char] = Stop
	end
end

function module.StopTrails(char: Model)
	local stop = ActiveTrails[char]
	if stop then
		ActiveTrails[char] = nil
		stop()
	end
end


function module.WindupVFX(char: Model, weaponTarget: string?)
	if not char then return end
	if not weaponTarget or weaponTarget == "" then
		warn("[WindupVFX] missing weaponTarget")
		return
	end
	-- Recursive: paired weapons nest SecondWeapon inside Weapon[currentWeapon],
	-- so neither blade is a direct child of the character.
	local weaponModel = char:FindFirstChild(weaponTarget, true)
	if not weaponModel then
		warn(string.format("[WindupVFX] weapon %q not found under %s", tostring(weaponTarget), char:GetFullName()))
		return
	end
	local template = RS.Effects.Combat:FindFirstChild("WindupFX")
	if not template then
		warn("[WindupVFX] RS.Effects.Combat.WindupFX missing")
		return
	end
	local bladeTip = weaponModel:FindFirstChild("BladeTip", true)
	if not bladeTip or not bladeTip:IsA("Attachment") then
		warn(string.format("[WindupVFX] BladeTip missing under %s", weaponModel:GetFullName()))
		return
	end
	-- Template is an Attachment (not a BasePart), so EmitEffect's
	-- workspace.VFX + .CFrame path can't host it. Clone the emitters into the
	-- live BladeTip instead: they track the moving blade and need no proxy part.
	for _, emitter in ipairs(template:GetDescendants()) do
		if emitter:IsA("ParticleEmitter") then
			local clone = emitter:Clone() :: ParticleEmitter
			clone.Parent = bladeTip
			local count = clone:GetAttribute("EmitCount")
			if typeof(count) ~= "number" then
				count = 1
			end
			clone:Emit(count)
			Debris:AddItem(clone, 3)
		end
	end
end

-- Flicker (Time Mode1 R swap VFX): tween every BasePart (and every
-- Decal/Texture -- faces keep rendering on a fully transparent head, so
-- they must fade WITH the body: user 2026-11-12 "faces do not like the
-- invis and highlight combo ... applies on the flickers ... add the fix
-- to the flicker function") under a model between its ORIGINAL
-- transparency and 1, very quickly -- default 4 pulses over 0.25s,
-- Linear. Originals are stamped per run so parts whose base
-- transparency isn't 0 restore exactly. Each run takes a per-model token:
-- a newer call bumps it, cancels the in-flight run's tweens, restores the
-- originals that run stamped, and takes over -- so overlapping flickers can
-- never strand a part at Transparency = 1.
--
-- Optional 4th arg holdInvisible: nil = legacy behavior (end restored to
-- originals). A number runs the Astral dodge sequence under ONE token --
-- flicker OUT ending invisible, hold that many seconds, flicker IN ending
-- visible -- so a WeaponSwap flicker mid-sequence still supersedes cleanly.
local FlickerTokens: { [Model]: number } = {}
local FlickerTweens: { [Model]: { Tween } } = {}
local FlickerOriginals: { [Model]: { [BasePart | Decal | Texture]: number } } = {}

local function FlickerImpl(model: Model, pulses: number?, duration: number?, holdInvisible: number?)
	local nPulses = pulses or 4
	local totalDuration = duration or 0.25
	local halfPulse = (totalDuration / nPulses) / 2
	local tweenInfo = TweenInfo.new(halfPulse, Enum.EasingStyle.Linear)

	-- Supersede: bump the token (the old run exits at its next check),
	-- cancel its tweens mid-flight, restore the originals IT stamped so this
	-- run stamps from true base values rather than a half-faded state.
	local token = (FlickerTokens[model] or 0) + 1
	FlickerTokens[model] = token
	local oldTweens = FlickerTweens[model]
	if oldTweens then
		for _, tw in oldTweens do
			tw:Cancel()
		end
		FlickerTweens[model] = nil
	end
	local oldOriginals = FlickerOriginals[model]
	if oldOriginals then
		for part, trans in oldOriginals do
			if part.Parent then
				part.Transparency = trans
			end
		end
		FlickerOriginals[model] = nil
	end

	-- BaseParts AND surface textures: the face (Decal/Texture) keeps
	-- rendering on a fully transparent head, so it fades with the body
	-- instead of floating through the invisibility.
	local parts: { BasePart | Decal | Texture } = {}
	local originals: { [BasePart | Decal | Texture]: number } = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") or d:IsA("Decal") or d:IsA("Texture") then
			table.insert(parts, d)
			originals[d] = d.Transparency
		end
	end
	if #parts == 0 then
		FlickerTokens[model] = nil
		return
	end
	FlickerOriginals[model] = originals

	local tweens: { Tween } = {}
	FlickerTweens[model] = tweens

	-- This run still owns the model: no newer token AND the originals table
	-- is still this run's (token values can recycle after a full supersede
	-- cycle completes during a long hold, so identity-check the table too).
	local function owned(): boolean
		return FlickerTokens[model] == token and FlickerOriginals[model] == originals
	end

	-- One phase = one tween pass over every part (and face). Cancel first:
	-- the wait below can end slightly before a tween completes, and two
	-- tweens writing the same property in the same frame fight each other.
	local function phase(target: (BasePart | Decal | Texture) -> number)
		for _, tw in tweens do
			tw:Cancel()
		end
		table.clear(tweens)
		for _, part in ipairs(parts) do
			if part.Parent then
				local tw = TS:Create(part, tweenInfo, { Transparency = target(part) })
				tw:Play()
				table.insert(tweens, tw)
			end
		end
	end

	for i = 1, nPulses do
		if not owned() then
			return -- superseded; the newer run owns restore/cleanup
		end
		phase(function()
			return 1
		end)
		task.wait(halfPulse)

		if not owned() then
			return
		end
		-- Astral sequence (holdInvisible set): the LAST pulse lands on
		-- invisible instead of returning to base -- that is the "flicker
		-- out" half; the hold + flicker-in below follow it.
		if holdInvisible ~= nil and i == nPulses then
			break
		end
		phase(function(part)
			return originals[part]
		end)
		task.wait(halfPulse)
	end

	if holdInvisible ~= nil then
		-- HOLD invisible for the dodge travel window, then flicker back in:
		-- appear/disappear pairs landing on the base (visible) state.
		if holdInvisible > 0 then
			task.wait(holdInvisible)
		end
		if not owned() then
			return
		end
		for i = 1, nPulses do
			phase(function(part)
				return originals[part]
			end)
			task.wait(halfPulse)

			if not owned() then
				return
			end
			if i < nPulses then
				phase(function()
					return 1
				end)
				task.wait(halfPulse)
			end
		end
	end

	-- Exact restore (the last tween already lands on it -- belt and braces)
	-- and release the model's slot so the next flicker starts clean.
	if not owned() then
		return
	end
	for _, part in ipairs(parts) do
		if part.Parent then
			part.Transparency = originals[part]
		end
	end
	FlickerTokens[model] = nil
	FlickerTweens[model] = nil
	FlickerOriginals[model] = nil
end

-- SnapVanish (Astral travel dodge, 2026-11-15): instant vanish + hold +
-- fade-in, ALL under the SAME token/originals tables as Flicker. Why
-- here and not inline: a spot flicker mid-travel must supersede the snap
-- cleanly -- if SnapVanish had private state, it would stamp "invisible"
-- as the base and the spot flicker-in would restore INVISIBLE forever.
-- Sharing FlickerTokens/FlickerOriginals gives that supersede invariant
-- for free. Rejected: adding a snap flag to Flicker itself (user:
-- "flicker should just stay flicker and nothing else"), and an inline
-- snap in init.lua (cannot see Flicker's state, recreates the lockout).
-- Face safety: also stamps Decal/Texture (the documented face-fix
-- design) -- harmless if faces were never the issue, catastrophic if
-- they were. Signature matches Flicker's public wrapper: SnapVanish(model,
-- holdSeconds) -> task.spawns internally.
local function SnapVanishImpl(model: Model, holdSeconds: number)
	-- Supersede: same token bump + restore as FlickerImpl
	local token = (FlickerTokens[model] or 0) + 1
	FlickerTokens[model] = token
	local oldTweens = FlickerTweens[model]
	if oldTweens then
		for _, tw in oldTweens do
			tw:Cancel()
		end
		FlickerTweens[model] = nil
	end
	local oldOriginals = FlickerOriginals[model]
	if oldOriginals then
		for part, trans in oldOriginals do
			if part.Parent then
				part.Transparency = trans
			end
		end
		FlickerOriginals[model] = nil
	end

	-- BaseParts AND surface textures (Decal/Texture) -- same set as
	-- FlickerImpl so a superseding flicker restores the true base.
	local parts: { BasePart | Decal | Texture } = {}
	local originals: { [BasePart | Decal | Texture]: number } = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") or d:IsA("Decal") or d:IsA("Texture") then
			table.insert(parts, d)
			originals[d] = d.Transparency
		end
	end
	if #parts == 0 then
		FlickerTokens[model] = nil
		return
	end
	FlickerOriginals[model] = originals

	local tweens: { Tween } = {}
	FlickerTweens[model] = tweens

	local function owned(): boolean
		return FlickerTokens[model] == token and FlickerOriginals[model] == originals
	end

	-- INSTANT vanish: set Transparency = 1 on everything THIS FRAME
	-- (no tween, no wait). This is the "snap trans to 1".
	for _, part in ipairs(parts) do
		if part.Parent then
			part.Transparency = 1
		end
	end

	-- HOLD invisible for the travel window
	if holdSeconds > 0 then
		task.wait(holdSeconds)
	end
	if not owned() then
		return
	end

	-- FADE IN: one smooth tween over ~0.125s (matching the old fade-in
	-- half-pulse) back to original transparencies. Quad Out fronts the
	-- return so the reappear reads snappy.
	local fadeDur = 0.125
	local fadeInfo = TweenInfo.new(fadeDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, part in ipairs(parts) do
		if part.Parent then
			local tw = TS:Create(part, fadeInfo, { Transparency = originals[part] })
			tw:Play()
			table.insert(tweens, tw)
		end
	end
	-- Wait for the fade tweens to finish
	task.wait(fadeDur)

	if not owned() then
		return
	end

	-- Exact restore (the last tween already lands on it -- belt and braces)
	-- and release the model's slot so the next flicker starts clean.
	for _, part in ipairs(parts) do
		if part.Parent then
			part.Transparency = originals[part]
		end
	end
	FlickerTokens[model] = nil
	FlickerTweens[model] = nil
	FlickerOriginals[model] = nil
end

function module.SnapVanish(model: Model?, holdSeconds: number?)
	if not model then
		return
	end
	task.spawn(SnapVanishImpl, model, holdSeconds or 0)
end

-- Public entry: spawn so CombatVFXHandler's serial OnClientEvent thread
-- never yields for the flicker's full duration (a blocking handler queues
-- every other VFX event behind it). Overlapping calls on the same model
-- are resolved by the token/supersede guard inside FlickerImpl.
-- holdInvisible (4th arg, optional) runs the Astral dodge sequence:
-- flicker out -> hold invisible -> flicker in, all under one token.
function module.Flicker(model: Model?, pulses: number?, duration: number?, holdInvisible: number?)
	if not model then
		return
	end
	task.spawn(FlickerImpl, model, pulses, duration, holdInvisible)
end

-- Run the function.

return module
