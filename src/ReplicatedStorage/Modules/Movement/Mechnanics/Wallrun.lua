local Wallrun = {}
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local RSModules = RS.Modules

local Cast = require(RSModules.Cast)
local ClientTypes = require(RSModules.ClientTypes)
local FlowManager = require(RSModules.Movement.Ultils.Flow)
local Sprinting = require(RSModules.Movement.Mechnanics.Sprinting)
local MovementData = require(RSModules.Movement.Data)
local SpeedMods = require(RSModules.Movement.Ultils.Speed)
local CameraLocks = require(RSModules.Movement.Ultils.CameraLocks)

local WeaponAnimations = RS.Animations.Weapons

local function easeOutCubic(t: number): number
	local omt = 1 - t
	return 1 - omt * omt * omt
end

local function wjLerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Anti-fling (mirrors Dodge HitWallHeadOn): head-on wall contact bonk-stops
-- the jump mover; the Wallhop anim has no stop handle and finishes naturally.
-- Grazes/parallels pass so a side approach can still start a wallrun.
local JUMP_WALL_STOP_DOT = -0.3
local JUMP_WALL_PROBE_MARGIN = 2.5

local VFXFolder = workspace:WaitForChild("VFX")
local NPCFolder = workspace:WaitForChild("NPC")
local CharactersFolder = workspace:WaitForChild("Characters")

local WallrunCooldowns = {}

local AnimationCache = setmetatable({}, { __mode = "k" })

-- Helper function to fetch or cache animation tracks safely
-- Rotate a vector around the Y axis (radians). Used by the corner-wrap fan probe.
local function rotateY(vec: Vector3, radians: number): Vector3
	local cos = math.cos(radians)
	local sin = math.sin(radians)
	return Vector3.new(vec.X * cos + vec.Z * sin, vec.Y, -vec.X * sin + vec.Z * cos)
end

-- Forward offsets (studs) scanned to locate where the current wall ends before a corner
local CORNER_SCAN_STEPS = { 1, 2, 3, 4, 5, 6, 8, 10 }

-- Cooldown for the wall bounce (held-space approach), so a held key cannot
-- machine-gun off the same wall.
local bounceCooldown = 0

-- TEMP DIAGNOSTIC: the bounce reports where it stops, so a bounce that never
-- fires says which test rejected it.
local bounceDebugAt = 0
local function bounceDebug(reason: string, now: number, camLook: Vector3, flatVel: Vector3)
	if now - bounceDebugAt < 0.5 then
		return
	end
	bounceDebugAt = now
	print(string.format(
		"[Bounce] %s | camLook=(%.2f,%.2f) flatVel=(%.2f,%.2f) spd=%.1f",
		reason,
		camLook.X,
		camLook.Z,
		flatVel.X,
		flatVel.Z,
		flatVel.Magnitude
	))
end

local function flatVelForDebug(HRP: BasePart): Vector3
	return Vector3.new(HRP.AssemblyLinearVelocity.X, 0, HRP.AssemblyLinearVelocity.Z)
end

-- Intersection of two VERTICAL planes, in the XZ plane: the point where two
-- walls meet (the corner). Each plane is given by a point on it and its
-- horizontal normal. Returns nil when the planes are parallel.
local function intersectPlanesXZ(
	p0: Vector3,
	n0: Vector3,
	p1: Vector3,
	n1: Vector3
): Vector3?
	local det = n0.X * n1.Z - n0.Z * n1.X
	if math.abs(det) < 1e-4 then
		return nil
	end
	local b0 = n0.X * p0.X + n0.Z * p0.Z
	local b1 = n1.X * p1.X + n1.Z * p1.Z
	local x = (b0 * n1.Z - b1 * n0.Z) / det
	local z = (n0.X * b1 - n1.X * b0) / det
	return Vector3.new(x, p0.Y, z)
end

-- Corner-probe diagnostics. Prints one summary per wrap attempt plus a line
-- per candidate that hit, so the probe's behaviour can be read from the
-- output window instead of guessed at. Set false to silence.
local DEBUG_CORNER = false

local function GetCachedTrack(MovementObj, Hum, weapon, animType)
	if not AnimationCache[MovementObj] then
		AnimationCache[MovementObj] = {}
	end

	local cacheKey = weapon .. "_" .. animType
	if not AnimationCache[MovementObj][cacheKey] then
		local animAsset = WeaponAnimations[weapon].Movement[animType]
		AnimationCache[MovementObj][cacheKey] = Hum.Animator:LoadAnimation(animAsset)
	end

	return AnimationCache[MovementObj][cacheKey]
end

local function WallChecker(char)
	local HRP: BasePart = char.HumanoidRootPart
	if not HRP then
		return
	end

	local range = MovementData.Data.WallRunCheckRange
	local leniency = MovementData.Data.WallRunFacingLeniency
	local filter = { char, VFXFolder, NPCFolder, CharactersFolder }

	-- The detection frame follows the CAMERA, not the rig. Under the
	-- non-rotational shiftlock the rig no longer yaws with the camera, so a
	-- detection built on the rig's facing stopped matching where the player
	-- is aiming - and "stick to the wall I am running at" is an aim, not a
	-- torso direction. Falls back to the rig's facing if there is no camera.
	local lookVector = Vector3.zero
	local rightVector = Vector3.zero
	local cam = workspace.CurrentCamera
	if cam then
		local flatLook = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
		local flatRight = Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z)
		if flatLook.Magnitude > 0.01 and flatRight.Magnitude > 0.01 then
			lookVector = flatLook.Unit
			rightVector = flatRight.Unit
		end
	end
	if lookVector.Magnitude < 0.01 then
		lookVector = Vector3.new(HRP.CFrame.LookVector.X, 0, HRP.CFrame.LookVector.Z)
		if lookVector.Magnitude > 0.01 then
			lookVector = lookVector.Unit
		end
		rightVector = lookVector:Cross(Vector3.new(0, 1, 0)).Unit
	end

	local function CastDir(origin, direction)
		return Cast.Ray({
			Origin = origin,
			Direction = direction,
			Range = range,
			FilterList = filter,
		})
	end

	local forwardClearance = CastDir(HRP.Position, lookVector)
	local forwardPush = forwardClearance and math.min(range * 0.5, forwardClearance.Distance * 0.5) or range * 0.5
	local forwardOrigin = HRP.Position + lookVector * forwardPush

	-- Perpendicular side rays: exact facing, highest priority.
	local LeftResult = CastDir(HRP.Position, -rightVector)
	local RightResult = CastDir(HRP.Position, rightVector)

	if LeftResult and math.abs(LeftResult.Normal.Y) < 0.2 then
		return LeftResult, -1
	elseif RightResult and math.abs(RightResult.Normal.Y) < 0.2 then
		return RightResult, 1
	end

	-- Gentle facing leniency: forward-leaning diagonal per side, so the player
	-- can stick slightly before being fully perpendicular to the wall.
	local LeftLean = CastDir(forwardOrigin, (-rightVector + lookVector * leniency).Unit)
	local RightLean = CastDir(forwardOrigin, (rightVector + lookVector * leniency).Unit)

	local facingMax = MovementData.Data.WallRunFacingMax

	if LeftLean and math.abs(LeftLean.Normal.Y) < 0.2 and math.abs(lookVector:Dot(LeftLean.Normal)) < facingMax then
		return LeftLean, -1
	elseif
		RightLean
		and math.abs(RightLean.Normal.Y) < 0.2
		and math.abs(lookVector:Dot(RightLean.Normal)) < facingMax
	then
		return RightLean, 1
	end

	return nil
end

local function StartWallRun(MovementObj: ClientTypes.MovementObj, hit: RaycastResult, side)
	if not MovementObj or not MovementObj.char or not MovementObj.identifer then
		return
	end
	-- Opt A: ignore re-trigger while already wallrunning — don't nuke the active movers
	if MovementObj.IsActing.WallRunning then
		return
	end
	-- Kill any lingering jump-tail mover so wallrun never stacks on it
	do
		local prevConn = MovementObj.InfoTable.Wallrun._JumpConn :: RBXScriptConnection?
		if prevConn then
			pcall(function()
				prevConn:Disconnect()
			end)
			MovementObj.InfoTable.Wallrun._JumpConn = nil
		end
		local prevLV = MovementObj.InfoTable.Wallrun._JumpLV :: LinearVelocity?
		if prevLV and prevLV.Parent then
			pcall(function()
				prevLV:Destroy()
			end)
		end
		MovementObj.InfoTable.Wallrun._JumpLV = nil
	end
	pcall(function()
		MovementObj:CancelConflictingActions("WallRunStart")
	end)

	local char = MovementObj.char
	local CurrentWeapon = char:GetAttribute("CurrentWeapon")
	local Hum = char.Humanoid
	local HRP: Part = char.HumanoidRootPart
	local WallrunSpeed = SpeedMods.GetMovementSpeed(char, "WallRunSpeed", "WallRun")

	if not Hum or not HRP then
		return
	end

	if MovementObj.IsActing.IsSprinting then
		WallrunSpeed = SpeedMods.GetMovementSpeed(char, "WallRunSprintSpeed", "WallRun")
	elseif MovementObj.IsActing.IsEXSprinting then
		WallrunSpeed = SpeedMods.GetMovementSpeed(char, "WallRunExSprintSpeed", "WallRun")
	end

	local Sprintflag = MovementObj.IsActing.IsSprinting or MovementObj.IsActing.IsEXSprinting
	local finalespeed = FlowManager.OnWallRunStart(MovementObj, WallrunSpeed, Sprintflag)

	WallrunSpeed = finalespeed
	-- The entry speed the loop normalizes the flow's live speed against
	-- (WallrunSpeed itself keeps absorbing corner carry below).
	local entrySpeed = finalespeed

	local conn

	local Normal = hit.Normal.Unit

	local R_anim = GetCachedTrack(MovementObj, Hum, CurrentWeapon, "WallrunR")
	local L_anim = GetCachedTrack(MovementObj, Hum, CurrentWeapon, "WallrunL")

	if AnimationCache[MovementObj] then
		local hopR = AnimationCache[MovementObj][CurrentWeapon .. "_WallhopR"]
		local hopL = AnimationCache[MovementObj][CurrentWeapon .. "_WallhopL"]

		if hopR and hopR.IsPlaying then
			hopR:Stop(0.15)
		end
		if hopL and hopL.IsPlaying then
			hopL:Stop(0.15)
		end
	end

	if math.abs(Normal.Y) > 0.2 then
		warn("[Wallrun Module] = Normal Y failed to be in range")
	end

	local WallDir = Normal:Cross(Vector3.new(0, 1, 0)).Unit

	-- Which way along the wall is the run heading? Reference the player's AIM
	-- (the camera, falling back to the rig), not the velocity: on the jump arc
	-- the velocity is mostly vertical and the run's own velocity blends in the
	-- carried entry momentum, so the dot product with it is unreliable here
	-- and can flip the run the wrong way along the wall.
	local initRef: Vector3? = nil
	local initCam = workspace.CurrentCamera
	if initCam then
		local flat = Vector3.new(initCam.CFrame.LookVector.X, 0, initCam.CFrame.LookVector.Z)
		if flat.Magnitude > 0.01 then
			initRef = flat.Unit
		end
	end
	if not initRef then
		local flat = Vector3.new(HRP.CFrame.LookVector.X, 0, HRP.CFrame.LookVector.Z)
		if flat.Magnitude > 0.01 then
			initRef = flat.Unit
		end
	end
	if initRef and initRef:Dot(WallDir) < 0 then
		WallDir = -WallDir
	end

	local entryvel = HRP.AssemblyLinearVelocity
	MovementObj.InfoTable.Wallrun.Side = side

	local playerFlag = MovementObj.identifer
	if playerFlag:IsA("Player") then
		local infotable = {
			Action = "Wallrun",
		}

		MovementObj:BarTween(infotable)
	end

	char:SetAttribute("IsWallRunning", true) -- for server to tell clients
	MovementObj.IsActing.WallRunning = true -- for the client to know they are wallrunning

	if not RunService:IsServer() then
		MovementObj:ServerRequest("WallRunStart")
		CameraLocks.SetNonRotationalLock(true)
	end

	if MovementObj.InfoTable.DoubleJump then
		MovementObj.InfoTable.DoubleJump.Used = 0
	end

	local Att = HRP:FindFirstChild("WallRunAttachment")

	if not Att then
		Att = Instance.new("Attachment")
		Att.Name = "WallRunAttachment"
		Att.Parent = HRP
	end

	local vel = Instance.new("LinearVelocity")
	vel.Attachment0 = Att
	vel.RelativeTo = Enum.ActuatorRelativeTo.World
	vel.Parent = HRP
	vel.ForceLimitsEnabled = true
	vel.ForceLimitMode = Enum.ForceLimitMode.PerAxis

	local mass = HRP.AssemblyMass * 1500
	vel.MaxAxesForce = Vector3.new(mass, mass, mass)

	-- HUG: hold the run against the wall. A CFrame nudge does not work -
	-- the solver pushes a simulated character straight back out of the wall -
	-- so this is a real constraint whose target runs along the wall with the
	-- contact point. Without it the run points at a wall it is never touching
	-- (the contact ray eventually loses the wall and the run dies).

	local algin = Instance.new("AlignOrientation")
	algin.Attachment0 = Att
	algin.Mode = Enum.OrientationAlignmentMode.OneAttachment
	algin.MaxTorque = math.huge
	algin.Responsiveness = 50
	algin.Parent = HRP

	Hum.AutoRotate = false

	if side == 1 then
		R_anim:Play()
	elseif side == -1 then
		L_anim:Play()
	end

	local lastHug = hit.Distance
	-- The distance the run should HOLD off the wall: the rig's own half-width
	-- plus a small gap. It must NOT be the distance the run happened to
	-- attach from - the detection ray reaches WallRunCheckRange (4.5), so
	-- attaching to a distant wall was possible, and the run then wallran at
	-- arm's length until any geometry change pushed it past the contact
	-- range and killed it. The run has no hug constraint of its own, so this
	-- is also what keeps it ON the wall (on a curve the straight path drifts
	-- off: a tangent path lies outside a circle).
	local hugTarget = HRP.Size.X / 2 + 0.3

	-- Corner wrap state: while wrapUntil is in the future, the run is pivoting
	-- around a corner toward the wrap target and perpendicular contact is suspended
	local wrapUntil = 0
	local wrapTargetNormal: Vector3? = nil
	local wrapTargetDir: Vector3? = nil
	local wrapTargetCorner: Vector3? = nil
	local wrapSpeed: number? = nil
	-- The coyote window is armed once per loss of contact, not every frame.
	local coyotePending = false

	-- CORNER WRAP PROBE: search a fan of candidate wall directions ahead of the
	-- corner for a continuation wall. Only called on frames the run would die,
	-- so the normal path pays zero extra casts. Sets the wrap target on success.
	local function TryCornerWrap(filter: { Instance }): boolean
		local D = MovementData.Data

		-- Locate the corner: the first forward-offset contact probe that misses
		-- marks where the current wall ends
		local cornerDist: number? = nil
		local cornerEstimate = HRP.Position - Normal * lastHug
		for _, step in ipairs(CORNER_SCAN_STEPS) do
			local probe = Cast.Ray({
				Origin = HRP.Position + WallDir * step,
				Direction = -Normal,
				Range = D.WallRunContactRange,
				FilterList = filter,
			})
			if not probe then
				cornerDist = step
				break
			end
			-- The last surface we actually touched is the wall's edge, and
			-- so the best estimate of where the corner is.
			cornerEstimate = probe.Position
		end
		if not cornerDist then
			return false -- wall continues for the whole scan: not a corner
		end

		local minRad = math.rad(D.WallRunCornerMinAngle)
		local maxRad = math.rad(D.WallRunCornerMaxAngle)
		local up = Vector3.new(0, 1, 0)
		-- Where the current wall was last touched: one of the two vertical
		-- planes we intersect to find the corner.
		local contactPoint = HRP.Position - Normal * lastHug

		if DEBUG_CORNER then
			print(string.format(
				"[Wallrun] corner probe: dist=%s hug=%.2f pos=(%.1f,%.1f,%.1f) dir=(%.2f,%.2f,%.2f) nrm=(%.2f,%.2f,%.2f) spd=%.1f",
				tostring(cornerDist),
				lastHug,
				HRP.Position.X,
				HRP.Position.Y,
				HRP.Position.Z,
				WallDir.X,
				WallDir.Y,
				WallDir.Z,
				Normal.X,
				Normal.Y,
				Normal.Z,
				HRP.AssemblyLinearVelocity.Magnitude
			))
		end

		local hitCount = 0
		local sweepSteps = D.WallRunCornerFanSteps * 2
		local bestDistance: number? = nil
		local bestNormal: Vector3? = nil
		local bestDir: Vector3? = nil
		local bestCorner: Vector3? = nil
		local bestSigned = 0
		for step = 1, sweepSteps do
			-- Sweep a FULL circle from the player. Every wall-like hit is a
			-- candidate; a candidate is only accepted if its plane actually
			-- meets the CURRENT wall's plane at the corner we detected. That
			-- is a geometric test rather than a guess: a hit on the current
			-- wall is parallel to it (no intersection), and a hit on some far
			-- wall meets the plane somewhere else entirely (rejected by the
			-- distance to the corner). Nothing here predicts a wall's
			-- normal, so nothing depends on guessing which way the wall
			-- faces or which way it extends.
			local sweep = (2 * math.pi) * ((step - 1) / sweepSteps)
			local sweepDir = rotateY(WallDir, sweep)
			local sweepHit = Cast.Ray({
				Origin = HRP.Position,
				Direction = sweepDir,
				Range = D.WallRunCornerProbeRange,
				FilterList = filter,
			})
			if not sweepHit then
				continue
			end

			local hitNormal = sweepHit.Normal.Unit
			if math.abs(hitNormal.Y) >= 0.2 then
				continue -- not a wall surface (floor, ceiling, slope)
			end
			-- The surface has to FACE the ray. A thick wall's side face is
			-- still vertical, so it passes the test above - but its plane
			-- meets the current wall's plane somewhere else, and taking it
			-- is how the wrap could pick the wrong wall.
			if hitNormal:Dot(-sweepDir) < 0.3 then
				continue
			end

			hitCount += 1
			if DEBUG_CORNER then
				print(string.format(
					"   sweep %3.0f hit n=(%.2f,%.2f,%.2f) dist=%.2f inst=%s",
					math.deg(sweep),
					hitNormal.X,
					hitNormal.Y,
					hitNormal.Z,
					sweepHit.Distance,
					sweepHit.Instance and sweepHit.Instance.Name or "?"
				))
			end

			-- Where do this wall and the current wall meet?
			local corner = intersectPlanesXZ(contactPoint, Normal, sweepHit.Position, hitNormal)
			if not corner then
				continue -- parallel to the current wall
			end
			if (corner - cornerEstimate).Magnitude > D.WallRunCornerTolerance then
				continue -- meets the current wall somewhere else entirely
			end

			-- The wall's normal gives the travel AXIS, not the direction
			-- along it. The direction is away from the corner - but only if
			-- the hit is far enough from the corner to tell which way the
			-- wall extends. A hit right at the corner is a 50/50 coin flip,
			-- and taking the wrong one sends the run off in the opposite
			-- direction to the corner, so skip it.
			local axis = hitNormal:Cross(up).Unit
			local awayDot = (sweepHit.Position - corner):Dot(axis)
			if math.abs(awayDot) < 0.35 then
				continue
			end
			local newWallDir = axis
			if awayDot < 0 then
				newWallDir = -axis
			end

			local signed = math.atan2(WallDir:Cross(newWallDir).Y, WallDir:Dot(newWallDir))
			local turn = math.abs(signed)
			if turn >= minRad and turn <= maxRad then
				-- Keep the CLOSEST valid candidate rather than taking the first
				-- one the sweep happens to reach. The sweep goes all the way
				-- round, and a wall further away whose plane still passes near
				-- the corner can satisfy the same test - taking it is how the run
				-- ended up pivoting onto the wrong wall and running on air.
				if not bestDistance or sweepHit.Distance < bestDistance then
					bestDistance = sweepHit.Distance
					bestNormal = hitNormal
					bestDir = newWallDir
					bestCorner = corner
					bestSigned = signed
				end
			end
		end

		if bestNormal and bestDir and bestCorner then
			wrapTargetNormal = bestNormal
			wrapTargetDir = bestDir
			wrapTargetCorner = bestCorner
			wrapUntil = os.clock() + D.WallRunCornerWrapWindow
			if DEBUG_CORNER then
				print(string.format(
					"   WRAP OK  turn=%+.0f deg  newDir=(%.2f,%.2f,%.2f) corner=(%.1f,%.1f,%.1f) dist=%.2f",
					math.deg(bestSigned),
					bestDir.X,
					bestDir.Y,
					bestDir.Z,
					bestCorner.X,
					bestCorner.Y,
					bestCorner.Z,
					bestDistance or 0
				))
			end
			return true
		end

		if DEBUG_CORNER then
			print(string.format("[Wallrun] corner probe: %d wall hits -> NO WRAP", hitCount))
		end

		return false
	end

	local wallRunStopped = false
	-- WHY the run ended. Several paths stop it without a reason (landing, a
	-- contact that hit a non-wall, the coyote drop), and they are very
	-- different bugs, so the exit reports both.
	local stopCause: string? = nil

	local function StopWallRun(reason)
		if wallRunStopped then
			return
		end
		wallRunStopped = true
		if DEBUG_CORNER then
			-- Every exit reports itself: which path ended the run is
			-- otherwise invisible.
			print(string.format(
				"[Wallrun] STOP reason=%s cause=%s speed=%.1f hug=%.2f pos=(%.1f,%.1f,%.1f)",
				reason or "-",
				stopCause or "-",
				WallrunSpeed,
				lastHug,
				HRP.Position.X,
				HRP.Position.Y,
				HRP.Position.Z
			))
		end

		if conn then
			pcall(function()
				(conn :: RBXScriptConnection):Disconnect()
			end)
			conn = nil
		end

		-- The teardown below MUST run even when the IsActing flag was already
		-- cleared: a cancel path can clear it before calling Stop, and bailing
		-- out early left the mover, the align and the camera/lean/FOV reset
		-- behind (the sticky-camera bug). Only the one-shot side effects are
		-- gated on the run actually having been live.
		local wasRunning = MovementObj.IsActing.WallRunning
		MovementObj.IsActing.WallRunning = false
		char:SetAttribute("IsWallRunning", false)

		if wasRunning then
			WallrunCooldowns[MovementObj] = tick()

			if reason ~= "Jump" and reason ~= "Corner" then
				HRP.AssemblyLinearVelocity += Normal * MovementData.Data.WallRunEntryPush
			end
		end

		vel.Enabled = false
		algin.Enabled = false

		vel:Destroy()
		algin:Destroy()
		Att:Destroy()

		if not RunService:IsServer() then
			MovementObj:ServerRequest("WallRunEnd")
			CameraLocks.SetNonRotationalLock(false)
		end

		R_anim:Stop()
		L_anim:Stop()

		FlowManager.OnWallRunEnd(MovementObj, function()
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

		MovementObj:UpdateWalkTracks()
		MovementObj:BarTweenStop({
			Action = "Wallrun",
		})
	end

	-- Register the stop BEFORE the heartbeat starts: a cancel in the first
	-- frame(s) used to find no stop registered, skip the teardown and leave
	-- a ghost wallrun behind (the mover, the align and the camera reset).
	MovementObj.InfoTable.Wallrun.Stop = StopWallRun

	conn = RunService.Heartbeat:Connect(function(dt)
		-- Ragdoll gate: eject mid-run if ragdolled/stunned (covers both entry + active)
		if char:GetAttribute("IsRagdoll") or char:GetAttribute("Stunned") then
			StopWallRun("Ragdoll")
			return
		end

		if Hum.FloorMaterial ~= Enum.Material.Air then
			stopCause = "Landed"
			StopWallRun()
			return
		end

		local D = MovementData.Data
		local filter = { char, VFXFolder, NPCFolder, CharactersFolder }

		local check = Cast.Ray({
			Origin = HRP.Position,
			Direction = -Normal,
			Range = D.WallRunContactRange,
			FilterList = filter,
		})

		if check then
			lastHug = check.Distance
			coyotePending = false
		end

		-- Set by the corner pivot: the run has to travel at omega * radius
		-- through a corner, or it arcs off the wall.
		local speedOverride: number? = nil
		-- Set by the hug: the velocity correction that pulls the run onto the
		-- wall's surface.
		local hugVelocity = Vector3.zero

		if wrapUntil > 0 then
			-- CORNER WRAP: pivoting around a corner. Perpendicular contact is
			-- expected to be lost mid-pivot, so the contact gate is suspended and
			-- the run re-locks once the new wall is actually under us.
			local targetNormal = wrapTargetNormal
			local targetDir = wrapTargetDir
			if not targetNormal or not targetDir then
				StopWallRun("Corner")
				return
			end

			-- Re-lock onto the NEW wall. Testing along the lerping Normal
			-- re-locks onto the OLD wall - the player is still beside it at
			-- the start of the pivot - which ends the wrap before it has
			-- happened, and the run then drives off the corner a moment
			-- later and dies. Test the wall we are actually pivoting onto.
			local relock = Cast.Ray({
				Origin = HRP.Position,
				Direction = -targetNormal,
				Range = D.WallRunContactRange,
				FilterList = filter,
			})

			if
				relock
				and math.abs(relock.Normal.Y) < 0.2
				and relock.Normal:Dot(targetNormal) > 0.5
			then
				-- Hard-snap to the ACTUAL wall geometry, so the next frame's
				-- angle check never sees the lerp's residual. Left at the
				-- stopping point, that residual exceeded
				-- WallRunCurveMaxAngle and ejected the run a frame after
				-- every corner - and it broke wrapping round a pillar.
				local snapNormal = relock.Normal.Unit
				local snapAxis = snapNormal:Cross(Vector3.new(0, 1, 0)).Unit
				Normal = snapNormal
				WallDir = if snapAxis:Dot(targetDir) >= 0 then snapAxis else -snapAxis

				wrapUntil = 0
				wrapTargetNormal = nil
				wrapTargetDir = nil
				wrapTargetCorner = nil
				wrapSpeed = nil
				-- Carrying a corner costs speed, cumulatively per corner
				WallrunSpeed *= D.WallRunCornerCarry
				lastHug = relock.Distance
			elseif os.clock() >= wrapUntil then
				-- Window expired with no wall to land on: drop without the fling
				if DEBUG_CORNER then
					print("[Wallrun] wrap window expired with no relock")
				end
				StopWallRun("Corner")
				return
			else
				-- The pivot's path radius is speed / omega. If the speed is
				-- not matched to the corner's radius, the player swings AWAY
				-- from the wall on a wide arc and loses it a moment later -
				-- which is what killed the run after the wrap. Couple them:
				-- rotate at a constant rate, and travel at omega * radius so
				-- the arc IS the corner's arc.
				local cornerPoint = wrapTargetCorner
				local radius = if cornerPoint then (HRP.Position - cornerPoint).Magnitude else lastHug
				-- The corner speed is a design value (a fraction of the run's
				-- speed), NOT a side effect of the turn rate. The turn rate
				-- then follows from the geometry - speed / radius is the rate
				-- at which the path curves - so the run still traces the
				-- corner's arc instead of arcing off it.
				local targetSpeed = WallrunSpeed * D.WallRunCornerSpeedFactor
				local omega = math.min(
					D.WallRunCornerSteerRate,
					targetSpeed / math.max(radius, 0.5)
				)
				local speedAlpha = 1 - math.exp(-D.WallRunCornerSpeedRamp * dt)
				if wrapSpeed then
					wrapSpeed = wrapSpeed + (targetSpeed - wrapSpeed) * speedAlpha
				else
					wrapSpeed = targetSpeed
				end
				speedOverride = wrapSpeed

				-- Constant-rate rotation toward the target (the lerp's
				-- decaying rate made the radius grow as the turn completed).
				local remaining = (WallDir - targetDir).Magnitude
				local turnAlpha = math.min(1, (omega * dt) / math.max(remaining, 1e-4))
				Normal = Normal:Lerp(targetNormal, turnAlpha).Unit
				WallDir = WallDir:Lerp(targetDir, turnAlpha).Unit

				-- The run has no wall-hug constraint: it moves along a
				-- direction and raycasts for contact. So a pivot that only
				-- aims at the new wall leaves the player stranded off it and
				-- the contact never re-acquires. Guide the player onto the
				-- new wall's hug line (the line parallel to the new wall, one
				-- hug distance out from it) instead - that is the path round
				-- a corner, and it puts them where the contact ray can see
				-- the new wall.
				if cornerPoint then
					-- Guide the player onto the new wall's hug line (the line
					-- parallel to the new wall, one hug distance out from it)
					-- - that is the path round a corner, and it puts them where
					-- the contact ray can see the new wall. Commanded as a
					-- velocity: a CFrame write is fought by the solver.
					local hugPoint = cornerPoint + targetNormal * hugTarget
					local along = (HRP.Position - hugPoint):Dot(targetDir)
					local ideal = hugPoint + targetDir * along
					local pivotError = ideal - HRP.Position
					hugVelocity = pivotError * D.WallRunHugGain
				end

				if DEBUG_CORNER then
					print(string.format(
						"   wrap pivot: radius=%.2f speed=%.1f remaining=%.2f",
						radius,
						speedOverride,
						remaining
					))
				end
			end
		elseif check then
			-- FOLLOW WALL CURVATURE: re-derive the wall direction from the fresh hit
			local freshNormal = check.Normal.Unit
			if math.abs(freshNormal.Y) > 0.2 then
				stopCause = "NotWall"
				StopWallRun()
				return
			end

			local freshWallDir = freshNormal:Cross(Vector3.new(0, 1, 0)).Unit
			-- Keep the fresh direction agreeing with the CURRENT travel, not
			-- the velocity: the run's velocity blends in the carried entry
			-- momentum, so it can point the other way and flip the wall
			-- direction mid-run.
			if freshWallDir:Dot(WallDir) < 0 then
				freshWallDir = -freshWallDir
			end

			local steerAlpha = 1 - math.exp(-D.WallRunCurveSteerRate * dt)

			-- CYLINDER LOOK-AHEAD TANGENT: pre-read the surface normal one
			-- step ahead so the steer corrects for curvature before the fact
			-- rather than after it.
			if wrapUntil == 0 then
				local tangentStep = math.min(2.0, WallrunSpeed * dt * 3)
				local aheadCheck = Cast.Ray({
					Origin = HRP.Position + WallDir * tangentStep,
					Direction = -freshNormal,
					Range = D.WallRunContactRange,
					FilterList = filter,
				})
				if aheadCheck and math.abs(aheadCheck.Normal.Y) < 0.2 then
					local aheadNormal = aheadCheck.Normal.Unit
					local aheadDir = aheadNormal:Cross(Vector3.new(0, 1, 0)).Unit
					if aheadDir:Dot(WallDir) < 0 then
						aheadDir = -aheadDir
					end
					local leadAlpha = steerAlpha * 0.3
					freshWallDir = freshWallDir:Lerp(aheadDir, leadAlpha).Unit
					freshNormal = freshNormal:Lerp(aheadNormal, leadAlpha).Unit
				end
			end

			-- Corners sharper than the allowed curve try a wrap before dying
			local angleChange = math.deg(math.acos(math.clamp(WallDir:Dot(freshWallDir), -1, 1)))
			if angleChange > D.WallRunCurveMaxAngle and not TryCornerWrap(filter) then
				StopWallRun("Corner")
				return
			end

			WallDir = WallDir:Lerp(freshWallDir, steerAlpha).Unit
			Normal = Normal:Lerp(freshNormal, steerAlpha).Unit

			-- Hug: command a pull TOWARD the wall so the run stays against it.
			-- This is a velocity correction, not a position constraint: a
			-- constraint and the run's velocity mover fight each other and
			-- the constraint wins (the player stops moving). Commanding the
			-- velocity works because the character's own collision with the
			-- surface does the rest - it cannot penetrate, so the run slides
			-- along the wall at the rig's own stand-off.
			local hugExcess = check.Distance - hugTarget
			hugVelocity = -Normal
				* math.clamp(
					hugExcess * D.WallRunHugGain,
					-D.WallRunHugMaxSpeed,
					D.WallRunHugMaxSpeed
				)

			-- INSIDE CORNER LOOK-AHEAD: an inside corner never loses contact
			-- (the run stays on wall A until it collides with wall B), so the
			-- outside-corner probe never fires for it. Probe ahead for a wall
			-- blocking the run and start the wrap early.
			if wrapUntil == 0 then
				local lookAhead = D.WallRunInsideCornerLookAhead
				local incomingHit = Cast.Ray({
					Origin = HRP.Position,
					Direction = WallDir,
					Range = lookAhead,
					FilterList = filter,
				})
				if incomingHit and math.abs(incomingHit.Normal.Y) < 0.2 then
					local inNormal = incomingHit.Normal.Unit
					-- Inside corner: the blocking wall faces us (opposes travel).
					if inNormal:Dot(-WallDir) > 0.25 then
						local inAxis = inNormal:Cross(Vector3.new(0, 1, 0)).Unit
						local inDir = inAxis
						if inDir:Dot(WallDir) < 0 then
							inDir = -inAxis
						end
						local signed = math.atan2(WallDir:Cross(inDir).Y, WallDir:Dot(inDir))
						local turn = math.abs(signed)
						local minRad = math.rad(D.WallRunCornerMinAngle)
						local maxRad = math.rad(D.WallRunCornerMaxAngle)
						if turn >= minRad and turn <= maxRad then
							local contactPoint = HRP.Position - Normal * lastHug
							local corner =
								intersectPlanesXZ(contactPoint, Normal, incomingHit.Position, inNormal)
							wrapTargetNormal = inNormal
							wrapTargetDir = inDir
							wrapTargetCorner = corner
							wrapUntil = os.clock() + D.WallRunCornerWrapWindow
							wrapSpeed = nil
							if DEBUG_CORNER then
								print(string.format(
									"   INSIDE corner look-ahead: turn=%+.0f deg",
									math.deg(signed)
								))
							end
						end
					end
				end
			end
		else
			-- Lost perpendicular contact: try to wrap around a corner before
			-- falling through to the coyote drop
			if DEBUG_CORNER then
				print("[Wallrun] contact lost -> probing for a corner")
			end
			if not TryCornerWrap(filter) then
				local FPS = workspace:GetRealPhysicsFPS()
				local coyotetime = (1 / FPS) * 5
				-- Arm the coyote window ONCE. Re-arming it every frame means
				-- the timer never expires: the run keeps probing, keeps
				-- drifting along a wall it is not touching, and never dies.
				if not coyotePending then
					coyotePending = true
					task.delay(coyotetime, function()
						if not MovementObj.IsActing.WallRunning then
							return
						end
						-- A corner wrap is deliberately contact-free while it
						-- pivots, and the wrap's own window governs it. Without
						-- this the coyote drop ends the run MID-PIVOT, which is
						-- what was killing every wrap.
						if wrapUntil > 0 then
							return
						end

						-- Test the CURRENT wall, not the one frozen when the
						-- coyote was armed: after a corner wrap the run has
						-- re-locked onto a NEW wall, and the stale normal points
						-- at the wall it just left - so the check missed and
						-- killed a run that had successfully rounded a corner.
						local checkv2 = Cast.Ray({
							Origin = HRP.Position,
							Direction = -Normal,
							Range = D.WallRunContactRange,
							FilterList = filter,
						})

						if not checkv2 then
							stopCause = "LostContact"
							StopWallRun()
						end
					end)
				end
				return
			end
		end

		local gforce = Vector3.new(0, -workspace.Gravity * D.WallRunGravityScale, 0)

		-- LIVE FLOW (step 2): WallrunSpeed is the base (entry speed x corner
		-- carry) and the wrap's speedOverride replaces it during a pivot --
		-- either way the flow scales it. With no bonus, no momentum and no
		-- global multiplier liveSpeed == entrySpeed, so runSpeed passes
		-- through untouched (the old behaviour, byte for byte).
		local runSpeed = speedOverride or WallrunSpeed
		if MovementObj.Flow then
			local liveSpeed = select(2, FlowManager.GetFlowSpeeds(MovementObj))
			if liveSpeed > 0 and entrySpeed > 0 then
				runSpeed = liveSpeed * (runSpeed / entrySpeed)
			end
		end
		vel.VectorVelocity =
			WallDir * runSpeed + hugVelocity + gforce * dt + entryvel * D.WallRunCarry
		algin.CFrame = CFrame.lookAt(HRP.Position, HRP.Position + WallDir, Vector3.new(0, 1, 0))
		MovementObj.InfoTable.Wallrun.Side = side
		MovementObj.InfoTable.Wallrun.Normal = Normal
	end)
end

--- Start a wallrun. `spaceHeld` suppresses the attach: holding space is the
--- BOUNCE intent (kick off the wall), so the run must not grab the player
--- while they are holding it.
function Wallrun.Start(MovementObj: ClientTypes.MovementObj, spaceHeld: boolean?)
	if spaceHeld then
		return
	end
	local char = MovementObj.char
	if not char then
		return
	end
	local hum = char.Humanoid
	if not hum then
		return
	end

	-- Ragdoll gate: never start wallrun while ragdolled/stunned
	if char:GetAttribute("IsRagdoll") or char:GetAttribute("Stunned") then
		return
	end

	if hum.FloorMaterial ~= Enum.Material.Air then
		return
	end

	if
		MovementObj.IsActing.WallRunning
		or MovementObj.IsActing.Climbing
		or MovementObj:IsDodgeLike()
		or MovementObj.States.IsOnWall
		or MovementObj.States.IsCrouching
	then
		return
	end

	-- Opt A: only sweep after confirming we're not already wallrunning
	pcall(function()
		MovementObj:CancelConflictingActions("WallRunStart")
	end)

	if WallrunCooldowns[MovementObj] and tick() - WallrunCooldowns[MovementObj] < MovementData.Data.WallRunCooldown then
		return
	end

	local hit, side = WallChecker(char)
	if not hit then
		return
	end

	MovementObj:ClearWalkAnims()

	StartWallRun(MovementObj, hit, side)
end

function Wallrun.Jump(MovementObj: ClientTypes.MovementObj)
	if not MovementObj or not MovementObj.IsActing.WallRunning then
		return
	end

	local char = MovementObj.char
	if char and (char:GetAttribute("IsRagdoll") or char:GetAttribute("Stunned")) then
		return
	end
	local Hum = char.Humanoid
	local HRP = char.HumanoidRootPart
	local CurrentWeapon = char:GetAttribute("CurrentWeapon")
	if not HRP then
		return
	end

	MovementObj:ServerRequest("WallRunJump")
	if type(MovementObj.InfoTable.Wallrun.Stop) == "function" then
		pcall(function()
			MovementObj.InfoTable.Wallrun.Stop("Jump")
		end)
	else
		MovementObj.InfoTable.Wallrun.Stop("Jump")
	end

	FlowManager.OnMechanicJump(MovementObj, "WallRunJump")

	local R_animJump = GetCachedTrack(MovementObj, Hum, CurrentWeapon, "WallhopR")
	local L_animJump = GetCachedTrack(MovementObj, Hum, CurrentWeapon, "WallhopL")
	local side = MovementObj.InfoTable.Wallrun.Side
	local Normal = MovementObj.InfoTable.Wallrun.Normal

	if not side or not Normal then
		return
	end

	local D = MovementData.Data

	local WallDir = Normal:Cross(Vector3.new(0, 1, 0)).Unit
	-- Same reasoning as the wallrun entry: the run's velocity blends in the
	-- carried entry momentum, so it can point the wrong way along the wall and
	-- launch the jump backwards. Reference the player's aim instead.
	local jumpRef: Vector3? = nil
	local jumpCam = workspace.CurrentCamera
	if jumpCam then
		local flat = Vector3.new(jumpCam.CFrame.LookVector.X, 0, jumpCam.CFrame.LookVector.Z)
		if flat.Magnitude > 0.01 then
			jumpRef = flat.Unit
		end
	end
	if not jumpRef then
		local flat = Vector3.new(HRP.CFrame.LookVector.X, 0, HRP.CFrame.LookVector.Z)
		if flat.Magnitude > 0.01 then
			jumpRef = flat.Unit
		end
	end
	if jumpRef and jumpRef:Dot(WallDir) < 0 then
		WallDir = -WallDir
	end

	local uppower = SpeedMods.GetJumpSpeed(char, "WallJumpUp")
	local forwardPower = SpeedMods.GetJumpSpeed(char, "WallJumpForward")

	-- Preserve horizontal velocity and layer the launch on top of it
	local flatVel = Vector3.new(HRP.AssemblyLinearVelocity.X, 0, HRP.AssemblyLinearVelocity.Z)

	-- Camera-only launch with a hint of wall direction so it never dives into the wall
	local launchDir = WallDir
	local cam = workspace.CurrentCamera
	if not RunService:IsServer() and cam then
		local camLook = cam.CFrame.LookVector
		local camFlat = Vector3.new(camLook.X, 0, camLook.Z)
		if camFlat.Magnitude > 0.1 then
			launchDir = camFlat.Unit:Lerp(WallDir, D.WallJumpWallDirBlend).Unit
		end
	end

	-- Input decides whether we hop to the next wall (pushing away from it) or
	-- just launch forward. S and D intentionally do nothing lateral.
	local inputDir = Vector3.new(Hum.MoveDirection.X, 0, Hum.MoveDirection.Z)
	local hop = Vector3.zero
	local forwardScale = 1
	if inputDir.Magnitude > 0.1 then
		inputDir = inputDir.Unit
		if inputDir:Dot(Normal) > 0.1 then
			hop = Normal * SpeedMods.GetJumpSpeed(char, "WallJumpHop")
			forwardScale = 0.8
		end
	end

	local boostFlat = flatVel + launchDir * (forwardPower * forwardScale) + hop
	local launchVect = boostFlat + Vector3.new(0, uppower, 0)

	if side == 1 then
		R_animJump:Play(0)
	elseif side == -1 then
		L_animJump:Play(0)
	end

	local attachment = HRP:FindFirstChild("RootAttachment") or Instance.new("Attachment", HRP)

	-- Kill any previous jump tail before launching (spam-safe)
	do
		local prevConn = MovementObj.InfoTable.Wallrun._JumpConn :: RBXScriptConnection?
		if prevConn then
			pcall(function()
				prevConn:Disconnect()
			end)
			MovementObj.InfoTable.Wallrun._JumpConn = nil
		end
		local prevLV = MovementObj.InfoTable.Wallrun._JumpLV :: LinearVelocity?
		if prevLV and prevLV.Parent then
			pcall(function()
				prevLV:Destroy()
			end)
		end
		MovementObj.InfoTable.Wallrun._JumpLV = nil
	end

	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = attachment
	lv.MaxForce = math.huge
	lv.VectorVelocity = launchVect
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.Parent = HRP
	MovementObj.InfoTable.Wallrun._JumpLV = lv

	local boostDuration = D.WallJumpBoostDuration
	local decayTime = D.WallJumpDecayTime
	local totalDur = boostDuration + decayTime

	-- Decay end-point: lose 40% of launch velocity over decay, Y is cut (gravity wins)
	local walkSpeed = SpeedMods.GetMovementSpeed(char, "WalkSpeed", "Walk") or 16
	local launchFlat = Vector3.new(launchDir.X, 0, launchDir.Z)
	local startFlat = Vector3.new(boostFlat.X, 0, boostFlat.Z)
	local retainFactor = D.WallJumpRetainFactor or 0.6
	local endFlat: Vector3
	if startFlat.Magnitude > 0.1 then
		local retained = startFlat * retainFactor
		if retained.Magnitude >= walkSpeed then
			endFlat = retained
		elseif launchFlat.Magnitude > 0.1 then
			endFlat = launchFlat.Unit * walkSpeed
		else
			endFlat = startFlat.Unit * walkSpeed
		end
	elseif launchFlat.Magnitude > 0.1 then
		endFlat = launchFlat.Unit * walkSpeed
	else
		endFlat = Vector3.zero
	end

	local startT = os.clock()
	local jumpConn: RBXScriptConnection? = nil
	jumpConn = RunService.Heartbeat:Connect(function(dt)
		if not lv or not lv.Parent then
			if jumpConn then
				jumpConn:Disconnect()
			end
			MovementObj.InfoTable.Wallrun._JumpConn = nil
			return
		end
		-- Anti-fling: head-on contact kills the mover, anim finishes solo.
		do
			local curVel = lv.VectorVelocity
			if curVel.Magnitude > 1 then
				local d = curVel.Unit
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { char, VFXFolder, NPCFolder, CharactersFolder }
				local range = curVel.Magnitude * math.max(dt or 0.016, 0.001) * 2 + JUMP_WALL_PROBE_MARGIN
				local hit = workspace:Raycast(HRP.Position, d * range, params)
				if hit and d:Dot(hit.Normal) < JUMP_WALL_STOP_DOT then
					if jumpConn then
						jumpConn:Disconnect()
					end
					MovementObj.InfoTable.Wallrun._JumpConn = nil
					MovementObj.InfoTable.Wallrun._JumpLV = nil
					lv:Destroy()
					return
				end
			end
		end
		local t = os.clock() - startT
		if t < boostDuration then
			lv.VectorVelocity = launchVect
			return
		end
		if t >= totalDur then
			if jumpConn then
				jumpConn:Disconnect()
			end
			MovementObj.InfoTable.Wallrun._JumpConn = nil
			MovementObj.InfoTable.Wallrun._JumpLV = nil
			if lv and lv.Parent then
				lv:Destroy()
			end
			return
		end
		local u = math.clamp((t - boostDuration) / math.max(0.001, decayTime), 0, 1)
		local e = easeOutCubic(u)
		local curFlat = Vector3.new(wjLerp(startFlat.X, endFlat.X, e), 0, wjLerp(startFlat.Z, endFlat.Z, e))
		-- Y cut: fade fast in first ~40% of decay, then 0 so gravity takes over
		local yFade = 1 - easeOutCubic(math.clamp(u * 2.5, 0, 1))
		local curY = uppower * yFade
		lv.VectorVelocity = curFlat + Vector3.new(0, curY, 0)
	end)
	MovementObj.InfoTable.Wallrun._JumpConn = jumpConn
end


function Wallrun.Bounce(MovementObj: ClientTypes.MovementObj, spaceHeld: boolean?)
	if not MovementObj or not MovementObj.char then
		return
	end
	if RunService:IsServer() then
		return
	end
	if MovementObj.IsActing.WallRunning or MovementObj.IsActing.Climbing then
		return
	end
	if MovementObj:IsDodgeLike() then
		return
	end
	
	if spaceHeld == false then
		return
	end

	local char = MovementObj.char
	local HRP = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	local normal = nil
	local side  = 0
	if not HRP or not hum then
		return
	end

	local D = MovementData.Data
	local now = os.clock()
	if now - bounceCooldown < D.WallBounceCooldown then
		return
	end

	-- Detection frame follows the camera, like the wallrun's own detection:
	-- a bounce is an aim, not a torso direction.
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local camLook = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
	if camLook.Magnitude < 0.01 then
		return
	end
	camLook = camLook.Unit

	-- Side rays: exact facing, highest priority (similar to WallChecker)
	local rightVector = Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z)
	if rightVector.Magnitude > 0.01 then
		rightVector = rightVector.Unit
	else
		rightVector = camLook:Cross(Vector3.new(0, 1, 0)).Unit
	end

	local LeftResult = Cast.Ray({
		Origin = HRP.Position,
		Direction = -rightVector,
		Range = D.WallBounceRange,
		FilterList = { char, VFXFolder, NPCFolder, CharactersFolder },
	})

	local RightResult = Cast.Ray({
		Origin = HRP.Position,
		Direction = rightVector,
		Range = D.WallBounceRange,
		FilterList = { char, VFXFolder, NPCFolder, CharactersFolder },
	})

	-- Check left side first (highest priority)
	if LeftResult and math.abs(LeftResult.Normal.Y) < 0.2 then
		normal = LeftResult.Normal.Unit
		side = -1
	elseif RightResult and math.abs(RightResult.Normal.Y) < 0.2 then
		normal = RightResult.Normal.Unit
		side = 1
	else
		bounceDebug("no side wall in front", now, camLook, flatVelForDebug(HRP))
		return
	end

	-- The player has to be travelling INTO the wall for this to read as a
	-- bounce rather than a nudge.
	local flatVel = Vector3.new(HRP.AssemblyLinearVelocity.X, 0, HRP.AssemblyLinearVelocity.Z)
	if flatVel.Magnitude < 3 or flatVel.Unit:Dot(camLook) < 0.3 then
		bounceDebug(
			string.format("not approaching (speed=%.1f align=%.2f)", flatVel.Magnitude, flatVel.Magnitude > 0 and flatVel.Unit:Dot(camLook) or 0),
			now,
			camLook,
			flatVel
		)
		return
	end

	bounceCooldown = now
	-- normal and side are already set from the side rays above
	local upPower = SpeedMods.GetJumpSpeed(char, "WallJumpUp")
	local forwardPower = SpeedMods.GetJumpSpeed(char, "WallJumpForward")
	local pushPower = SpeedMods.GetJumpSpeed(char, "WallBouncePush")

	local boostFlat = flatVel + normal * pushPower + camLook * forwardPower
	local launchVect = boostFlat + Vector3.new(0, upPower, 0)
	HRP.AssemblyLinearVelocity = launchVect

	-- The wallhop anim, on the side the wall is.
	local CurrentWeapon = char:GetAttribute("CurrentWeapon")
	-- side is already set from the side rays (-1 for left, 1 for right)
	local R_animJump = GetCachedTrack(MovementObj, hum, CurrentWeapon, "WallhopR")
	local L_animJump = GetCachedTrack(MovementObj, hum, CurrentWeapon, "WallhopL")
	if side == 1 then
		R_animJump:Play(0)
	else
		L_animJump:Play(0)
	end

	print(string.format(
		"[Bounce] BOUNCED off the wall | camLook=(%.2f,%.2f) speed=%.1f",
		camLook.X,
		camLook.Z,
		flatVel.Magnitude
	))
	MovementObj:ServerRequest("WallBounce")
	FlowManager.OnMechanicJump(MovementObj, "WallBounce")
end

return Wallrun
