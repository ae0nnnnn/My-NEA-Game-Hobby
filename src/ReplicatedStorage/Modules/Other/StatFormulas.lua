local module = {}

local CONFIG = {
	VIT = {
		BASE_HEALTH = 250,
		VIT_HEALTH_MULTIPLIER = 1,
		LOW_HEALTH_THRESHOLD = 0.25,
	},

	MANA = {
		Floor = 80,
		Cap = 320,
		K = 0.045,
		Midpoint = 110,
		TailStart = 160,
	},

	MF = {
		Floor = 40,
		Cap = 120,
		K = 0.045,
		Midpoint = 110,
		TailStart = 160,
		BuildupRate = 1,
		END_SUB = {
			Floor = 0,
			Cap = 20,
			K = 0.05,
			Midpoint = 99,
			TailStart = 99,
		},
	},

	END = {
		Floor = 80,
		Cap = 240,
		K = 0.045,
		Midpoint = 110,
		TailStart = 160,
	},

	WPN = {
		Floor = 0,
		Cap = 160,
		K = 0.05,
		Midpoint = 99,
		TailStart = 99,
	},

	EXP = {
		k = 0.08,
		MidPoint = 50,
		Base = 100,
		Gain = 2300,
	},

	LEVEL_EXP = {
		k = 0.06,
		MidPoint = 30,
		Base = 150,
		Gain = 8000,
	},

	POWER_LEVELS = {
		{ Name = "Peasant",  LevelReq = 1,   StatCap = 15, TotalCap = 105 },
		{ Name = "Squire",   LevelReq = 15,  StatCap = 25, TotalCap = 175 },
		{ Name = "Knight",   LevelReq = 30,  StatCap = 35, TotalCap = 245 },
		{ Name = "Nobel",    LevelReq = 45,  StatCap = 42, TotalCap = 294 },
		{ Name = "Royal",    LevelReq = 60,  StatCap = 46, TotalCap = 322 },
		{ Name = "Emperor",  LevelReq = 80,  StatCap = 48, TotalCap = 336 },
		{ Name = "Calamity", LevelReq = 95, StatCap = 50, TotalCap = 350 },
	},

	MAX_LEVEL = 100,

	TRANSFORM = {
		StatMult = 2.5, -- 2.5x boost when using mode2
	},
}

local STAT_MULT_ATTRIBUTE = "StatMult"

local function Curve(x, cfg)
	local range = cfg.Cap - cfg.Floor

	if x <= cfg.TailStart then
		local e = math.exp(-cfg.K * (x - cfg.Midpoint))
		return cfg.Floor + range / (1 + e)
	end

	local d = 1 + math.exp(-cfg.K * (cfg.TailStart - cfg.Midpoint))
	local Value = cfg.Floor + range / d
	local Slope = range * cfg.K * math.exp(-cfg.K * (cfg.TailStart - cfg.Midpoint)) / (d * d)

	return Value + Slope * (x - cfg.TailStart)
end

function module.GetStat(char, stat, default)
	local base = char:GetAttribute(stat) or default or 0
	local mult = char:GetAttribute(STAT_MULT_ATTRIBUTE) or 1
	return math.ceil(base * mult)
end

function module.MaxMana(SPT)
	return math.ceil(Curve(SPT, CONFIG.MANA))
end

function module.MaxMF(SPT, END)
	return math.ceil(Curve(SPT, CONFIG.MF) + Curve(END, CONFIG.MF.END_SUB))
end

function module.MaxStamina(END)
	return math.ceil(Curve(END, CONFIG.END))
end

function module.WeaponPoints(WPN)
	return Curve(WPN, CONFIG.WPN)
end

function module.MaxHealth(VIT)
	return math.ceil(CONFIG.VIT.BASE_HEALTH + (VIT * CONFIG.VIT.VIT_HEALTH_MULTIPLIER))
end

function module.RequiredEXP(StatPoints)
	return CONFIG.EXP.Base
		+ (CONFIG.EXP.Gain / (1 + math.exp(-CONFIG.EXP.k * ((StatPoints + 1) - CONFIG.EXP.MidPoint))))
end

function module.RequiredLevelUpExp(Level: number): number
	return CONFIG.LEVEL_EXP.Base
		+ (CONFIG.LEVEL_EXP.Gain / (1 + math.exp(-CONFIG.LEVEL_EXP.k * ((Level + 1) - CONFIG.LEVEL_EXP.MidPoint))))
end

function module.CanLevelUp(level: number, avgStats: number, totalStats: number, powerLevel: number): boolean
	if level >= CONFIG.MAX_LEVEL then
		return false
	end
	local tier = CONFIG.POWER_LEVELS[powerLevel]
	if tier and (totalStats > tier.TotalCap or avgStats > tier.StatCap) then
		return false
	end
	return avgStats >= level * 0.5
end

function module.GetPowerLevelTier(level: number): number
	for i = #CONFIG.POWER_LEVELS, 1, -1 do
		if level >= CONFIG.POWER_LEVELS[i].LevelReq then
			return i
		end
	end
	return 1
end

-- Deepwoken-shaped PvE damage term (revised 2026-11-07, replaces
-- floor(Level/5) * 0.0225 which capped at +45% and was far too weak).
-- Maps their Power 1-20 onto our Level 1-100 in 5-level steps:
--   3(Power + 3.33) * 0.089  ->  1.16x at Lv1 .. 6.23x at Lv100
-- Returns a BONUS (multiplier - 1); stored on char attribute "PveDmgBonus"
-- and applied at the END of the M1 damage chain, NPC defenders only.
function module.PveDmgBonus(level: number): number
	local power = math.max(1, math.ceil(level / 5))
	return 3 * (power + 3.33) * 0.089 - 1
end

module.CONFIG = CONFIG
module.STAT_MULT_ATTRIBUTE = STAT_MULT_ATTRIBUTE

return module
