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
local SkillController = require(RSModules.Skills.ClientSkillMasterController)
local ClientHelpful = require(RSModules.ClientHelpfull)

local WeaponAnims = RS.Animations.Weapons


Dodge.MAX_SPEED_FACTOR = 1.6
local WALL_STOP_DOT = -0.3
local WALL_PROBE_MARGIN = 2.5

local VFXFolder = workspace:WaitForChild("VFX")
local NPCFolder = workspace:WaitForChild("NPC")
local CharactersFolder = workspace:WaitForChild("Characters")

local function GetCamera()
	return workspace.CurrentCamera or workspace:FindFirstChildWhichIsA("Camera")
end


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


local function easeOutCubic(t: number): number
	local omt = 1 - t
	return 1 - omt * omt * omt
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local DodgeCoolDowns = {}
local CancelCoolDown = {}
local DodgeCharges = {}
local StopToken = {}

local function AstralDodgeCharges(char): number? --// Pending rework to becomne generlaised into the movement obj and beoming bumped by talents 
	if char:GetAttribute("Element") ~= "Astral" or not char:GetAttribute("Mode2") then
		return nil
	end
	local moveset = SkillController.GetMoveset("Astral")
	if moveset and type(moveset.DodgeCharges) == "number" and moveset.DodgeCharges >= 1 then
		return math.floor(moveset.DodgeCharges)
	end
	return nil
end

local function SetIntent(char, intent)
	if not RunService:IsServer() then return end
	local SSModules = game:GetService("ServerStorage").Modules
	local IntentService = require(SSModules.Combat.IntentService)
	IntentService.SetIntent(char, nil, intent)
end



-- Astral Mode2 dash DISTANCE multiplier (Ut.CONFIG.DodgeDistanceMult).
-- Lazy read in the same shape as AstralDodgeCharges below: nil unless the
-- char is Astral Mode2 (or the moveset failed to load), which selects the
-- plain dodge speed everywhere else. The NUMBER lives in the moveset because
-- plan A3 forbids Astral fields on Movement/Data.lua.
local function AstralDashDistanceMult(char: Model): number?
	if char:GetAttribute("Element") ~= "Astral" or not char:GetAttribute("Mode2") then
		return nil
	end
	local moveset = SkillController.GetMoveset("Astral")
	if moveset and type(moveset.DodgeDistanceMult) == "number" and moveset.DodgeDistanceMult > 0 then
		return moveset.DodgeDistanceMult
	end
	return nil
end

local function CalculateDodgeSpeed(MovementObj: ClientTypes.MovementObj, isAir: boolean): number?
    local char = MovementObj.char
    if not char then return nil end 
    local baseSpeed = SpeedMods.GetDodgeSpeed(char)
    local astralDistMult = AstralDashDistanceMult(char)

    if astralDistMult then
        baseSpeed = baseSpeed * astralDistMult
    end
   
    if isAir then
        baseSpeed = baseSpeed * MovementData.Data.AirDodgeMultiplier
    end

    return baseSpeed
end


Dodge.CalculateDodgeSpeed = CalculateDodgeSpeed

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

    if HeldKey ~= "None" then
        local cam = GetCamera()
        if cam then
            local camCF = cam.CFrame
            local forward = camCF.LookVector
            local right = camCF.RightVector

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

function Dodge.Dodge(MovementObj: ClientTypes.MovementObj, isBoost: boolean?)
    if not MovementObj or not MovementObj.char or MovementObj:IsDodgeLike() then
        return
    end

    pcall(function() MovementObj:CancelConflictingActions("Dodge") end)

    local char = MovementObj.char
    local HRP = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    local isServer = RunService:IsServer()

    local myGen = (StopToken[MovementObj] or 0) + 1

    local chargeToConsume = false
    local astralCharges = AstralDodgeCharges(char)
    if astralCharges then
        local have = DodgeCharges[MovementObj]
        if have == nil then have = astralCharges end
        local stamp = DodgeCoolDowns[MovementObj]
        if have < astralCharges and (not stamp or os.clock() - stamp >= MovementData.Data.DodgeCooldown) then
            have = astralCharges -- cooldown expiry refills BOTH charges
        end
        if have <= 0 then
            return -- bank empty: the second dodge's cooldown is still running
        end
        DodgeCharges[MovementObj] = have
        chargeToConsume = true -- committed below (at the Dodging flag set)
    elseif DodgeCoolDowns[MovementObj] and os.clock() - DodgeCoolDowns[MovementObj] < MovementData.Data.DodgeCooldown then
        return
    end
    if not HRP or not hum then
        return
    end

    if not isServer then
        if ClientHelpful.CheckForAttributes(char, true, true, true, true, false, true, true, false) then
            return
        end
        if ClientHelpful.CheckStamina(char, "Dodge") then
            return
        end
    end

    local dashdir = Get3DMovement(MovementObj)
    local isAir = MovementObj.States.IsInAir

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
    -- Dodge committed (every kind -- ground/air/spot all pass through here):
    -- spend the Astral charge the gate above reserved. Early returns between
    -- the gate and this line (stamina, attributes, zero-direction air) never
    -- consume.
    if chargeToConsume then
        DodgeCharges[MovementObj] = (DodgeCharges[MovementObj] or 0) - 1
    end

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
            if not isServer then
                MovementObj:ServerRequest("Dodge", retained.Magnitude, nil, isBoost)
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

        -- DOUBLE JUMP -> AIR DODGE BONUS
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

        lv = Instance.new("LinearVelocity", HRP)
        lv.Name = "DashForce"
        lv.Attachment0 = att
        lv.MaxForce = math.huge

        local walkSpeed = SpeedMods.GetMovementSpeed(char, "WalkSpeed", "Walk")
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
        local decay = if isAir  then MovementData.Data.AirDodgeDuration - accel - 0.07 else MovementData.Data.DodgeDecayTime
        local cruiseEnd = MovementData.Data.DodgeCruiseEnd
        local totalDur = cruiseEnd + decay
        
        if isBoost and char:GetAttribute("Element") == "Astral" and char:GetAttribute("Mode2") then
            local moveset = SkillController.GetMoveset("Astral")
            if moveset and moveset.DodgeDuration then
                totalDur = moveset.DodgeDuration
            end
        end

        local retainedMag = retained.Magnitude
        local basePeak = DodgeSpeed * MovementData.Data.DodgePeakScale * speedFactor
        local peak = basePeak + retainedMag
        peak = math.max(peak, minCarry)

        if not isServer then
            MovementObj:ServerRequest("Dodge", retained.Magnitude, peak, isBoost)
        end

        local gravityCounter = Vector3.zero
        local launchDir: Vector3 = if dashdir.Magnitude > 0 then dashdir.Unit else Vector3.zero
        local flatDashDir: Vector3 = Vector3.zero
        if isAir then
            launchDir = airDir.Unit
            flatDashDir = Vector3.new(launchDir.X, 0, launchDir.Z)
            if flatDashDir.Magnitude > 0 then flatDashDir = flatDashDir.Unit end
        else
            launchDir = if dashdir.Magnitude > 0 then dashdir.Unit else Vector3.zero
        end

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

        lv.VectorVelocity = launchDir * peak + gravityCounter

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
            -- Anti-fling

            if HitWallHeadOn(char, HRP.Position, launchDir, peak, dt) then
                if conn then conn:Disconnect() end
                MovementObj.InfoTable.Dodge._CurveConn = nil
                lv:Destroy()
                return
            end
        end)
        -- Store for Stop() to disconnect
        ;MovementObj.InfoTable.Dodge._CurveConn = conn

        local budgetWindow = totalDur
        task.delay(budgetWindow, function()
            -- Token check
            if StopToken[MovementObj] ~= myGen then return end
            if MovementObj.IsActing.Dodging then
                MovementObj.IsActing.Dodging = false
                SetIntent(char, "None")
            end
        end)
    end

    if not isServer then
        local infoTable = { Action = "Dodge" }
        MovementObj:BarTween(infoTable)
    end

    local function Stop(reason: string?)
        -- Superseded stop (token mismatch): a newer Dodge() claimed the token
        -- at its assignment below, so every shared field this closure could
        -- touch -- Dodging flag, intent, flow, camera, InfoTable conns, wall
        -- chain, glide keeper -- now belongs to THAT dodge. Tear down only
        -- what THIS call owns (its animation track, its mover, its aligner),
        -- refresh the cooldown stamp (a finished dodge always arms the
        -- refill) and leave everything else alone. Reached by the old dodge's
        -- pending stopDur task after a cancel-then-redodge; the instances
        -- below were already destroyed by the cancel's full teardown, which
        -- is why the track ops are pcall'd (Instance:Destroy itself is
        -- idempotent).
        if StopToken[MovementObj] ~= myGen then
            if DodgeAnim then
                pcall(function() DodgeAnim:Stop() end)
                pcall(function() DodgeAnim:Destroy() end)
            end
            if lv then lv:Destroy(); lv = nil end
            if algin then algin:Destroy(); algin = nil end
            DodgeCoolDowns[MovementObj] = os.clock()
            return
        end
   
        if not MovementObj.IsActing.Dodging and not lv and not algin then return end

        local conn = MovementObj.InfoTable.Dodge._CurveConn
        if conn then
            pcall(function() conn:Disconnect() end)
            ;MovementObj.InfoTable.Dodge._CurveConn = nil
        end
        -- A stale glide keeper must never survive a fresh stop.
        do
            local glide = MovementObj.InfoTable.Dodge._GlideConn 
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
    -- Token claim: from HERE on this closure is the CURRENT Stop; older
    -- closures still pending see the mismatch above and take the stale path.
    StopToken[MovementObj] = myGen

    local dodgeType = MovementObj.InfoTable.Dodge.Type

    local stopDur = if dodgeType == "SpotDodge"
        then MovementData.Data.SpotDodgeDuration
        elseif dodgeType == "AirDodge"
        then MovementData.Data.DodgeCruiseEnd
            + (MovementData.Data.AirDodgeDuration - MovementData.Data.DodgeAccelTime - 0.07)
        else (MovementData.Data.DodgeCruiseEnd + MovementData.Data.DodgeDecayTime)

    if isBoost and char:GetAttribute("Element") == "Astral" and char:GetAttribute("Mode2") then
        local moveset = SkillController.GetMoveset("Astral")

        if moveset then
            if dodgeType == "SpotDodge" then
                if moveset.SpotDuration then
                    stopDur = moveset.SpotDuration
                end
            elseif moveset.DodgeDuration then
                stopDur = moveset.DodgeDuration
            end
        end
    end
    task.delay(stopDur, function()
        Stop()
    end)
end

function Dodge.DodgeCancel(MovementObj: ClientTypes.MovementObj)
    if not MovementObj or not MovementObj.IsActing.Dodging then return end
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

    local astralRefundMax = AstralDodgeCharges(char)
    if astralRefundMax then
        DodgeCharges[MovementObj] = math.min((DodgeCharges[MovementObj] or 0) + 1, astralRefundMax)
    else
        DodgeCoolDowns[MovementObj] = 0
    end

    if not isServer then
        MovementObj:ServerRequest("DodgeCancel")
    end
end

function Dodge.GetDodgeCharges(MovementObj)
    local char = MovementObj and MovementObj.char
    if not char then return 0 end
    local astralCharges = AstralDodgeCharges(char)
    if astralCharges then
        local have = DodgeCharges[MovementObj]
        if have == nil then have = astralCharges end
        local stamp = DodgeCoolDowns[MovementObj]
        if have < astralCharges and (not stamp or os.clock() - stamp >= MovementData.Data.DodgeCooldown) then
            have = astralCharges
        end
        return math.max(0, have)
    else

        return (DodgeCoolDowns[MovementObj] and os.clock() - DodgeCoolDowns[MovementObj] < MovementData.Data.DodgeCooldown) and 0 or 1
    end
end

return Dodge