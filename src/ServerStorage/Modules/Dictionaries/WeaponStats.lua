local module = {}

--> this might be turned into an object so i can also sscript their weapon arts
--> also it would allow me to add the different types (Resonator/ Elemental)  though this could aleady be done via thier respective element objs



-- do not re-key or reshape: WeaponBases index LevelDmg[Config.Archetype][lvl]
module.LevelDmg = {
	["Light"] = {
		6, 6.6, 7.2, 7.8, 8.4, 9, 9.6, 10.2, 10.8, 11.4, 12,
	},
	["Med"] = {
		10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
	},
	["Heavy"] = {
		20, 20.5, 21, 21.5, 22, 22.5, 23, 23.5, 24, 24.5, 25,
	},
	["Fist"] = {
		10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
	},
}

module.DurablityDamage = {
	Swing  =  1,
	Blocked  = 2,
	Parried  = 5,
	HyprParried = 25,
	GroundBounce = 2,
}

module.ProficiencyPool= {
	["STORAGE"] = {
		PhysPEN =  0,
		MagicPEN =  0,
		PhysArmour =  0,
		MagicArmour =  0,
		MaxStamina =  0,
		MaxMana =  0,
		MaxMF =  0,
		CritRate =  0,
		CritDmg =  0,
		LuckBonus =  0,
		SpeedBonus =  0,
	},

	["Example"] = {
		SubStat = "SomethingfromStoarge",
		PerStar = {1, 2,3} -- The Bonus given per Star
	},

	["Precision"] = {
		SubStat = "CritRate",
		PerStar = {0.03, 0.06,0.10}
	}
}

-- =====================================================================
-- Archetypes -- the hand-tuned axis. Weight only picks the LevelDmg row;
-- the Archetype (weapon family) owns the feel numbers, so two weapons of
-- the same weight can still have different tempo, and the stat bands
-- (block, stun, knockback, fades) can drift per family later.
--
-- SwingReset math -- SwingReset is the dead time AFTER the swing anim
-- before the next M1 is allowed (CombatHelper: task.wait(swingReset /
-- attackSpeed) then Attacking = false, +0.7s on the final combo hit):
--
--     SwingReset = weapon.SwingAnimBase * archetype.SwingRatio
--
-- Anchor: Fractured_Kunai 0.16 / 0.50s anim = 0.32. Weight should live in
-- the anim length and windup, not stack on top of it as extra dead time,
-- so SwingRatio FALLS as weight rises (the anim carries the feel, the
-- recovery gap compresses).
--
-- Hand-tune SwingRatio INSIDE these bands (recovery / animBase):
--     Fist  0.26 - 0.34    Light 0.28 - 0.36
--     Med   0.24 - 0.34    Heavy 0.22 - 0.30
-- With anim bases Light 0.45-0.55 / Med 0.55-0.65 / Heavy 0.75-0.85 that
-- yields absolute SwingReset bands of roughly:
--     Light 0.13-0.19 | Med 0.14-0.21 | Heavy 0.17-0.24
-- (old hand-tuned absolutes were 0.14-0.16 / 0.20-0.23 / 0.28).
-- Worked examples at the Rec ratios below:
--     kunai        0.50 * 0.32 = 0.160  (unchanged)
--     Wyvern       0.60 * 0.27 = 0.162  (was 0.23)
--     ShootingStar 0.80 * 0.25 = 0.200  (was 0.28)
-- Floor: keep SwingReset >= 0.12 -- CombatHelper warns when
-- swingReset / attackSpeed < 0.08, so 0.12 still clears it up to 1.5x
-- attack speed (flow + AGL), below that it warns every swing.
-- =====================================================================

export type ArchetypeData = {
	Weight: string,
	SwingRatio: number,
	SwingRatioMin: number,
	SwingRatioMax: number,
	BlockDmg: number,
	Knockback: number,
	SwingFade: number,
	StunTime: number,
	BlockingWalkSpeed: number,
}

local archetypes: { [string]: ArchetypeData } = {
	["Fists"] = {
		Weight = "Fist",
		SwingRatio = 0.30, SwingRatioMin = 0.26, SwingRatioMax = 0.34,
		BlockDmg = 6.6,
		Knockback = 4,
		SwingFade = 0.15,
		StunTime = 0.25,
		BlockingWalkSpeed = 6,
	},
	["Dagger"] = {
		Weight = "Light",
		SwingRatio = 0.32, SwingRatioMin = 0.28, SwingRatioMax = 0.36,
		BlockDmg = 6.6,
		Knockback = 5,
		SwingFade = 0.15,
		StunTime = 0.25,
		BlockingWalkSpeed = 6,
	},
	["Sword"] = {
		Weight = "Med",
		SwingRatio = 0.27, SwingRatioMin = 0.24, SwingRatioMax = 0.32,
		BlockDmg = 12,
		Knockback = 5,
		SwingFade = 0.2,
		StunTime = 0.3,
		BlockingWalkSpeed = 6,
	},
	["Spear"] = {
		Weight = "Med",
		SwingRatio = 0.31, SwingRatioMin = 0.27, SwingRatioMax = 0.35,
		BlockDmg = 12,
		Knockback = 5,
		SwingFade = 0.2,
		StunTime = 0.3,
		BlockingWalkSpeed = 6,
	},
	["Scythe"] = {
		Weight = "Heavy",
		SwingRatio = 0.25, SwingRatioMin = 0.22, SwingRatioMax = 0.30,
		BlockDmg = 25,
		Knockback = 6,
		SwingFade = 0.25,
		StunTime = 0.4,
		BlockingWalkSpeed = 6,
	},
}

module.Archetypes = archetypes


export type WeaponEntryData = {
	Archetype: string,
	SwingAnimBase: number?,
	SwingReset: number?,
	Damage: number,
	Scaling: number,
	ChipDamage: number,
	HitboxSize: Vector3,
	HitboxOffset: CFrame,
	BlockDmg: number?,
	Knockback: number?,
	SwingFade: number?,
	StunTime: number?,
	BlockingWalkSpeed: number?,
}

local info: { [string]: WeaponEntryData } = {
	["Bare_Fists"] = {
		Archetype = "Fists",
		SwingAnimBase = 0.45, -- TODO verify (HitEnd/Length)
		Damage = 10,
		Scaling = 10,
		ChipDamage = 0,
		HitboxSize = Vector3.new(4, 5, 6),
		HitboxOffset = CFrame.new(0, 0, -2.3),
	},

	["Fractured_Kunai"] = {
		Archetype = "Dagger",
		SwingAnimBase = 0.5,
		Damage = 8,
		Scaling = 10,
		ChipDamage = 5,
		HitboxSize = Vector3.new(6, 6, 6),
		HitboxOffset = CFrame.new(0, 0, -2.3),
	},

	["DrakeFang"] = {
		Archetype = "Sword",
		SwingAnimBase = 0.6, -- TODO verify (own anim set)
		Damage = 18,
		Scaling = 10,
		ChipDamage = 0,
		HitboxSize = Vector3.new(6, 6, 6),
		HitboxOffset = CFrame.new(0, 0, -2.3),
	},

	["Wyvern"] = {
		Archetype = "Sword",
		SwingAnimBase = 0.6,
		Damage = 18,
		Scaling = 10,
		ChipDamage = 0,
		HitboxSize = Vector3.new(6, 6, 6),
		HitboxOffset = CFrame.new(0, 0, -2.3),
	},

	["TwinSpears"] = {
		Archetype = "Spear",
		SwingAnimBase = 0.6, -- TODO verify (HitEnd/Length)
		Damage = 18,
		Scaling = 9,
		ChipDamage = 0,
		HitboxSize = Vector3.new(6, 5, 9),
		HitboxOffset = CFrame.new(0, 0, -2.3),
	},

	["ShootingStar"] = {
		Archetype = "Scythe",
		SwingAnimBase = 0.8,
		Damage = 21,
		Scaling = 10,
		ChipDamage = 10,
		HitboxSize = Vector3.new(6, 6, 6),
		HitboxOffset = CFrame.new(0, 0, -2.3),
	},
}

export type WeaponData = {
	Damage: number,
	Scaling: number,
	BlockDmg: number,
	Knockback: number,
	SwingReset: number,
	SwingFade: number,
	StunTime: number,
	BlockingWalkSpeed: number,
	ChipDamage: number,
	HitboxSize: Vector3,
	HitboxOffset: CFrame,
	Archetype: string,
	Weight: string,
	SwingAnimBase: number?,
	SwingRatio: number?,
}

local resolved: { [string]: WeaponData } = {}

for weaponName, entry in info do
	local archetype = archetypes[entry.Archetype]
	if not archetype then
		error(string.format("[WeaponStats] %s has unknown Archetype %q", weaponName, entry.Archetype), 2)
	end

	local stats: WeaponData = {
		BlockDmg = archetype.BlockDmg,
		Knockback = archetype.Knockback,
		SwingFade = archetype.SwingFade,
		StunTime = archetype.StunTime,
		BlockingWalkSpeed = archetype.BlockingWalkSpeed,
		Weight = archetype.Weight,
	}

	for key, value in entry do
		stats[key] = value :: any
	end

	local directReset = stats.SwingReset
	local animBase = entry.SwingAnimBase
	if directReset == nil then
		if animBase == nil then
			error(string.format("[WeaponStats] %s needs SwingAnimBase or a direct SwingReset", weaponName), 2)
		end
		stats.SwingReset = animBase * archetype.SwingRatio
		stats.SwingRatio = archetype.SwingRatio
	end

	resolved[weaponName] = stats
end

function module.getStats(weapon: string): WeaponData
	return resolved[weapon]
end




return module
