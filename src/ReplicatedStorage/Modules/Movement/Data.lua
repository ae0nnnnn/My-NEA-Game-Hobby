local StarterPlayer = game:GetService("StarterPlayer")
local Data = {}


export type DataSet = {
	--// General
	WalkSpeed: number,
	JumpHeight: number,
	JumpPower: number,
	BaseFov: number,
	DoubleJumps: number,

	--// Sprint
	SprintSpeed: number,
	ExSprintSpeed: number,
	ExSprintFallbackSpeed: number,
	SprintFov: number,
	ExSprintFov: number,

	--// Dodge
	DodgeSpeed: number,
	MaxDodgeSpeed: number,
	SpotDodgeDuration: number,
	DodgeCooldown: number,
	DodgeCancelCooldown: number,
	AirDodgeMultiplier: number,
	AirDodgeDuration: number,
	AirDodgeBonusMultiplier: number,
	AirDodgeBonusWindow: number,
	AirDodgeCamPitchAngle: number,
	DodgeMomentumRetention: number,
	DodgeAccelTime: number,
	DodgeDecayTime: number,
	DodgePeakScale: number,
	DodgeMinCarry: number,
	DodgeCruiseEnd: number,
	DodgeGlideDuration: number,

	--// Dive (E + IsInAir stance: accelerating forward-then-down arc,
	--// no time limit, killed by Landed / DoubleJump only)
	DiveSpeedBoost: number,
	DiveCooldown: number,
	DiveAccel: number,
	DiveMaxSpeed: number,
	DiveArcTime: number,
	DiveEntryBias: number,
	DiveEndBias: number,
	DivePosePitch: number,
	DiveDoubleJumpConversion: number,

	--// Double Jump
	DoubleJumpPower: number,
	DoubleJumpForward: number,
	DoubleJumpStaminaCost: number,

	--// Vault
	VaultBoost: number,
	VaultUp: number,
	VaultDuration: number,
	LedgeDistance: number,

	--// Crouch
	CrouchSpeed: number,
	CrouchCooldown: number,
	CrouchFov: number,

	--// Slide
	SlideEntryMomentumGain: number,
	SlideSpeedDrain: number,
	SlideSpeedGain: number,
	SlideMomentumDrain: number,
	SlideMomentumGain: number,
	SlideMaxSpeed: number,
	SlideEndSpeed: number,

	--// Climb
	ClimbSpeed: number,
	ClimbMaxHeight: number,
	ClimbDetectionRange: number,
	ClimbStaminaDrain: number,
	ClimbStaminaRegen: number,
	MaxClimbsPerSet:number,
	ClimbStaminaCost:number,

	--// Wall Run
	WallRunSpeed: number,
	WallRunSprintSpeed: number,
	WallRunExSprintSpeed: number,
	WallRunCheckRange: number,
	WallRunFacingLeniency: number,
	WallRunFacingMax: number,
	WallRunCamLean: number,
	WallRunContactRange: number,
	WallRunCooldown: number,
	WallRunGravityScale: number,
	WallRunCarry: number,
	WallRunEntryPush: number,

	--// Wall Jump
	WallJumpForward: number,
	WallJumpUp: number,
	WallJumpHop: number,
	WallJumpBoostDuration: number,
	WallJumpDecayTime: number,
	WallJumpWallDirBlend: number,
	WallJumpRetainFactor: number,
	-- Wall bounce: holding space while approaching a wall kicks off it in the
	-- camera's direction, without the run having to attach first.
	WallBounceRange: number,
	WallBounceCooldown: number,
	WallBouncePush: number,

	--// Wall Run Curvature
	WallRunCurveSteerRate: number,
	WallRunCurveMaxAngle: number,

	--// Wall Run Corner Wrap
	WallRunCornerMinAngle: number,
	WallRunCornerMaxAngle: number,
	WallRunCornerProbeRange: number,
	WallRunCornerTolerance: number,
	WallRunCornerFanSteps: number,
	WallRunCornerSteerRate: number,
	WallRunCornerSpeedFactor: number,
	WallRunCornerSpeedRamp: number,
	WallRunCornerWrapWindow: number,
	WallRunCornerCarry: number,
	WallRunInsideCornerLookAhead: number,
	WallRunHugGain: number,
	WallRunHugMaxSpeed: number,

	--// Fall
	SafeFallDistance: number,
	FallDamagePerStud: number,
	FallReductionEndMax: number,
	FallReductionCap: number,
	FallEndStatMax: number,
	--// Ground Bounce
	GroundBounceLandingWindow: number,     -- 0.3 secs window to trigger ground bounce after landing
	GroundBounceInputWindow: number,       -- 0.2s pre-landing M1 window (matches TryGroundBounce wind-up length)
	GroundBounceFallThreshold: number,     -- 60 - minimum fall speed required to bounce (jump-spam lands ~50)
	GroundBounceBaseSpeed: number,         -- 60 - base forward speed floor (added before fall*ForwardFactor)
	GroundBounceBaseLift: number,          -- 45 - base vertical lift floor (added before fall*UpFactor)
	GroundBounceUpFactor: number,          -- 0.65 - vertical boost factor
	GroundBounceForwardFactor: number,     -- 0.70 - horizontal boost factor
	GroundBounceSpeedCap: number,          -- 160 - max boost magnitude
	GroundBounceMomentumFactor: number,    -- 0.55 - boost multiplier at full momentum (1 + Momentum/MaxMomentum * factor)
	GroundBounceDuration: number,          -- 0.5s - LinearVelocity lifetime
	GroundBounceMissCooldown: number,      -- 0.2s lockout stamped by every whiffed attempt (anti-mash)
	GroundBounceDebug: boolean,     -- DEBUG: prints bounce state info
}

local DataTable: DataSet = {
	--// General
	WalkSpeed = 16, 
	JumpHeight = StarterPlayer.CharacterJumpHeight,
	JumpPower = 50,
	BaseFov = 70,
	DoubleJumps = 2,

	--// Sprint
	SprintSpeed = 32,
	ExSprintSpeed = 45,
	ExSprintFallbackSpeed = 64,
	SprintFov = 80,
	ExSprintFov = 95,

	--// Dodge (retuned 2026-09-30: old peaks ran ~2x over the 10 → 14.5 target)
	DodgeSpeed = 40,
	MaxDodgeSpeed = 65,
	-- Spot has no mover; this is stopDur only. 0.40 = parry-window parity and
	-- matches the 24f spot anim (locked 2026-10-18). There is deliberately no
	-- ground state window here anymore (DodgeDuration deleted 2026-10-23): the
	-- state follows the mover via budgetWindow = totalDur, never its own number.
	SpotDodgeDuration = 0.40,
	DodgeCooldown = 0.55,
	DodgeCancelCooldown = 0.5,
	AirDodgeMultiplier = 1.15,
	-- 0.45 -> 0.40 -> 0.30 (2026-10-23, user playtest: air dodges should be
	-- SHORTER than ground). stopDur = AirDodgeDuration + 0.04, so 0.30 gives a
	-- 0.34s (~20f) window vs ground 0.40 (24f): less time committed while the
	-- 1.15 peak keeps reach ~= a ground dodge (0.34 x 1.15 = 0.39 vs 0.40).
	-- Do NOT shorten reach via AirDodgeMultiplier instead -- that makes air
	-- both shorter and weaker than ground. State follows via budgetWindow =
	-- totalDur (state == mover by construction).
	AirDodgeDuration = 0.30,
	AirDodgeBonusMultiplier = 1.5,
	AirDodgeBonusWindow = 1.0,
	AirDodgeCamPitchAngle = 90,
	DodgeMomentumRetention = 0.20,
	DodgeAccelTime = 0.04,
	-- 0.29 -> 0.25 (2026-10-18): ground full window 0.44 -> 0.40 (parry-parity
	-- evade window; user call "ground also 0.40 since players use it to evade").
	-- One shared expression re-times client mover, client stopDur and the
	-- server DashDur/DodgeExpire/validator budget at once.
	DodgeDecayTime = 0.25,
	DodgePeakScale = 1.18,
	DodgeMinCarry = 0.32,
	-- Cruise end of the dodge velocity curve (see Dodge.lua heartbeat phases:
	-- accel -> cruise to CruiseEnd -> cubic decay). Stop/total durations are
	-- CruiseEnd + decay so the curve completes instead of freezing mid-tail.
	DodgeCruiseEnd = 0.15,
	-- Post-air-dodge glide keeper: how long handoff drift is held after the
	-- mover dies. Air-only, physics, no iframes.
	DodgeGlideDuration = 0.35,

	--// Dive
	DiveSpeedBoost = 1.25,
	DiveCooldown = 0.55,
	DiveAccel = 170,
	DiveMaxSpeed = 180,
	DiveArcTime = 0.65,
	DiveEntryBias = 0.15,
	DiveEndBias = 0.60,
	-- A dive is a vertical investment: the double jump that cancels it
	-- converts this fraction of the dive's fall speed back into horizontal
	-- speed along the dive's committed line. Capped at DiveMaxSpeed.
	DiveDoubleJumpConversion = 0.6,
	-- Extra local-X pitch on the dive align: the dive pose is authored
	-- face-up (+90 deg about X off the root), so the root pitches -90 to put
	-- the body headfirst along the fall line. Tune if the pose changes.
	DivePosePitch = -90,

	--// Double Jump
	DoubleJumpPower = 50,
	DoubleJumpForward = 45,
	DoubleJumpStaminaCost = 15,

	--// Vault
	VaultBoost = 35,
	VaultUp = 25,
	VaultDuration = 0.3,
	LedgeDistance = 0.4,

	--// Crouch
	CrouchSpeed = 9,
	CrouchCooldown = 0.1,
	CrouchFov = 65,

	--// Slide
	SlideEntryMomentumGain = 2,
	SlideSpeedDrain = 18,
	SlideSpeedGain = 28,
	SlideMomentumDrain = 6,
	SlideMomentumGain = 10,
	SlideMaxSpeed = 60,
	SlideEndSpeed = 2,

	--// Climb
	ClimbSpeed = 20,
	ClimbMaxHeight = 40,
	ClimbDetectionRange = 5,
	ClimbStaminaDrain = 1,
	ClimbStaminaRegen = 1,
	MaxClimbsPerSet = 3,
	ClimbStaminaCost = 10,
	
	

	--// Wall Run
	WallRunSpeed = 50,
	WallRunSprintSpeed = 80,
	WallRunExSprintSpeed = 85,
	WallRunCheckRange = 6.5,
	WallRunFacingLeniency = 0.4,
	WallRunFacingMax = 0.6,
	WallRunCamLean = 8,
	WallRunContactRange = 7.5,
	WallRunCooldown = 0.2,
	WallRunGravityScale = 0.5,
	WallRunCarry = 0.15,
	WallRunEntryPush = 15,

	--// Wall Jump
	WallJumpForward = 125,
	WallJumpUp = 82.5,
	WallJumpHop = 75,
	WallJumpBoostDuration = 0.15,
	WallJumpDecayTime = 0.15,
	WallBounceRange = 5.5,
	WallBounceCooldown = 0.5,
	WallBouncePush = 55,
	WallJumpWallDirBlend = 0.25,
	WallJumpRetainFactor = 0.6,

	--// Wall Run Curvature
	WallRunCurveSteerRate = 18,
	WallRunCurveMaxAngle = 35,

	--// Wall Run Corner Wrap
	WallRunCornerMinAngle = 40,
	-- 140 (was 100): the fan's ceiling was the reason an obtuse corner could
	-- never be found - the required turn was outside the sampled range.
	WallRunCornerMaxAngle = 140,
	WallRunCornerProbeRange = 8,
	-- How far the two wall planes have to meet for a probed surface to count
	-- as the wall the run continues onto. The corner is detected by a
	-- forward scan, so it is only known to within one scan step.
	WallRunCornerTolerance = 4,
	-- Sweep resolution for the corner probe: the sweep goes all the way
	-- round, so this is steps over 360 degrees (x2, for both sides). A
	-- coarse sweep can step over a thin wall corner entirely.
	WallRunCornerFanSteps = 24,
	-- The corner pivot's rotation rate, AND (through omega * radius) the
	-- speed the run travels through a corner: the path's radius is
	-- speed / omega, so the two are coupled to keep the player against the
	-- wall instead of arcing off it.
	WallRunCornerSteerRate = 20,
	-- The speed the run carries through a corner, as a fraction of its own
	-- speed. The turn rate then follows from the geometry (speed / radius),
	-- so the run traces the corner's arc instead of arcing off it.
	WallRunCornerSpeedFactor = 0.85,
	-- How fast the run eases into (and out of) the corner speed.
	WallRunCornerSpeedRamp = 12,
	-- 0.45 (was 0.3): a 120-degree pivot needs longer than a 40-degree one to
	-- converge before the re-lock.
	WallRunCornerWrapWindow = 0.45,
	WallRunCornerCarry = 0.9,
	-- Studs ahead to probe for a wall blocking the run: an INSIDE corner never
	-- loses contact, so the outside-corner probe never fires for it and the
	-- wrap has to be started early by a look-ahead.
	WallRunInsideCornerLookAhead = 3.5,
	-- How fast the run is pulled back onto the wall when its path has drifted
	-- off the surface (curves, cylinders). The run has no hug constraint of
	-- its own, so without this it slides away and the contact is lost.
	-- The hug is a velocity correction pulling the run onto the wall: Gain
	-- is how hard it corrects per stud of excess distance, and MaxSpeed caps
	-- the correction so it cannot dominate the run's own speed.
	WallRunHugGain = 6,
	WallRunHugMaxSpeed = 45,

	--// Fall
	SafeFallDistance = 35,
	FallDamagePerStud = 3,
	FallReductionEndMax = 0.5,
	FallReductionCap = 1.0,
	FallEndStatMax = 99,
	--// Ground Bounce
	GroundBounceLandingWindow = 0.3,
	GroundBounceInputWindow = 0.2,
	GroundBounceFallThreshold = 60,
	GroundBounceBaseSpeed = 60,
	GroundBounceBaseLift = 45,
	GroundBounceUpFactor = 0.65,
	GroundBounceForwardFactor = 0.70,
	GroundBounceSpeedCap = 160,
	GroundBounceMomentumFactor = 0.55,
	GroundBounceDuration = 0.5,
	GroundBounceMissCooldown = 0.2,
	GroundBounceDebug = true,
}

Data.Data = DataTable

return Data
