local NPC_Info = {}

---// END is misssing as npcs dont have to worry about stamina so its not needed and for downtime they would always use the base time

--- Race: category label for the mob ("Anomaly", "Celestial", ...). NOT a
--- RaceInfo species key -- nothing consumes this field yet, and passing it to
--- RaceInfo.GetRaceInfo would return nil. If it ever gets consumed, use a
--- species key ("Human", "Elven", "Dullahan", "Seraphim", "Arch-Draculain")
--- or add a matching species entry to RaceInfo. (going to be added later so when npcs spwan we use the loadrce function in accesory module (Once it can handle npcs))

local info = {
	["TestNPC"] = {
		Difficulty = "Boss",
		Race = "Anomaly",
		MobType = "Humanoid",
		Element = "Time",
		Health = 5000,
		-- Fraction of MaxHealth at which npc.new's HealthChanged trigger fires
		-- ProgressPhase (nothing -> Mode1 happens on aggro; this steps -> Mode2).
		Phase2At = 0.5,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},

	["ShootingStar"] = {
		Difficulty = "SmallFry",
		Race = "Anomaly",
		MobType = "Humanoid",
		Element = "Astral",
		Health = 10000,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},

	["FracturedKunai"] = {
		Difficulty = "SmallFry",
		Race = "Anomaly",
		MobType = "Humanoid",
		Element = "Astral",
		Health = 10000,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},

	["TestNPC2"] = {
		Difficulty = "Elite",
		Race = "Anomaly",
		MobType = "Humanoid",
		Element = "Astral",
		Health = 10000,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},

	["SlashStormSpammer"] = {
		Difficulty = "SlashStormSpammer",
		Race = "Anomaly",
		MobType = "Humanoid",
		Element = "Astral",
		Health = 10000,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},

	["Bandit"] = {
		Difficulty = "Elite",
		Race = "Anomaly",
		MobType = "Humanoid",
		Element = "Astral",
		Chest = false,
		Health = 10000,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},

	["Asmondaios"] = {
		Difficulty = "Boss",
		Race = "Celestial",
		MobType = "Humanoid",
		Element = "Time",
		Chest = true,
		ChestType = "...",
		Health = 10000,
		Skills = {},
		Talents = {},
		Drops = {},
		STAT_POINTS = {
			VIT = 10,
			STR = 10,
			SPT = 10,
			DEX = 10,
			AGL = 10,
			WPN = 10,
		},
	},
}

local AIParams = {
	SmallFry = {
		AggroRange = 36,
		AttackRange = 10,
		ReactionTime = 0.17,
		LowHealthThreshold = 0.18,
		RetreatDuration = 1.0,
		BlockChance = 0.30,
		ParryChance = 0.55,
		HyprParryChance = 0.08,
		DodgeChance = 0.18,
		-- Inverted dice: base WHIFF chance (parry is the default). Proposed
		-- defaults, Aeon/Hypr bless from feel. Fatigue/feint terms live in
		-- DefensiveReact; existing Parry/Block numbers untouched.
		WhiffBase = 0.16,
	},
	MiniBoss = {
		AggroRange = 40,
		AttackRange = 10,
		ReactionTime = 0.30,
		LowHealthThreshold = 0.3,
		RetreatDuration = 1.2,
		BlockChance = 0.25,
		ParryChance = 0.6,
		HyprParryChance = 0.10,
		DodgeChance = 0.2,
		WhiffBase = 0.12,
	},
	Elite = {
		AggroRange = 50,
		AttackRange = 12,
		ReactionTime = 0.17,
		LowHealthThreshold = 0.35,
		RetreatDuration = 0.8,
		BlockChance = 0.4,
		ParryChance = 0.75,
		HyprParryChance = 0.12,
		DodgeChance = 0.3,
		WhiffBase = 0.09,
	},
	SuperEnemy = {
		AggroRange = 60,
		AttackRange = 14,
		ReactionTime = 0.13,
		LowHealthThreshold = 0.4,
		RetreatDuration = 0.4,
		BlockChance = 0.5,
		ParryChance = 0.85,
		HyprParryChance = 0.16,
		DodgeChance = 0.4,
		WhiffBase = 0.07,
	},

	Boss = {
		AggroRange = 60,
		AttackRange = 14,
		ReactionTime = 0.13,
		LowHealthThreshold = 0.4,
		RetreatDuration = 0, -- bosses likely never retreat
		BlockChance = 0.4,
		ParryChance = 0.8,
		DodgeChance = 0.3,
		HyprParryChance = 0.14,
		WhiffBase = 0.05,
	},
}

local Groups = {
	BanditGroup = {
		Leader = "TestNPC",
		Goons = "TestNPC",
		NumberOfGoons = 2,
	},
}

export type Npc_Info = typeof(info.TestNPC)
export type AI_info = typeof(AIParams.Elite)
export type GroupTemplate = typeof(Groups.BanditGroup)

function NPC_Info.getStats(npc):Npc_Info
	return info[npc]
end

-- NEW: lookup AI params by Difficulty tier
function NPC_Info.getAIParams(difficulty):AI_info
	return AIParams[difficulty]
end

function NPC_Info.getGroup(groupName: string): GroupTemplate?
	return Groups[groupName]
end

function NPC_Info.getAllGroups(): {[string]: GroupTemplate}
	return Groups
end

return NPC_Info
