local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local SFX = game:GetService("SoundService")
local SS = game:GetService("ServerStorage")

local RSModules = RS.Modules
local Helpful = require(SS.Modules.Other.Helpful)
local Movement = require(RSModules.Movement.Objects.Movement)
local SoundsModule = require(RSModules.Combat.SoundsModule)
local Flowmanager = require(RSModules.Movement.Ultils.Flow)
local MovementData = require(RSModules.Movement.Data)
local StatusEffects = require(SS.Modules.StatusEffectsModule)
local Validator = require(SS.Modules.Movement.MovementValidator)
local DodgeModule = require(RSModules.Movement.Mechnanics.Dodge)
local SpeedMods = require(RSModules.Movement.Ultils.Speed)
local CombatHelper = require(SS.Modules.Combat.CombatHelper)
local PassiveManger = require(SS.Modules.Combat.PassiveManger)
local Net = require(RSModules.Net.NetworkModule)

local Events = RS.Events
local MovementEvent: RemoteEvent = Events.Movement
-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
-- Boot guarantee: this script runs at server start, so requiring here
-- creates BytenetStorage/VFX + packet IDs before any client requires it.
local VFX = require(RS.Modules.Net.VFX)

local WeaponAnims = RS.Animations.Weapons

local ActiveDodges = {}
local ActiveDives = {}
local ClimbTimers = {}
local ActiveSlideTrails = {}

local ActiveExSprintTracks: { [Model]: { track: AnimationTrack?, markerConn: RBXScriptConnection?, playedConn: RBXScriptConnection? } } = {}

local function CleanupExSprintTrack(char: Model?)
	if not char then
		return
	end
	local data = ActiveExSprintTracks[char]
	if data then
		if data.markerConn then
			data.markerConn:Disconnect()
		end
		if data.playedConn then
			data.playedConn:Disconnect()
		end
		ActiveExSprintTracks[char] = nil
	end
end

local function BindExSprintEmit(char: Model, track: AnimationTrack)
	local existing = ActiveExSprintTracks[char]
	if existing and existing.track == track then
		return
	end
	CleanupExSprintTrack(char)

	local markerConn = track:GetMarkerReachedSignal("Emit"):Connect(function()
		if char:GetAttribute("IsEXSprinting") then
			Net.Ex_Sprint({ char = char }, HRP.CFrame)
		end
	end)

	ActiveExSprintTracks[char] = {
		track = track,
		markerConn = markerConn,
	}

	track.Stopped:Once(function()
		local current = ActiveExSprintTracks[char]
		if current and current.track == track then
			CleanupExSprintTrack(char)
		end
	end)
end

local function CheckAndBindExSprintAnim(char: Model)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end

	local currentWeapon = char:GetAttribute("CurrentWeapon")
	local weaponFolder = currentWeapon and WeaponAnims:FindFirstChild(currentWeapon)
	local movementFolder = weaponFolder and weaponFolder:FindFirstChild("Movement")
	local walkCycles = movementFolder and movementFolder:FindFirstChild("WalkCycles")
	local normalFolder = walkCycles and walkCycles:FindFirstChild("Normal")
	local targetAnim = normalFolder and normalFolder:FindFirstChild("Sprint")
	if not targetAnim or not targetAnim:IsA("Animation") then
		return
	end

	-- 1. Check if the Sprint track is already playing on the replicated Animator
	for _, track in animator:GetPlayingAnimationTracks() do
		if track.Animation and track.Animation.AnimationId == targetAnim.AnimationId then
			BindExSprintEmit(char, track)
			return
		end
	end

	-- 2. Otherwise, wait once for the track to replicate (prevents duplicate listeners on 0.5s ticks)
	local existing = ActiveExSprintTracks[char]
	if existing and existing.playedConn then
		return
	end

	local playedConn: RBXScriptConnection
	playedConn = animator.AnimationPlayed:Connect(function(track)
		if not char.Parent or not char:GetAttribute("IsEXSprinting") then
			CleanupExSprintTrack(char)
			return
		end

		if track.Animation and track.Animation.AnimationId == targetAnim.AnimationId then
			BindExSprintEmit(char, track)
		end
	end)

	ActiveExSprintTracks[char] = {
		playedConn = playedConn,
	}
end

local function CleanupForPlayer(plr: Player)
	ActiveDodges[plr] = nil
	ActiveDives[plr] = nil
	ActiveSlideTrails[plr] = nil
	CleanupExSprintTrack(plr.Character)
end

-- Named (not an anonymous callback) so the landing-race rejection below can
-- re-invoke it: the retry re-runs the FULL validation gate against the
-- server's then-current landing stamp. retriesLeft is server-side only --
-- it is never read from client args.
local function HandleMovementEvent(plr, action, retriesLeft, ...)
	local char = plr.Character
	if not char then
		return
	end

	--// Validation gate: provable spoofs get logged (debug: no kick), anything else is dropped.
	local ok, reason = Validator.Validate(plr, action, ...)
	if not ok then
		-- TEST TELEGRAPH (Data.GroundBounceDebug): non-spoof rejections are
		-- silent by design (ShouldKick is false for blocked/rate/untracked),
		-- and the GroundBounce branch's own warn only fires when rejection
		-- happens INSIDE that branch. Without this line a bounce rejected at
		-- the gate produced zero server output while the client printed
		-- "fired" -- the exact silence this trace exists to break.
		if action == "GroundBounce" and MovementData.Data.GroundBounceDebug then
			warn(string.format(
				"[GroundBounce] server validator rejected %s: %s -- not armed",
				plr.Name,
				tostring(reason)
			))
		end
		-- LANDING RACE RECOVERY (2026-11-09): reason "pending_landing" means
		-- the server was still airborne when the remote arrived -- its own
		-- Landed StateChanged fires the same millisecond but after the
		-- network phase, so a legal bounce read the PREVIOUS landing's
		-- stamp (repro log: "landed 11.91s ago" on a legal 328-stud fall).
		-- Re-validate shortly; once the stamp lands the retry arms the
		-- bounce normally. Two retries max per remote -- a genuine mid-air
		-- spoof is still airborne on every one and stays rejected.
		if reason == "pending_landing" and retriesLeft > 0 then
			if MovementData.Data.GroundBounceDebug then
				warn(string.format(
					"[GroundBounce] landing race for %s -- re-validating in 0.05s (%d left)",
					plr.Name,
					retriesLeft - 1
				))
			end
			task.delay(0.05, HandleMovementEvent, plr, action, retriesLeft - 1, ...)
		end
		if Validator.ShouldKick(reason) then
			warn(string.format("[ANTI-CHEAT] %s illegal movement action: %s", plr.Name, tostring(action)))
		end
		return
	end

	local Humanoid = char:FindFirstChildOfClass("Humanoid")
	local CurrentWeapon = char:GetAttribute("CurrentWeapon")
	local HRP: Part = char.HumanoidRootPart
	local Torso = char.Torso
	local MovementObj = Movement.GetMovementObj(plr)

	if action == "SprintStart" then
		char:SetAttribute("Sprinting", true)
		if MovementObj then
			MovementObj.IsActing.IsSprinting = true
		end
	end

	if action == "SprintEnd" then
		char:SetAttribute("Sprinting", false)
		char:SetAttribute("IsEXSprinting", false)
		CleanupExSprintTrack(char)
		if MovementObj then
			MovementObj.IsActing.IsSprinting = false
			MovementObj.IsActing.IsEXSprinting = false
		end
	end

	if action == "WallRunStart" then
		-- A movement action taking over must not let a buffered M1 fire after it.
		CombatHelper.ClearSwingQueue(plr)
		if MovementObj then
			MovementObj.IsActing.WallRunning = true
		end
		Validator.ResetJumps(plr)
		-- Wallrun fall protection: reset peak at start so long glides don't insta-kill on drop
		pcall(function()
			require(SS.Modules.Movement.FallDamage).ResetPeak(char)
		end)
	end

	if action == "WallRunEnd" then
		if MovementObj then
			MovementObj.IsActing.WallRunning = false
		end
	end

	if action == "LedgeHold" then
		if not Humanoid or not HRP then
			return
		end
		local ledgeArg, intoWallArg = ...
		local LedgeY: number
		local HorizontalLedgeFoward: Vector3

		if typeof(ledgeArg) == "Vector3" and typeof(intoWallArg) == "Vector3" then
			LedgeY = ledgeArg.Y
			HorizontalLedgeFoward = Vector3.new(intoWallArg.X, 0, intoWallArg.Z).Unit
		else
			local ledge = ledgeArg
			if not ledge then
				return
			end
			HorizontalLedgeFoward = Vector3.new((-ledge.CFrame.LookVector).X, 0, (-ledge.CFrame.LookVector).Z).Unit
			LedgeY = ledge.Position.Y
		end

		local LedgeHoldAnimation = Humanoid.Animator:loadAnimation(WeaponAnims[CurrentWeapon].Movement.LedgeGrab)

		HRP.Anchored = true
		Humanoid.AutoRotate = false
		local yOffset = -1.5
		local LedgeDistance = MovementData.Data.LedgeDistance

		local currentXZ = Vector3.new(HRP.Position.X, 0, HRP.Position.Z)
		local offset = currentXZ + HorizontalLedgeFoward * -LedgeDistance
		local finalPostion = Vector3.new(offset.X, LedgeY + yOffset, offset.Z)

		local lookat = finalPostion + HorizontalLedgeFoward
		HRP.CFrame = CFrame.new(finalPostion, lookat)

		LedgeHoldAnimation:Play(0.3)
	end

	if action == "ReleaseLedge" then
		local Vault = ...
		for i, anim in Humanoid:GetPlayingAnimationTracks() do
			if anim.Name == "LedgeGrab" then
				anim:Stop()
			end
		end

		if Vault then
			local jumpAnim = Humanoid.Animator:LoadAnimation(WeaponAnims[CurrentWeapon].Movement.Vault)
			jumpAnim:Play()
			HRP.Anchored = false
			Humanoid.AutoRotate = true

			local bv = Instance.new("BodyVelocity")
			bv.Velocity = HRP.CFrame.LookVector * SpeedMods.GetJumpSpeed(char, "VaultBoost")
				+ Vector3.new(0, SpeedMods.GetJumpSpeed(char, "VaultUp"), 0)
			bv.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
			bv.P = 1250
			bv.Parent = HRP
			Debris:AddItem(bv, MovementData.Data.VaultDuration)

			SoundsModule.PlaySound(SFX.SFX.Movement.LeapSound, HRP)

			Net.Highlight({
				char = char,
				duration = 0.9,
				fill = Color3.fromRGB(173, 173, 173),
				outline = Color3.fromRGB(176, 175, 175),
			}, HRP.CFrame)
		else
			HRP.Anchored = false
			Humanoid.AutoRotate = true
		end
	end

	if action == "CrouchStart" then
		if MovementObj.States.IsCrouching then
			return
		end
		SoundsModule.PlaySound(SFX.SFX.Movement.Crouch, Torso)
		MovementObj.States.IsCrouching = true
		Flowmanager.OnCrouchStart(MovementObj)
	end

	if action == "CrouchEnd" then
		if not MovementObj.States.IsCrouching then
			return
		end
		SoundsModule.PlaySound(SFX.SFX.Movement.GetUp, Torso)
		MovementObj.States.IsCrouching = false
		Flowmanager.OnCrouchEnd(MovementObj)
	end

	if action == "SlideStart" then
		if MovementObj then
			MovementObj.States.ISSliding = true
			Flowmanager.OnSlideStart(MovementObj)
			Net.Trail({ char = char }, HRP.CFrame)
			ActiveSlideTrails[plr] = true
		end
	end

	if action == "SlideEnd" then
		if MovementObj then
			MovementObj.States.ISSliding = false
			Flowmanager.OnSlideEnd(MovementObj, function() end)
		end
		if ActiveSlideTrails[plr] then
			ActiveSlideTrails[plr] = nil
			Net.TrailStop({ char = char }, HRP.CFrame)
		end
	end

	if action == "Dodge" then
		-- A movement action taking over must not let a buffered M1 fire after it.
		CombatHelper.ClearSwingQueue(plr)
		-- Full-slide iframes (curve-completion 2026-10-15, retimed 2026-10-18):
		-- ground mirrors the client Normal stopDur (cruiseEnd + decay = 0.40),
		-- not the 0.25 stamina budget. Spot (no mover) inherits the same window
		-- and matches the client SpotDodgeDuration=0.40; air 0.49. Astral
		-- Mode2 spot overrides this below (B6) with the moveset's longer
		-- SpotDuration -- client stopDur reads the same field.
		local Config = {
			DashDur = MovementData.Data.DodgeCruiseEnd + MovementData.Data.DodgeDecayTime,
			Buffer_distance = 10.0, -- Increased slightly to fully cushion network-to-physics latency
		}

		local retainedSpeed, clientPeak, isBoost = ...
		if retainedSpeed and retainedSpeed > 0 then
			local MaxIncoming = MovementData.Data.MaxDodgeSpeed * 2
			local MaxRetained = MaxIncoming * MovementData.Data.DodgeMomentumRetention + 20
			if retainedSpeed > MaxRetained then
				warn(string.format("[ANTI-CHEAT] %s Speed Spoofing for Dodge Momentum (retained: %.1f)", plr.Name, retainedSpeed))
				return
			end
		end

		if char:GetAttribute("Dodging") == true then
			return
		end
		if Helpful.CheckForAttributes(char, true, true, true, true, false, true, false, false) then
			return
		end

		if Helpful.ManageStamina(char, action) then
			warn(string.format("[ANTI-CHEAT] %s Stamina Spoofing for Dodge", plr.Name))
			return
		end

		-- AUTHORITATIVE AIR STATE (mirrored from the server Humanoid).
		-- Resolved server-side so a client can never talk its way into the
		-- longer air budget; everything below (trail, window, gravity) follows it.
		local isAir = Validator.IsAirborne(plr)
		if isAir then
			Config.DashDur = MovementData.Data.DodgeCruiseEnd
				+ (MovementData.Data.AirDodgeDuration - MovementData.Data.DodgeAccelTime - 0.07)
			-- Air dodges get their own whoosh asset; ground and spot share the ground one.
			SoundsModule.PlaySound(SFX.SFX.Movement.AirDodge, HRP)
		else
			SoundsModule.PlaySound(SFX.SFX.Movement.Dodge, HRP)
		end

		if isAir then
			Net.Trail({ char = char, duration = Config.DashDur }, HRP.CFrame)
		end

		-- B6 (astral-zigzag-dodge): Astral Mode2 spot dodges hold LONGER
		-- than the generic window. The client's stopDur reads the same
		-- moveset field (Astral.SpotDuration), so this attribute window --
		-- which is what BlockModule.Dodging's i-frame accounting keys
		-- off -- stays locked to the client's dodge state. A successful
		-- spot read still releases the window early in BlockModule, and
		-- the travel budget below is unaffected (spot never trips it: no
		-- mover, distance ~0). Spot is ground-only (air forces W), so
		-- this never collides with the isAir branch above.
		if clientPeak == nil and char:GetAttribute("Element") == "Astral" and char:GetAttribute("Mode2") then
			local spotWindowOk, astral = pcall(require, RSModules.Skills.Movesets.Astral)
			if spotWindowOk and astral and astral.SpotDuration then
				Config.DashDur = astral.SpotDuration
			end
		end

		-- Astral TRAVEL window (DodgeDuration: user 0.8s ask 2026-11-12,
		-- now 0.4 per playtest compression): Mode2 ground/air runs
		-- Astral.DodgeDuration -- the
		-- SAME field the client's totalDur/stopDur read -- so the Dodging
		-- i-frame window, DodgeExpire and the travel budget below all match
		-- the client's mover. Gated on clientPeak ~= nil (travel) AND isBoost:
		-- tap Q (regular dodge) uses generic durations.
		if isBoost and clientPeak ~= nil and char:GetAttribute("Element") == "Astral" and char:GetAttribute("Mode2") then
			local travelWindowOk, astral = pcall(require, RSModules.Skills.Movesets.Astral)
			if travelWindowOk and astral and astral.DodgeDuration then
				Config.DashDur = astral.DodgeDuration
			end
		end

		char:SetAttribute("Dodging", true)
		StatusEffects.RemoveStatusEffect(char, nil, "Burn")

		-- Dodge-cast hook: the Astral afterimage (and any future talent that
		-- overwrites the dodge mechanic) lives in PassiveManger, not here.
		-- B5 dodge-kind threading (append-only): spot is detectable as
		-- clientPeak == nil (Dodge.lua's SpotDodge branch sends only the
		-- retained magnitude, no peak); air/ground comes from the
		-- authoritative airborne check above. Kind precedence: spot > air >
		-- ground -- spot has no mover at all, so it is the more specific case.
		-- isBoost gates the full Astral VFX (clones, wash, glass pulses).
		local dodgeKind = if clientPeak == nil then "spot" elseif isAir then "air" else "ground"
		PassiveManger.OnDodgeCast(char, dodgeKind, isBoost)

		-- Authoritative speed from the SAME shared formula the client uses, so the
		-- validation budget always matches what the client can actually reach
		-- (honors future AGL scaling automatically; the old Astral Mode2 2x
		-- dodge mult was removed 2026-11-09, and the small distance-only
		-- DodgeDistanceMult that replaced it on 2026-11-12 rides THIS
		-- function too -- see Dodge.CalculateDodgeSpeed, so legitPeak below
		-- inherits it with no edit here).
		local baseSpeed = DodgeModule.CalculateDodgeSpeed(MovementObj, isAir) or MovementData.Data.DodgeSpeed

		-- DOUBLE JUMP -> AIR DODGE BONUS (server mirror): keeps the validation budget honest
		if isAir and MovementObj.InfoTable.DoubleJump then
			local lastDoubleJump = MovementObj.InfoTable.DoubleJump.LastTime or 0
			if lastDoubleJump > 0 and os.clock() - lastDoubleJump < MovementData.Data.AirDodgeBonusWindow then
				baseSpeed = baseSpeed * MovementData.Data.AirDodgeBonusMultiplier
				MovementObj.InfoTable.DoubleJump.LastTime = 0
			end
		end

		-- Now safe to start the flow transition state window
		Flowmanager.OnDodgeStart(MovementObj)
		MovementObj.IsActing.Dodging = true
		char:SetAttribute("Dodging", true)

		local StartTime = workspace:GetServerTimeNow()
		local StartPosition = HRP.Position
		-- StatesViewer stamp (display-only, tick() base for cross-boundary reads).
		char:SetAttribute("DodgeExpire", tick() + Config.DashDur)

		-- Travel budget speed. The client reports the peak it actually used
		-- (the MaxDodgeSpeed ceiling was removed 2026-10-20), so the budget is
		-- built from that reported peak. The old baseSpeed + retained budget
		-- sat ~30% under the real peak and every legit sprint dodge would have
		-- tripped the distance check. The reported peak is validated against
		-- the legitimate maximum the shared formula can produce before it is
		-- trusted (MAX_SPEED_FACTOR is the sprint-factor clamp the client uses;
		-- the minCarry floor is the client's own lower bound on the peak).
		local budgetSpeed = baseSpeed + (retainedSpeed or 0)
		if clientPeak and clientPeak > 0 then
			local walkSpeed = SpeedMods.GetMovementSpeed(char, "WalkSpeed", "Walk") or 0
			local minCarry = walkSpeed * MovementData.Data.DodgeMinCarry
			local legitPeak = math.max(
				baseSpeed * MovementData.Data.DodgePeakScale * DodgeModule.MAX_SPEED_FACTOR + (retainedSpeed or 0),
				minCarry
			)
			if clientPeak > legitPeak then
				warn(string.format("[ANTI-CHEAT] %s Dodge Peak Spoofing (peak: %.1f / max: %.1f)", plr.Name, clientPeak, legitPeak))
				budgetSpeed = legitPeak
			else
				budgetSpeed = clientPeak
			end
		end

		ActiveDodges[plr] = {
			StartTime = StartTime,
			StartPos = StartPosition,
			Speed = budgetSpeed,
			WasAirborne = isAir,
		}

		task.delay(Config.DashDur, function()
			if not char or not HRP then
				ActiveDodges[plr] = nil
				return
			end

			char:SetAttribute("Dodging", false)
			MovementObj.IsActing.Dodging = false

			Flowmanager.OnDodgeEnd(MovementObj, function() end)

			local TrackedVictim = ActiveDodges[plr]
			if TrackedVictim then
				local endpos = HRP.Position
				local Travel = (endpos - TrackedVictim.StartPos).Magnitude

				local actualTimeElapsed = workspace:GetServerTimeNow() - TrackedVictim.StartTime
				local timeWindow = math.max(Config.DashDur, actualTimeElapsed)

				-- The measurement window can outlast the client-side dodge burst, so the
				-- budget must also cover the fastest speed the character can legitimately
				-- sustain: ExSprint fallback tier x the AGL-scaled Flow clamp (MaxFlowBonus
				-- breathing with BasePayback + MomentumCompensation and the StatMult-boosted
				-- AGL pool). Mirrors Flow.lua's heartbeat ceiling exactly, so the check stays
				-- honest at high AGL, mid-momentum chains and during the mode2 transform.
				local flowCfg = Flowmanager.Config
				local momentumCeiling = SpeedMods.AGLMult(SpeedMods.GetAGL(char)) * SpeedMods.GetIsLowFactor(char)
				local ceilingBonus = flowCfg.BasePayback + flowCfg.MomentumCompensation * (momentumCeiling - 1)
				local flowSpeedBound = SpeedMods.GetMovementSpeed(char, "ExSprintFallbackSpeed", "Sprint")
					* flowCfg.MaxFlowBonus * ceilingBonus
				local expectedSpeed = math.max(TrackedVictim.Speed, flowSpeedBound)

				local ExpectedDistance = expectedSpeed * timeWindow

				if TrackedVictim.WasAirborne then
					local gravityVectorMagnitude = (workspace.Gravity * Config.DashDur) * timeWindow
					ExpectedDistance = ExpectedDistance + gravityVectorMagnitude
					-- Post-dodge glide keeper: client holds handoff drift briefly
					-- after the mover dies, so the budget covers it.
					ExpectedDistance = ExpectedDistance + TrackedVictim.Speed * MovementData.Data.DodgeGlideDuration
				end

				local MaxDistance = ExpectedDistance + Config.Buffer_distance

				if Travel > MaxDistance then
					warn(
						string.format(
							"[ANTI-CHEAT] %s speed mismatch detected! Distance: %.2f | Allowed: %.2f (Airborne: %s) | Elapsed Time: %.3f",
							plr.Name,
							Travel,
							MaxDistance,
							tostring(TrackedVictim.WasAirborne),
							actualTimeElapsed
						)
					)
					warn(string.format("[ANTI-CHEAT] %s Dodge Speed Validation Failure (Travel: %.2f / Allowed: %.2f)", plr.Name, Travel, MaxDistance))
				end
				ActiveDodges[plr] = nil
			end
		end)
	end

	if action == "DodgeCancel" then
		if Helpful.CheckForAttributes(char, true, true, true, true, false, true, false, false) then
			warn(string.format("[ANTI-CHEAT] %s State Stacking done on dodge cancel", plr.Name))
			return
		end
		-- Manual cancel only banks if a dodge was actually live (the validator
		-- also gates, but the handler must not mark on ghosts).
		if not MovementObj.IsActing.Dodging and char:GetAttribute("Dodging") ~= true then
			return
		end
		Helpful.RefundStamina(char, action)

		-- Synchronize server object state tracking properties
		MovementObj.IsActing.Dodging = false
		-- Bugfix: the expiry path clears both flags; cancel only cleared one,
		-- leaving a stale Dodging attribute behind.
		char:SetAttribute("Dodging", false)
		Flowmanager.OnDodgeEnd(MovementObj, function() end)

		-- Bank the Manual punish mark: 1.0s, version-guarded, consumed at swing.
		local ver = (char:GetAttribute("PostDodgeVer") or 0) + 1
		char:SetAttribute("PostDodgeVer", ver)
		char:SetAttribute("PostDodgeMark", "Manual")
		-- StatesViewer stamp (display-only, tick() base; ver guard still owns clears).
		char:SetAttribute("PostDodgeExpire", tick() + 1.0)
		task.delay(1.0, function()
			if char.Parent and char:GetAttribute("PostDodgeVer") == ver then
				char:SetAttribute("PostDodgeMark", nil)
			end
		end)

		Net.Highlight({ char = char, duration = 0.5, fill = Color3.fromRGB(173, 173, 173), outline = Color3.fromRGB(255, 255, 255) }, HRP.CFrame)
		Net.Trail({ char = char, duration = 0.6 }, HRP.CFrame)
	end

	if action == "Dive" then
		-- A movement action taking over must not let a buffered M1 fire after it.
		CombatHelper.ClearSwingQueue(plr)
		-- Dive stance entry: one-time gates, no distance budget (open-ended
		-- fall, capped client-side to DiveMaxSpeed). Cleared on landing
		-- (airborne poll below) or DoubleJump. All failures blocked, never kick.
		if char:GetAttribute("Dodging") == true then
			return
		end
		if Helpful.CheckForAttributes(char, true, true, true, true, false, true, false, false) then
			return
		end

		local isAir = Validator.IsAirborne(plr)
		if not isAir then
			local hrpCheck = char:FindFirstChild("HumanoidRootPart")
			if not (hrpCheck and hrpCheck.AssemblyLinearVelocity.Y > 5) then
				return
			end
		end

		char:SetAttribute("Dodging", true)
		-- The dive shares the "Dodging" combat attribute with the dash; this
		-- separate flag lets debug overlays (StatesViewer) tell them apart.
		char:SetAttribute("Diving", true)
		StatusEffects.RemoveStatusEffect(char, nil, "Burn")

		Flowmanager.OnDive(MovementObj)
		MovementObj.IsActing.Diving = true

		ActiveDives[plr] = {
			Token = {},
			StartTime = workspace:GetServerTimeNow(),
			StartPos = HRP.Position,
		}
		local diveToken = (ActiveDives[plr] :: any).Token

		-- Landing watch: poll airborne state, clear the stance when grounded.
		-- Failsafe 15s cap so a leaked entry can never stick Dodging on forever.
		-- Token-guarded: a dive -> double-jump -> second-dive chain must not let
		-- the first watch clear the second stance.
		task.spawn(function()
			local deadline = os.clock() + 15
			while os.clock() < deadline do
				local entry = ActiveDives[plr]
				if not (entry and (entry :: any).Token == diveToken) then
					break
				end
				task.wait(0.1)
				if not (char and char.Parent) then
					break
				end
				if not Validator.IsAirborne(plr) then
					local hrpNow = char:FindFirstChild("HumanoidRootPart")
					if not (hrpNow and hrpNow.AssemblyLinearVelocity.Y > 5) then
						break
					end
				end
			end
			local entry = ActiveDives[plr]
			if not (entry and (entry :: any).Token == diveToken) then
				-- A newer dive took over (or DoubleJump cleared us): hands off.
				return
			end
			ActiveDives[plr] = nil
			if char and char.Parent then
				char:SetAttribute("Dodging", false)
				char:SetAttribute("Diving", false)
			end
			if MovementObj and MovementObj.IsActing then
				MovementObj.IsActing.Diving = false
				Flowmanager.OnDodgeEnd(MovementObj, function() end)
			end
		end)
	end

	if action == "WallRunJump" then
		Net.Highlight({ char = char, duration = 0.4, fill = Color3.fromRGB(255, 240, 240), outline = Color3.fromRGB(235, 235, 235) }, HRP.CFrame)
		Net.Trail({ char = char, duration = 0.5 }, HRP.CFrame)
		Flowmanager.OnMechanicJump(MovementObj, "WallRunJump")
	end

	if action == "WallBounce" then
		-- A movement action taking over must not let a buffered M1 fire after it.
		CombatHelper.ClearSwingQueue(plr)
		-- The launch is client-side; the server mirrors the chain credit only.
		Flowmanager.OnMechanicJump(MovementObj, "WallBounce")
		Net.Highlight({ char = char, duration = 0.4, fill = Color3.fromRGB(255, 240, 240), outline = Color3.fromRGB(235, 235, 235) }, HRP.CFrame)
		Net.Trail({ char = char, duration = 0.5 }, HRP.CFrame)
	end

	if action == "DoubleJump" then
		-- STAMINA VALIDATION: the free pool (declarable via
		-- MovementObj.InfoTable.DoubleJump.FreeJumps) is free out of combat;
		-- jumps past it cost stamina. In combat the validator hard-caps at the
		-- pool AND every jump costs stamina.
		local info = MovementObj and MovementObj.InfoTable and MovementObj.InfoTable.DoubleJump
		local freeJumps = (info and info.FreeJumps) or MovementData.Data.DoubleJumps
		if char:GetAttribute("InCombat") or Validator.GetJumpsUsed(plr) >= freeJumps then
			if Helpful.ManageStamina(char, "DoubleJump") then
				warn(string.format("[ANTI-CHEAT] %s Stamina Spoofing for DoubleJump", plr.Name))
				return
			end
		end

		Flowmanager.OnMechanicJump(MovementObj, "DoubleJump")

		-- DoubleJump kills an open dive stance server-side too.
		if ActiveDives[plr] then
			ActiveDives[plr] = nil
		end
		if char:GetAttribute("Dodging") == true and MovementObj.IsActing.Diving then
			char:SetAttribute("Dodging", false)
			char:SetAttribute("Diving", false)
			MovementObj.IsActing.Diving = false
		end

		Net.Trail({ char = char, duration = 0.35 }, HRP.CFrame)

		-- Server-side bonus window so the dodge anti-cheat budget matches reality.
		-- os.clock() matches the client's own LastTime timebase (see DoubleJump.lua).
		if MovementObj and MovementObj.InfoTable and MovementObj.InfoTable.DoubleJump then
			MovementObj.InfoTable.DoubleJump.LastTime = os.clock()
		end
	end

	if action == "GroundBounce" then
		-- A movement action taking over must not let a buffered M1 fire after it.
		CombatHelper.ClearSwingQueue(plr)
		-- Every path below is traced (Data.GroundBounceDebug): an early return
		-- here means GroundBouncing/FallDamageImmuneUntil are NEVER armed, so
		-- fall damage lands at +LandingWindow even though the client bounced.
		if char:GetAttribute("Dodging") == true then
			if MovementData.Data.GroundBounceDebug then
				warn(string.format("[GroundBounce] server blocked %s: Dodging -- not armed", char.Name))
			end
			return
		end
		-- NOTE (2026-11-02): attack/swing no longer block here. The
		-- hold-to-swing loop (Keybinds) fires Swing every 0.1s while M1 is
		-- held, so the player's OWN swing is almost always in flight on the
		-- landing frame -- gating on it meant the client bounced but this
		-- branch early-returned before arming GroundBouncing /
		-- FallDamageImmuneUntil, so fall damage still landed anyway. Hard
		-- disables (stun/ragdoll/blocking) stay; ClearSwingQueue above kills
		-- the queued resends.
		if Helpful.CheckForAttributes(char, false, false, true, true, false, true, false, false) then
			if MovementData.Data.GroundBounceDebug then
				warn(string.format(
					"[GroundBounce] server blocked %s: hard disable (Stunned=%s, IsRagdoll=%s, IsBlocking=%s) -- not armed",
					char.Name,
					tostring(char:GetAttribute("Stunned")),
					tostring(char:GetAttribute("IsRagdoll")),
					tostring(char:GetAttribute("IsBlocking"))
				))
			end
			return
		end

		-- No stamina charge (removed 2026-11-01): the validator already gated
		-- the window + fall speed off the server's own sampler.

		if not MovementObj then
			if MovementData.Data.GroundBounceDebug then
				warn(string.format("[GroundBounce] server branch: no MovementObj for %s -- not armed", plr.Name))
			end
			return
		end

		MovementObj.IsActing.GroundBouncing = true
		char:SetAttribute("GroundBouncing", true)
		-- Set fall damage immune period: LandingWindow + BounceDuration
		local data = MovementData.Data
		char:SetAttribute("FallDamageImmuneUntil", os.clock() + data.GroundBounceLandingWindow + data.GroundBounceDuration)
		if data.GroundBounceDebug then
			print(string.format(
				"[GroundBounce] server armed %s: GroundBouncing for %.2fs, FallDamageImmuneUntil=+%.2fs",
				char.Name,
				data.GroundBounceDuration,
				data.GroundBounceLandingWindow + data.GroundBounceDuration
			))
		end

		Flowmanager.OnMechanicJump(MovementObj, "GroundBounce")

		task.delay(MovementData.Data.GroundBounceDuration, function()
			if MovementObj and MovementObj.IsActing then
				MovementObj.IsActing.GroundBouncing = false
			end
			if char and char.Parent then
				char:SetAttribute("GroundBouncing", false)
			end
		end)
	end

	if action == "Climb" then
		local info = MovementObj and MovementObj.InfoTable and MovementObj.InfoTable.Climb
		local freeClimbs = (info and info.FreeClimbs) or MovementData.Data.MaxClimbsPerSet
		if char:GetAttribute("InCombat") or Validator.GetClimbsUsed(plr) >= freeClimbs then
			if Helpful.ManageStamina(char, "Climb") then
				warn(string.format("[ANTI-CHEAT] %s Stamina Spoofing for Climb", plr.Name))
				return
			end
		end

		-- IsClimbing drives the combat gate (CombatServer.ServerEnemyCheck).
		-- Refreshed on every accepted push, cleared when the set dies.
		if ClimbTimers[plr] then
			task.cancel(ClimbTimers[plr])
		end
		char:SetAttribute("IsClimbing", true)
		-- StatesViewer stamp (display-only, tick() base; refreshed per push).
		char:SetAttribute("ClimbExpire", tick() + 2)
		ClimbTimers[plr] = task.delay(2, function()
			if char and char.Parent then
				char:SetAttribute("IsClimbing", false)
			end
			ClimbTimers[plr] = nil
		end)
	end

	if action == "ExSprintStart" then
		local isOutOfStamina = Helpful.ManageStamina(char, "ExSprint")

		if isOutOfStamina then
			char:SetAttribute("IsEXSprinting", false)
			char:SetAttribute("Sprinting", false)
			CleanupExSprintTrack(char)
			if MovementObj then
				MovementObj.IsActing.IsEXSprinting = false
				MovementObj.IsActing.IsSprinting = false
			end
		else
			char:SetAttribute("IsEXSprinting", true)
			char:SetAttribute("Sprinting", true)
			if MovementObj then
				MovementObj.IsActing.IsEXSprinting = true
				MovementObj.IsActing.IsSprinting = true
			end

			-- Idempotent across the 0.5s stamina ticks: binds once per track.
			CheckAndBindExSprintAnim(char)
		end
	elseif action == "ExSprintEnd" then
		CleanupExSprintTrack(char)
		char:SetAttribute("IsEXSprinting", false)
		if MovementObj then
			MovementObj.IsActing.IsEXSprinting = false
		end
	end

	if action == "FlowUpdate" then
		local bonus = ...
		Helpful.SetFlowBonus(plr, bonus)
	end
end

MovementEvent.OnServerEvent:Connect(function(plr, action, ...)
	HandleMovementEvent(plr, action, 2, ...)
end)

local function OnPlayerAdded(plr)
	Validator.Track(plr)

	plr.CharacterAdded:Connect(function(newChar)
		CleanupExSprintTrack(newChar)
		Validator.Untrack(plr)
		Validator.Track(plr)
	end)
end

Players.PlayerAdded:Connect(OnPlayerAdded)
for _, plr in Players:GetPlayers() do
	OnPlayerAdded(plr)
end

Players.PlayerRemoving:Connect(function(plr)
	Validator.Untrack(plr)
	CleanupForPlayer(plr)
end)