-- BetterGearing: stat list, per-spec profiles (default weights), spec detection.
local _, BG = ...

-- Every stat the addon understands, in display order.
-- Percent stats (hit, crit, ...) are weighted per 1%.
BG.STAT_ORDER = {
    "rdps", "dps",
    "str", "agi", "sta", "int", "spi",
    "ap", "rap", "feralap", "hit", "crit", "expertise", "haste",
    "heal", "spdmg", "spellhit", "spellcrit", "spellhaste", "mp5",
    "armor", "defense", "dodge", "parry", "block", "blockvalue", "hp5",
}

BG.STAT_LABELS = {
    rdps = "Ranged weapon DPS", dps = "Melee weapon DPS",
    str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit",
    ap = "Attack Power", rap = "Ranged Attack Power", feralap = "AP in feral forms",
    hit = "Hit %", crit = "Crit %", expertise = "Expertise %", haste = "Attack speed %",
    heal = "Healing", spdmg = "Spell damage", spellhit = "Spell hit %", spellcrit = "Spell crit %",
    spellhaste = "Cast speed %", mp5 = "Mana per 5",
    armor = "Armor", defense = "Defense", dodge = "Dodge %", parry = "Parry %",
    block = "Block %", blockvalue = "Block value", hp5 = "Health per 5",
}

BG.STAT_SHORT = {
    rdps = "ranged DPS", dps = "DPS", str = "Str", agi = "Agi", sta = "Sta", int = "Int", spi = "Spi",
    ap = "AP", rap = "RAP", feralap = "feral AP", hit = "% hit", crit = "% crit", expertise = "% expertise", haste = "% haste",
    heal = "healing", spdmg = "spell dmg", spellhit = "% spell hit", spellcrit = "% spell crit",
    spellhaste = "% cast speed", mp5 = "mp5", armor = "armor", defense = "defense", dodge = "% dodge",
    parry = "% parry", block = "% block", blockvalue = "block value", hp5 = "hp5",
}

-- Rough item-budget cost of one point of each stat. Only used to decide whether
-- an item's stats are mostly wasted on a profile ("wrong stats" rule), never for scoring.
BG.STAT_BUDGET = {
    str = 1, agi = 1, sta = 1, int = 1, spi = 1,
    ap = 0.5, rap = 0.4, feralap = 0.5, hit = 10, crit = 14, expertise = 10, haste = 10,
    heal = 0.45, spdmg = 0.86, spellhit = 8, spellcrit = 14, spellhaste = 10, mp5 = 2.5,
    defense = 1.5, dodge = 12, parry = 20, block = 5, blockvalue = 0.65, hp5 = 2,
}

--[[ Profiles
    Sources: Icy Veins "WoW Forever" leveling stat priorities, cross-checked against
    GearQuestForever's and Pawn's Forever weights. All are starting points - tune them
    in game with /bgear.

    when = "group"  : auto-selected while in a dungeon/raid or in a group
    when = "solo"   : auto-selected otherwise
    needShield      : two-handers are rejected, one-handers only compete for the main hand
    school          : spell school whose school-only spell damage counts as spell damage
    schools         : instead of school, { school = fraction of the spell damage weight }
                      for specs that cast from more than one school
    byLevel         : weights change while leveling. A list of { below = level, scale = { stat =
                      factor }, weights = { stat = weight } }, lowest level first: the first range
                      the character is under scales those default weights, or replaces them
                      (weights you set yourself are never changed). From the last range's level
                      on, the weights are used as they are.

    The level ranges follow Classic talent tiers: tier N opens at level 10 + 5 * (N - 1) (tier 3 at
    20, tier 4 at 25...), rows as in ClassCodex's Icy Veins data.
]]

--[[ Level ranges shared by casters and healers (see byLevel above).
    Spells learned before level 20 get only part of the spell power bonus (Classic: 3.75% less
    for each level the spell is under 20), so spell power and healing are worth less early on.
    options (all optional):
      wand  : wand DPS weight while leveling (to 30), when the class levels with a wand between casts
      melee : melee weapon DPS weight before level 20, for casters who melee early (shamans)
      hold  : more weights held until a level, { { below = level, weights = { stat = weight } } },
              for weights a talent changes (the profile's weights are the ones after it) ]]
local function CasterLevels(powers, options)
    options = options or {}
    local hold = {}
    if options.wand then
        hold[#hold + 1] = { below = 30, weights = { rdps = options.wand } }
    end
    if options.melee then
        hold[#hold + 1] = { below = 20, weights = { dps = options.melee } }
    end
    for _, entry in ipairs(options.hold or {}) do
        hold[#hold + 1] = entry
    end

    -- One range per level where something changes: 12 and 20 for spell power, and each held weight's.
    local levels, seen = { 12, 20 }, { [12] = true, [20] = true }
    for _, entry in ipairs(hold) do
        if not seen[entry.below] then
            levels[#levels + 1], seen[entry.below] = entry.below, true
        end
    end
    table.sort(levels)

    local ranges = {}
    for _, below in ipairs(levels) do
        local factor = (below <= 12 and 0.5) or (below <= 20 and 0.75) or nil
        local scale, weights = {}, {}
        for _, stat in ipairs(powers) do
            scale[stat] = factor
        end
        for _, entry in ipairs(hold) do
            if below <= entry.below then
                for stat, weight in pairs(entry.weights) do
                    weights[stat] = weight
                end
            end
        end
        ranges[#ranges + 1] = { below = below, scale = scale, weights = weights }
    end
    return ranges
end
local SPELL_POWER = { "spdmg" }
local HEALING = { "heal", "spdmg" }
BG.SPECS = {
    HUNTER = {
        tabs = { "beast_mastery", "marksmanship", "survival" },
        default = "beast_mastery",
        specs = {
            beast_mastery = {
                label = "Beast Mastery",
                profiles = {
                    {
                        id = "ranged", label = "BM Hunter",
                        -- ranged weapon damage > hit > crit > agility > attack power
                        weights = {
                            rdps = 8, dps = 0.1,
                            agi = 1, sta = 0.4, int = 0.15, spi = 0.05, str = 0.05,
                            ap = 0.45, rap = 0.45, hit = 12, crit = 10, haste = 5,
                            mp5 = 0.3, hp5 = 0.2, armor = 0.01,
                        },
                    },
                },
            },
            marksmanship = {
                label = "Marksmanship",
                profiles = {
                    {
                        id = "ranged", label = "MM Hunter",
                        -- ranged weapon damage > hit > crit > agility > ranged attack power
                        weights = {
                            rdps = 8, dps = 0.1,
                            agi = 1, sta = 0.35, int = 0.15, spi = 0.05, str = 0.05,
                            ap = 0.4, rap = 0.5, hit = 13, crit = 11, haste = 5,
                            mp5 = 0.3, hp5 = 0.2, armor = 0.01,
                        },
                    },
                },
            },
            survival = {
                label = "Survival",
                profiles = {
                    {
                        id = "ranged", label = "Survival Hunter",
                        -- agility > hit > crit > ranged weapon damage > attack power
                        weights = {
                            rdps = 7, dps = 0.3,
                            agi = 1.2, sta = 0.4, int = 0.15, spi = 0.05, str = 0.05,
                            ap = 0.45, rap = 0.45, hit = 12, crit = 11, haste = 5,
                            mp5 = 0.3, hp5 = 0.2, armor = 0.01,
                        },
                    },
                },
            },
        },
    },
    WARRIOR = {
        tabs = { "arms", "fury", "protection" },
        default = "protection",
        specs = {
            arms = {
                label = "Arms",
                profiles = {
                    {
                        id = "dps", label = "Arms Warrior",
                        -- two-hand weapon damage > hit > crit > expertise > strength
                        weights = {
                            dps = 7, hit = 10, crit = 10, expertise = 8, str = 1, agi = 0.6,
                            ap = 0.45, haste = 5, sta = 0.45, armor = 0.02, hp5 = 0.3,
                        },
                        -- Warriors get crit, not attack power, from agility. Crit pays off with
                        -- Deep Wounds (tier 3, level 20) and Impale (tier 4, level 25).
                        -- Mortal Strike (tier 7, level 40) does 150% weapon damage since the
                        -- December 2026 hotfix, so weapon DPS beats attack power from then on;
                        -- before it, weapon DPS matches attack power (14 AP = 1 DPS = 6.3).
                        byLevel = {
                            { below = 20, scale = { crit = 0.5, agi = 0.5 }, weights = { dps = 6.3 } },
                            { below = 25, scale = { crit = 0.75, agi = 0.75 }, weights = { dps = 6.3 } },
                            { below = 40, weights = { dps = 6.3 } },
                        },
                    },
                },
            },
            fury = {
                label = "Fury",
                profiles = {
                    {
                        id = "dps", label = "Fury Warrior",
                        -- weapon damage > hit > expertise > crit > strength
                        weights = {
                            dps = 5, hit = 10, expertise = 9, crit = 9, str = 1, agi = 0.6,
                            ap = 0.45, haste = 6, sta = 0.45, armor = 0.02, hp5 = 0.3,
                        },
                        -- Crit pays off with Enrage (tier 3, level 20) and Flurry (tier 6, level 35).
                        byLevel = {
                            { below = 20, scale = { crit = 0.5, agi = 0.5 } },
                            { below = 35, scale = { crit = 0.8, agi = 0.8 } },
                        },
                    },
                },
            },
            protection = {
                label = "Protection",
                profiles = {
                    {
                        id = "tank", label = "Prot Warrior - Tanking", short = "Tanking",
                        when = "group", needShield = true,
                        -- stamina > armor > agility > avoidance > defense
                        weights = {
                            sta = 1, armor = 0.06, agi = 0.6, str = 0.4,
                            dodge = 12, parry = 12, block = 5, blockvalue = 0.3, defense = 0.8,
                            expertise = 8, hit = 6, crit = 3, ap = 0.15, dps = 2, hp5 = 0.5,
                        },
                    },
                    {
                        id = "solo", label = "Prot Warrior - Solo", short = "Solo",
                        when = "solo",
                        -- weapon > expertise > hit > agility > strength > stamina
                        weights = {
                            dps = 5, expertise = 10, hit = 10, agi = 1, str = 0.9, sta = 0.6,
                            crit = 8, ap = 0.45, haste = 5, armor = 0.02,
                            defense = 0.2, dodge = 4, parry = 4, block = 2, blockvalue = 0.2, hp5 = 0.5,
                        },
                    },
                },
            },
        },
    },
    PALADIN = {
        tabs = { "holy", "protection", "retribution" },
        default = "retribution",
        -- The weapon picks the spec unless one is set by hand (see BG:SpecFromWeapon).
        weaponSpecs = { shield = "protection", twohand = "retribution" },
        specs = {
            holy = {
                label = "Holy",
                profiles = {
                    {
                        id = "heal", label = "Holy Paladin",
                        -- healing power > intellect > spell crit > mp5 > stamina
                        weights = {
                            heal = 1, spdmg = 0.05, int = 1, mp5 = 2, spellcrit = 8, spi = 0.3,
                            spellhaste = 4, sta = 0.3, armor = 0.005, dps = 0.05,
                        },
                        byLevel = CasterLevels(HEALING),
                    },
                },
            },
            retribution = {
                label = "Retribution",
                profiles = {
                    {
                        id = "dps", label = "Ret Paladin",
                        -- weapon damage > hit > expertise > strength > spell power
                        weights = {
                            dps = 5, hit = 10, expertise = 9, str = 1, crit = 8, ap = 0.45,
                            spdmg = 0.3, agi = 0.5, sta = 0.5, int = 0.15, haste = 5,
                            spellcrit = 1, mp5 = 0.3, armor = 0.02, hp5 = 0.3,
                        },
                        -- Paladins get crit, not attack power, from agility. Crit pays off
                        -- with Vengeance (tier 5, level 30).
                        byLevel = {
                            { below = 30, scale = { crit = 0.5, agi = 0.5 } },
                        },
                    },
                },
            },
            protection = {
                label = "Protection",
                profiles = {
                    {
                        id = "tank", label = "Prot Paladin", needShield = true,
                        -- stamina > defense > spell power > intellect > strength
                        weights = {
                            sta = 1, defense = 0.9, spdmg = 0.6, int = 0.4, str = 0.35,
                            armor = 0.06, agi = 0.3, dodge = 10, parry = 10, block = 5, blockvalue = 0.35,
                            hit = 5, expertise = 5, spellhit = 3, crit = 2, dps = 1, mp5 = 0.6, hp5 = 0.5,
                        },
                    },
                },
            },
        },
    },
    MAGE = {
        tabs = { "arcane", "fire", "frost" },
        default = "arcane",
        specs = {
            arcane = {
                label = "Arcane",
                profiles = {
                    {
                        id = "dps", label = "Arcane Mage", school = "arcane",
                        -- spell hit = spell power > crit > intellect > spirit > mp5
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 8, int = 0.5, spi = 0.3, mp5 = 1,
                            spellhaste = 6, sta = 0.3, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 1.5 }),
                    },
                },
            },
            fire = {
                label = "Fire",
                profiles = {
                    {
                        id = "dps", label = "Fire Mage", school = "fire",
                        -- spell hit = spell power > crit > intellect > mp5 > spirit
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 9, int = 0.45, spi = 0.25, mp5 = 0.9,
                            spellhaste = 6, sta = 0.3, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 1.5 }),
                    },
                },
            },
            frost = {
                label = "Frost",
                profiles = {
                    {
                        id = "dps", label = "Frost Mage", school = "frost",
                        -- spell power > spell hit > intellect > crit > mp5 > stamina
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 6, int = 0.5, spi = 0.3, mp5 = 1,
                            spellhaste = 5, sta = 0.35, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 1.5 }),
                    },
                },
            },
        },
    },
    PRIEST = {
        tabs = { "discipline", "holy", "shadow" },
        default = "holy",
        specs = {
            discipline = {
                label = "Discipline",
                profiles = {
                    {
                        id = "heal", label = "Disc Priest",
                        -- healing power > mp5 > intellect > spirit > some spell damage for soloing
                        weights = {
                            heal = 1, spdmg = 0.3, mp5 = 2.2, int = 0.9, spi = 0.7,
                            spellcrit = 5, spellhaste = 4, spellhit = 2, sta = 0.3, armor = 0.005, rdps = 0.05,
                        },
                        byLevel = CasterLevels(HEALING, { wand = 2.5 }),
                    },
                },
            },
            shadow = {
                label = "Shadow",
                profiles = {
                    {
                        id = "dps", label = "Shadow Priest", school = "shadow",
                        -- shadow spell power > spell hit > spirit > stamina > intellect
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 3, spi = 0.5, sta = 0.4, int = 0.3,
                            mp5 = 0.8, spellhaste = 5, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 2.5 }),
                    },
                },
            },
            holy = {
                label = "Holy",
                profiles = {
                    {
                        id = "heal", label = "Holy Priest - Healing",
                        -- healing power > mp5 > spirit = intellect > crit
                        weights = {
                            heal = 1.2, spdmg = 0.1, mp5 = 2.5, spi = 0.8, int = 0.8,
                            spellcrit = 5, spellhaste = 4, sta = 0.25, armor = 0.005, rdps = 0.05,
                        },
                        byLevel = CasterLevels(HEALING),
                    },
                },
            },
        },
    },
    ROGUE = {
        tabs = { "assassination", "combat", "subtlety" },
        default = "combat",
        specs = {
            assassination = {
                label = "Assassination",
                profiles = {
                    {
                        id = "dps", label = "Assassination Rogue",
                        -- weapon damage > hit > crit > expertise > agility
                        weights = {
                            dps = 5, hit = 10, crit = 10, expertise = 9, agi = 1, str = 0.5,
                            ap = 0.45, haste = 6, sta = 0.4, armor = 0.02, hp5 = 0.3, rdps = 0.3,
                        },
                        -- Crit pays off with Lethality (tier 3, level 20) and Seal Fate (tier 6,
                        -- level 35). Agility also gives rogues attack power, so it stays.
                        byLevel = {
                            { below = 20, scale = { crit = 0.6 } },
                            { below = 35, scale = { crit = 0.8 } },
                        },
                    },
                },
            },
            combat = {
                label = "Combat",
                profiles = {
                    {
                        id = "dps", label = "Combat Rogue",
                        -- weapon damage > hit > expertise > crit > agility
                        weights = {
                            dps = 5.5, hit = 10, expertise = 10, crit = 9, agi = 1, str = 0.5,
                            ap = 0.45, haste = 7, sta = 0.4, armor = 0.02, hp5 = 0.3, rdps = 0.3,
                        },
                    },
                },
            },
            subtlety = {
                label = "Subtlety",
                profiles = {
                    {
                        id = "dps", label = "Subtlety Rogue",
                        -- agility > weapon damage > hit > crit > expertise
                        weights = {
                            dps = 5, hit = 10, crit = 9, expertise = 8, agi = 1.1, str = 0.5,
                            ap = 0.45, haste = 6, sta = 0.4, armor = 0.02, hp5 = 0.3, rdps = 0.3,
                        },
                    },
                },
            },
        },
    },
    SHAMAN = {
        tabs = { "elemental", "enhancement", "restoration" },
        default = "enhancement",
        specs = {
            elemental = {
                label = "Elemental",
                profiles = {
                    {
                        id = "dps", label = "Elemental Shaman", school = "nature",
                        -- spell power > spell hit > crit > intellect > mp5
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 8, int = 0.35, mp5 = 0.8, spi = 0.15,
                            spellhaste = 5, heal = 0.05, sta = 0.35, armor = 0.005, dps = 0.1,
                        },
                        -- Shamans melee a good part of the time before level 20. Call of Thunder
                        -- (tier 5, level 30; December 2026 hotfix) halves Lightning Bolt's and
                        -- Chain Lightning's mana cost, so mana stats count more before it.
                        byLevel = CasterLevels(SPELL_POWER, {
                            melee = 3,
                            hold = { { below = 30, weights = { int = 0.5, mp5 = 1.2, spi = 0.2 } } },
                        }),
                    },
                },
            },
            enhancement = {
                label = "Enhancement",
                profiles = {
                    {
                        id = "dps", label = "Enhancement Shaman",
                        -- weapon damage > hit > expertise > crit > strength > agility
                        -- 1 DPS = 14 AP = 6.3 points at ap = 0.45, so dps matches ap.
                        weights = {
                            dps = 6.3, hit = 10, expertise = 9, crit = 9, str = 1, agi = 0.7,
                            ap = 0.45, haste = 6, int = 0.25, mp5 = 0.4, spdmg = 0.15,
                            sta = 0.45, armor = 0.02, hp5 = 0.3,
                        },
                        -- Shamans get no attack power from agility, only crit (and armor), and
                        -- before Flurry (tier 4, level 25) a crit is just one bigger hit.
                        byLevel = {
                            { below = 25, scale = { agi = 0.35, crit = 0.35 } },
                        },
                    },
                },
            },
            restoration = {
                label = "Restoration",
                profiles = {
                    {
                        id = "heal", label = "Resto Shaman",
                        -- healing power > mp5 > intellect > spell crit > spirit
                        weights = {
                            heal = 1, spdmg = 0.05, mp5 = 2.5, int = 0.9, spellcrit = 6, spi = 0.4,
                            spellhaste = 4, sta = 0.3, armor = 0.005, dps = 0.05,
                        },
                        byLevel = CasterLevels(HEALING),
                    },
                },
            },
        },
    },
    WARLOCK = {
        tabs = { "affliction", "demonology", "destruction" },
        default = "affliction",
        specs = {
            affliction = {
                label = "Affliction",
                profiles = {
                    {
                        id = "dps", label = "Affliction Warlock", school = "shadow",
                        -- shadow spell power > spell hit > stamina > spirit > intellect
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 3, sta = 0.6, spi = 0.4, int = 0.35,
                            spellhaste = 5, mp5 = 0.6, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 2.5 }),
                    },
                },
            },
            demonology = {
                label = "Demonology",
                profiles = {
                    {
                        id = "dps", label = "Demo Warlock", schools = { shadow = 1, fire = 0.5 },
                        -- stamina > spell power > spell hit > intellect > crit
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 5, sta = 0.8, int = 0.35, spi = 0.3,
                            spellhaste = 5, mp5 = 0.6, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 2.5 }),
                    },
                },
            },
            destruction = {
                label = "Destruction",
                profiles = {
                    {
                        id = "dps", label = "Destro Warlock", schools = { shadow = 1, fire = 0.6 },
                        -- spell power > spell hit > crit > stamina > intellect
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 9, sta = 0.5, int = 0.4, spi = 0.25,
                            spellhaste = 6, mp5 = 0.6, armor = 0.005, rdps = 0.1,
                        },
                        byLevel = CasterLevels(SPELL_POWER, { wand = 2.5 }),
                    },
                },
            },
        },
    },
    DRUID = {
        tabs = { "balance", "feral", "restoration" },
        default = "feral",
        specs = {
            balance = {
                label = "Balance",
                profiles = {
                    {
                        id = "dps", label = "Balance Druid", schools = { arcane = 0.6, nature = 0.6 },
                        -- spell power > spell hit > crit > intellect > mp5 > spirit
                        weights = {
                            spdmg = 1, spellhit = 10, spellcrit = 8, int = 0.5, spi = 0.3, mp5 = 1,
                            spellhaste = 5, heal = 0.05, sta = 0.35, armor = 0.01,
                        },
                        byLevel = CasterLevels(SPELL_POWER),
                    },
                },
            },
            feral = {
                label = "Feral",
                -- Forms ignore weapon damage, so weapons are judged on their stats only.
                -- Cat is the default; use "/bgear profile bear" while tanking.
                profiles = {
                    {
                        id = "cat", label = "Feral Druid - Cat", short = "Cat",
                        -- agility > strength > hit > crit > expertise > attack power
                        weights = {
                            agi = 1, str = 0.9, ap = 0.45, feralap = 0.45, hit = 10, crit = 9,
                            expertise = 9, haste = 4, sta = 0.45, armor = 0.02, hp5 = 0.3,
                            int = 0.05,
                        },
                    },
                    {
                        id = "bear", label = "Feral Druid - Bear", short = "Bear",
                        -- armor > stamina > agility > dodge > defense
                        weights = {
                            sta = 1, armor = 0.12, agi = 0.9, dodge = 12, defense = 0.8,
                            hit = 6, expertise = 8, str = 0.4, ap = 0.15, feralap = 0.15,
                            crit = 3, hp5 = 0.5,
                        },
                    },
                },
            },
            restoration = {
                label = "Restoration",
                profiles = {
                    {
                        id = "heal", label = "Resto Druid",
                        -- healing power > mp5 > spirit > intellect > spell crit
                        weights = {
                            heal = 1, spdmg = 0.05, mp5 = 2.2, spi = 0.8, int = 0.8,
                            spellcrit = 4, spellhaste = 4, sta = 0.3, armor = 0.005,
                        },
                        byLevel = CasterLevels(HEALING),
                    },
                },
            },
        },
    },
}

for classFile, classData in pairs(BG.SPECS) do
    for specId, spec in pairs(classData.specs) do
        for _, profile in ipairs(spec.profiles) do
            profile.key = classFile .. ":" .. specId .. ":" .. profile.id
            profile.class, profile.spec = classFile, specId
            profile.short = profile.short or profile.label
            if profile.school and not profile.schools then
                profile.schools = { [profile.school] = 1 }
            end
        end
    end
end

local function PlayerClass()
    local _, classFile = UnitClass("player")
    return classFile
end

function BG:SpecExists(specId)
    local classData = self.SPECS[PlayerClass()]
    return classData and classData.specs[specId] ~= nil
end

-- Your class's specs in talent-tab order: list of { id, label }.
function BG:ClassSpecs()
    local classData = self.SPECS[PlayerClass()]
    local list = {}
    for _, specId in ipairs(classData and classData.tabs or {}) do
        local spec = classData.specs[specId]
        if spec then
            list[#list + 1] = { id = specId, label = spec.label or specId }
        end
    end
    return list
end

-- Label of one of your class's specs ("Protection"), or the ID when it has none.
function BG:SpecLabel(specId)
    local classData = self.SPECS[PlayerClass()]
    local spec = classData and specId and classData.specs[specId]
    return spec and spec.label or tostring(specId)
end

-- True when your class's spec follows the weapon you hold (paladins).
function BG:SpecFollowsWeapon()
    local classData = self.SPECS[PlayerClass()]
    return classData ~= nil and classData.weaponSpecs ~= nil
end

--[[ BG:SetSpec(specId) -> true when set. nil, "auto" or "weapon" goes back to the automatic spec:
    the weapon's for paladins, else the talents'.
    Saved per character; used by /bgear spec and the tuning window's Spec button. ]]
function BG:SetSpec(specId)
    specId = type(specId) == "string" and specId:lower() or specId
    if specId == nil or specId == "" or specId == "auto" or specId == "weapon" then
        BetterGearingCharDB.spec = nil
        local now = self:SpecLabel((self:GetSpec()))
        if self:SpecFollowsWeapon() then
            self:Print("spec follows your weapon again: shield = Protection, two-hander = Retribution, "
                .. "otherwise your talents. Now " .. now .. ".")
        else
            self:Print("spec is detected from talents again (" .. now .. ").")
        end
    elseif self:SpecExists(specId) then
        BetterGearingCharDB.spec = specId
        self:Print("spec set to " .. self:SpecLabel(specId) .. ".")
    else
        self:Print("unknown spec. Available for your class: " .. self:ListSpecs())
        return false
    end
    self:Changed()
    return true
end

function BG:ListSpecs()
    local classData = self.SPECS[PlayerClass()]
    local names = {}
    for specId in pairs(classData and classData.specs or {}) do
        table.insert(names, specId)
    end
    return #names > 0 and table.concat(names, ", ") or "(none yet)"
end

function BG:ListStats()
    return table.concat(self.STAT_ORDER, ", ")
end

-- Points spent in a talent tab. GetTalentInfo's 5th return is the rank on Classic-style clients.
-- inspect = true reads the talents of the player being inspected (after INSPECT_READY).
local function TabPoints(tab, inspect)
    if not GetNumTalents or not GetTalentInfo then
        return 0
    end
    local total = 0
    local okCount, count = pcall(GetNumTalents, tab, inspect)
    for index = 1, (okCount and tonumber(count) or 0) do
        local ok, _, _, _, _, rank = pcall(GetTalentInfo, tab, index, inspect)
        rank = ok and tonumber(rank)
        if rank and rank > 0 and rank <= 10 then
            total = total + rank
        end
    end
    if total == 0 and GetTalentTabInfo then
        -- Fallback: points spent is the 3rd return on Classic Era, the 5th on later clients.
        local ok, _, _, third, _, fifth = pcall(GetTalentTabInfo, tab, inspect)
        if ok then
            local points = (type(third) == "number" and third) or (type(fifth) == "number" and fifth) or 0
            if points > 0 and points <= 71 then
                total = points
            end
        end
    end
    return total
end

-- WoW Forever answers the functions above with nothing: its talents are one modern tree per class,
-- with the three specs side by side. These are the borders between them (a talent's posX).
local COLUMN_BORDERS = { 4000, 8000 }

-- Points per spec column, or nil when the tree can't be read (yet).
local function TreePoints(inspect)
    if not (C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo) then
        return nil
    end
    local points, seen = { 0, 0, 0 }, false
    local ok = pcall(function()
        local configID
        if inspect then
            configID = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1
        else
            configID = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
        end
        local config = configID and C_Traits.GetConfigInfo(configID)
        for _, treeID in ipairs(config and config.treeIDs or {}) do
            for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
                local node = C_Traits.GetNodeInfo(configID, nodeID)
                local rank = node and (node.ranksPurchased or node.activeRank)
                if rank and node.posX then
                    local column = node.posX < COLUMN_BORDERS[1] and 1 or node.posX < COLUMN_BORDERS[2] and 2 or 3
                    points[column] = points[column] + rank
                    seen = true
                end
            end
        end
    end)
    return ok and seen and points or nil
end

-- Your own points are asked for with every item scored, so they're kept until talents change (Core.lua).
local ownPoints
function BG:ForgetTalents()
    ownPoints = nil
end
local function OwnTreePoints()
    ownPoints = ownPoints or TreePoints()
    return ownPoints
end

-- Returns specId, how ("forced" | "weapon" | "talents" | "default")
function BG:GetSpec()
    local classData = self.SPECS[PlayerClass()]
    if not classData then
        return nil, "unsupported class"
    end
    local forced = BetterGearingCharDB and BetterGearingCharDB.spec
    if forced then
        return forced, "forced"
    end
    return self:AutoSpec()
end

-- The spec when none is set by hand: the weapon's (paladins), else the talents'. Same returns as GetSpec.
function BG:AutoSpec()
    local fromWeapon = self:SpecFromWeapon()
    if fromWeapon then
        return fromWeapon, "weapon"
    end
    return self:SpecFromTalents(PlayerClass())
end

-- What you hold: "shield" (a shield in the off hand), "twohand" (a two-handed weapon) or "other".
function BG:WeaponKind()
    local Instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local function EquipLoc(slot)
        local id = GetInventoryItemID and GetInventoryItemID("player", slot)
        return id and Instant and select(4, Instant(id))
    end
    if EquipLoc(17) == "INVTYPE_SHIELD" then
        return "shield"
    elseif EquipLoc(16) == "INVTYPE_2HWEAPON" then
        return "twohand"
    end
    return "other"
end

-- The spec your weapon shows, for classes that have one (paladins: shield = Protection,
-- two-hander = Retribution). nil for other classes and other weapons.
function BG:SpecFromWeapon()
    local classData = self.SPECS[PlayerClass()]
    local bySpec = classData and classData.weaponSpecs
    return bySpec and bySpec[self:WeaponKind()]
end

-- Spec of a class from the talent tab with the most points: yours, or with inspect = true the
-- inspected player's. Returns specId, how ("talents" | "default"), or nil for an unsupported class.
function BG:SpecFromTalents(classFile, inspect)
    local classData = self.SPECS[classFile]
    if not classData then
        return nil, "unsupported class"
    end
    local bestTab, bestPoints = nil, 0
    for tab = 1, #classData.tabs do
        local points = TabPoints(tab, inspect)
        if points > bestPoints then
            bestTab, bestPoints = tab, points
        end
    end
    if not bestTab then
        local tree
        if inspect then tree = TreePoints(true) else tree = OwnTreePoints() end
        for tab, points in ipairs(tree or {}) do
            if points > bestPoints then
                bestTab, bestPoints = tab, points
            end
        end
    end
    if bestTab then
        return classData.tabs[bestTab], "talents"
    end
    return classData.default, "default"
end

--[[ A second spec to judge gear for as well (prot and ret on one paladin): its profiles come after
    the main spec's, so tooltips show both verdicts and upgrade lists mark those only it gains from.
    Saved per character. Returns nil when not set, unknown, or the same as the main spec.
    When the weapon made the compared spec the main one (secondary Prot, shield on), the other
    weapon spec is compared instead, so Prot and Ret stay side by side whichever you hold. ]]
function BG:GetCompareSpec()
    local specId = BetterGearingCharDB and BetterGearingCharDB.compareSpec
    if not (specId and self:SpecExists(specId)) then
        return nil
    end
    local main, how = self:GetSpec()
    if specId ~= main then
        return specId
    end
    if how == "weapon" then
        for _, other in pairs(self.SPECS[PlayerClass()].weaponSpecs) do
            if other ~= main then
                return other
            end
        end
    end
    return nil
end

-- BG:SetCompareSpec(specId) -> true when set. nil, "" or "off" stops comparing.
function BG:SetCompareSpec(specId)
    specId = type(specId) == "string" and specId:lower() or specId
    if specId == nil or specId == "" or specId == "off" or specId == "none" then
        BetterGearingCharDB.compareSpec = nil
        self:Print("no longer comparing a second spec.")
    elseif not self:SpecExists(specId) then
        self:Print("unknown spec. Available for your class: " .. self:ListSpecs())
        return false
    elseif specId == (self:GetSpec()) then
        self:Print(self:SpecLabel(specId) .. " is already your main spec.")
        return false
    else
        BetterGearingCharDB.compareSpec = specId
        self:Print("also comparing gear for " .. self:SpecLabel(specId) .. ".")
    end
    self:Changed()
    return true
end

-- Profiles of the spec gear is scored for, without the compared spec.
function BG:MainProfiles()
    return self:ProfilesFor(PlayerClass(), (self:GetSpec()))
end

-- All profiles for the current spec, then the compared spec's (empty table when none yet).
local combined = {}   -- [main .. "+" .. compare] = list, so callers get the same table each time
function BG:GetProfiles()
    local main = self:MainProfiles()
    local compare = self:GetCompareSpec()
    if not compare then
        return main
    end
    local key = tostring((self:GetSpec())) .. "+" .. compare
    if not combined[key] then
        local list = {}
        for _, profile in ipairs(main) do
            list[#list + 1] = profile
        end
        for _, profile in ipairs(self:ProfilesFor(PlayerClass(), compare)) do
            list[#list + 1] = profile
        end
        combined[key] = list
    end
    return combined[key]
end

-- Profiles of any class and spec (empty table when unknown).
function BG:ProfilesFor(classFile, specId)
    local classData = self.SPECS[classFile]
    local spec = classData and specId and classData.specs[specId]
    return spec and spec.profiles or {}
end

local function InGroupContent()
    local inInstance, instanceType = IsInInstance()
    if inInstance and (instanceType == "party" or instanceType == "raid") then
        return true
    end
    return IsInGroup and IsInGroup() or false
end

function BG:GetActiveProfile()
    -- Always one of the main spec's: the compared spec never becomes the active one.
    local profiles = self:MainProfiles()
    if #profiles == 0 then
        return nil
    end
    local mode = BetterGearingCharDB and BetterGearingCharDB.profileMode or "auto"
    if mode ~= "auto" then
        for _, profile in ipairs(profiles) do
            if profile.id == mode then
                return profile
            end
        end
    end
    local want = InGroupContent() and "group" or "solo"
    for _, profile in ipairs(profiles) do
        if profile.when == want then
            return profile
        end
    end
    return profiles[1]
end

--[[ Weights (defaults + saved overrides) ]]--

-- The byLevel range a character of that level is in, or nil (no level, or past every range).
local function LevelRange(profile, level)
    if not (level and profile.byLevel) then
        return nil
    end
    for _, range in ipairs(profile.byLevel) do
        if level < range.below then
            return range
        end
    end
end

-- A default weight at a character level (see byLevel above).
local function DefaultWeight(profile, stat, level)
    local value = profile.weights[stat] or 0
    local range = LevelRange(profile, level)
    if not range then
        return value
    end
    if range.weights and range.weights[stat] then
        return range.weights[stat]
    end
    return value * (range.scale and range.scale[stat] or 1)
end

-- For the stat weights window, which shows full weights: when a character's level changes this
-- stat's weight, returns the weight at that level and the level it stops at, else nil.
function BG:LevelChange(profile, stat, level)
    if self:IsOverridden(profile, stat) then
        return nil
    end
    local range = LevelRange(profile, level)
    local changed = range and ((range.weights and range.weights[stat]) or (range.scale and range.scale[stat]))
    if not changed then
        return nil
    end
    return DefaultWeight(profile, stat, level), range.below
end

-- BG:GetWeight(profile, stat[, level]): the weight for a character of that level; without a
-- level, the profile's full weights (the stat weights window shows those).
function BG:GetWeight(profile, stat, level)
    -- "school:arcane" etc: spell damage for one school only. Worth the profile's spell
    -- damage weight times that school's share for the profile, nothing for other schools.
    local school = stat:match("^school:(.+)$")
    if school then
        local share = profile.schools and profile.schools[school]
        if not share then
            return 0
        end
        return share * self:GetWeight(profile, "spdmg", level)
    end
    local overrides = BetterGearingDB and BetterGearingDB.weights[profile.key]
    local value = overrides and overrides[stat]
    if value ~= nil then
        return value
    end
    return DefaultWeight(profile, stat, level)
end

function BG:IsOverridden(profile, stat)
    local overrides = BetterGearingDB and BetterGearingDB.weights[profile.key]
    return overrides ~= nil and overrides[stat] ~= nil
end

function BG:FindProfile(key)
    for _, classData in pairs(self.SPECS) do
        for _, spec in pairs(classData.specs) do
            for _, profile in ipairs(spec.profiles) do
                if profile.key == key then
                    return profile
                end
            end
        end
    end
end

function BG:SetWeight(profileKey, stat, value)
    local profile = self:FindProfile(profileKey)
    if not profile or not value then
        return
    end
    local weights = BetterGearingDB.weights
    weights[profileKey] = weights[profileKey] or {}
    if value == (profile.weights[stat] or 0) then
        weights[profileKey][stat] = nil   -- back to default, drop the override
    else
        weights[profileKey][stat] = value
    end
    self:Changed()
end

function BG:ResetWeights(profileKey)
    BetterGearingDB.weights[profileKey] = nil
    self:Changed()
end
