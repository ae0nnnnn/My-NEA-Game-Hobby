-- Dive - the airborne forward-then-tips-down stance.
--
-- Split out of Dodge.lua (2026-10-19). A dive and a dash are unrelated
-- mechanics that were sharing one state table (InfoTable.Dodge) and one flag
-- (IsActing.Dodging), which made the double jump's dive-cancel depend on the
-- entanglement. They now own:
--   InfoTable.Dive  - Dir / Speed / Stop / _CurveConn
--   IsActing.Diving - "a dive is live"
-- The speed BASIS is still shared (a dive is priced off the same air-dodge
-- speed via Dodge.CalculateDodgeSpeed), but the state is not.

local Dive = {}
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local RSModules = RS.Modules
local ClientTypes = require(RSModules.ClientTypes)
local FlowManager = require(RSModules.Movement.Ultils.Flow)
local MovementData = require(RSModules.Movement.Data)
local Sprinting = require(RSModules.Movement.Mechnanics.Sprinting)
local SpeedMods = require(RSModules.Movement.Ultils.Speed)
local CameraLocks = require(RSModules.Movement.Ultils.CameraLocks)
local Dodge = require(RSModules.Movement.Mechnanics.Dodge)

local WeaponAnims = RS.Animations.Weapons

local VFXFolder = workspace:WaitForChild("VFX")
local NPCFolder = workspace:WaitForChild("NPC")
local CharactersFolder = workspace:WaitForChild("Characters")

local DiveCoolDowns = {}

-- Camera read fresh at use-time: the CurrentCamera reference can swap (respawn,
-- cutscene, etc.), so capturing it at require-time is a footgun.
local function GetCamera()
	return workspace.CurrentCamera or workspace:FindFirstChildWhichIsA("Camera")
end

-- Wall-contact probe (anti-fling): MaxForce-inf movers driven into a wall
-- fling on penetration resolve. Probe ahead along the commanded dir each
-- tick; head-on contact (vel into the face past the dot gate) bonk-stops
-- the mover. Grazes/parallels pass so wallrun/wallbounce can still catch.
-- Returns true when the mover should die (LV destroyed by caller).
local WALL_STOP_DOT = -0.3
local WALL_PROBE_MARGIN = 2.5
local function HitWallHeadOn(char, origin: Vector3, dir: Vector3, speed: number, dt: number): boolean
	if dir.Magnitude < 0.05 or speed <= 0 then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char, VFXFolder, NPCFolder, CharactersFolder }
	local range = speed * math.max(dt, 0.001) * 2 + WALL_PROBE_MARGIN
	local result = workspace:Raycast(origin, dir.Unit * range, params)
	if not result then
		return false
	end
	return dir.Unit:Dot(result.Normal) < WALL_STOP_DOT
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function SetIntent(char, intent)
	if not RunService:IsServer() then
		return
	end
	local SSModules = game:GetService("ServerStorage").Modules
	local IntentService = require(SSModules.Combat.IntentService)
	IntentService.SetIntent(char, nil, intent)
end

-- DIVE (E + IsInAir): accelerating forward-then-tips-down stance.
-- No time limit: the mover lives until Landed / DoubleJump (which routes
-- through CancelConflictingActions -> InfoTable.Dive.Stop) or a dead-man
-- failsafe (death / teardown). Never consumes the DoubleJump air-bonus.
function Dive.Start(MovementObj: ClientTypes.MovementObj)
	if not MovementObj or not MovementObj.char or MovementObj:IsDodgeLike() then
		return
	end

	pcall(function() MovementObj:CancelConflictingActions("Dive") end)

	local char = MovementObj.char
	local HRP = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	local isServer = RunService:IsServer()

	if DiveCoolDowns[MovementObj] and os.clock() - DiveCoolDowns[MovementObj] < MovementData.Data.DiveCooldown then
		return
	end
	if not HRP or not hum then
		return
	end
	-- Double-guard: the E resolver already gates on IsInAir, this covers
	-- server/client state races (grounded E must equip, never dive).
	if not MovementObj.States.IsInAir then
		return
	end

	if not isServer then
		local ClientHelpful = require(RSModules.ClientHelpfull)
		if ClientHelpful.CheckForAttributes(char, true, true, true, true, false, true, true, false) then
			return
		end
		-- Same 20 stamina price as a dodge, shared pool.
		if ClientHelpful.CheckStamina(char, "Dodge") then
			return
		end
	end

	-- Commit the forward line once: camera flat at entry, HRP flat fallback.
	local flatDir = Vector3.new(0, 0, 1)
	do
		local cam = GetCamera()
		if cam and cam.CFrame then
			local f = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
			if f.Magnitude > 0.05 then
				flatDir = f.Unit
			end
		end
		if flatDir == Vector3.new(0, 0, 1) then
			local hf = Vector3.new(HRP.CFrame.LookVector.X, 0, HRP.CFrame.LookVector.Z)
			if hf.Magnitude > 0.05 then
				flatDir = hf.Unit
			end
		end
	end
	local downDir = Vector3.new(0, -1, 0)

	-- Entry speed: same AGL-aware base as air dodge, boosted, plus retained
	-- incoming flat momentum along the dive line. Capped to DiveMaxSpeed so
	-- the validator has a provable ceiling.
	local walkSpeed = SpeedMods.GetMovementSpeed(char, "WalkSpeed", "Walk")
	-- LIVE FLOW (step 2, same read as Dodge): the chain bonus and momentum
	-- reach the dive; the 1.6 ceiling comes from the shared export instead of
	-- a hardcoded twin (drift guard, plan row "Dive").
	local curFlow = walkSpeed
	if MovementObj.Flow then
		local liveSpeed = select(2, FlowManager.GetFlowSpeeds(MovementObj))
		if liveSpeed > 0 then
			curFlow = liveSpeed
		end
	end
	local speedFactor = math.clamp(curFlow / math.max(1, walkSpeed), 0.85, Dodge.MAX_SPEED_FACTOR)
	local baseSpeed = Dodge.CalculateDodgeSpeed(MovementObj, true)
	if not baseSpeed then
		return
	end
	local incomingFlat = Vector3.new(HRP.AssemblyLinearVelocity.X, 0, HRP.AssemblyLinearVelocity.Z)
	local retainedMag = math.max(0, incomingFlat:Dot(flatDir)) * MovementData.Data.DodgeMomentumRetention
	local cur = math.min(
		MovementData.Data.DiveMaxSpeed,
		baseSpeed * MovementData.Data.DiveSpeedBoost * speedFactor + retainedMag
	)
	cur = math.max(cur, walkSpeed * MovementData.Data.DodgeMinCarry)

	FlowManager.OnDive(MovementObj)

	-- A previous air glide must not fight the dive mover.
	do
		local dodgeInfo = MovementObj.InfoTable.Dodge
		local oldGlide = dodgeInfo and dodgeInfo._GlideConn :: RBXScriptConnection?
		if oldGlide then
			pcall(function() (oldGlide :: RBXScriptConnection):Disconnect() end)
			dodgeInfo._GlideConn = nil
		end
	end

	MovementObj.IsActing.Diving = true
	SetIntent(char, "Dodge")
	MovementObj.InfoTable.Dive.Dir = flatDir
	MovementObj.InfoTable.Dive.Speed = cur

	if not isServer then
		MovementObj:ServerRequest("Dive", retainedMag)
	end

	local att = HRP:FindFirstChild("DiveAtt")
	if not att then
		att = Instance.new("Attachment")
		att.Parent = HRP
	end
	att.Name = "DiveAtt"

	local lv = Instance.new("LinearVelocity")
	lv.Name = "DiveForce"
	lv.Attachment0 = att
	lv.MaxForce = math.huge
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.Parent = HRP

	-- Dive always faces its fall line (not W-only like Q dash).
	-- Pose compensation: the dive anim is authored face-up, so the root
	-- carries an extra local-X pitch putting the body headfirst along dir.
	local posePitch = math.rad(MovementData.Data.DivePosePitch)
	if not isServer and hum then
		hum.AutoRotate = false
	end
	CameraLocks.SetNonRotationalLock(true)
	local align = Instance.new("AlignOrientation")
	align.Name = "DiveRotation"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = att
	align.MaxTorque = math.huge
	align.Responsiveness = 18
	align.CFrame = CFrame.lookAlong(Vector3.zero, flatDir) * CFrame.Angles(posePitch, 0, 0)
	align.Parent = HRP

	-- Per-weapon Dive anim: RS.Animations.Weapons.<Weapon>.Movement.Dive.
	local CurrentWeapon = char:GetAttribute("CurrentWeapon") or "BareFists"
	local animObj = WeaponAnims[CurrentWeapon].Movement.Dive
	local DiveAnim = nil
	if animObj then
		local animator = hum:FindFirstChildOfClass("Animator")
		if animator then
			local okLoad, track = pcall(function()
				return animator:LoadAnimation(animObj)
			end)
			if okLoad and track then
				DiveAnim = track
			end
		end
	end
	if DiveAnim then
		pcall(function()
			(DiveAnim :: AnimationTrack):Play(0.1)
		end)
	end

	local entryBias = MovementData.Data.DiveEntryBias
	local endBias = MovementData.Data.DiveEndBias
	local arcTime = math.max(0.05, MovementData.Data.DiveArcTime)
	local accel = MovementData.Data.DiveAccel
	local maxSpeed = MovementData.Data.DiveMaxSpeed
	local t = 0

	local conn: RBXScriptConnection? = nil
	local diedConn: RBXScriptConnection? = nil
	local stopped = false

	local function Stop()
		if stopped then
			return
		end
		stopped = true
		if conn then
			pcall(function()
				(conn :: RBXScriptConnection):Disconnect()
			end)
			conn = nil
		end
		if diedConn then
			pcall(function()
				(diedConn :: RBXScriptConnection):Disconnect()
			end)
			diedConn = nil
		end
		MovementObj.InfoTable.Dive._CurveConn = nil
		MovementObj.InfoTable.Dive.Speed = 0
		if DiveAnim then
			pcall(function()
				(DiveAnim :: AnimationTrack):Stop()
			end)
			pcall(function()
				(DiveAnim :: AnimationTrack):Destroy()
			end)
			DiveAnim = nil
		end
		CameraLocks.SetNonRotationalLock(false)
		if lv then
			pcall(function()
				lv:Destroy()
			end)
		end
		if align then
			pcall(function()
				align:Destroy()
			end)
		end

		MovementObj.IsActing.Diving = false
		SetIntent(char, "None")

		FlowManager.OnDodgeEnd(MovementObj, function()
			if isServer then
				return
			end
			if MovementObj.IsActing.IsEXSprinting then
				MovementObj.IsActing.IsSprinting = false
				Sprinting.NormalToggle(MovementObj)
				MovementObj.IsActing.IsEXSprinting = false
				Sprinting.ExToggle(MovementObj)
			else
				MovementObj.IsActing.IsSprinting = false
				Sprinting.NormalToggle(MovementObj)
			end
		end)

		if not isServer then
			local infoTable = { Action = "Dive" }
			MovementObj:BarTweenStop(infoTable)
		end
		DiveCoolDowns[MovementObj] = os.clock()
	end

	MovementObj.InfoTable.Dive.Stop = Stop

	-- Dead-man failsafe: orphaned dive LV on a dead char is a fling bug.
	diedConn = hum.Died:Connect(function()
		Stop()
	end)

	conn = RunService.Heartbeat:Connect(function(dt)
		if stopped then
			return
		end
		if not lv or not (lv :: LinearVelocity).Parent or not char.Parent then
			Stop()
			return
		end
		t += dt
		local u = math.clamp(t / arcTime, 0, 1)
		-- easeInQuad: slow tip at first (leap read), commits late.
		local k = lerp(entryBias, endBias, u * u)
		local dir = (flatDir * (1 - k) + downDir * k).Unit
		cur = math.min(maxSpeed, cur + accel * dt)
		MovementObj.InfoTable.Dive.Speed = cur
		-- Anti-fling: head-on wall contact kills the mover only. Stance,
		-- align, and anim survive until Landed per design.
		if HitWallHeadOn(char, HRP.Position, dir, cur, dt) then
			pcall(function()
				(lv :: LinearVelocity):Destroy()
			end)
			if conn then
				pcall(function()
					(conn :: RBXScriptConnection):Disconnect()
				end)
				conn = nil
			end
			MovementObj.InfoTable.Dive._CurveConn = nil
			return
		end
		local diveMover = lv :: LinearVelocity
		diveMover.VectorVelocity = dir * cur
		-- Landing brake: at dive speeds Landed fires AFTER penetration and
		-- the solver ejects (the fling) - post-touchdown zeroing can't undo
		-- it. When the floor is close, clamp descent to a solver-safe sink
		-- rate; stance still ends at Landed via the normal hook.
		do
			local velocityNow: Vector3 = diveMover.VectorVelocity
			local downSpeed = math.max(0, -velocityNow.Y)
			if downSpeed > 0 then
				local brakeParams = RaycastParams.new()
				brakeParams.FilterDescendantsInstances = { char }
				brakeParams.FilterType = Enum.RaycastFilterType.Exclude
				-- Posture + velocity landing system: the align holds headfirst
				-- pitch all the way into contact, so the head strikes first
				-- and the humanoid trips (physics ragdoll, nowhere to go).
				-- Single 12-stud scan, two zones: level out early (feet-down
				-- landing posture), clamp descent late (solver-safe sink).
				-- Stance still ends at Landed via the normal hook.
				local brakeLength = 12
				local floorHit = workspace:Raycast(
					HRP.Position,
					Vector3.new(0, -1, 0) * brakeLength,
					brakeParams
				)
				if floorHit then
					-- Feet-down: upright facing on the committed flat line,
					-- headfirst pitch dropped so the head can't strike first.
					if align and (align :: AlignOrientation).Parent then
						pcall(function()
							local levelAlign = align :: AlignOrientation
							-- Stiffened: ~0.08s to level at full-send depths.
							levelAlign.Responsiveness = 60
							levelAlign.CFrame = CFrame.lookAlong(Vector3.zero, flatDir)
						end)
					end
					if floorHit.Distance < 4 then
						diveMover.VectorVelocity =
							Vector3.new(velocityNow.X, math.max(velocityNow.Y, -12), velocityNow.Z)
					end
					return
				end
			end
		end
		if align and (align :: AlignOrientation).Parent then
			pcall(function()
				(align :: AlignOrientation).CFrame =
					CFrame.lookAlong(Vector3.zero, dir) * CFrame.Angles(posePitch, 0, 0)
			end)
		end
		if DiveAnim then
			pcall(function()
				(DiveAnim :: AnimationTrack):AdjustSpeed(0.9 + 0.5 * (cur / maxSpeed))
			end)
		end
	end)
	MovementObj.InfoTable.Dive._CurveConn = conn

	if not isServer then
		local infoTable = { Action = "Dive" }
		MovementObj:BarTween(infoTable)
	end
end

return Dive
