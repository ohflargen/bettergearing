-- Offline test of upgrades for other characters (Alts.lua): which alts are checked, which items
-- count, and the blue bag arrow. Run from the BetterGearing folder: luajit tools/test_alts.lua
dofile("tools/wow_stubs.lua")
ITEM_SOULBOUND, ITEM_BIND_ON_PICKUP, ITEM_BIND_QUEST = "Soulbound", "Binds when picked up", "Quest Item"
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua", "Preview.lua", "Alts.lua" })
BG.Print = function() end

-- Items, judged by their stats (Stats.lua is bypassed).
local items = {
    oldRobe = { name = "Old Robe", equipLoc = "INVTYPE_CHEST", stats = { int = 1 }, classID = 4, subclassID = 1 },
    robe = { name = "Wizard Robe", equipLoc = "INVTYPE_CHEST", stats = { int = 6, spdmg = 5, sta = 3 }, classID = 4, subclassID = 1 },
    laterRobe = { name = "Later Robe", equipLoc = "INVTYPE_CHEST", stats = { int = 9, spdmg = 9 }, classID = 4, subclassID = 1, reqLevel = 16 },
    farRobe = { name = "Far Robe", equipLoc = "INVTYPE_CHEST", stats = { int = 20 }, classID = 4, subclassID = 1, reqLevel = 30 },
    mail = { name = "Mail Chest", equipLoc = "INVTYPE_CHEST", stats = { str = 10, sta = 10, armor = 300 }, classID = 4, subclassID = 3 },
    plate = { name = "Plate Chest", equipLoc = "INVTYPE_CHEST", stats = { str = 12, sta = 12, armor = 400 }, classID = 4, subclassID = 4 },
    bopRobe = { name = "Bound Robe", equipLoc = "INVTYPE_CHEST", stats = { int = 6 }, classID = 4, subclassID = 1 },
    leather = { name = "Leather Tunic", equipLoc = "INVTYPE_CHEST", stats = { agi = 8, sta = 8, armor = 100 }, classID = 4, subclassID = 2 },
    sword = { name = "Sword", equipLoc = "INVTYPE_WEAPON", stats = { dps = 7, agi = 2 }, classID = 2, subclassID = 7 },
    ["item:7005"] = { name = "Skinning Knife", equipLoc = "INVTYPE_WEAPON", stats = { dps = 2 }, classID = 2, subclassID = 15, tool = true },
    ["item:2901"] = { name = "Mining Pick", equipLoc = "INVTYPE_WEAPON", stats = { dps = 5 }, classID = 2, subclassID = 0, tool = true },
    pole = { name = "Fishing Pole", equipLoc = "INVTYPE_2HWEAPON", stats = { dps = 9 }, classID = 2, subclassID = 20, tool = true },
    dagger = { name = "Real Dagger", equipLoc = "INVTYPE_WEAPON", stats = { dps = 6, agi = 3 }, classID = 2, subclassID = 15 },
}
for link, item in pairs(items) do
    item.link, item.unparsed, item.unread = link, {}, {}
    item.reqLevel = item.reqLevel or 0
    item.minLevel = item.reqLevel
end
BG.GetItem = function(_, link) return items[link] end
BG.TooltipLines = function(_, link)
    return { { text = link }, { text = link == "bopRobe" and ITEM_SOULBOUND:gsub("Soulbound", "Binds when picked up") or "Binds when equipped" } }
end

-- Logged in: Tester-Realm, a Horde character. Its alts:
BetterGearingDB.chars = {
    ["Tester-Realm"] = { name = "Tester", class = "HUNTER", spec = "beastmastery", level = 30, gear = {} },
    ["Vudu-Realm"] = { name = "Vudu", class = "WARLOCK", spec = "affliction", level = 13, faction = "Horde", gear = { [5] = "oldRobe" } },
    ["Pala-Realm"] = { name = "Pala", class = "PALADIN", spec = "retribution", level = 40, gear = { [5] = "mail" } },
    ["Mange-Realm"] = { name = "Mange", class = "HUNTER", spec = "beast_mastery", level = 22, dualWield = true,
        gear = { [5] = "leather", [16] = "sword", [17] = "item:7005" } },
    ["Faraway-OtherRealm"] = { name = "Faraway", class = "WARLOCK", spec = "affliction", level = 13, gear = {} },
    ["Ally-Realm"] = { name = "Ally", class = "WARLOCK", spec = "affliction", level = 13, faction = "Alliance", gear = {} },
}

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end
local function Names(list)
    local names = {}
    for _, entry in ipairs(list or {}) do names[#names + 1] = (entry.target or entry).name end
    return table.concat(names, ",")
end

Check("Alts checked: same realm and faction, highest level first: " .. Names(BG:AltTargets()),
    Names(BG:AltTargets()) == "Pala,Mange,Vudu")

-- Mange's off hand is a Skinning Knife: a real dagger is an upgrade, profession tools never are.
Check("Dagger is an upgrade for Mange: " .. Names(BG:AltUpgrades("dagger")), Names(BG:AltUpgrades("dagger")) == "Mange")
Check("Mining Pick is never suggested: " .. Names(BG:AltUpgrades("item:2901")), Names(BG:AltUpgrades("item:2901")) == "")
Check("Fishing pole is never suggested: " .. Names(BG:AltUpgrades("pole")), Names(BG:AltUpgrades("pole")) == "")
Check("No blue arrow on the Mining Pick", BG:AltArrowState("item:2901") == false)
local pala = BG:ProfilesFor("PALADIN", "retribution")[1]
Check("Tools aren't judged for the character you're on either",
    BG:Compare("item:2901", pala, { isPlayer = true, class = "PALADIN", level = 20, Link = function() end }).reason == "notgear")

Check("Robe is an upgrade for Vudu only: " .. Names(BG:AltUpgrades("robe")), Names(BG:AltUpgrades("robe")) == "Vudu")
Check("Plate is an upgrade for Pala only: " .. Names(BG:AltUpgrades("plate")), Names(BG:AltUpgrades("plate")) == "Pala")
local later = BG:AltUpgrades("laterRobe")
Check("Robe for level 16 counts for level 13 Vudu, at level 16",
    Names(later) == "Vudu" and later[1].result.level == 16)
Check("Robe for level 30 doesn't count for Vudu yet", Names(BG:AltUpgrades("farRobe")) == "")
Check("Vudu's own robe is no upgrade for Vudu", Names(BG:AltUpgrades("oldRobe")) == "")

Check("Blue arrow for the robe", BG:AltArrowState("robe") == "alt")
Check("No arrow for a robe bound to this character (bag flag)", BG:AltArrowState("robe", true) == false)
Check("No arrow for a Binds when picked up robe (link)", BG:AltArrowState("bopRobe") == false)
Check("No arrow when nothing is an upgrade", BG:AltArrowState("farRobe") == false)

BG:SetAltsOn(false)
Check("Off: no alt upgrades, no arrow", #BG:AltUpgrades("robe") == 0 and BG:AltArrowState("robe") == false)
BG:SetAltsOn(true)
Check("On again", BG:AltArrowState("robe") == "alt")

-- More than one spec per alt: Pala compares Prot on its own (snapshot), or you tick it here.
local function Specs(list)
    local names = {}
    for _, entry in ipairs(list or {}) do names[#names + 1] = entry.target.name .. ":" .. entry.target.spec end
    return table.concat(names, ",")
end
Check("Pala alone: Ret only: " .. BG:AltSpecText("Pala-Realm"), BG:AltSpecText("Pala-Realm") == "Retribution")
BetterGearingDB.chars["Pala-Realm"].compareSpec = "protection"
BG:SetAltsOn(true)      -- rebuilds the list
Check("Pala's own compare spec is checked too: " .. BG:AltSpecText("Pala-Realm"),
    BG:AltSpecText("Pala-Realm") == "Retribution + Protection")
Check("Plate is an upgrade for both of Pala's specs: " .. Specs(BG:AltUpgrades("plate")),
    Specs(BG:AltUpgrades("plate")) == "Pala:retribution,Pala:protection")
BG:SetAltSpec("Pala-Realm", "protection", false)
Check("Unticked: Ret only again", Specs(BG:AltUpgrades("plate")) == "Pala:retribution")
BG:SetAltSpec("Pala-Realm", "holy", true)
Check("Ticked Holy: " .. BG:AltSpecText("Pala-Realm"), BG:AltSpecText("Pala-Realm") == "Holy + Retribution"
    or BG:AltSpecText("Pala-Realm") == "Retribution + Holy")
Check("Talent spec can't be unticked", BG:SetAltSpec("Pala-Realm", "retribution", false) == false)
BG:AltsCommand("spec pala protection")
Check("/bgear alts spec pala protection ticks it", BG:AltSpecText("Pala-Realm"):find("Protection") ~= nil)
local profiles = BG:AltProfiles("Pala-Realm")
Check("Preview profiles: talent spec first, all three specs", #profiles == 3 and profiles[1].spec == "retribution")
local palaEntry
for _, alt in ipairs(BG:AltList()) do if alt.name == "Pala" then palaEntry = alt end end
Check("Menu entry lists every spec with ticks", palaEntry and #palaEntry.specs == 3 and palaEntry.label:find("Retribution") == 1)

-- Last played, and forgetting a deleted character.
time = os.time
local now = time()
BetterGearingDB.chars["Vudu-Realm"].lastSeen = now - 3 * 86400
BetterGearingDB.chars["Pala-Realm"].lastSeen = now
Check("Last played: today / yesterday / days / no date",
    BG:LastPlayedText(now) == "today" and BG:LastPlayedText(now - 86400) == "yesterday"
    and BG:LastPlayedText(now - 3 * 86400) == "3 days ago" and BG:LastPlayedText(nil) == "before this update")
local list = BG:AltList()
Check("Alt list: everyone but me, last played first, others not checked: " .. Names(list),
    Names(list) == "Pala,Vudu,Ally,Faraway,Mange" and list[1].checked and not list[3].checked)
BG:AltsCommand("forget vudu")
Check("Forget Vudu: gone from the list and from upgrades",
    BetterGearingDB.chars["Vudu-Realm"] == nil and not Names(BG:AltUpgrades("robe")):find("Vudu"))
Check("Can't forget the character you're on", BG:ForgetAlt("Tester-Realm") == false and BetterGearingDB.chars["Tester-Realm"] ~= nil)

if failed == 0 then
    print("all passed")
else
    print(failed .. " failed")
end
