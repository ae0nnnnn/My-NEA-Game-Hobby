--// MovementValidator
--// Server-authoritative sanity checks for client-fired MovementEvent actions.
--// Mirrors the authoritative Humanoid state (air/ground) and jump usage so the
--// server can reject state-spoofing/farming without replicating the whole
--// client-side movement simulation.

local module = {}

local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Movement = require(RS.Modules.Movement.Objects.Movement)
local ClientTypes = require(RS.Modules.ClientTypes)
local MovementData = require(RS.Modules.Movement.Data)
local FlowManager = require(RS.Modules.Movement.Ultils.Flow)

local States = setmetatable({}, { __mode = "k" })

local MAX_FLOW_BONUS = FlowManager.Config.MaxFlowBonus

local AIR_GRACE = 0.15

--// Minimum seconds between accepted attempts, per action. Tighter values kill
--// spam; anything closer is silently dropped (no kick).
local RATES = {
	SprintStart = 0.1,
	SprintEnd = 0.1,
	ExSprintStart = 0.4,
	ExSprintEnd = 0.4,
	WallRunStart = 0.2,
	WallRunEnd = 0.1,
	WallRunJump = 0.2,
	WallBounce = MovementData.Data.WallBounceCooldown,
	DoubleJump = 0.05,
	Climb = 0.3,
	Dodge = MovementData.Data.DodgeCooldown,
	Dive = MovementData.Data.DiveCooldown,
	DodgeCancel = MovementData.Data.DodgeCancelCooldown,
	GroundBounce = 0.4,
	CrouchStart = 0.1,
	CrouchEnd = 0.1,
	SlideStart = 0.1,
	SlideEnd = 0.1,
	LedgeHold = 0.5,
	ReleaseLedge = 0.5,
	FlowUpdate = 0.1,
}

--// Which failure reasons escalate to a kick. Anything not true here is
--// silently dropped.
local KICK_REASONS = {
	untracked = false,
	rate = false,
	blocked = false,
	spoof = true,
}

local function WasRecentlyAirborne(state, char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.FloorMaterial == Enum.Material.Air then
		return true
	end
	if state.air then
		return true
	end
	-- Fresh upward velocity = just jumped (covers the server-state lag window
	-- on rapid double-jumps, same secondary check the old dodge code used).
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp.AssemblyLinearVelocity.Y > 5 then
		return true
	end
	return state.lastAirborneAt and (os.clock() - state.lastAirborneAt) < AIR_GRACE
end

--// Astral Mode2 double-dodge (user spec 2026-11-12): server mirror of the
--// client's charge bank (Dodge.lua). Bank size comes from the moveset's
--// exposed DodgeCharges (Ut.CONFIG via Astral) -- pcall-require so a missing
--// or client-only moveset never takes the validator down: it just returns
--// nil and the classic fixed RATES.Dodge path applies. Nil = not Astral
--// Mode2 (or moveset failed to load).
local function AstralDodgeCharges(char): number?
	if char:GetAttribute("Element") ~= "Astral" or not char:GetAttribute("Mode2") then
		return nil
	end
	local ok, moveset = pcall(function()
		return require(RS.Modules.Skills.Movesets.Astral)
	end)
	if ok and type(moveset) == "table" and type(moveset.DodgeCharges) == "number" and moveset.DodgeCharges >= 1 then
		return math.floor(moveset.DodgeCharges)
	end
	return nil
end

local function CheckAction(state, char, MovementObj:ClientTypes.MovementObj, action, ...)
	local acting = MovementObj.IsActing
	local states = MovementObj.States
	-- A dive is dodge-like: it owns the rig and blocks the other movement
	-- states exactly like a dash does. The double jump is the deliberate
	-- exception - it is how a dive is cancelled.
	local dodging = acting.Dodging or acting.Diving

	--// "blocked" = real state conflicts that can also happen from harmless
	--// client/server timing races (e.g. buffered inputs during an attack).
	--// Never kick for these. "spoof" = provable exploit/farming; kick.
	if char:GetAttribute("Stunned") then return false, "blocked" end
	if char:GetAttribute("IsRagdoll") then return false, "blocked" end
	if char:GetAttribute("IsBlocking") then return false, "blocked" end
	-- Attacking blocks every action EXCEPT GroundBounce (2026-11-03): the
	-- hold-to-swing loop keeps this attribute true through the landing frame,
	-- and an air M1's own Swing landed on the same frame as its bounce. A
	-- rejection here is SILENT -- reason "blocked" never kicks, and this gate
	-- runs BEFORE the GroundBounce branch's debug warn -- so the client
	-- bounced, the server armed nothing, and fall damage landed anyway. The
	-- bounce re-checks real state conflicts in its own branch below; attack/
	-- swing deliberately do not block it (MovementServer branch note).
	if char:GetAttribute("Attacking") and action ~= "GroundBounce" then
		return false, "blocked"
	end

	if action == "SprintStart" then
		if acting.IsSprinting or acting.IsEXSprinting then return false, "blocked" end
		if acting.Climbing or acting.WallRunning or dodging then return false, "blocked" end
		if states.IsCrouching then return false, "blocked" end
		-- Note: no grounded check. The client legitimately starts sprinting while
		-- airborne (double-tap W buffering a landing), and client/server landing
		-- state can diverge, so a grounded heuristic is not provable.
	elseif action == "SprintEnd" then
		if not acting.IsSprinting and not acting.IsEXSprinting then return false, "blocked" end
	elseif action == "Climb" then
		if acting.WallRunning or dodging then return false, "blocked" end 
		if not WasRecentlyAirborne(state, char) then return false, "blocked" end 

		if char:GetAttribute("InCombat") then
			local info = MovementObj.InfoTable and MovementObj.InfoTable.Climb
			local freeClimbs = (info and info.FreeClimbs) or MovementData.Data.MaxClimbsPerSet
			if state.climbsUsed >= freeClimbs then return false, "spoof" end 
		end
	elseif action == "ExSprintStart" then
		if not acting.IsSprinting or acting.IsEXSprinting then return false, "blocked" end
	elseif action == "ExSprintEnd" then
		if not acting.IsEXSprinting then return false, "blocked" end
	elseif action == "WallRunStart" then
		if acting.WallRunning or acting.Climbing or dodging then return false, "blocked" end
		-- Airborne mismatch is a client/server state race (e.g. low wall runs
		-- where the server humanoid grounds out first), not proof of a cheat.
		if not WasRecentlyAirborne(state, char) then return false, "blocked" end
	elseif action == "WallRunEnd" then
		if not acting.WallRunning then return false, "blocked" end
	elseif action == "WallRunJump" then
		-- The boost is client-side; the mirror check is consistency only, and the
		-- client tears down the wall run before the jump remote arrives. Never kick.
		if not acting.WallRunning then return false, "blocked" end
		if not WasRecentlyAirborne(state, char) then return false, "blocked" end
	elseif action == "WallBounce" then
		-- The bounce is a client-side kick off a wall: the server only has to
		-- not block it. Never kick.
		if dodging or acting.WallRunning then return false, "blocked" end
	elseif action == "DoubleJump" then
		-- acting.Dodging only: a dive must NOT block the double jump - the
		-- double jump is what cancels a dive and converts its fall speed.
		if acting.Climbing or acting.WallRunning or acting.Dodging then return false, "blocked" end
		-- Airborne mismatch is a state race; the jump-count is the hard gate.
		if not WasRecentlyAirborne(state, char) then return false, "blocked" end
		-- Free pool is declarable per character (talents write
		-- MovementObj.InfoTable.DoubleJump.FreeJumps). In combat the pool is a
		-- HARD cap -- no stamina-purchased jumps. Out of combat, jumps past the
		-- pool are paid for with stamina server-side (MovementServer), so the
		-- validator only needs the combat ceiling.
		if char:GetAttribute("InCombat") then
			local info = MovementObj.InfoTable and MovementObj.InfoTable.DoubleJump
			local freeJumps = (info and info.FreeJumps) or MovementData.Data.DoubleJumps
			if state.jumpsUsed >= freeJumps then return false, "spoof" end
		end
	elseif action == "Dodge" then
		if dodging then
			-- Astral Mode2's SECOND charge can land here while the mirror
			-- still holds the first dodge (frame/RTT race on the budget
			-- clear): an honest player must never be kicked for it -- drop to
			-- the non-kicking "rate" instead. For every other element a
			-- mid-dodge re-entry stays the classic provable "spoof" (the
			-- fixed cooldown makes it impossible legitimately).
			if AstralDodgeCharges(char) then return false, "rate" end
			return false, "spoof"
		end
	elseif action == "Dive" then
		-- Dive is a stance, not a burst: entry-gated on air + not already
		-- diving. Air mismatch is a state race -> blocked, never kick.
		if dodging then return false, "blocked" end
		if not WasRecentlyAirborne(state, char) then return false, "blocked" end
	elseif action == "GroundBounce" then
		local blockReason = nil
		-- LANDING RACE flag: pending_landing rejections are timing, not
		-- whiffs (see the window branch below) -- distinct reason so Validate
		-- skips the miss-cooldown stamp and MovementServer re-validates.
		local pendingLanding = false
		-- WHIFF COOLDOWN (Data.GroundBounceMissCooldown): Validate stamps
		-- state.lastBounceMissAt on a rejected bounce; retries inside the
		-- lockout are rejected here and never refresh it (same rule as the
		-- client's stamp in GroundBounce.Start).
		local missCd = MovementData.Data.GroundBounceMissCooldown
		local sinceMiss = state.lastBounceMissAt
			and (os.clock() - state.lastBounceMissAt)
		if sinceMiss and sinceMiss < missCd then
			blockReason = string.format("cooldown after miss (%.2fs left)", missCd - sinceMiss)
		elseif acting.GroundBouncing or dodging or acting.Climbing or acting.WallRunning then
			blockReason = "state conflict"
		elseif not state.lastLandedAt
			or (os.clock() - state.lastLandedAt) > MovementData.Data.GroundBounceLandingWindow then
			if state.air then
				-- LANDING RACE (2026-11-09): the remote beat the server's own
				-- Landed processing. The humanoid StateChanged dispatch lands in
				-- the SAME millisecond but AFTER the network phase of the frame
				-- (proof: FallDamage's Landed handler logged at .217 while this
				-- check read "landed 11.91s ago"). The state mirror still says
				-- AIRBORNE, so this may be a legal landing in flight. This
				-- branch never accepts anything itself -- it only defers:
				-- MovementServer re-validates shortly, and acceptance then
				-- requires a real fresh stamp. A genuine mid-air spoof stays
				-- rejected (still airborne on every retry).
				blockReason = "landing in flight (server still airborne) -- retrying"
				pendingLanding = true
			else
				blockReason = string.format(
					"outside server window (landed %.2fs ago)",
					if state.lastLandedAt > 0 then os.clock() - state.lastLandedAt else -1
				)
			end
		elseif state.lastFallSpeed < MovementData.Data.GroundBounceFallThreshold then
			blockReason = string.format(
				"server fall %.0f < threshold %.0f",
				state.lastFallSpeed,
				MovementData.Data.GroundBounceFallThreshold
			)
		end
		if blockReason then
			-- TEST TELEGRAPH (Data.GroundBounceDebug): client said "fired" but
			-- the server disagreed -- without this a blocked bounce just silently
			-- does nothing and reads as a client bug.
			if MovementData.Data.GroundBounceDebug then
				warn(string.format("[GroundBounce] server blocked %s: %s", char.Name, blockReason))
			end
			if pendingLanding then
				return false, "pending_landing"
			end
			return false, "blocked"
		end
	elseif action == "DodgeCancel" then
		if not dodging and not char:GetAttribute("Dodging") then return false, "blocked" end
	elseif action == "CrouchStart" then
		if states.IsCrouching then return false, "blocked" end
		if dodging or acting.Climbing or acting.WallRunning then return false, "blocked" end
	elseif action == "CrouchEnd" then
		if not states.IsCrouching then return false, "blocked" end
	elseif action == "SlideStart" then
		if states.ISSliding then return false, "blocked" end
		if dodging or acting.Climbing or acting.WallRunning then return false, "blocked" end
		if not acting.IsSprinting and not acting.IsEXSprinting then return false, "blocked" end
	elseif action == "SlideEnd" then
		if not states.ISSliding then return false, "blocked" end
	elseif action == "LedgeHold" then
		if acting.Climbing then return false, "blocked" end
		if not WasRecentlyAirborne(state, char) then return false, "blocked" end
	elseif action == "ReleaseLedge" then
		-- Harmless either way; rate-limit handles abuse.
		return true, "ok"
	elseif action == "FlowUpdate" then
		local value = ...
		if type(value) ~= "number" or value < 1.0 or value > MAX_FLOW_BONUS + 0.01 then
			return false, "spoof"
		end
	end

	return true, "ok"
end

function module.Validate(player, action, ...)
	local state = States[player]
	if not state then return false, "untracked" end
	local char = state.char
	if not char or not char.Parent then return false, "untracked" end

	local rate = RATES[action]
	if rate then
		local now = os.clock()
		local last = state.lastAction[action] or 0
		if action == "Dodge" then
			-- Astral Mode2 replaces the fixed Dodge spacing with the charge
			-- bank: a charge available = free (the back-to-back pair), bank
			-- empty = "rate". The refill is lazy on the last ACCEPTED dodge
			-- (the server stamps at accept, the client at Stop -- so the
			-- server can refill up to a stop earlier; the client gate binds
			-- honest play, this bound stops chargeless iframe chaining).
			-- _astralDodgeCharge marks the astral path so the accept block
			-- below knows to spend one. Every other action keeps its exact
			-- per-action minimum verbatim.
			local astralMax = AstralDodgeCharges(char)
			state._astralDodgeCharge = if astralMax then true else nil
			if astralMax then
				if state.dodgeCharges == nil then
					state.dodgeCharges = astralMax
				end
				if state.dodgeCharges < astralMax
					and (now - last) >= MovementData.Data.DodgeCooldown then
					state.dodgeCharges = astralMax -- expiry refills BOTH
				end
				if state.dodgeCharges <= 0 then
					return false, "rate"
				end
				-- charge available: bypass the fixed spacing entirely
			elseif now - last < rate then
				return false, "rate"
			end
		elseif now - last < rate then
			return false, "rate"
		end
	end

	local MovementObj = Movement.GetMovementObj(player)
	if not MovementObj then return false, "untracked" end

	local ok, reason = CheckAction(state, char, MovementObj, action, ...)
	if not ok then
		-- WHIFF COOLDOWN stamp (server half): a rejected GroundBounce locks
		-- the action out briefly (anti-mash through the landing window).
		-- Rejections that happen WHILE cooling never refresh the stamp --
		-- same rule as the client stamp in GroundBounce.Start. Reason
		-- "pending_landing" is a timing race, NOT a whiff -- stamping it
		-- would poison MovementServer's deferred re-validation with the
		-- MissCooldown lockout and the retry could never pass.
		if action == "GroundBounce" and reason ~= "pending_landing" then
			local cd = MovementData.Data.GroundBounceMissCooldown
			if not (state.lastBounceMissAt and (os.clock() - state.lastBounceMissAt) < cd) then
				state.lastBounceMissAt = os.clock()
			end
		end
		return false, reason
	end

	state.lastAction[action] = os.clock()

	-- Astral Mode2 bank: an ACCEPTED dodge spends exactly one charge (the
	-- rate gate above already proved one was available; a rejected attempt
	-- never reaches this line, so it never consumes).
	if action == "Dodge" and state._astralDodgeCharge then
		state.dodgeCharges = math.max(0, (state.dodgeCharges or 0) - 1)
		state._astralDodgeCharge = nil
	end

	-- DodgeCancel refunds EXACTLY ONE charge, clamped to the bank (mirror of
	-- Dodge.lua's client refund). The server never had the client's
	-- stamp-zeroing, so there is nothing to skip here -- the refill window
	-- (last accepted dodge + Data.DodgeCooldown) always stands.
	if action == "DodgeCancel" then
		local astralMax = AstralDodgeCharges(char)
		if astralMax then
			state.dodgeCharges = math.min((state.dodgeCharges or 0) + 1, astralMax)
		end
	end

	if action == "DoubleJump" then
		state.jumpsUsed = state.jumpsUsed + 1
	end

	if action == "Climb" then
		state.climbsUsed = state.climbsUsed + 1
	end

	return true, "ok"
end

function module.ShouldKick(reason)
	return KICK_REASONS[reason] == true
end

function module.Track(player)
	if States[player] then return end
	local char = player.Character
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then return end

	local state = {
		char = char,
		lastAction = {},
		air = false,
		jumpsUsed = 0,
		climbsUsed = 0,
		lastAirborneAt = 0,
		lastLandedAt = 0,
		lastFallSpeed = 0,
		_lastAirborneDownSpeed = 0,
		connection = nil,
		samplerConn = nil,
	}

	state.connection = hum.StateChanged:Connect(function(_, newState)
		if newState == Enum.HumanoidStateType.Freefall
			or newState == Enum.HumanoidStateType.Jumping
			or newState == Enum.HumanoidStateType.Climbing then
			state.air = true
			state.lastAirborneAt = os.clock()
		elseif newState == Enum.HumanoidStateType.Landed
			or newState == Enum.HumanoidStateType.Running then
			state.air = false
			state.jumpsUsed = 0
			state.climbsUsed = 0
			local prevLandedAt = state.lastLandedAt
			state.lastLandedAt = os.clock()
			local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
			local fresh = if state._lastAirborneDownSpeed > 0
				then state._lastAirborneDownSpeed
				else (hrp and math.max(0, -hrp.AssemblyLinearVelocity.Y) or 0)
			-- Never clobber a recorded fall with 0 INSIDE the landing window:
			-- Landed->Running fires a frame or two after touchdown, by which
			-- time the sampler has reset _lastAirborneDownSpeed and the HRP
			-- velocity reads ~0 -- zeroing there failed the threshold check
			-- for legal bounces. Outside the window a 0 IS wanted so a stale
			-- fall speed never survives GettingUp/ragdoll re-entries.
			if fresh > 0 then
				state.lastFallSpeed = fresh
			elseif (os.clock() - prevLandedAt) > MovementData.Data.GroundBounceLandingWindow then
				state.lastFallSpeed = 0
			end
		end
	end)

	state.samplerConn = RunService.Heartbeat:Connect(function()
		if state.air then
			local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp then
				state._lastAirborneDownSpeed = math.max(0, -hrp.AssemblyLinearVelocity.Y)
			end
		else
			state._lastAirborneDownSpeed = 0
		end
	end)

	States[player] = state
end

function module.Untrack(player)
	local state = States[player]
	if state then
		if state.connection then state.connection:Disconnect() end
		if state.samplerConn then state.samplerConn:Disconnect() end
		States[player] = nil
	end
end

function module.IsAirborne(player)
	local state = States[player]
	return state and state.air or false
end

function module.ResetJumps(player)
	local state = States[player]
	if state then
		state.jumpsUsed = 0
	end
end

function module.GetJumpsUsed(player)
	local state = States[player]
	return state and state.jumpsUsed or 0
end

function module.GetClimbsUsed(player)
	local state = States[player]
	return state and state.climbsUsed or 0
end

function module.WasRecentlyLanded(player): (boolean, number)
	local state = States[player]
	if not state or state.lastLandedAt == 0 then
		return false, 0
	end
	local inWindow = (os.clock() - state.lastLandedAt) <= MovementData.Data.GroundBounceLandingWindow
	return inWindow, state.lastFallSpeed
end

function module.GetLastFallSpeed(player): number
	local state = States[player]
	return state and state.lastFallSpeed or 0
end

return module
