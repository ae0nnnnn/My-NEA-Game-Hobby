local SpeedModule = {}
local RS = game:GetService("ReplicatedStorage")
local MovementData = require(RS.Modules.Movement.Data)
-- StatFormulas now lives in ReplicatedStorage so the client-side Flow chain can
-- read the AGL/StatMult transform with the SAME formula the server uses for
-- HP/mana/stamina (single source of truth; no inline mirror to drift).
local StatFormulas = require(RS.Modules.Other.StatFormulas)

local CONFIG = {
	-- Saturating exponential AGL curve (rebalanced 2026-10-18; the old
	-- logistic+linear-tail was UNBOUNDED past TailStart and hit 2.04x at 99).
	-- mult(AGL) = 1 + Gain * (1 - exp(-K * (AGL - BASE_AGL)))
	-- Tuned so AGL 99 -> 1.50x and, with the mode2 StatMult (x2.5 -> AGL 247.5),
	-- mult -> 1.652. The math hard-asymptotes at 1 + Gain = 1.668, so no clamp
	-- is needed at ANY input -- the transform can never exceed 1.668x.
	-- Dial: raise Gain to lift the mode2 ceiling; retune K to keep mult(99)=1.5
	-- (_K = -ln(1 - 0.5/Gain) / 89).
	AGL = {
		Gain = 0.668,
		K = 0.0155,
	},
	-- InCombat mobility debuff (2026-10-18): -25% movement while combat-tagged,
	-- -55% TOTAL when also low (ABSOLUTE -- the low value REPLACES the 25%, it
	-- does not multiply on top). Applied inside GetMovementSpeed/GetJumpSpeed so
	-- every movement/jump channel inherits it from one choke point; dodge and
	-- attack speed are deliberately untouched (dodge keeps the IsLow-only
	-- GetIsLowFactor halving, attack speed keeps its own curve).
	Combat = {
		InCombatMult = 0.75,
		InCombatLowMult = 0.45,
	},
	-- Dodge scales at a fraction of the AGL curve so it stays powerful but
	-- never runaway. 0.43 + the new curve keeps the standing 10 -> 14.5 ratio
	-- (1 + 0.43 * (AGLMult(99) - 1) = 1.215).
	DodgeAGLStrength = 0.43,
	-- Fighting Momentum (§4): swing-speed boost while the server-held
	-- FightingMomentum attribute is true. CombatHelper derives anim speed AND
	-- swingReset/attackSpeed recovery from GetAttackSpeed, so this one knob
	-- does both. Opening bid -- playtest feel decides.
	FightingMomentumAttackMult = 1.25,
}

local BASE_AGL = 10 -- Starting stat point value; Data.lua speeds are tuned here (mult = 1.0)

local ACTION_ATTRIBUTE = {
	Walk = "SpeedMultiplier",
	Sprint = "SpeedMultiplier",
	ExSprint = "SpeedMultiplier",
	WallRun = "SpeedMultiplier",
	Crouch = "SpeedMultiplier",
	Climb = "SpeedMultiplier",
	Vault = "SpeedMultiplier",
	Jump = "JumpSpeedMultiplier",
	Dodge = "DodgeSpeedMultiplier",
	Attack = "AttackSpeedMultiplier",
}

--- Effective AGL for speed math: pipes the raw stat through StatFormulas.GetStat
--- so the mode2 transform (StatMult attribute, x2.5) applies to movement the
--- same way it applies to HP/mana/stamina. Falls back to BASE_AGL when the
--- attribute is missing entirely (consistent for every speed source).
function SpeedModule.GetAGL(char)
	if not char then
		return BASE_AGL
	end
	return StatFormulas.GetStat(char, "AGL", BASE_AGL)
end

--- Saturating AGL -> speed multiplier. Normalized so the starting stat value
--- (BASE_AGL) yields exactly 1.0, keeping Data.lua speeds untouched at base
--- stats. Bounded by construction: never exceeds 1 + CONFIG.AGL.Gain no matter
--- how high the (StatMult-boosted) AGL input goes.
function SpeedModule.AGLMult(AGL)
	local a = AGL or BASE_AGL
	return 1 + CONFIG.AGL.Gain * (1 - math.exp(-CONFIG.AGL.K * (a - BASE_AGL)))
end

--- Per-action speed multiplier attribute, falling back to the global
--- SpeedMultiplier attribute, then 1.
function SpeedModule.GetSpeedMult(char, action)
	if not char then
		return 1
	end

	local attr = ACTION_ATTRIBUTE[action] or "SpeedMultiplier"
	return char:GetAttribute(attr) or char:GetAttribute("SpeedMultiplier") or 1
end

--- Global speed multiplier (for passives / NPC parry-block slow). Single source
--- is char:GetAttribute("GlobalSpeedMult"), mirrored to Flow.GlobalSpeedMult on client.
function SpeedModule.GetGlobalSpeedMult(char)
	if not char then return 1 end
	return char:GetAttribute("GlobalSpeedMult") or 1
end

--- THE mobility debuff (movement/jump channels): single combat gate for every
--- speed that comes out of GetMovementSpeed/GetJumpSpeed -- walk, sprint,
--- ex-sprint, wallrun, crouch, climb height, vault boost, double-jump,
--- wall-jump. 1 when untagged, -25% while InCombat, -55% TOTAL when also low
--- (absolute, never stacked). Flow.lua's heartbeat re-snapshots the lerp
--- target the frame this flips, so it lands mid-sprint, not at the next
--- action boundary.
function SpeedModule.GetMobilityFactor(char)
	if not char or char:GetAttribute("InCombat") ~= true then
		return 1
	end
	if char:GetAttribute("IsLow") then
		return CONFIG.Combat.InCombatLowMult
	end
	return CONFIG.Combat.InCombatMult
end

--- NON-movement channels only (dodge burst, attack speed, momentum pool):
--- half while BOTH low health and in combat, 1 otherwise. Movement no longer
--- uses this -- see GetMobilityFactor above (which replaces the old x0.5
--- movement penalty with the steeper -55% low tier). Halving the pool here
--- still lowers the Flow clamp ceiling (see Flow.lua) -- losing while low is
--- measurably slower, not just jump-slower.
function SpeedModule.GetIsLowFactor(char)
	if not char then
		return 1
	end
	if char:GetAttribute("IsLow") and char:GetAttribute("InCombat") then
		return 0.5
	end
	return 1
end

--- Movement speed for an action, scaled by AGL and the action's speed multiplier.
function SpeedModule.GetMovementSpeed(char, dataKey, action)
	local value = MovementData.Data[dataKey]
	if not value then
		warn(string.format("[Speed] Unknown movement data key '%s'", tostring(dataKey)))
		return nil
	end

	return value
		* SpeedModule.AGLMult(SpeedModule.GetAGL(char))
		* SpeedModule.GetSpeedMult(char, action or dataKey)
		* SpeedModule.GetMobilityFactor(char)
end

--- Jump-power speed (vertical action speed), scaled by AGL and the Jump multiplier.
function SpeedModule.GetJumpSpeed(char, dataKey)
	local value = MovementData.Data[dataKey]
	if not value then
		warn(string.format("[Speed] Unknown jump data key '%s'", tostring(dataKey)))
		return nil
	end

	return value
		* SpeedModule.AGLMult(SpeedModule.GetAGL(char))
		* SpeedModule.GetSpeedMult(char, "Jump")
		* SpeedModule.GetMobilityFactor(char)
end

--- Max momentum pool, scaled by AGL. Normalized so base AGL yields exactly 100
--- (the Momentum system's base pool), keeping the default fill feel untouched.
--- NOTE: Flow.lua's speed clamp breathes off MaxMomentum / BaseMomentum, so
--- this directly raises the earned speed ceiling at high AGL (momentum
--- compensation for the 2026-10-18 AGL curve nerf).
function SpeedModule.GetMaxMomentum(char)
	return 100 * SpeedModule.AGLMult(SpeedModule.GetAGL(char)) * SpeedModule.GetIsLowFactor(char)
end

--- Dodge speed, scaled softly by AGL (CONFIG.DodgeAGLStrength) plus the Dodge
--- multiplier attribute. Kept weaker than movement speeds by design.
function SpeedModule.GetDodgeSpeed(char)
	local dodgeMult = 1 + CONFIG.DodgeAGLStrength * (SpeedModule.AGLMult(SpeedModule.GetAGL(char)) - 1)
	return MovementData.Data.DodgeSpeed * dodgeMult * SpeedModule.GetSpeedMult(char, "Dodge") * SpeedModule.GetIsLowFactor(char)
end

--- Dodge speed cap, scaled the same soft way as GetDodgeSpeed.
function SpeedModule.GetMaxDodgeSpeed(char)
	local dodgeMult = 1 + CONFIG.DodgeAGLStrength * (SpeedModule.AGLMult(SpeedModule.GetAGL(char)) - 1)
	return MovementData.Data.MaxDodgeSpeed * dodgeMult * SpeedModule.GetSpeedMult(char, "Dodge") * SpeedModule.GetIsLowFactor(char)
end

--- Attack animation speed, softly scaled by AGL so high AGL feels faster but never runaway.
--- Uses 20% of the AGL curve bonus, capped at 1.2. Respects AttackSpeedMultiplier attribute and IsLow.
--- Fighting Momentum multiplies after the AGL cap (up to ~1.5x at high AGL).
--- Nerf lever: reduce 0.20 to 0.15 or lower cap if too strong.
function SpeedModule.GetAttackSpeed(char)
	local aglMult = SpeedModule.AGLMult(SpeedModule.GetAGL(char))
	local attackMult = 1 + 0.20 * (aglMult - 1)
	if attackMult > 1.2 then attackMult = 1.2 end
	if attackMult < 1 then attackMult = 1 end
	local fightingMult = 1.0
	if char and char:GetAttribute("FightingMomentum") == true then
		fightingMult = CONFIG.FightingMomentumAttackMult
	end
	return attackMult * SpeedModule.GetSpeedMult(char, "Attack") * SpeedModule.GetIsLowFactor(char) * fightingMult
end

SpeedModule.CONFIG = CONFIG
SpeedModule.BASE_AGL = BASE_AGL

return SpeedModule
