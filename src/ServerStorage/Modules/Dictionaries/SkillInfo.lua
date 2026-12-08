-- Costs: signed deltas. Negative = spend, positive = fatigue gain (MF only).
-- Example: Costs = { Stamina = -15, Mana = -15, MF = 15 }.
-- Legacy positive Stamina/Mana values warn and are treated as spends.
local SkillInfo = {}

export type SkillEntry = {
	Name: string,
	Type: string,        -- "Light" | "Heavy" | "None"
	DamageType: string,  -- "Phys" | etc.
	ParryInterupt: boolean,
	CanParry: boolean?,
	CanHyprParry: boolean?,
	HitType: string?,    -- "Multi" | "Single" | nil (nil = "Single")
	CanCrit: boolean?,   -- nil = false (opt-in)
	ProcInterval: number?, -- element-proc gate for Multi hits
	Cooldown: number?,
	Costs: { [string]: number }?,
}

SkillInfo.Elements = {
	Astral = {
		R = {
			Mode1 = { 
				Name = "", 
				Type = "Heavy", 
				DamageType = "Phys",
				ParryInterupt = true,
				CanParry = true,
				CanHyprParry = false,
		 },

			Mode2 = {
				 Name = "",
				 Type = "Heavy",
				 ParryInterupt = true 
				},
		},
		Z = {
			Mode1 = { Name = "", Type = "Light", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Light", ParryInterupt = true },
		},
		X = {
			Mode1 = { Name = "", Type = "Light", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Light", ParryInterupt = true },
		},
		C = {
			Mode1 = { Name = "", Type = "Heavy", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Heavy", ParryInterupt = true },
		},
		V = {
			Mode1 = { Name = "", Type = "Heavy", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Heavy", ParryInterupt = true },
		},
	},
	Time = {
		R = {
			-- WeaponSwap: no animation, swap lands ~2 frames after press.
			-- Cooldown starts in Time.doSwap (not at press) so the queue
			-- window is not double-charged.
			-- Cooldown has been overrules by me its actually meant to be a debounce to prevent cycle spam
			Mode1 = { Name = "WeaponSwap", Type = "None", ParryInterupt = false, Cooldown = 0.45 },
			Mode2 = { Name = "", Type = "Heavy", ParryInterupt = true },
		},
		Z = {
			Mode1 = { Name = "", Type = "Light", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Light", ParryInterupt = true },
		},
		X = {
			Mode1 = { Name = "", Type = "Light", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Light", ParryInterupt = true },
		},
		C = {
			Mode1 = { Name = "", Type = "Heavy", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Heavy", ParryInterupt = true },
		},
		V = {
			Mode1 = { Name = "", Type = "Heavy", ParryInterupt = true },
			Mode2 = { Name = "", Type = "Heavy", ParryInterupt = true },
		},
	},
}

SkillInfo.Stats = {
	WPN = {
		SlashStorm = {
			Name = "SlashStorm",
			Type = "Light",
			DamageType = "Phys",
			ParryInterupt = false,
			CanParry = true,
			CanHyprParry = false,
			-- HitType drives NPC defence: "Multi" skills (held hitboxes like
			-- this storm) Zare re-rolled while the intent persists; anything
			-- absent reads as "Single" (one roll per intent), so M1/Blink and
			-- the Name = "" placeholders need no entry.
			HitType = "Multi",
			-- Crit opt-in for skills (PassiveManger.OnSkillLanded; a NIL
			-- CanCrit anywhere reads as false). The storm rolls up to 40
			-- hits per target per cast, so crits stay off until a balance
			-- pass says otherwise -- flip to true to enable.
			CanCrit = false,
			-- Karma-application gate for Multi hits (PassiveManger.allowProc):
			-- a Time ATTACKER's karma+5 / DoT spawn run at most once per
			-- interval, not once per 0.1s tick. Matches DefensiveReact's
			-- Multi re-roll cadence. (Dodge side is NOT gated: multi-hit
			-- dodges are free per the 2026-11-02 Time rework.)
			ProcInterval = 0.4,
			Cooldown = 8,
			Costs = {
				Stamina = -15,
				Mana = -15,
				MF = 15,
			},
		},
	},
	DEX = {},
	STR = {},
	AGL = {},
	SPT = {},
}

function SkillInfo.getSkill(skillName)
	for _, statFolder in pairs(SkillInfo.Stats) do
		if statFolder[skillName] then
			return statFolder[skillName]
		end
	end

	for _, element in pairs(SkillInfo.Elements) do
		for _, slot in pairs(element) do
			for _, mode in pairs(slot) do
				if mode.Name == skillName then
					return mode
				end
			end
		end
	end

	return nil
end

-- NPC skills keyed by mob name (populate when mobs are added)
-- SkillInfo.NPCs = {
-- 	["MobName"] = {
-- 		SkillName =  {
--            Type = "Light" , CanParry = false, CanHyprParry = true
--        }
--
-- 	},
-- }

return SkillInfo
