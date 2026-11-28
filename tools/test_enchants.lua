-- Offline test of enchant and consumable scoring. Run from the BetterGearing folder:
--     luajit tools/test_effects.lua && luajit tools/test_enchants.lua
-- Loads the real addon files with stand-ins for the WoW functions they touch.
dofile("tools/wow_stubs.lua")
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Stats.lua", "Score.lua", "Preview.lua", "RecipeData.lua", "Recipes.lua", "Enchants.lua" })

-- A level 30 hunter wearing bracers with +1 Agility and a 2.8 speed two-hand axe, no enchant.
local items = {
    bracers = { link = "bracers", name = "Bracers", equipLoc = "INVTYPE_WRIST", stats = { agi = 3 }, enchantText = "+1 Agility", classID = 4, subclassID = 2 },
    axe = { link = "axe", name = "Axe", equipLoc = "INVTYPE_2HWEAPON", stats = { dps = 20 }, speed = 2.8, classID = 2, subclassID = 1 },
}
BG.GetItem = function(_, link) return items[link] end
local worn = { [9] = "bracers", [16] = "axe" }
local who = { class = "HUNTER", level = 30, dualWield = true, Link = function(slot) return worn[slot] end }
local profiles = BG:ProfilesFor("HUNTER", "beast_mastery")
assert(#profiles > 0, "no hunter profile")

SPELLS = {
    [1] = { "Enchant Bracer - Lesser Agility", "Permanently enchant bracers to increase Agility by 3." },
    [2] = { "Enchant Bracer - Minor Agility", "Permanently enchant bracers to increase Agility by 1." },
    [3] = { "Enchant 2H Weapon - Lesser Impact", "Permanently enchant a two-handed melee weapon to do 5 additional points of damage." },
    [4] = { "Enchant Shield - Minor Stamina", "Permanently enchant a shield to increase Stamina by 1." },
    [5] = { "Enchant Gloves - Mining", "Permanently enchant gloves to increase mining skill by 2." },
    [6] = { "Enchant Boots - Minor Agility", "Permanently enchant boots to increase Agility by 1." },
}

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

local r = BG:EvaluateEnchant({ spell = 1 }, who, profiles)
Check("Lesser Agility beats +1 Agility on bracers: " .. tostring(r and r.delta), type(r) == "table" and r.delta > 0 and r.slotLabel == "Wrist" and r.currentText == "+1 Agility")
Check("Minor Agility is no better than +1 Agility already on", BG:EvaluateEnchant({ spell = 2 }, who, profiles) == nil)
r = BG:EvaluateEnchant({ spell = 3 }, who, profiles)
Check("Lesser Impact on a 2.8 speed axe adds DPS: " .. tostring(r and r.effect), type(r) == "table" and r.effect:find("DPS") ~= nil)
Check("Shield enchant with no shield worn", BG:EvaluateEnchant({ spell = 4 }, who, profiles) == nil)
Check("Mining skill enchant is not scored", BG:EvaluateEnchant({ spell = 5 }, who, profiles) == nil)
Check("Boots enchant with no boots worn", BG:EvaluateEnchant({ spell = 6 }, who, profiles) == nil)
Check("Unloaded spell is pending", BG:EvaluateEnchant({ spell = 99 }, who, profiles) == "pending")

-- Consumables: item data and Use: text.
ITEMS = {
    [100] = { "Smoked Bear Meat", 15, "Use: Restores 294 health over 21 sec. If you spend at least 10 seconds eating you will become well fed and gain 6 Stamina and Spirit for 15 min." },
    [101] = { "Elixir of Lesser Agility", 18, "Use: Increases agility by 8 for 1 hour." },
    [102] = { "Elixir of Wisdom", 10, "Use: Increases intellect by 6 for 1 hour." },
    [103] = { "Major Healing Potion", 45, "Use: Restores 1050 to 1750 health." },
    [104] = { "Elixir of Greater Agility", 33, "Use: Increases agility by 25 for 1 hour." },
}
r = BG:EvaluateConsumable({ id = 101 }, who, profiles)
Check("Agility elixir suits a hunter: " .. tostring(r and r.effect), type(r) == "table" and r.delta > 0 and r.level == nil)
r = BG:EvaluateConsumable({ id = 100 }, who, profiles)
Check("Stamina/Spirit food has some value: " .. tostring(r and r.effect), type(r) == "table" and r.effect == "+6 Spi, +6 Sta")
Check("Healing potion is not a buff", BG:EvaluateConsumable({ id = 103 }, who, profiles) == nil)
r = BG:EvaluateConsumable({ id = 104 }, who, profiles)
Check("Level 33 elixir shows as 'at 33' for level 30", type(r) == "table" and r.level == 33)
Check("Unloaded item is pending", BG:EvaluateConsumable({ id = 999 }, who, profiles) == "pending")

-- Candidate lists from the generated data.
local enchants = BG:EnchantCandidates("all")
Check("Enchant candidates from RecipeData: " .. #enchants, #enchants > 100)
local consumables = BG:ConsumableCandidates("all")
Check("Consumable candidates from RecipeData: " .. #consumables, #consumables > 200)
Check("Nothing known yet, so 'mine' is empty", #BG:EnchantCandidates("mine") == 0)

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
