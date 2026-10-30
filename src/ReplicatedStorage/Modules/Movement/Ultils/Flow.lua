local FlowManager = {}

--// Services
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RSModules = RS.Modules
local ClientTypes = require(RSModules.ClientTypes)
local MovementData = require(RSModules.Movement.Data)
local SpeedModule = require(RSModules.Movement.Ultils.Speed)
local MovementEvent: RemoteEvent = RS.Events.Movement

local Config = {
    SprintToWallRunBonus = 1.15,        
    WallRunToSprintCarry = 0.95,        
    SlideToJumpCarry = 1.0,             
    DashMomentumRetention = 0.85,       
    LandingMomentumRetention = 0.9,     

    SpeedLerpAlpha = 0.18,              
    GroundedLerpAlpha = 0.22,           
    AirborneLerpAlpha = 0.12,           

    IntentMemoryDuration = 0.35,        
    LandingGracePeriod = 0.2,           

    SprintRestoreDelay = 0.05,          

    FlowBonusDecay = 0.92,              
    MaxFlowBonus = 1.3,                 

    TransitionCushion = 0.12,            

    MomentumDecayRate = 4.5,
    MaxMomentumBonus = 0.45,
    BaseMomentum = 100,
    -- Speed-ceiling compensation knobs (2026-10-18): the heartbeat clamp is
    -- MaxFlowBonus * (BasePayback + MomentumCompensation * (poolScale - 1)),
    -- poolScale = MaxMomentum/BaseMomentum == AGLMult. BasePayback lifts the
    -- ceiling for EVERY AGL (1.10 -> base cap 1.43x); MomentumCompensation
    -- scales the extra headroom with the AGL-scaled pool (0.9 -> ~2.0x at AGL
    -- 99, paying back the AGL-curve nerf through earned momentum).
    BasePayback = 1.10,
    MomentumCompensation = 0.9,
    -- Combat mint (§5): pool points granted client-side on combat success
    -- (server tags only flip the FightingMomentum attribute + tint; the bar
    -- number lives here and combat never wrote to it before).
    CombatMomentum = {
        Dodge = 9,
        Hit = 5,
        Parry = 10,
    },
    -- Fighting Momentum (§4): while the server-held FightingMomentum attribute
    -- is true, only this fraction of the momentum-pool boost applies.
    -- FlowBonus chain/trick bonuses are untouched by design.
    FightingMomentumEfficiency = 0.5,

    MomentumRetainOnCrouch = 0.25,      
    CrouchMomentumDrainMultiplier = 2.5, 

    WallRunMomentumBase = 4,            
    WallRunMomentumRamp = 0.6,          
    WallRunMomentumEntry = 0,           
    
    -- Chain window: OnMechanicJump only increments while the previous event
    -- is younger than this, so an older ChainCount is stale by definition.
    ChainExpiry = 1.5,

    FlowDebug = false,
}

local ActiveFlows = setmetatable({}, { __mode = "k" })

local function IsPlayerActing(MovementObj: ClientTypes.MovementObj) : boolean
    local acting = MovementObj.IsActing
    local states = MovementObj.States
    
    return acting.Dodging 
        or acting.WallRunning 
        or acting.Climbing 
        or acting.IsSprinting 
        or acting.IsEXSprinting
        or states.ISSliding
end

local function VerifyFlowStructure(MovementObj: ClientTypes.MovementObj)
    if not ActiveFlows[MovementObj] then
        local flow = MovementObj.Flow
        -- AGL + per-action multiplier scaled walk speed so the whole lerp chain
        -- (walk, sprint, wallrun targets) is consistent on both client and server.
        local baseSpeed = MovementData.Data.WalkSpeed
        if MovementObj.char then
            baseSpeed = SpeedModule.GetMovementSpeed(MovementObj.char, "WalkSpeed", "Walk")
        end
        flow.FlowBonus = 1.0
        flow.Momentum = 0
        flow.MaxMomentum = SpeedModule.GetMaxMomentum(MovementObj.char)  --- scaled by AGL via SpeedModule
        flow.MobilityFactor = SpeedModule.GetMobilityFactor(MovementObj.char) -- baseline for the heartbeat's flip detector
        flow.CurrentSpeed = baseSpeed
        flow.TargetSpeed = baseSpeed
        flow.BaseSpeed = baseSpeed
        flow.ChainCount = 0
        flow.LastChainTime = 0
        flow.SprintIntentTime = 0
        flow.WasSprinting = false
        flow.IsTransitioning = false
        flow.LastMechanic = "None"
        flow.StoredVelocity = Vector3.zero
        flow.EntryVelocity = Vector3.zero
        flow.LerpConnection = nil
        flow.LastFlowSent = 1.0
        flow.LastFlowSentTime = 0
        flow.GlobalSpeedMult = 1
        flow.WallRunElapsed = 0

        ActiveFlows[MovementObj] = flow
    end
    return ActiveFlows[MovementObj]
end

function FlowManager.Cleanup(MovementObj: ClientTypes.MovementObj)
    if not MovementObj then return end
    local flow = ActiveFlows[MovementObj]
    if not flow then return end

    if flow.LerpConnection then
        flow.LerpConnection:Disconnect()
        flow.LerpConnection = nil
    end

    ActiveFlows[MovementObj] = nil
    MovementObj.Flow = nil
end

function FlowManager.StartSpeedLerp(MovementObj: ClientTypes.MovementObj)
    local flow = VerifyFlowStructure(MovementObj)
    local char = MovementObj.char
    if not char then return end
    
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end

    if flow.LerpConnection then
        flow.LerpConnection:Disconnect()
    end

    local debugTimer = 0

    flow.LerpConnection = RunService.Heartbeat:Connect(function(dt)
        if not hum or not hum.Parent then
            if flow.LerpConnection then flow.LerpConnection:Disconnect() end 
            return
        end

        local isGrounded = hum.FloorMaterial ~= Enum.Material.Air
        local lerpAlpha = isGrounded and Config.GroundedLerpAlpha or Config.AirborneLerpAlpha

        if flow.FlowBonus > 1.0 then
            flow.FlowBonus = math.max(1.0, flow.FlowBonus * (Config.FlowBonusDecay ^ dt))
        end

        -- CHAIN EXPIRY (ResetChain's wiring): the increment window alone left
        -- ChainCount stale forever, so the SECOND event after a quiet spell
        -- re-materialised a full bonus. The count dies with the window; the
        -- bonus itself is never snapped here -- FlowBonusDecay glides it
        -- home (a snap would drop earned speed in a single frame mid-idle).
        if flow.ChainCount > 0 and (os.clock() - flow.LastChainTime) > Config.ChainExpiry then
            FlowManager.ResetChain(MovementObj)
        end

        -- CLIENT -> SERVER FLOW SYNC: push the live flow bonus so the server can
        -- restore mobility with it (ResetMobility). Throttled: only on meaningful
        -- change or at most every 0.25s. Never fired on the server itself.
        if RunService:IsClient() then
            local roundedBonus = math.floor(flow.FlowBonus * 100 + 0.5) / 100
            local now = os.clock()
            if math.abs(roundedBonus - flow.LastFlowSent) >= 0.01 or (now - flow.LastFlowSentTime) >= 0.25 then
                flow.LastFlowSent = roundedBonus
                flow.LastFlowSentTime = now
                MovementEvent:FireServer("FlowUpdate", roundedBonus)
            end
        end

        -- MOMENTUM PROFILE HANDLING
        if MovementObj.States.IsCrouching then
            flow.Momentum = math.max(0, flow.Momentum - (Config.MomentumDecayRate * Config.CrouchMomentumDrainMultiplier * dt))
        elseif MovementObj.States.ISSliding then
            -- the slide loop owns momentum while sliding (flat/uphill drains, downhill gains) --
            -- sprint must NOT refill against it, or flat slides gain momentum.
        elseif MovementObj.IsActing.WallRunning then
            flow.WallRunElapsed += dt
            local rampGain = Config.WallRunMomentumBase + (flow.WallRunElapsed * Config.WallRunMomentumRamp)
            flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + (rampGain * dt))
        elseif MovementObj.IsActing.IsEXSprinting then
            flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + (10 * dt))
        elseif MovementObj.IsActing.IsSprinting then
            flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + (7 * dt))
        elseif not IsPlayerActing(MovementObj) and flow.Momentum > 0 then
            flow.Momentum = math.max(0, flow.Momentum - (Config.MomentumDecayRate * dt))
        end

        -- LIVE POOL SCALE: MaxMomentum used to be a spawn snapshot, which made
        -- the IsLow pool-halving and the mode2 pool scale dead mid-life. AGL,
        -- StatMult, IsLow and InCombat all feed GetMaxMomentum, so re-derive it
        -- every frame and take the cheap path (one compare) when nothing moved.
        -- Clamping Momentum to the new max also fires the Flow proxy's
        -- "Momentum" signal, which is what repaints the StaminaBars fill.
        local maxMomentum = SpeedModule.GetMaxMomentum(char)
        if maxMomentum ~= flow.MaxMomentum then
            flow.MaxMomentum = maxMomentum
            flow.Momentum = math.min(flow.Momentum, flow.MaxMomentum)
        end

        -- LIVE MOBILITY DEBUFF: TargetSpeed is a snapshot taken at action start,
        -- so the getters' combat factor would only land at the NEXT action
        -- boundary. Detect the flip and re-derive the target for the active
        -- state -- idempotent, because the getters are the only speed source
        -- (no ratio math, no double-application path). Slides, dodges and
        -- wallruns own their speed, so they are guarded out -- a wallrun's
        -- target IS its entry speed (OnWallRunStart), a flip must not stomp
        -- it with a walk/sprint getter mid-run.
        if
            not MovementObj.States.ISSliding
            and not MovementObj:IsDodgeLike()
            and not MovementObj.IsActing.WallRunning
        then
            local mobilityFactor = SpeedModule.GetMobilityFactor(char)
            if mobilityFactor ~= flow.MobilityFactor then
                flow.MobilityFactor = mobilityFactor
                if MovementObj.IsActing.IsEXSprinting then
                    flow.TargetSpeed = SpeedModule.GetMovementSpeed(char, "ExSprintSpeed", "Sprint")
                elseif MovementObj.IsActing.IsSprinting then
                    flow.TargetSpeed = SpeedModule.GetMovementSpeed(char, "SprintSpeed", "Sprint")
                else
                    flow.TargetSpeed = SpeedModule.GetMovementSpeed(char, "WalkSpeed", "Walk")
                end
                flow.BaseSpeed = flow.TargetSpeed
            end
        end

        flow.CurrentSpeed = flow.CurrentSpeed + (flow.TargetSpeed - flow.CurrentSpeed) * lerpAlpha

        -- One implementation of the flow's speed maths: the heartbeat and any
        -- action that reads the flow live both go through GetFlowSpeeds, so
        -- the momentum ramp and the chain bonus cannot drift apart.
        local finalSpeed, clampedSpeed = FlowManager.GetFlowSpeeds(MovementObj)

        -- GLOBAL MECHANIC DEBUG MONITOR (Throttled to every 100ms)
        local acting = MovementObj.IsActing
        local states = MovementObj.States
        local isAnyMechanicActive = acting.Dodging or acting.WallRunning or acting.Climbing or acting.IsSprinting or acting.IsEXSprinting or states.ISSliding

        if Config.FlowDebug and (isAnyMechanicActive or flow.IsTransitioning) then
            debugTimer += dt
            if debugTimer >= 0.1 then
                debugTimer = 0
                
                -- Determine active mechanic string for accurate reporting
                local currentActiveLabel = "Idle/None"
                if acting.IsEXSprinting then currentActiveLabel = "EXSprint"
                elseif acting.IsSprinting then currentActiveLabel = "Sprint"
                elseif acting.Dodging then currentActiveLabel = "Dodge"
                elseif acting.WallRunning then currentActiveLabel = "WallRun"
                elseif acting.Climbing then currentActiveLabel = "Climb"
                elseif states.ISSliding then currentActiveLabel = "Slide"
                end

                print(string.format(
                    "[FLOW DEBUG] ActiveMec: %s | LastMec: %s | TargetSpd: %.1f | CurSpd: %.1f | FlowBonus: %.2f | Momentum: %.1f | FinalSpd: %.1f | Clamped: %.1f | Locked: %s | Grounded: %s",
                    currentActiveLabel,
                    tostring(flow.LastMechanic),
                    flow.TargetSpeed,
                    flow.CurrentSpeed,
                    flow.FlowBonus,
                    flow.Momentum,
                    finalSpeed,
                    clampedSpeed,
                    tostring(flow.IsTransitioning),
                    tostring(isGrounded)
                ))
            end
        end

        -- SPEED ASSIGNMENT & OVERRIDE SAFETY GUARD
        if MovementObj.States.IsCrouching then
            hum.WalkSpeed = SpeedModule.GetMovementSpeed(MovementObj.char, "CrouchSpeed", "Crouch")
        elseif MovementObj:IsDodgeLike() then
            hum.WalkSpeed = flow.BaseSpeed
        elseif not flow.IsTransitioning then
            hum.WalkSpeed = clampedSpeed
        end
    end)
end


function FlowManager.MarkSprinting(MovementObj: ClientTypes.MovementObj, isSprinting: boolean)
    local flow = VerifyFlowStructure(MovementObj)
    flow.WasSprinting = isSprinting
    flow.SprintIntentTime = os.clock() 
end

function FlowManager.ShouldRestoreSprint(MovementObj: ClientTypes.MovementObj): boolean
    local flow = ActiveFlows[MovementObj]
    if not flow then return false end
    local timeSinceIntent = os.clock() - flow.SprintIntentTime
    return flow.WasSprinting and timeSinceIntent < Config.IntentMemoryDuration
end

function FlowManager.ClearIntent(MovementObj: ClientTypes.MovementObj)
    local flow = ActiveFlows[MovementObj]
    if not flow then return end

    flow.WasSprinting = false
    flow.SprintIntentTime = 0
end

function FlowManager.StoreVelocity(MovementObj: ClientTypes.MovementObj, velocityMultiplier: number?)
    local flow = VerifyFlowStructure(MovementObj)
    local hrp = MovementObj.char:FindFirstChild("HumanoidRootPart") :: BasePart
    if not hrp then return end

    local multiplier = velocityMultiplier or 1.0
    flow.StoredVelocity = hrp.AssemblyLinearVelocity * multiplier
    flow.EntryVelocity = hrp.AssemblyLinearVelocity
end

function FlowManager.GetStoredVelocity(MovementObj: ClientTypes.MovementObj): Vector3
    local flow = ActiveFlows[MovementObj]
    return flow and flow.StoredVelocity or Vector3.zero
end

function FlowManager.ApplyStoredMomentum(MovementObj: ClientTypes.MovementObj, additive: boolean?)
    local flow = ActiveFlows[MovementObj]
    local hrp = MovementObj.char:FindFirstChild("HumanoidRootPart") :: BasePart
    if not flow or not hrp then return end

    if additive then
        hrp.AssemblyLinearVelocity += flow.StoredVelocity
    else
        hrp.AssemblyLinearVelocity = flow.StoredVelocity
    end
end

function FlowManager.OnSprintStart(MovementObj: ClientTypes.MovementObj, sprintSpeed: number, isEXSprint: boolean)
    local flow = VerifyFlowStructure(MovementObj)

    FlowManager.MarkSprinting(MovementObj, true)

    flow.TargetSpeed = sprintSpeed
    flow.BaseSpeed = sprintSpeed
    
    if isEXSprint then
        flow.LastMechanic = "ExSprint"
    else
        flow.LastMechanic = "Sprint"
    end

    local hrp = MovementObj.char:FindFirstChild("HumanoidRootPart") :: BasePart
    if hrp then
        local currentVel = hrp.AssemblyLinearVelocity
        if currentVel.Magnitude > sprintSpeed then
            flow.CurrentSpeed = math.min(currentVel.Magnitude, sprintSpeed * 1.3)
        end
    end
end

function FlowManager.OnSprintStop(MovementObj: ClientTypes.MovementObj, walkSpeed: number)
    local flow = VerifyFlowStructure(MovementObj)

    local hrp = MovementObj.char:FindFirstChild("HumanoidRootPart") :: BasePart
    if hrp then
        flow.StoredVelocity = hrp.AssemblyLinearVelocity * Config.DashMomentumRetention
        flow.EntryVelocity = hrp.AssemblyLinearVelocity
    end

    flow.TargetSpeed = walkSpeed
    flow.BaseSpeed = walkSpeed
end

function FlowManager.OnWallRunStart(MovementObj: ClientTypes.MovementObj, wallrunSpeed: number, wasSprinting: boolean)
    local flow = VerifyFlowStructure(MovementObj)

    if wasSprinting then
        FlowManager.MarkSprinting(MovementObj, true)
    end

    flow.LastMechanic = "WallRun"
    flow.IsTransitioning = true

    if os.clock() - flow.LastChainTime < 1.0 then 
        flow.ChainCount = math.min(7, flow.ChainCount + 1)
        flow.FlowBonus = math.min(Config.MaxFlowBonus, 1.0 + (flow.ChainCount * 0.05))
    else
        flow.ChainCount = 1
        flow.FlowBonus = 1.0
    end

    flow.LastChainTime = os.clock()
    flow.WallRunElapsed = 0
    if Config.WallRunMomentumEntry > 0 then
        flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + Config.WallRunMomentumEntry)
    end

    local speedMult = wasSprinting and Config.SprintToWallRunBonus or 1.0
    local finalSpeed = wallrunSpeed * speedMult

    -- STRUCTURAL (step 2): the run owns its speed, so it also owns the flow's
    -- target while it lives. Targeting used to stay at the pre-run walk/sprint
    -- value: CurrentSpeed lerped at the wrong state for the whole run and the
    -- live getter had no wallrun speed to scale, so the momentum ramp and the
    -- chain bonus never reached the run.
    FlowManager.SetTargetSpeed(MovementObj, finalSpeed)
    flow.BaseSpeed = finalSpeed
    flow.CurrentSpeed = finalSpeed

    return finalSpeed
end

function FlowManager.OnWallRunEnd(MovementObj: ClientTypes.MovementObj, onSprintRestore: () -> ())
    local flow = ActiveFlows[MovementObj]
    local char = MovementObj.char
    if not flow or not char then return end 
    
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end

    flow.IsTransitioning = false
    flow.WallRunElapsed = 0
    FlowManager.StoreVelocity(MovementObj, Config.WallRunToSprintCarry)

    -- Hand the target back: the run owned it while it lived (OnWallRunStart).
    -- State-aware like the re-derive -- sprint flags may still be lit from
    -- entry, and the restore below upgrades to sprint 0.05s later anyway.
    -- CurrentSpeed is NOT snapped: the grounded lerp glides it off run speed.
    local walkSpeed = SpeedModule.GetMovementSpeed(char, "WalkSpeed", "Walk") or MovementData.Data.WalkSpeed
    local targetSpeed = walkSpeed
    if MovementObj.IsActing.IsEXSprinting then
        targetSpeed = SpeedModule.GetMovementSpeed(char, "ExSprintSpeed", "Sprint") or walkSpeed
    elseif MovementObj.IsActing.IsSprinting then
        targetSpeed = SpeedModule.GetMovementSpeed(char, "SprintSpeed", "Sprint") or walkSpeed
    end
    FlowManager.SetTargetSpeed(MovementObj, targetSpeed)
    flow.BaseSpeed = targetSpeed

    task.delay(Config.SprintRestoreDelay, function()
        if FlowManager.ShouldRestoreSprint(MovementObj) then
            if hum.MoveDirection.Magnitude > 0 then
                onSprintRestore()
            end
        end
    end)
end

function FlowManager.OnSlideStart(MovementObj: ClientTypes.MovementObj)
    local flow = VerifyFlowStructure(MovementObj)

    if MovementObj.IsActing.IsSprinting or MovementObj.IsActing.IsEXSprinting then
        FlowManager.MarkSprinting(MovementObj, true)
    end

    flow.LastMechanic = "Slide"
    flow.IsTransitioning = true
    flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + (MovementData.Data.SlideEntryMomentumGain or 2))

    FlowManager.StoreVelocity(MovementObj, 1.0)
end

function FlowManager.OnSlideEnd(MovementObj: ClientTypes.MovementObj, onSprintRestore: () -> ())
    local flow = ActiveFlows[MovementObj]
    local char = MovementObj.char
    if not flow or not char then return end
    
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end

    flow.IsTransitioning = false

    -- Hand the target back (the documented slide gap: TargetSpeed/BaseSpeed
    -- used to stay stale after a slide). Normalize to the live state;
    -- CurrentSpeed is left to the grounded lerp.
    local walkSpeed = SpeedModule.GetMovementSpeed(char, "WalkSpeed", "Walk") or MovementData.Data.WalkSpeed
    local targetSpeed = walkSpeed
    if MovementObj.IsActing.IsEXSprinting then
        targetSpeed = SpeedModule.GetMovementSpeed(char, "ExSprintSpeed", "Sprint") or walkSpeed
    elseif MovementObj.IsActing.IsSprinting then
        targetSpeed = SpeedModule.GetMovementSpeed(char, "SprintSpeed", "Sprint") or walkSpeed
    end
    FlowManager.SetTargetSpeed(MovementObj, targetSpeed)
    flow.BaseSpeed = targetSpeed

    task.delay(Config.SprintRestoreDelay, function()
        if FlowManager.ShouldRestoreSprint(MovementObj) then
            if hum.MoveDirection.Magnitude > 0 then
                onSprintRestore()
            end
        end
    end)
end

function FlowManager.OnCrouchStart(MovementObj: ClientTypes.MovementObj, retain: number?)
    local flow = VerifyFlowStructure(MovementObj)
    local char = MovementObj.char
    if not char then return end

    local keep = retain or Config.MomentumRetainOnCrouch
    flow.LastMechanic = "Crouch"
    flow.IsTransitioning = true
    flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum * keep)
    flow.FlowBonus = 1.0
    flow.ChainCount = 0
    -- AGL/mobility SCALED crouch speed: the heartbeat writes the getter, so
    -- the raw knob here was a second, different number for one state.
    local crouchSpeed = SpeedModule.GetMovementSpeed(char, "CrouchSpeed", "Crouch")
        or MovementData.Data.CrouchSpeed
    flow.TargetSpeed = crouchSpeed
    flow.BaseSpeed = crouchSpeed
    flow.CurrentSpeed = crouchSpeed
end

function FlowManager.OnCrouchEnd(MovementObj: ClientTypes.MovementObj, walkSpeed: number?)
    local flow = ActiveFlows[MovementObj]
    local char = MovementObj.char
    if not flow or not char then return end

    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end

    flow.IsTransitioning = false

    local target = walkSpeed
    if not target then
        target = MovementData.Data.WalkSpeed
        if MovementObj.char then
            target = SpeedModule.GetMovementSpeed(MovementObj.char, "WalkSpeed", "Walk")
        end
    end
    flow.TargetSpeed = target
    flow.BaseSpeed = target
    flow.CurrentSpeed = target
    hum.WalkSpeed = target
end

function FlowManager.OnDodgeStart(MovementObj: ClientTypes.MovementObj)
    local flow = VerifyFlowStructure(MovementObj)

    if MovementObj.IsActing.IsSprinting or MovementObj.IsActing.IsEXSprinting then
        FlowManager.MarkSprinting(MovementObj, true)
    end

    flow.LastMechanic = "Dodge"
    flow.IsTransitioning = true

    
    FlowManager.StoreVelocity(MovementObj)
end

function FlowManager.OnDive(MovementObj: ClientTypes.MovementObj)
    -- Dive stance entry: mirrors OnDodgeStart (sprint intent, transition lock,
    -- velocity snapshot) but tagged "Dive" so chain accounting stays honest
    -- and the DoubleJump air-bonus window is never consumed by diving.
    local flow = VerifyFlowStructure(MovementObj)

    if MovementObj.IsActing.IsSprinting or MovementObj.IsActing.IsEXSprinting then
        FlowManager.MarkSprinting(MovementObj, true)
    end

    flow.LastMechanic = "Dive"
    flow.IsTransitioning = true

    FlowManager.StoreVelocity(MovementObj)
end

function FlowManager.OnDodgeEnd(MovementObj: ClientTypes.MovementObj, OnSprintRestore: () -> ())
    local flow = ActiveFlows[MovementObj]
    local char = MovementObj.char
    if not flow or not char then return end
    
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end

    flow.IsTransitioning = false

    

    task.delay(Config.SprintRestoreDelay, function()
        if FlowManager.ShouldRestoreSprint(MovementObj) then
            if hum.MoveDirection.Magnitude > 0 then
                OnSprintRestore()
            end
        end
    end)
end

function FlowManager.OnLanding(MovementObj: ClientTypes.MovementObj, OnSprintRestore: () -> (), fallVelocity: number)
    local flow = VerifyFlowStructure(MovementObj)
    local char = MovementObj.char
    local HRP = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    
    if not HRP or not hum then return end

    local velMagnitude = HRP.AssemblyLinearVelocity.Magnitude
    if velMagnitude > flow.BaseSpeed then
        flow.StoredVelocity = HRP.AssemblyLinearVelocity * Config.LandingMomentumRetention
        flow.CurrentSpeed = math.min(velMagnitude * Config.LandingMomentumRetention, flow.BaseSpeed * 1.5)
    end

    task.delay(Config.LandingGracePeriod, function()
        if FlowManager.ShouldRestoreSprint(MovementObj) then
            if hum.MoveDirection.Magnitude > 0 then
                OnSprintRestore()
            end
        end
    end)
end

function FlowManager.OnMechanicJump(MovementObj: ClientTypes.MovementObj, mechanicName: string)
    local flow = VerifyFlowStructure(MovementObj)

    if os.clock() - flow.LastChainTime < 1.5 then
        flow.ChainCount = math.min(7, flow.ChainCount + 1)
        flow.FlowBonus = math.min(Config.MaxFlowBonus, 1.0 + (flow.ChainCount * 0.08))
    end 
    
    flow.LastChainTime = os.clock()
end

function FlowManager.OnDoubleJump(MovementObj: ClientTypes.MovementObj)
    local flow = VerifyFlowStructure(MovementObj)

    FlowManager.OnMechanicJump(MovementObj, "DoubleJump")
    flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + 10)
end

-- Combat mint (§5): client-side pool gain on combat success. Called from the
-- client's MovementEvent handler on targeted server remotes ("HitLanded" /
-- "DodgeLanded" / "ParryLanded") — never from VFX broadcasts, which can't
-- attribute who earned it.
function FlowManager.OnCombatSuccess(MovementObj: ClientTypes.MovementObj, kind: string)
    local flow = VerifyFlowStructure(MovementObj)
    local gain = Config.CombatMomentum[kind] or 0
    if gain > 0 then
        flow.Momentum = math.min(flow.MaxMomentum, flow.Momentum + gain)
    end
end

function FlowManager.GetFlowBonus(MovementObj: ClientTypes.MovementObj): number
    local flow = ActiveFlows[MovementObj]
    return flow and flow.FlowBonus or 1.0
end

--- The flow's LIVE speed: the current speed scaled by the chain bonus, the
--- momentum multiplier and the global multiplier, clamped to the
--- momentum-scaled ceiling. Returns the unclamped and the clamped value.
---
--- This exists because the actions used to snapshot the flow's target ONCE at
--- entry and keep it for the action's whole life, which made the flow's
--- momentum ramp and chain bonus dead for them. An action that owns its own
--- speed reads THIS instead, so momentum actually reaches it.
function FlowManager.GetFlowSpeeds(MovementObj: ClientTypes.MovementObj): (number, number)
    local flow = ActiveFlows[MovementObj]
    if not flow then
        return 0, 0
    end

    local char = MovementObj.char
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local fighting = hum and hum.Parent and hum.Parent:GetAttribute("FightingMomentum") == true
    local efficiency = if fighting then Config.FightingMomentumEfficiency else 1.0

    local momentumCeiling = if flow.MaxMomentum > 0 then flow.MaxMomentum / Config.BaseMomentum else 1.0
    local clampMult = Config.MaxFlowBonus
        * (Config.BasePayback + Config.MomentumCompensation * (momentumCeiling - 1))
    local momentumMultiplier = 1.0 + ((flow.Momentum / Config.BaseMomentum) * Config.MaxMomentumBonus * efficiency)
    local finalSpeed = flow.CurrentSpeed * flow.FlowBonus * momentumMultiplier * flow.GlobalSpeedMult
    local clampedSpeed = math.clamp(finalSpeed, 0, flow.TargetSpeed * clampMult * flow.GlobalSpeedMult)

    return finalSpeed, clampedSpeed
end

function FlowManager.GetChainCount(MovementObj: ClientTypes.MovementObj): number
    local flow = ActiveFlows[MovementObj]
    return flow and flow.ChainCount or 0
end

--- Reset the chain SLOT (the count). The bonus is deliberately NOT snapped:
--- FlowBonusDecay glides FlowBonus home, and a hard snap would drop earned
--- speed in a single frame mid-idle (the heartbeat calls this on expiry).
--- A future combo mechanic that needs an immediate wipe can zero
--- flow.FlowBonus itself.
function FlowManager.ResetChain(MovementObj: ClientTypes.MovementObj)
    local flow = ActiveFlows[MovementObj]
    if not flow then return end

    flow.ChainCount = 0
end

function FlowManager.SetTargetSpeed(MovementObj: ClientTypes.MovementObj, speed: number)
    local flow = VerifyFlowStructure(MovementObj)
    flow.TargetSpeed = speed
end

function FlowManager.SetLocked(MovementObj: ClientTypes.MovementObj, locked: boolean)
    local flow = VerifyFlowStructure(MovementObj)
    flow.IsTransitioning = locked
end

Players.PlayerRemoving:Connect(function(player)
    for obj, _ in pairs(ActiveFlows) do
        if obj.identifer == player or (obj.char and Players:GetPlayerFromCharacter(obj.char) == player) then
            FlowManager.Cleanup(obj)
        end
    end
end)

FlowManager.Config = Config

return FlowManager