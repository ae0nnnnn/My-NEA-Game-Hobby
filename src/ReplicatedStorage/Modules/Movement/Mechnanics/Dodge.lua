local Dodge = {}
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local RSModules = RS.Modules
local ClientTypes = require(RSModules.ClientTypes)
local FlowManager = require(RSModules.Movement.Ultils.Flow)
local MovementData = require(RSModules.Movement.Data)
local Sprinting = require(RSModules.Movement.Mechnanics.Sprinting)
local SpeedMods = require(RSModules.Movement.Ultils.Speed)
local CameraLocks = require(RSModules.Movement.Ultils.CameraLocks)
local Wallrun = require(RSModules.Movement.Mechnanics.Wallrun)

local WeaponAnims = RS.Animations.Weapons

-- Upper bound on how far the player's CURRENT speed may scale the dodge peak
-- (sprinting is ~2x walk, but the dodge only takes 1.6x of that). Shared with
-- the server (MovementServer) so the anti-cheat travel budget can mirror the
-- client's real peak instead of guessing it.
Dodge.MAX_SPEED_FACTOR = 1.6

local VFXFolder = workspace:WaitForChild("VFX")
local NPCFolder = workspace:WaitForChild("NPC")
local CharactersFolder = workspace:WaitForChild("Characters")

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

local function easeOutQuad(t: number): number
	return 1 - (1 - t) * (1 - t)
end

local function easeOutCubic(t: number): number
	local omt = 1 - t
	return 1 - omt * omt * omt
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local DodgeCoolDowns = {}
local CancelCoolDown = {}

local function SetIntent(char, intent)
	if not RunService:IsServer() then return end
	local SSModules = game:GetService("ServerStorage").Modules
	local IntentService = require(SSModules.Combat.IntentService)
	IntentService.SetIntent(char, nil, intent)
end



local function CalculateDodgeSpeed(MovementObj: ClientTypes.MovementObj, isAir: boolean): number?
    local char = MovementObj.char
    if not char then return nil end 
    local Element = char:GetAttribute("Element")
    -- AGL-scaled (softly) via SpeedMods, honoring the DodgeSpeedMultiplier attribute.
    -- NO HARD CEILING (2026-10-20): the MaxDodgeSpeed cap was removed -- it
    -- truncated the peak and ATE the player's carried speed instead of using
    -- it, which read as a speed loss mid-dodge (not smooth). The only ceiling
    -- left is the sprint-factor clamp in the peak math (MAX_SPEED_FACTOR).
    local baseSpeed = SpeedMods.GetDodgeSpeed(char)
    if Element == "Astral" and char:GetAttribute("Mode2") then
        baseSpeed = baseSpeed * 2
    end
   
    if isAir then
        baseSpeed = baseSpeed * MovementData.Data.AirDodgeMultiplier -- air dodges run slightly faster than ground
    end

    return baseSpeed
end

local function Get3DMovement(MovementObj: ClientTypes.MovementObj)
    local isServer = RunService:IsServer()
    if isServer then
        return Vector3.zero
    end

    local char = MovementObj.char
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then
        return Vector3.zero
    end

    local MoveInput = hum.MoveDirection
    local HeldKey = char:GetAttribute("CurrentMoveKey") or "None"

    -- Priority-resolved WASD intent beats the live MoveDirection blend: with
    -- W+A held the resolved key is "A" (see Keybinds.updateMovementAttribute),
    -- so the dodge goes clean left instead of a forward-left diagonal.
    if HeldKey ~= "None" then
        local cam = GetCamera()
        if cam then
            local camCF = cam.CFrame
            local forward = camCF.LookVector
            local right = camCF.RightVector

            -- Flatten vectors to prevent camera tilt from altering launch angles
            forward = Vector3.new(forward.X, 0, forward.Z).Unit
            right = Vector3.new(right.X, 0, right.Z).Unit

            if HeldKey == "W" then return forward end
            if HeldKey == "S" then return -forward end
            if HeldKey == "A" then return -right end
            if HeldKey == "D" then return right end
        end
    end

    if MoveInput.Magnitude > 0 then
        return MoveInput.Unit
    end

    local cam = GetCamera()
    if cam then
        local flatCam = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z).Unit
        return flatCam
    end

    return Vector3.zero
end

function Dodge.Dodge(MovementObj: ClientTypes.MovementObj)
    if not MovementObj or not MovementObj.char or MovementObj:IsDodgeLike() then
        return
    end

    -- Tear down any previous mover before creating the new one (fixes ghost when spamming)
    pcall(function() MovementObj:CancelConflictingActions("Dodge") end)

    local char = MovementObj.char
    local HRP = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    local isServer = RunService:IsServer()

    if DodgeCoolDowns[MovementObj] and os.clock() - DodgeCoolDowns[MovementObj] < MovementData.Data.DodgeCooldown then
        return
    end
    if not HRP or not hum then
        return
    end

    if not isServer then
        local ClientHelpful = require(RSModules.ClientHelpfull)
        if ClientHelpful.CheckForAttributes(char, true, true, true, true, false, true, true, false) then
            return
        end
        if ClientHelpful.CheckStamina(char, "Dodge") then
            return
        end
    end

    local dashdir = Get3DMovement(MovementObj)
    local isAir = MovementObj.States.IsInAir

    -- Air 3D direction (full camera vectors, NEVER flattened): W follows the
    -- exact cam direction including pitch, so floor-cam W drills down and
    -- S climbs. The flattened dashdir above destroys Y (straight-down cams
    -- launder to ~zero), so it can't gate or aim air dodges. Ground keeps
    -- the flattened path untouched. Computed before the zero-gate so
    -- vertical dodges survive it. Server has no camera (NPCs) → falls back
    -- to dashdir, i.e. NPC air dodges stay horizontal.
    local airDir = Vector3.zero
    if isAir then
        local cam3D = GetCamera()
        if cam3D and cam3D.CFrame then
            local key3D = char:GetAttribute("CurrentMoveKey") or "None"
            local cf = cam3D.CFrame
            if key3D == "W" then airDir = cf.LookVector
            elseif key3D == "S" then airDir = -cf.LookVector
            elseif key3D == "A" then airDir = -cf.RightVector
            elseif key3D == "D" then airDir = cf.RightVector end
        end
        if airDir.Magnitude == 0 then airDir = dashdir end
    end


    ---  Introduce Moementum from previous actions in direction of dodge 

    local retained = Vector3.zero
    local dashMag = dashdir.Magnitude

    if dashMag > 0 then
        local incomingFlat = Vector3.new(HRP.AssemblyLinearVelocity.X,0,HRP.AssemblyLinearVelocity.Z)
        local dashflat = dashdir/dashMag
        retained = dashflat * (math.max(0,incomingFlat:Dot(dashflat)) * MovementData.Data.DodgeMomentumRetention)
    end

    if dashdir == Vector3.zero and airDir == Vector3.zero and isAir then
        return
    end

    local HeldKey = char:GetAttribute("CurrentMoveKey")
    local CurrentWeapon = char:GetAttribute("CurrentWeapon") or "BareFists"
    local DodgeAnim = nil :: Animation?

    FlowManager.OnDodgeStart(MovementObj)
    -- A previous air glide must not fight the new mover.
    do
        local dodgeInfo = MovementObj.InfoTable.Dodge
        local oldGlide = dodgeInfo and dodgeInfo._GlideConn :: RBXScriptConnection?
        if oldGlide then
            pcall(function() (oldGlide :: RBXScriptConnection):Disconnect() end)
            dodgeInfo._GlideConn = nil
        end
    end
    MovementObj.IsActing.Dodging = true
    SetIntent(char, "Dodge")

    if isAir then
        if HeldKey == nil or HeldKey == "None" then HeldKey = "W" end
        local animator = hum:FindFirstChildOfClass("Animator")
        if animator then
            local animObj = WeaponAnims[CurrentWeapon] and WeaponAnims[CurrentWeapon].Dodging and WeaponAnims[CurrentWeapon].Dodging.InAir and WeaponAnims[CurrentWeapon].Dodging.InAir[HeldKey]
                or WeaponAnims[CurrentWeapon] and WeaponAnims[CurrentWeapon].Dodging and WeaponAnims[CurrentWeapon].Dodging.InAir and WeaponAnims[CurrentWeapon].Dodging.InAir.W
                or WeaponAnims[CurrentWeapon] and WeaponAnims[CurrentWeapon].Dodging and WeaponAnims[CurrentWeapon].Dodging[HeldKey]
                or WeaponAnims[CurrentWeapon] and WeaponAnims[CurrentWeapon].Dodging and WeaponAnims[CurrentWeapon].Dodging.W
            if animObj then
                DodgeAnim = animator:LoadAnimation(animObj)
            end
        end
        MovementObj.InfoTable.Dodge.Type = "AirDodge"
    else
        if dashdir == Vector3.zero or HeldKey == "None" then
            HeldKey = "None"
            MovementObj.InfoTable.Dodge.Type = "SpotDodge"
        else
            if HeldKey == nil then HeldKey = "W" end
            MovementObj.InfoTable.Dodge.Type = "Normal"
        end
        if MovementObj.InfoTable.Dodge.Type ~= "SpotDodge" then
            local animObj2 = WeaponAnims[CurrentWeapon] and WeaponAnims[CurrentWeapon].Dodging and WeaponAnims[CurrentWeapon].Dodging[HeldKey]
                or WeaponAnims[CurrentWeapon] and WeaponAnims[CurrentWeapon].Dodging and WeaponAnims[CurrentWeapon].Dodging.W
            if animObj2 then
                DodgeAnim = hum:FindFirstChildOfClass("Animator"):LoadAnimation(animObj2)
            end
        else
            -- Spot dodge: no mover, no peak -- the server only needs the
            -- retained speed for its travel budget.
            if not isServer then
                MovementObj:ServerRequest("Dodge", retained.Magnitude)
            end
        end
    end

    if DodgeAnim then
        DodgeAnim:Play()
    end
    MovementObj.InfoTable.Dodge.Dir = dashdir

    local shouldAlign = (HeldKey == "W" and MovementObj.InfoTable.Dodge.Type ~= "SpotDodge")
    local lv, algin
    if MovementObj.InfoTable.Dodge.Type ~= "SpotDodge" then
        local DodgeSpeed = CalculateDodgeSpeed(MovementObj, isAir)
        if not DodgeSpeed then return end

        -- DOUBLE JUMP -> AIR DODGE BONUS: fresh double jump makes the next air dodge faster
        if isAir and MovementObj.InfoTable.DoubleJump then
            local lastDoubleJump = MovementObj.InfoTable.DoubleJump.LastTime or 0
            if lastDoubleJump > 0 and os.clock() - lastDoubleJump < MovementData.Data.AirDodgeBonusWindow then
                DodgeSpeed = DodgeSpeed * MovementData.Data.AirDodgeBonusMultiplier
                MovementObj.InfoTable.DoubleJump.LastTime = 0 -- consume the bonus
            end
        end

        local att = HRP:FindFirstChild("DodgeAtt")
        if not att then
            att = Instance.new("Attachment")
            att.Parent = HRP
        end
        att.Name = "DodgeAtt"

        lv = Instance.new("LinearVelocity")
        lv.Name = "DashForce"
        lv.Attachment0 = att
        lv.MaxForce = math.huge

        -- Flat hold setup (curve archived) - respects current movement speed so sprint dodge doesn't tweak
        local walkSpeed = SpeedMods.GetMovementSpeed(char, "WalkSpeed", "Walk")
        -- LIVE FLOW (step 2): flow.CurrentSpeed carries no chain bonus and no
        -- momentum, so the flow never reached the dodge. Read the live getter
        -- (clamped = what the heartbeat would write); no flow, or a flow with
        -- no live entry, keeps walkSpeed -- the old fallback.
        local curFlow = walkSpeed
        if MovementObj.Flow then
            local liveSpeed = select(2, FlowManager.GetFlowSpeeds(MovementObj))
            if liveSpeed > 0 then
                curFlow = liveSpeed
            end
        end
        local speedFactor = math.clamp(curFlow / math.max(1, walkSpeed), 0.85, Dodge.MAX_SPEED_FACTOR) -- sprinting ~2x walk, but the dodge only takes 1.6x of it
        local minCarry = walkSpeed * MovementData.Data.DodgeMinCarry
        local accel = MovementData.Data.DodgeAccelTime
        -- Air dodges run a longer decay tail. Accel/cruise untouched.
        local decay = if isAir
            then MovementData.Data.AirDodgeDuration - accel - 0.07
            else MovementData.Data.DodgeDecayTime
        local cruiseEnd = MovementData.Data.DodgeCruiseEnd
        -- Curve-completion: the decay phase needs cruiseEnd + decay to finish
        -- (ground 0.44, air 0.49). The old accel + 0.07 + decay cut the writer
        -- ~0.04s early, freezing the LV on a stale hover velocity (the air stall).
        local totalDur = cruiseEnd + decay
        local retainedMag = retained.Magnitude
        local basePeak = DodgeSpeed * MovementData.Data.DodgePeakScale * speedFactor
        -- NO CAP (2026-10-20): the MaxDodgeSpeed ceiling is gone. The peak is
        -- the dodge's own speed PLUS the speed the player is already carrying
        -- -- the carried speed is USED, not eaten (the old ceiling truncated
        -- the sum and threw the excess away).
        local peak = basePeak + retainedMag
        peak = math.max(peak, minCarry)

        if not isServer then
            -- Report the peak we actually used: the server's travel budget is
            -- built from it (the cap that used to hide the gap is gone).
            MovementObj:ServerRequest("Dodge", retained.Magnitude, peak)
        end

        -- Air specific: gravity and launch dir (pitch up-only)
        local gravityCounter = Vector3.zero
        local launchDir: Vector3 = if dashdir.Magnitude > 0 then dashdir.Unit else Vector3.zero
        local flatDashDir: Vector3 = Vector3.zero
        if isAir then
            -- Full-3D launch (see airDir): no flattening, no pitch mapping,
            -- no gravity pop. flatDashDir kept horizontal for anything
            -- downstream that assumes it.
            launchDir = airDir.Unit
            flatDashDir = Vector3.new(launchDir.X, 0, launchDir.Z)
            if flatDashDir.Magnitude > 0 then flatDashDir = flatDashDir.Unit end
        else
            launchDir = if dashdir.Magnitude > 0 then dashdir.Unit else Vector3.zero
        end

        lv.Parent = HRP

        if shouldAlign then
            if not isServer and hum then hum.AutoRotate = false end
            CameraLocks.SetNonRotationalLock(true)
            algin = Instance.new("AlignOrientation")
            algin.Name = "DashRotation"
            algin.Mode = Enum.OrientationAlignmentMode.OneAttachment
            algin.Attachment0 = att
            algin.MaxTorque = math.huge
            algin.Responsiveness = 18
            if isAir then
                algin.CFrame = CFrame.lookAlong(Vector3.zero, launchDir)
            else
                algin.CFrame = CFrame.lookAlong(Vector3.zero, Vector3.new(dashdir.X, 0, dashdir.Z).Unit)
            end
            algin.Parent = HRP
        end

        -- Flat hold (curve archived 2026-10-15, see DodgeCurve_ARCHIVE.lua):
        -- full peak for the whole window. Handoff + glide keeper do the easing.
        lv.VectorVelocity = launchDir * peak + gravityCounter

        -- Flat hold (curve archived 2026-10-15): velocity is set once above;
        -- this tick only keeps the anti-fling wall probe alive to totalDur.
        local startT = os.clock()
        local conn: RBXScriptConnection? = nil
        conn = RunService.Heartbeat:Connect(function(dt)
            if not lv or not lv.Parent then
                if conn then conn:Disconnect() end
                return
            end
            local t = os.clock() - startT
            if t >= totalDur then
                if conn then conn:Disconnect() end
                return
            end
            -- Anti-fling: head-on wall contact kills the mover, anim/align
            -- finish via the scheduled Stop() (Dodging flag untouched).
            if HitWallHeadOn(char, HRP.Position, launchDir, peak, dt) then
                if conn then conn:Disconnect() end
                MovementObj.InfoTable.Dodge._CurveConn = nil
                lv:Destroy()
                return
            end
        end)
        -- Store for Stop() to disconnect
        ;MovementObj.InfoTable.Dodge._CurveConn = conn

        -- The state lasts exactly as long as the mover: budgetWindow IS the
        -- same totalDur the curve writer and stopDur use, so the flag, the
        -- intent and the dodge-cancel gate all release the moment the mover
        -- does. (Was an early-clear at DodgeDuration 0.25 / AirDodgeDuration:
        -- it bought earlier stamina regen but cut the cancel window and the
        -- state short of the travel, and disagreed with the server attribute,
        -- which already cleared at DashDur = the mover's end.)
        local budgetWindow = totalDur
        task.delay(budgetWindow, function()
            if MovementObj.IsActing.Dodging then
                MovementObj.IsActing.Dodging = false
                SetIntent(char, "None")
                -- Keep _CurveConn and lv alive for the flat hold to Stop().
            end
        end)
    end

    if not isServer then
        local infoTable = { Action = "Dodge" }
        MovementObj:BarTween(infoTable)
    end

    local function Stop(reason: string?)
        -- Don't early-return on Dodging flag alone — the budget window may have
        -- cleared it while the mover/tail still needs cleanup.
        if not MovementObj.IsActing.Dodging and not lv and not algin then return end

        local conn = MovementObj.InfoTable.Dodge._CurveConn :: RBXScriptConnection?
        if conn then
            pcall(function() conn:Disconnect() end)
            ;MovementObj.InfoTable.Dodge._CurveConn = nil
        end
        -- A stale glide keeper must never survive a fresh stop.
        do
            local glide = MovementObj.InfoTable.Dodge._GlideConn :: RBXScriptConnection?
            if glide then
                pcall(function() (glide :: RBXScriptConnection):Disconnect() end)
                MovementObj.InfoTable.Dodge._GlideConn = nil
            end
        end

        if DodgeAnim then DodgeAnim:Stop(); DodgeAnim:Destroy() end
        CameraLocks.SetNonRotationalLock(false)
        if lv then
            -- Handoff: seed physics with the last mover velocity so the curve
            -- continues ballistically instead of dropping to crawl.
            if not isServer and HRP and HRP.Parent then
                pcall(function()
                    HRP.AssemblyLinearVelocity = (lv :: LinearVelocity).VectorVelocity
                end)
            end
            lv:Destroy()
        end
        if algin then algin:Destroy() end

        MovementObj.IsActing.Dodging = false
        MovementObj.InfoTable.Dodge.Type = "None"
        SetIntent(char, "None")

        FlowManager.OnDodgeEnd(MovementObj, function()
            if isServer then return end 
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
            local infoTable = { Action = "Dodge" }
            MovementObj:BarTweenStop(infoTable)
        end
        DodgeCoolDowns[MovementObj] = os.clock()

        -- TRANSITION: a dodge that ran its course next to a wall becomes a
        -- wallrun, so an air dash into a wall carries straight on along it
        -- instead of dropping. A CANCELLED dodge does not chain - cancelling
        -- is meant to cancel.
        if not isServer and reason == nil and MovementObj.States.IsInAir then
            Wallrun.Start(MovementObj)
        end

        -- Air glide keeper: hold the handoff drift briefly (horizontal only,
        -- Y stays fully physical). Dies on landing, expiry, or teardown.
        -- Ground needs none of this: the floor takes over at handoff.
        if
            not isServer
            and isAir
            and HRP
            and HRP.Parent
            and hum
            and hum.Parent
            and not MovementObj.IsActing.WallRunning
        then
            local handoff = HRP.AssemblyLinearVelocity
            local flatHandoff = Vector3.new(handoff.X, 0, handoff.Z)
            if flatHandoff.Magnitude > 1 then
                local glideDur = MovementData.Data.DodgeGlideDuration
                local glideStart = os.clock()
                local glideConn: RBXScriptConnection? = nil
                glideConn = RunService.Heartbeat:Connect(function()
                    local hrpNow = char:FindFirstChild("HumanoidRootPart")
                    local humNow = char:FindFirstChildOfClass("Humanoid")
                    if not hrpNow or not humNow or not char.Parent then
                        if glideConn then glideConn:Disconnect() end
                        MovementObj.InfoTable.Dodge._GlideConn = nil
                        return
                    end
                    if humNow.FloorMaterial ~= Enum.Material.Air then
                        if glideConn then glideConn:Disconnect() end
                        MovementObj.InfoTable.Dodge._GlideConn = nil
                        return
                    end
                    local u = math.clamp((os.clock() - glideStart) / glideDur, 0, 1)
                    if u >= 1 then
                        if glideConn then glideConn:Disconnect() end
                        MovementObj.InfoTable.Dodge._GlideConn = nil
                        return
                    end
                    local keep = lerp(1, 0.25, easeOutCubic(u))
                    local liveVel = hrpNow.AssemblyLinearVelocity
                    hrpNow.AssemblyLinearVelocity =
                        Vector3.new(flatHandoff.X * keep, liveVel.Y, flatHandoff.Z * keep)
                end)
                MovementObj.InfoTable.Dodge._GlideConn = glideConn
            end
        end
    end

    MovementObj.InfoTable.Dodge.Stop = Stop

    local dodgeType = MovementObj.InfoTable.Dodge.Type
    -- Mirrors totalDur above (curve-completion): spot 0.40 (SpotDodgeDuration,
    -- 2026-10-18), ground 0.40 (decay 0.25), air 0.49.
    local stopDur = if dodgeType == "SpotDodge"
        then MovementData.Data.SpotDodgeDuration
        elseif dodgeType == "AirDodge"
        then MovementData.Data.DodgeCruiseEnd
            + (MovementData.Data.AirDodgeDuration - MovementData.Data.DodgeAccelTime - 0.07)
        else (MovementData.Data.DodgeCruiseEnd + MovementData.Data.DodgeDecayTime)
    task.delay(stopDur, function()
        Stop()
    end)
end

Dodge.CalculateDodgeSpeed = CalculateDodgeSpeed

function Dodge.DodgeCancel(MovementObj: ClientTypes.MovementObj)
    if not MovementObj or not MovementObj.IsActing.Dodging then return end
    -- Dive is a committed stance: only Landed / DoubleJump kill it, RMB aborts Q dashes only.
    if MovementObj.IsActing.Diving then return end
    local isServer = RunService:IsServer()
    local cooldownTime = isServer and os.clock() or tick()

    if CancelCoolDown[MovementObj] and (cooldownTime - CancelCoolDown[MovementObj] < MovementData.Data.DodgeCancelCooldown) then return end

    local char = MovementObj.char
    local hum = char:FindFirstChildOfClass("Humanoid")
    local currentWeapon = char:GetAttribute("CurrentWeapon")
    local DodgeCancelAnim = hum.Animator:LoadAnimation(WeaponAnims[currentWeapon].Dodging.DodgeCancel)

    if typeof(MovementObj.InfoTable.Dodge.Stop) == "function" then
        MovementObj.InfoTable.Dodge.Stop("Cancel")
    end

    DodgeCancelAnim:Play()
    CancelCoolDown[MovementObj] = cooldownTime
    DodgeCoolDowns[MovementObj] = 0

    if not isServer then
        MovementObj:ServerRequest("DodgeCancel")
    end
end

return Dodge