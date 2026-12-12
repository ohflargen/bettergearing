-- Offline test of a paladin's spec following the weapon: shield = Protection, two-hander =
-- Retribution, anything else = talents. Run from the BetterGearing folder: luajit tools/test_weapon_spec.lua
dofile("tools/wow_stubs.lua")
local class = "PALADIN"
UnitClass = function() return "Paladin", class end

-- Worn items by slot (16 main hand, 17 off hand) and their equip slots.
local worn = {}
local EQUIP_LOC = { claymore = "INVTYPE_2HWEAPON", mace = "INVTYPE_WEAPON", shield = "INVTYPE_SHIELD", book = "INVTYPE_HOLDABLE" }
GetInventoryItemID = function(unit, slot) return unit == "player" and worn[slot] or nil end
C_Item.GetItemInfoInstant = function(id) return id, "Armor", "Misc", EQUIP_LOC[id] end

local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua" })
local printed = {}
BG.Print = function(_, text) printed[#printed + 1] = text end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end
local function Spec()
    local specId, how = BG:GetSpec()
    return tostring(specId) .. "/" .. tostring(how)
end

local ret = BG:ProfilesFor("PALADIN", "retribution")[1]
local prot = BG:ProfilesFor("PALADIN", "protection")[1]

Check("Paladins follow the weapon", BG:SpecFollowsWeapon() == true)
Check("Nothing held: class default, " .. Spec(), Spec() == "retribution/default")

worn = { [16] = "claymore" }
Check("Two-hander: Retribution, " .. Spec(), BG:WeaponKind() == "twohand" and Spec() == "retribution/weapon")
Check("Ret profile active", BG:GetActiveProfile() == ret)

worn = { [16] = "mace", [17] = "shield" }
Check("One-hander and shield: Protection, " .. Spec(), BG:WeaponKind() == "shield" and Spec() == "protection/weapon")
Check("Prot profile active", BG:GetActiveProfile() == prot)

worn = { [16] = "mace", [17] = "book" }
Check("One-hander and off-hand book: talents, " .. Spec(), BG:WeaponKind() == "other" and Spec() == "retribution/default")

-- A spec set by hand wins over the weapon, until set back to automatic.
worn = { [16] = "claymore" }
BG:SetSpec("protection")
Check("Set by hand wins: " .. Spec(), Spec() == "protection/forced")
printed = {}
Check("/bgear spec weapon goes back to automatic", BG:SetSpec("weapon") == true and Spec() == "retribution/weapon")
Check("...and says the weapon picks it: " .. tostring(printed[1]), tostring(printed[1]):find("follows your weapon") ~= nil)
BG:SetSpec("protection")
BG:SetSpec("auto")
Check("/bgear spec auto does the same", Spec() == "retribution/weapon")

-- Secondary Prot: with a two-hander Ret is main and Prot second; with a shield they swap.
Check("Secondary Prot", BG:SetCompareSpec("protection") == true)
local profiles = BG:GetProfiles()
Check("Two-hander: Ret then Prot", #profiles == 2 and profiles[1] == ret and profiles[2] == prot)
worn = { [16] = "mace", [17] = "shield" }
profiles = BG:GetProfiles()
Check("Shield: Prot then Ret, " .. tostring(BG:GetCompareSpec()),
    BG:GetCompareSpec() == "retribution" and #profiles == 2 and profiles[1] == prot and profiles[2] == ret)
Check("Prot active with the shield", BG:GetActiveProfile() == prot)

-- The swap is only for weapon-picked specs: set by hand, a secondary equal to main is ignored.
BG:SetSpec("protection")
Check("Set by hand: secondary equal to main is ignored", BG:GetCompareSpec() == nil and #BG:GetProfiles() == 1)
BG:SetSpec(nil)

-- A secondary spec that isn't a weapon spec stays as it is.
BG:SetCompareSpec("holy")
Check("Secondary Holy with a shield: Prot + Holy", Spec() == "protection/weapon" and BG:GetCompareSpec() == "holy")
BG:SetCompareSpec("off")

-- Other classes ignore the weapon.
class = "WARRIOR"
worn = { [16] = "mace", [17] = "shield" }
local specId, how = BG:GetSpec()
Check("Warrior with a shield: not by weapon (" .. tostring(specId) .. "/" .. tostring(how) .. ")",
    BG:SpecFollowsWeapon() == false and how ~= "weapon")

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
