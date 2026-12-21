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
Check("Level 30: full agility weight", BG:GetWeight(profile, "agi", 30) == 0.7)

local r = BG:Compare("axe", profile, Shaman(16))
Check(string.format("Level 16: the axe is an upgrade over the staff (%.2f)", r.delta or 0), r.upgrade == true)
local why = BG:DescribeDiffs(r, profile) or ""
Check("Its reasons use the level 16 weights: " .. why, why:find("DPS") ~= nil)

-- A weight set by hand is the player's call: never scaled.
BetterGearingDB.weights[profile.key] = { agi = 2 }
Check("Weight set by hand is not scaled", BG:GetWeight(profile, "agi", 16) == 2)
BetterGearingDB.weights[profile.key] = nil

-- Other profiles have no level ranges: the level changes nothing.
local holy = BG:ProfilesFor("PRIEST", "holy")[1]
Check("Profiles without byLevel ignore the level", BG:GetWeight(holy, "spi", 10) == BG:GetWeight(holy, "spi"))

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
