-- Offline test of comparing a second spec (prot and ret on one paladin).
-- Run from the BetterGearing folder: luajit tools/test_compare_spec.lua
dofile("tools/wow_stubs.lua")
UnitClass = function() return "Paladin", "PALADIN" end
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua", "Recipes.lua" })
BG.Print = function() end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

local ret = BG:ProfilesFor("PALADIN", "retribution")[1]
local prot = BG:ProfilesFor("PALADIN", "protection")[1]

-- No talents: the class default (retribution), nothing compared.
Check("Main spec is ret", BG:GetSpec() == "retribution")
Check("Nothing compared by default", BG:GetCompareSpec() == nil and #BG:GetProfiles() == 1)

Check("Compare with protection", BG:SetCompareSpec("Protection") == true)
local profiles = BG:GetProfiles()
Check("Ret then prot", #profiles == 2 and profiles[1] == ret and profiles[2] == prot)
Check("Same table each call", BG:GetProfiles() == profiles)
Check("Active profile stays ret", BG:GetActiveProfile() == ret)
BetterGearingCharDB.profileMode = "tank"
Check("Forcing the prot profile id can't make the compared spec active", BG:GetActiveProfile() == ret)
BetterGearingCharDB.profileMode = "auto"

Check("Main spec can't be compared", BG:SetCompareSpec("retribution") == false and BG:GetCompareSpec() == "protection")
Check("Unknown spec refused", BG:SetCompareSpec("shadow") == false)

-- Switching the main spec to the compared one: no duplicate, nothing compared.
BG:SetSpec("protection")
Check("Compared spec equal to main is ignored", BG:GetCompareSpec() == nil and #BG:GetProfiles() == 1
    and BG:GetActiveProfile() == prot)
BG:SetSpec("retribution")
Check("And comes back after switching away", BG:GetCompareSpec() == "protection")

-- A shield: an upgrade only for prot, so it is listed as the other spec's.
local items = {
    shield = { link = "shield", name = "Shield", equipLoc = "INVTYPE_SHIELD", stats = { defense = 10, blockvalue = 20 }, minLevel = 0 },
}
BG.GetItem = function(_, link) return items[link] end
local who = { isPlayer = true, class = "PALADIN", level = 10, Link = function() return nil end, BagLinks = function() return {} end }
local best = BG:BestUpgrade("shield", who, { BG:GetActiveProfile(), prot })
Check("Shield is a prot upgrade, shown as the other spec's: " .. tostring(best and best.profile.label),
    type(best) == "table" and best.profile == prot and best.other)

Check("Turn off", BG:SetCompareSpec("off") == true and BG:GetCompareSpec() == nil and #BG:GetProfiles() == 1)

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
