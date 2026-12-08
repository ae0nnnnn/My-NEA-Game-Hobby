-- GroundBounce - the M1 landing bounce.
--
-- Inside the stamped JustLandedWindow with a weapon out and enough entry
-- speed, M1 converts the fall into a forward+up burst priced off the honest
-- pre-touchdown entry velocity (the airborne Heartbeat sampler in
-- Animate.client.lua), not the post-contact velocity a single Landed-frame
-- read would give (already redirected by the physics resolve).

local GroundBounce = {}
local Debris = game:GetService("Debris")
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules

local ClientTypes = require(RSModules.ClientTypes)
local FlowManager = require(RSModules.Movement.Ultils.Flow)
local MovementData = require(RSModules.Movement.Data)

local WeaponAnimations = RS.Animations.Weapons

local BounceAnims = {}

-- Airborne wind-up tracks (TryGroundBounce): one per movement object,
-- restarted on every airborne M1 press. Cosmetic only -- conversion always
-- runs off the LastM1PressTime stamp math, never off "is the anim playing".
local AttemptAnims = {}

local function GetCamera()
	return workspace.CurrentCamera or workspace:FindFirstChildWhichIsA("Camera")
end

function GroundBounce.InWindow(MovementObj: ClientTypes.MovementObj): boolean
	if not MovementObj or not MovementObj.States then
		return false
	end
	local stampedAt = MovementObj.States.JustLandedAt
	if not stampedAt then
		return false
	end
	
	return (os.clock() - stampedAt) <= MovementData.Data.GroundBounceLandingWindow
end

-- MISS TELEGRAPH (Data.GroundBounceDebug): Start's early-returns are silent
-- for the buffered path (Animate's task.defer bypasses the Keybinds
-- telegraph), so a dead bounce used to read as "nothing happens". Warn on
-- every block with its reason; flip the flag off for release.
local function debugBlock(reason: string)
	if MovementData.Data.GroundBounceDebug then
		warn(string.format("[GroundBounce] blocked: %s", reason))
	end
end

-- Non-fatal notice (e.g. a missing anim asset: the boost still fires).
local function debugNote(reason: string)
	if MovementData.Data.GroundBounceDebug then
		warn(string.format("[GroundBounce] %s", reason))
	end
end

-- AIR ATTEMPT (parry-style tell): Keybinds calls this on an airborne M1 so
-- the player sees TryGroundBounce wind up for the length of the input
-- window before the landing resolves. Guarded like the landed track --
-- a missing asset only warns (GroundBounceDebug), never blocks the press
-- or the stamp that actually converts the bounce.
function GroundBounce.PlayAttempt(MovementObj: ClientTypes.MovementObj)
	if not MovementObj or not MovementObj.char then
		return
	end
	local char = MovementObj.char
	local CurrentWeapon = char:GetAttribute("CurrentWeapon")
	if not CurrentWeapon then
		return -- no weapon = no bounce possible; no wind-up either
	end
	local Hum = char:FindFirstChildOfClass("Humanoid")
	if not Hum then
		return
	end

	local track = AttemptAnims[MovementObj]
	if not track then
		local weaponFolder = WeaponAnimations[CurrentWeapon]
		local animObj = weaponFolder and weaponFolder.Movement and weaponFolder.Movement.TryGroundBounce :: Animation?
		if not animObj then
			debugNote(string.format(
				"no TryGroundBounce anim under %s.Movement (wind-up skipped; bounce unaffected)",
				tostring(CurrentWeapon)
			))
			return
		end
		local okLoad, loaded = pcall(function()
			return Hum.Animator:LoadAnimation(animObj)
		end)
		if not okLoad or not loaded then
			debugNote("TryGroundBounce load failed (bounce unaffected): " .. tostring(loaded))
			return
		end
		track = loaded
		AttemptAnims[MovementObj] = track
	end

	-- Restart from frame 1 so a fresh press always shows the wind-up.
	pcall(function()
		track:Stop(0)
		track:Play(0.05)
	end)

	-- Safety stop: the asset should be GroundBounceInputWindow long; a stale
	-- wind-up must never outlive the window that gave it meaning.
	local window = MovementData.Data.GroundBounceInputWindow
	task.delay(window + 0.05, function()
		if AttemptAnims[MovementObj] == track and track.IsPlaying then
			pcall(function() track:Stop(0.1) end)
		end
	end)
end

-- Transition helper: the wind-up dies the moment the real bounce takes the
-- rig (Start), so TryGroundBounce -> GroundBounceLanded reads as one move.
function GroundBounce.StopAttempt(MovementObj: ClientTypes.MovementObj)
	local track = AttemptAnims[MovementObj]
	if track then
		pcall(function() track:Stop(0.05) end)
	end
end

function GroundBounce.Start(MovementObj: ClientTypes.MovementObj)
	if not MovementObj or not MovementObj.char then
		return
	end

	-- WHIFF COOLDOWN (Data.GroundBounceMissCooldown, 0.2s): a failed attempt
	-- locks the bounce out so mashing M1 through a landing cannot re-roll the
	-- window. The stamp lives in `block` below (every genuine miss); this
	-- gate calls debugBlock directly, so a cooldown block never refreshes
	-- its own lockout -- mash long enough and the lock still expires 0.2s
	-- after the last REAL miss.
	local cooldownUntil = MovementObj.States.GroundBounceCooldownUntil or 0
	local now = os.clock()
	if now < cooldownUntil then
		debugBlock(string.format("cooldown after miss (%.2fs left)", cooldownUntil - now))
		return
	end

	-- Every gate below is a WHIFF: telegraph it (GroundBounceDebug) and
	-- stamp the cooldown -- gameplay, not debug, so the stamp runs even
	-- with the flag off.
	local function block(reason: string)
		debugBlock(reason)
		MovementObj.States.GroundBounceCooldownUntil = os.clock() + MovementData.Data.GroundBounceMissCooldown
	end

	if MovementObj.IsActing.GroundBouncing then
		block("already acting")
		return
	end
	if not MovementObj.States.IsGrounded then
		block("not grounded")
		return
	end

	if not GroundBounce.InWindow(MovementObj) then
		block("outside landing window")
		return
	end

	local char = MovementObj.char
	local CurrentWeapon = char:GetAttribute("CurrentWeapon")
	if not CurrentWeapon then
		block("no weapon equipped")
		return
	end

	local fallSpeed = MovementObj.States.LastFallSpeed or 0
	if fallSpeed < MovementData.Data.GroundBounceFallThreshold then
		block(string.format(
			"fall %.0f < threshold %.0f",
			fallSpeed,
			MovementData.Data.GroundBounceFallThreshold
		))
		return
	end

	pcall(function() MovementObj:CancelConflictingActions("GroundBounce") end)

	local Hum = char:FindFirstChildOfClass("Humanoid")
	local HRP = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not Hum or not HRP then
		block("no Humanoid/HRP")
		return
	end

	local D = MovementData.Data
	local info = MovementObj.InfoTable.GroundBounce
	if not info then
		block("no InfoTable entry")
		return
	end


	FlowManager.OnMechanicJump(MovementObj, "GroundBounce")
	MovementObj:ServerRequest("GroundBounce")

	MovementObj.IsActing.GroundBouncing = true

	-- Per-weapon LANDED anim: RS.Animations.Weapons.<Weapon>.Movement.GroundBounceLanded
	-- (renamed from .GroundBounce when the TryGroundBounce wind-up was added).
	-- GUARDED (house pattern: Dive/DoubleJump): the old unguarded LoadAnimation
	-- threw when the asset was missing, and it sits BEFORE the LinearVelocity
	-- below -- a missing anim killed the entire boost, not just the cosmetic.
	-- Cosmetics must never gate gameplay.
	GroundBounce.StopAttempt(MovementObj) -- wind-up -> slam reads as one move
	local weaponFolder = WeaponAnimations[CurrentWeapon]
	local animObj = weaponFolder and weaponFolder.Movement and weaponFolder.Movement.GroundBounceLanded :: Animation?
	if animObj then
		local okLoad, track = pcall(function()
			return Hum.Animator:LoadAnimation(animObj)
		end)
		if okLoad and track then
			BounceAnims[MovementObj] = track
			pcall(function() (track :: AnimationTrack):Play() end)
		else
			debugNote("anim load failed (boost still fires): " .. tostring(track))
		end
	else
		debugNote(string.format(
			"no GroundBounceLanded anim under %s.Movement (boost still fires)",
			tostring(CurrentWeapon)
		))
	end

	


	local camFlat = Vector3.zero
	local cam = GetCamera()
	if cam then
		local camLook = cam.CFrame.LookVector
		camFlat = Vector3.new(camLook.X, 0, camLook.Z)
		if camFlat.Magnitude > 0.1 then
			camFlat = camFlat.Unit
		else
			-- // Fallback: use HRP's  Look Vector
			local hrpVel = HRP.CFrame.LookVector
			camFlat = Vector3.new(hrpVel.X, 0, hrpVel.Z)
			if camFlat.Magnitude > 0.1 then
				camFlat = camFlat.Unit
			else
				camFlat = Vector3.zero
			end
		end
	end


	local up = Vector3.new(0, 1, 0)
	-- BASE + FALL (2026-11-04, bases raised 2026-11-05, forward rebalanced
	-- 2026-11-14): the burst carries its own floor -- BaseSpeed forward,
	-- BaseLift vertical -- so even a threshold-level fall goes somewhere.
	-- Fall speed stacks ON TOP as the "harder fall = bigger burst" reward;
	-- momentum multiplies after; SpeedCap clamps last (with the default
	-- factors everything saturates the cap around fall ~90 -- raise
	-- SpeedCap if fall should keep mattering beyond that).
	local boost = camFlat * (D.GroundBounceBaseSpeed + fallSpeed * D.GroundBounceForwardFactor)
		+ up * (D.GroundBounceBaseLift + fallSpeed * D.GroundBounceUpFactor)

	-- MOMENTUM SCALING: full flow multiplies the whole burst by
	-- (1 + GroundBounceMomentumFactor), zero flow leaves it at exactly 1.0.
	-- There is deliberately NO damping/repeat penalty -- a player chaining
	-- landings keeps their momentum (decay is Flow's job, not ours), so a
	-- skilled chain is rewarded, never taxed. Fall speed already scales the
	-- base vector above; this stacks the Flow bar on top of it.
	local flow = MovementObj.Flow
	local momentumMult = 1.0
	if flow and (flow.MaxMomentum or 0) > 0 then
		momentumMult = 1.0
			+ math.clamp((flow.Momentum or 0) / flow.MaxMomentum, 0, 1) * D.GroundBounceMomentumFactor
	end
	boost = boost * momentumMult

	local boostMag = boost.Magnitude
	
	if boostMag > D.GroundBounceSpeedCap then
		boost = boost.Unit * D.GroundBounceSpeedCap
	end

	local attachment = HRP:FindFirstChild("RootAttachment")
	if not attachment then
		local newAttachment = Instance.new("Attachment")
		newAttachment.Parent = HRP
		attachment = newAttachment
	end

	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = attachment
	lv.MaxForce = math.huge
	lv.VectorVelocity = boost
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.Parent = HRP
	info._LV = lv

	task.delay(D.GroundBounceDuration, function()
		if info._LV == lv then
			GroundBounce.Stop(MovementObj)
		end
	end)

	Debris:AddItem(lv, D.GroundBounceDuration + 0.1)

	if MovementData.Data.GroundBounceDebug then
		print(string.format(
			"[GroundBounce] fired (fall %.0f, momentum %.0f/%.0f, mult %.2fx)",
			fallSpeed,
			flow and flow.Momentum or 0,
			flow and flow.MaxMomentum or 0,
			momentumMult
		))
		-- END-TO-END TRACE: the boost is client-predicted, but fall-damage
		-- immunity comes from the SERVER arming GroundBouncing (attribute
		-- replication). If it never comes back within 250ms, the server
		-- branch was blocked or the remote went nowhere -- and fall damage
		-- WILL land at +GroundBounceLandingWindow. This is the single check
		-- that answers "did the bounce fully go through?".
		task.delay(0.25, function()
			if char.Parent and char:GetAttribute("GroundBouncing") ~= true then
				warn(string.format(
					"[GroundBounce] SERVER ACK MISSING for %s -- GroundBouncing never armed; fall damage will land",
					char.Name
				))
			end
		end)
	end
end

function GroundBounce.Stop(MovementObj: ClientTypes.MovementObj)
	if not MovementObj or not MovementObj.InfoTable then
		return
	end

	local info = MovementObj.InfoTable.GroundBounce
	if not info then
		return
	end

	local lv = info._LV
	info._LV = nil
	if lv then
		pcall(function() lv:Destroy() end)
	end

	-- Guarded: if the anim never loaded (see Start), an unguarded :Stop()
	-- threw HERE -- before IsActing cleared -- stranding the bounce as
	-- permanently active. Cleanup order is load-bearing: mover first, flag last.
	local track = BounceAnims[MovementObj]
	BounceAnims[MovementObj] = nil
	if track then
		pcall(function() (track :: AnimationTrack):Stop() end)
	end
	-- Reset Stop to a no-op so a double-cancel is harmless (matches the
	-- tryStop contract in CancelConflictingActions).
	info.Stop = function() end
	MovementObj.IsActing.GroundBouncing = false
end

return GroundBounce
