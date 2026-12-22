-- Offline test of weights that change while leveling (byLevel in Profiles.lua).
-- Run from the BetterGearing folder: luajit tools/test_level_weights.lua
dofile("tools/wow_stubs.lua")
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua" })

-- A level 16 enhancement shaman wearing a staff with agility, looking at a plain axe with more
-- DPS, as in the screenshot that asked for this.
local items = {
    staff = { link = "staff", name = "Segmented Spider Leg", equipLoc = "INVTYPE_2HWEAPON",
        stats = { dps = 17.5, agi = 9, spi = 5 }, minLevel = 15 },
    axe = { link = "axe", name = "Corpse Chopper", equipLoc = "INVTYPE_2HWEAPON",
        stats = { dps = 18.2 }, minLevel = 16 },
}
BG.GetItem = function(_, link) return items[link] end

local worn = { [16] = "staff" }
local function Shaman(level)
    return {
        isPlayer = true, class = "SHAMAN", level = level, dualWield = false,
        Link = function(slot) return worn[slot] end,
        BagLinks = function() return {} end,
    }
end
local profile = BG:ProfilesFor("SHAMAN", "enhancement")[1]
assert(profile, "no enhancement shaman profile")

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

Check("Without a level, the full agility weight", BG:GetWeight(profile, "agi") == 0.7)
Check("Level 16: agility scaled down", BG:GetWeight(profile, "agi", 16) < 0.3)
Check("Level 16: crit scaled down too", BG:GetWeight(profile, "crit", 16) < 9)
Check("Level 16: weapon DPS unchanged", BG:GetWeight(profile, "dps", 16) == BG:GetWeight(profile, "dps"))
Check("Level 24: still scaled", BG:GetWeight(profile, "agi", 24) < 0.3)
Check("Level 25 (Flurry): full agility weight", BG:GetWeight(profile, "agi", 25) == 0.7)
local now, untilLevel = BG:LevelChange(profile, "agi", 16)
Check(string.format("Window: Agility at 16 is %s until %s", tostring(now), tostring(untilLevel)),
    math.abs((now or 0) - 0.245) < 1e-9 and untilLevel == 25)
Check("Window: weapon DPS not marked at 16", BG:LevelChange(profile, "dps", 16) == nil)
Check("Window: nothing marked at 25", BG:LevelChange(profile, "agi", 25) == nil)

local r = BG:Compare("axe", profile, Shaman(16))
Check(string.format("Level 16: the axe is an upgrade over the staff (%.2f)", r.delta or 0), r.upgrade == true)
local why = BG:DescribeDiffs(r, profile) or ""
Check("Its reasons use the level 16 weights: " .. why, why:find("DPS") ~= nil)

-- A weight set by hand is the player's call: never scaled.
BetterGearingDB.weights[profile.key] = { agi = 2 }
Check("Weight set by hand is not scaled", BG:GetWeight(profile, "agi", 16) == 2)
Check("Weight set by hand is not marked in the window", BG:LevelChange(profile, "agi", 16) == nil)
BetterGearingDB.weights[profile.key] = nil

-- Casters: low-rank spells get less from spell power, and wands carry the damage while leveling.
local lock = BG:ProfilesFor("WARLOCK", "affliction")[1]
Check("Warlock level 10: half spell power", BG:GetWeight(lock, "spdmg", 10) == 0.5)
Check("Warlock level 15: three quarters", BG:GetWeight(lock, "spdmg", 15) == 0.75)
Check("Warlock level 25: full spell power", BG:GetWeight(lock, "spdmg", 25) == 1)
Check("School spell damage follows the level", BG:GetWeight(lock, "school:shadow", 10) == 0.5)
Check("Warlock level 25: wand DPS set to 2.5", BG:GetWeight(lock, "rdps", 25) == 2.5)
Check("Warlock level 30: wand DPS back to 0.1", BG:GetWeight(lock, "rdps", 30) == 0.1)
Check("Window: wand DPS at 15 is 2.5 until 20", select(2, BG:LevelChange(lock, "rdps", 15)) == 20
    and BG:LevelChange(lock, "rdps", 15) == 2.5)
Check("Window: wand DPS at 25 is 2.5 until 30", select(2, BG:LevelChange(lock, "rdps", 25)) == 30)

local holy = BG:ProfilesFor("PRIEST", "holy")[1]
Check("Healer level 10: healing halved", BG:GetWeight(holy, "heal", 10) == 0.6)
Check("Healer: no wand weight", BG:GetWeight(holy, "rdps", 10) == BG:GetWeight(holy, "rdps"))
Check("Healer: spirit untouched", BG:GetWeight(holy, "spi", 10) == BG:GetWeight(holy, "spi"))

local ele = BG:ProfilesFor("SHAMAN", "elemental")[1]
Check("Elemental level 15: melee weapon DPS 3", BG:GetWeight(ele, "dps", 15) == 3)
Check("Elemental level 20: melee weapon DPS back to 0.1", BG:GetWeight(ele, "dps", 20) == 0.1)
Check("Elemental level 15: mana stats held, spell power scaled", BG:GetWeight(ele, "int", 15) == 0.5
    and BG:GetWeight(ele, "mp5", 15) == 1.2 and BG:GetWeight(ele, "spdmg", 15) == 0.75)
Check("Elemental level 29: mana stats still held", BG:GetWeight(ele, "int", 29) == 0.5
    and BG:GetWeight(ele, "spi", 29) == 0.2 and BG:GetWeight(ele, "spdmg", 29) == 1)
Check("Elemental level 30 (Call of Thunder): cheaper mana stats", BG:GetWeight(ele, "int", 30) == 0.35
    and BG:GetWeight(ele, "mp5", 30) == 0.8 and BG:GetWeight(ele, "spi", 30) == 0.15)

local arms = BG:ProfilesFor("WARRIOR", "arms")[1]
Check("Arms level 15: weapon DPS 6.3, crit halved", BG:GetWeight(arms, "dps", 15) == 6.3
    and BG:GetWeight(arms, "crit", 15) == 5)
Check("Arms level 30: weapon DPS 6.3, full crit", BG:GetWeight(arms, "dps", 30) == 6.3
    and BG:GetWeight(arms, "crit", 30) == 10)
Check("Arms level 40 (Mortal Strike): weapon DPS 7", BG:GetWeight(arms, "dps", 40) == 7)

-- Every range of every profile: rising levels, and only stats the addon knows.
local known = {}
for _, stat in ipairs(BG.STAT_ORDER) do known[stat] = true end
local bad = {}
for classFile, classData in pairs(BG.SPECS) do
    for specId, spec in pairs(classData.specs) do
        for _, p in ipairs(spec.profiles) do
            local last = 0
            for _, range in ipairs(p.byLevel or {}) do
                if not (range.below > last) then bad[#bad + 1] = classFile .. " " .. specId .. ": levels out of order" end
                last = range.below
                for _, list in ipairs({ range.scale or {}, range.weights or {} }) do
                    for stat in pairs(list) do
                        if not known[stat] then bad[#bad + 1] = classFile .. " " .. specId .. ": " .. stat end
                    end
                end
            end
        end
    end
end
Check("All level ranges well formed " .. table.concat(bad, "; "), #bad == 0)

-- Profiles without level ranges: the level changes nothing.
local hunter = BG:ProfilesFor("HUNTER", "beast_mastery")[1]
Check("Profiles without byLevel ignore the level", BG:GetWeight(hunter, "agi", 10) == BG:GetWeight(hunter, "agi"))

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
