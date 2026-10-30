local module = {}


local info = {
    Races = {
        ["Celestial"] = {
            ["Seraphim"] = {
                PhysicalTraits = {
                    Head = {"Halo"},
                    Torso = {"None"},
                },
                StatBonuses = { WNP = 3, SPT = 3, DEX = 1, END = 2 },
                Talents = {},
            },

            ["Arch-Draculain"] = {
                PhysicalTraits = {
                    Head = {"Horns", "Pointed_Ears"},
                    Torso = {"Vamp_Tail"},
                },
                StatBonuses = { WNP = 3, SPT = 3, DEX = 1, END = 2 },
                Talents = {},
            },

        },

        ["Mortal"] = {
            ["Human"] = {
                 PhysicalTraits = {
                    Head = {"None"},
                    Torso = {"None"},
                },
                StatBonuses = { WNP = 1, DEX = 1 },
                Talents = {},
            },

            ["Elven"] = {
                  PhysicalTraits = {
                    Head = {"Pointed_Ears"},
                    Torso = {"None"},
                },
                StatBonuses = { DEX = 2, SPT = 1 },
                Talents = {},
            },

            ["Dullahan"] = {
                PhysicalTraits = { "None" },
                StatBonuses = { END = 2 },
                Talents = {},
            },
            -- Crystalith, Feline, Rabbitkyn, Hyaenidae, etc.
        },
    },

    -- Anomaly = infection status layered onto an existing Mortal race,
   
    AnomalyData = {
        ["Human"] = {
            BaseRace = "Human", -- points back into Races.Mortal.Human for appearance/base talents
            InfectionTalents = {
                -- e.g. Waveform access, Balance drain, whatever's Anomaly-universal
            },
            StatModifiers = {
                -- deltas applied ON TOP of Races.Mortal.Human.StatBonuses, not a replacement
            },
        },

        ["Elf"] = {
            BaseRace = "Elf",
            InfectionTalents = {},
            StatModifiers = {},
        },
        -- only needs an entry once a Mortal race has actually had a documented Anomaly case
        
    },
}
export type StatMap = { [string]: number }

export type PhysicalTraits = {
    Head:   { string },
    Torso:  { string },
}

export type BaseRaceData = {
    PhysicalTraits: PhysicalTraits,
    StatBonuses:    StatMap,
    Talents:        { [string]: any },
}

export type AnomalyOverlay = {
    BaseRace:         string,
    InfectionTalents: { [string]: any },
    StatModifiers:    StatMap,
}

-- What GetRaceInfo actually returns
export type RaceResult = BaseRaceData & {
    AnomalyData: AnomalyOverlay?,   -- nil when not an Anomaly
}



function module.GetRaceInfo(race: string, IsAnomaly: boolean?): RaceResult?
    local baseData = nil
    for _, category in info.Races do
        if category[race] then
            baseData = category[race]
            break
        end
    end

    if not baseData then return nil end

    if IsAnomaly and info.AnomalyData[race] then
        -- shallow-clone so you don't mutate the source table
        local result = table.clone(baseData)
        result.AnomalyData = info.AnomalyData[race]
        return result
    end

    return baseData
end


return module

