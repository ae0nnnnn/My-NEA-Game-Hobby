local module = {}


local info = {
    Races = {
        ["Celestial"] = {
            ["Seraphim"] = {
                PhysicalTraits = {
                    Head = {"Halo"},
                    Torso = {"None"},
                    Extras = {"None"},
                },
                StatBonuses = { WNP = 3, SPT = 3, DEX = 1, END = 2 },
                Talents = {},
            },

            ["Arch-Draculain"] = {
                PhysicalTraits = {
                    Head = {"Horns", "Pointed_Ears"},
                    Torso = {"Tail"},
                    Extras = {},
                },
                StatBonuses = { WNP = 3, SPT = 3, DEX = 1, END = 2 },
                Talents = {},
            },

        },

        ["Mortal"] = {
            ["Human"] = {
                 -- BaseRace names the BASE race this species belongs to. The
                 -- anomaly overlay (AnomalyData) is keyed by base race, so an
                 -- infected Human resolves AnomalyData["Human"].
                 BaseRace = "Human",
                 PhysicalTraits = {
                    Head = {"None"},
                    Torso = {"None"},
                    Extras = {},
                },
                StatBonuses = { WNP = 1, DEX = 1 },
                Talents = {},
            },

            ["Elven"] = {
                  -- Base race for the anomaly overlay lookup (AnomalyData["Elven"]).
                  BaseRace = "Elven",
                  PhysicalTraits = {
                    Head = {"Pointed_Ears"},
                    Torso = {"None"},
                    Extras = {},
                },
                StatBonuses = { DEX = 2, SPT = 1 },
                Talents = {},
            },

            ["Dullahan"] = {
                -- Shape must match the other races: Head / Torso / Extras tables.
                -- A bare array (`{ "None" }`) makes AccessoriesManager.LoadRaceAcessories
                -- call pairs() on a string and throw on every Dullahan character.
                PhysicalTraits = {
                    Head = {"None"},
                    Torso = {"None"},
                    Extras = {},
                },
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

        -- Key MUST match the race key above ("Elven", not "Elf") and BaseRace
        -- must point at a real race entry, or GetRaceInfo(race, true) silently
        -- returns the base race with no overlay.
        ["Elven"] = {
            BaseRace = "Elven",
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
    Extras: { string },
}

export type BaseRaceData = {
    -- Optional: the base race this species belongs to. Species without one
    -- are their own base race (and have no anomaly overlay).
    BaseRace:       string?,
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



--[=[
    Looks up a race entry by SPECIES key (a key under Races.<Category>, e.g.
    "Human", "Elven", "Dullahan", "Seraphim", "Arch-Draculain").

    The anomaly overlay is keyed by BASE RACE, not by species: an infected
    Human is still the Human species with an overlay layered on top. A
    species declares its base race through the optional `BaseRace` field;
    without one, the species key is its own base race.

    @param race string -- Species key
    @param IsAnomaly boolean? -- Apply the base race's anomaly overlay
    @return RaceResult? -- nil when the species key is unknown
]=]
function module.GetRaceInfo(race: string, IsAnomaly: boolean?): RaceResult?
    local baseData = nil
    for _, category in info.Races do
        if category[race] then
            baseData = category[race]
            break
        end
    end

    if not baseData then return nil end

    if IsAnomaly then
        local baseRace = baseData.BaseRace or race
        local overlay = info.AnomalyData[baseRace]
        if overlay then
            -- shallow-clone so you don't mutate the source table
            local result = table.clone(baseData)
            result.AnomalyData = overlay
            return result
        end
    end

    return baseData
end


return module

