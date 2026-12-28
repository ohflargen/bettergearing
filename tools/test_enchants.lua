-- Offline test of enchant and consumable scoring. Run from the BetterGearing folder:
--     luajit tools/test_effects.lua && luajit tools/test_enchants.lua
-- Loads the real addon files with stand-ins for the WoW functions they touch.
dofile("tools/wow_stubs.lua")
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua", "Preview.lua", "RecipeData.lua", "Recipes.lua", "Enchants.lua" })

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

-- Items from other professions that improve a worn item.
items.legs = { link = "legs", name = "Leggings", equipLoc = "INVTYPE_LEGS", stats = { agi = 5 }, enchantText = "Reinforced (+8 Armor)", classID = 4, subclassID = 2 }
items.bow = { link = "bow", name = "Bow", equipLoc = "INVTYPE_RANGED", stats = { rdps = 15 }, speed = 3.0, classID = 2, subclassID = 2 }
worn[7], worn[18] = "legs", "bow"
ITEMS[200] = { "Thick Armor Kit", 30, "Use: Permanently increase the armor value of an item worn on the chest, legs, hands or feet by 24. Only one enchantment may be used per item." }
ITEMS[201] = { "Light Armor Kit", 1, "Use: Permanently increase the armor value of an item worn on the chest, legs, hands or feet by 8. Only one enchantment may be used per item." }
ITEMS[202] = { "Accurate Scope", 25, "Use: Attaches a permanent scope to a bow or gun that increases its damage by 3." }
ITEMS[203] = { "Iron Shield Spike", 20, "Use: Attaches an Iron Spike to your shield that deals damage every time you block with it." }
ITEMS[204] = { "Bolt of Linen Cloth", 0, "" }
r = BG:EvaluateItemEnchant({ id = 200, item = true }, who, profiles)
Check("Thick Armor Kit beats Reinforced (+8) on legs: " .. tostring(r and r[1] and r[1].effect),
    type(r) == "table" and #r == 1 and r[1].slotLabel == "Legs" and r[1].currentText == "Reinforced (+8 Armor)")
-- The same kit as the one already on isn't an upgrade: both its stats count.
items.legs.enchantText = "Enchanted: Stamina +3 and Armor +24"
ITEMS[208] = { "Heavy Armor Kit", 20, "Use: Permanently increase the Stamina value by 3 and armor value by 24 of an item worn on the chest, legs, hands or feet. Only usable on items level 15 and above." }
Check("Heavy Armor Kit is no upgrade over itself", BG:EvaluateItemEnchant({ id = 208, item = true }, who, profiles) == nil)
-- Forever's kits add a stat on top of the armor: the attack power one beats a plain kit for a hunter.
items.legs.enchantText = "Reinforced (+16 Armor)"
ITEMS[206] = { "Forceful Medium Armor Kit", 15, "Use: Permanently increase the Attack Power value by 4 and the armor value by 16 of an item worn on the chest, legs, hands, or feet." }
ITEMS[207] = { "Mystic Medium Armor Kit", 15, "Use: Permanently increase the Spell Power value by 2 and the armor value by 16 of an item worn on the chest, legs, hands, or feet." }
r = BG:EvaluateItemEnchant({ id = 206, item = true }, who, profiles)
Check("Forceful kit beats a Medium Armor Kit for a hunter: " .. tostring(r and r[1] and r[1].effect),
    type(r) == "table" and r[1].slotLabel == "Legs" and r[1].delta > 0)
Check("Mystic kit (spell power) is not suggested to a hunter", BG:EvaluateItemEnchant({ id = 207, item = true }, who, profiles) == nil)
items.legs.enchantText = "Reinforced (+8 Armor)"
Check("Light Armor Kit is no better than the +8 already on", BG:EvaluateItemEnchant({ id = 201, item = true }, who, profiles) == nil)
r = BG:EvaluateItemEnchant({ id = 202, item = true }, who, profiles)
Check("Accurate Scope on a 3.0 bow adds ranged DPS: " .. tostring(r and r[1] and r[1].effect),
    type(r) == "table" and r[1].slotLabel == "Ranged" and r[1].effect:find("ranged DPS") ~= nil)

-- A level 20 priest in cloth legs, gloves and boots, none enchanted: a spell power kit
-- improves each of the three, so it is listed under each slot.
items.robeLegs = { link = "robeLegs", name = "Cloth Pants", equipLoc = "INVTYPE_LEGS", stats = { int = 3 }, classID = 4, subclassID = 1 }
items.clothHands = { link = "clothHands", name = "Cloth Gloves", equipLoc = "INVTYPE_HAND", stats = { int = 2 }, classID = 4, subclassID = 1 }
items.clothFeet = { link = "clothFeet", name = "Cloth Boots", equipLoc = "INVTYPE_FEET", stats = { int = 2 }, classID = 4, subclassID = 1 }
local priestWorn = { [7] = "robeLegs", [10] = "clothHands", [8] = "clothFeet" }
local priest = { class = "PRIEST", level = 20, dualWield = false, Link = function(slot) return priestWorn[slot] end }
local priestProfiles = BG:ProfilesFor("PRIEST", "holy")
ITEMS[205] = { "Arcane Armor Kit", 20, "Use: Permanently adds 6 spell power to an item worn on the chest, legs, hands or feet. Only one enchantment may be used per item." }
r = BG:EvaluateItemEnchant({ id = 205, item = true }, priest, priestProfiles)
local slots = {}
for _, entry in ipairs(type(r) == "table" and r or {}) do slots[#slots + 1] = entry.slotLabel end
table.sort(slots)
Check("Spell power kit for a level 20 holy priest, per slot: " .. table.concat(slots, ", "), table.concat(slots, ",") == "Feet,Hands,Legs")
Check("Shield spike is not scored", BG:EvaluateItemEnchant({ id = 203, item = true }, who, profiles) == nil)
Check("Cloth is not an item enchant", BG:EvaluateItemEnchant({ id = 204, item = true }, who, profiles) == nil)
local itemEnchants = BG:ItemEnchantCandidates("all")
Check("Item enchant candidates (non-gear from four professions): " .. #itemEnchants, #itemEnchants > 100)

-- Candidate lists from the generated data.
local enchants = BG:EnchantCandidates("all")
Check("Enchant candidates from RecipeData: " .. #enchants, #enchants > 100)
local consumables = BG:ConsumableCandidates("all")
Check("Consumable candidates from RecipeData: " .. #consumables, #consumables > 200)
Check("Nothing known yet, so 'mine' is empty", #BG:EnchantCandidates("mine") == 0)

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
