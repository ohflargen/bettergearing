-- Offline test of turning Auction House browse results into candidates and scoring them.
-- Run from the BetterGearing folder: luajit tools/test_auction.lua
dofile("tools/wow_stubs.lua")
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua", "Recipes.lua", "Auction.lua" })

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

local function Result(id, price, suffix, quantity)
    return { itemKey = { itemID = id, itemLevel = 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 },
        minPrice = price, totalQuantity = quantity or 1 }
end

-- Candidates: buyout only, price limit. Suffixed items only once the suffix distance is known.
local browse = { Result(101, 5000), Result(102, 0), Result(103, 90000), Result(104, 20000, 14310, 3) }
local list = BG:AuctionCandidates(browse, nil)
Check("No buyout (minPrice 0), and suffixed while the distance is unknown, are left out: " .. #list, #list == 2)
BG:SetSuffixOffset(-1580)
list = BG:AuctionCandidates(browse, nil)
Check("With the distance known, the suffixed item is in: " .. #list, #list == 3)
list = BG:AuctionCandidates(browse, 50000)
Check("Price limit 5g keeps 2: " .. #list, #list == 2)
local suffixed
for _, candidate in ipairs(list) do
    if candidate.id == 104 then suffixed = candidate end
end
-- The link form of a real listing: "item:11968::::::::20:1487:::1:12730" (bonus ID in field 14).
Check("Suffix becomes a bonus ID: " .. tostring(suffixed and suffixed.link),
    suffixed and suffixed.link == "item:104::::::::::::1:12730")
Check("Quantity, price and item key carried", suffixed and suffixed.quantity == 3 and suffixed.price == 20000
    and suffixed.itemKey == browse[4].itemKey)
Check("Plain item string without suffix", list[1].link == "item:101" and list[1].itemKey == nil)
Check("Nothing to list", #BG:AuctionCandidates(nil, nil) == 0)

-- A suffixed item is judged only when its link names what the Auction House lists.
local plainInfo = GetItemInfo
local linkName = "Amber Hoop of Spirit"
GetItemInfo = function(link)
    if tostring(link):match("^item:104") then
        return linkName, link, 2, 26, 21, "Armor", "Miscellaneous", 1, "INVTYPE_FINGER", 1, 0, 4, 0
    end
    return plainInfo(link)
end
C_Item.GetItemInfo = GetItemInfo
local keyName
C_AuctionHouse = { GetItemKeyInfo = function() return keyName and { itemName = keyName } end }
local hunter = { isPlayer = true, class = "HUNTER", level = 20, Link = function() return false end }
local hunterProfiles = BG:ProfilesFor("HUNTER", "marksmanship")
Check("Pending until the Auction House has the item's name",
    BG:EvaluateAuction(suffixed, hunter, hunterProfiles, 1) == "pending")
keyName = "Amber Hoop of Fire Protection"
Check("Left out when the link names another item", BG:EvaluateAuction(suffixed, hunter, hunterProfiles, 1) == nil)
keyName = "Amber Hoop of Spirit"
local judged = false
local realBest = BG.BestUpgrade
BG.BestUpgrade = function() judged = true return nil end
BG:EvaluateAuction(suffixed, hunter, hunterProfiles, 1)
Check("Judged when the names agree", judged)
-- Drift: suffix 14330 ("of the Bandit") is bonus 12751, not 12750 (which names "of the Hierophant").
local BONUS_NAMES = { [12749] = "Amber Hoop of the Gorilla", [12750] = "Amber Hoop of the Hierophant",
    [12751] = "Amber Hoop of the Bandit", [12752] = "Amber Hoop of the Beast" }
GetItemInfo = function(link)
    local bonus = tonumber(tostring(link):match(":1:(%d+)$"))
    if tostring(link):match("^item:104") then
        return BONUS_NAMES[bonus] or "Amber Hoop", link, 2, 26, 21, "Armor", "Miscellaneous", 1, "INVTYPE_FINGER", 1, 0, 4, 0
    end
    return plainInfo(link)
end
C_Item.GetItemInfo = GetItemInfo
keyName = "Amber Hoop of the Bandit"
local bandit = BG:AuctionCandidates({ Result(104, 100, 14330) }, nil)[1]
-- (a second item with the same suffix, its link made before the first one's was corrected)
local knife = BG:AuctionCandidates({ Result(104, 100, 14330) }, nil)[1]
Check("Bandit starts at the usual distance: " .. bandit.link, bandit.link == "item:104::::::::::::1:12750")
judged = false
BG.BestUpgrade = function() judged = true return nil end
BG:EvaluateAuction(bandit, hunter, hunterProfiles, 1)
Check("Nearby bonus ID found and judged: " .. bandit.link, judged and bandit.link == "item:104::::::::::::1:12751")
local again = BG:AuctionCandidates({ Result(104, 100, 14330) }, nil)[1]
Check("Remembered for the next search", again.link == "item:104::::::::::::1:12751")
judged = false
BG:EvaluateAuction(knife, hunter, hunterProfiles, 1)
Check("A link made before the correction still finds it: " .. knife.link,
    judged and knife.link == "item:104::::::::::::1:12751")
-- Later suffixes drift further: start from the nearest confirmed suffix's distance.
BONUS_NAMES[12890] = "Amber Hoop of the Monkey"      -- suffix 14455: 14455 - 1580 = 12875, 15 off
keyName = "Amber Hoop of the Monkey"
local monkey = BG:AuctionCandidates({ Result(104, 100, 14455) }, nil)[1]
judged = false
BG:EvaluateAuction(monkey, hunter, hunterProfiles, 1)
Check("Further drift found: " .. monkey.link, judged and monkey.link == "item:104::::::::::::1:12890")
keyName = "Amber Hoop of Nothing Listed"
local nothing = BG:AuctionCandidates({ Result(104, 100, 14500) }, nil)[1]
Check("No nearby match: left out", BG:EvaluateAuction(nothing, hunter, hunterProfiles, 1) == nil)
BG.BestUpgrade = realBest
GetItemInfo, C_Item.GetItemInfo = plainInfo, plainInfo

-- Scoring: a level 20 hunter, range 19-21 (lookahead 1).
local items = {
    ["item:101"] = { link = "item:101", name = "Agile Boots", equipLoc = "INVTYPE_FEET", stats = { agi = 8 }, minLevel = 19 },
    ["item:105"] = { link = "item:105", name = "Later Boots", equipLoc = "INVTYPE_FEET", stats = { agi = 12 }, minLevel = 21 },
    ["item:106"] = { link = "item:106", name = "Much Later Boots", equipLoc = "INVTYPE_FEET", stats = { agi = 20 }, minLevel = 23 },
    worn = { link = "worn", name = "Old Boots", equipLoc = "INVTYPE_FEET", stats = { agi = 1 }, minLevel = 0 },
}
BG.GetItem = function(_, link) return items[link] end
local who = {
    isPlayer = true, class = "HUNTER", level = 20,
    Link = function(slot) return slot == 8 and "worn" or false end,
}
local profiles = BG:ProfilesFor("HUNTER", "marksmanship")
assert(profiles and profiles[1], "no hunter profile")

local r = BG:EvaluateAuction({ id = 101, link = "item:101" }, who, profiles, 1)
Check("Wearable upgrade found", type(r) == "table" and r.level == nil and r.delta > 0)
r = BG:EvaluateAuction({ id = 105, link = "item:105" }, who, profiles, 1)
Check("One level up shows 'at 21'", type(r) == "table" and r.level == 21)
r = BG:EvaluateAuction({ id = 106, link = "item:106" }, who, profiles, 1)
Check("Past the range is left out", r == nil)
r = BG:EvaluateAuction({ id = 107, link = "item:107" }, who, profiles, 1)
Check("Unloaded item is pending", r == "pending")

-- Money text without GetMoneyString.
Check("Money: " .. BG:MoneyText(123456), BG:MoneyText(123456) == "12g 34s 56c")
Check("Money, copper only: " .. BG:MoneyText(7), BG:MoneyText(7) == "7c")

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
