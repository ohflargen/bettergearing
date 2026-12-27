-- Offline test of the dungeon list's quest rewards (Sources.lua): finished quests are left out.
-- Run from the BetterGearing folder: luajit tools/test_quests.lua
dofile("tools/wow_stubs.lua")
time = function() return 1 end

local finished = {}
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return finished[id] or false end }
ForeverDungeonJournal_NS = { DB = {
    ["Shadowfang Keep"] = {
        level = "20-30",
        bosses = { { name = "Arugal", loot = { { 300, "Drops too" } } } },
        quests = {
            { id = 1, name = "Arugal Must Die", faction = "Horde", rewardItems = { { 100, "Seal" } } },
            { id = 2, name = "Pick One", rewardItems = { { 200, "Taken" }, { 201, "Turned down" } } },
            { id = 3, name = "Also Drops", rewardItems = { { 300, "Drops too" } } },
            { id = 4, name = "Again", repeatable = true, rewardItems = { { 400, "Every time" } } },
            { id = 5, name = "Chain", rewardItems = { { 500, "Chain reward" } } },
            { id = 6, name = "Chain", rewardItems = { { 500, "Chain reward" } } },
        },
    },
} }

local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua", "Preview.lua", "Alts.lua", "Sources.lua" })
BG.Print = function() end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

-- The items the dungeon list would check for that character, and where they come from.
local function Listed(who)
    local seen
    local real = BG.ScanItems
    BG.ScanItems = function(_, candidates) seen = candidates return true end
    BG:ScanDungeons(who, {}, function() end)
    BG.ScanItems = real
    local byID = {}
    for _, candidate in ipairs(seen) do
        local from = {}
        for _, source in ipairs(candidate.sources) do from[#from + 1] = source.from end
        byID[candidate.id] = table.concat(from, ",")
    end
    return byID
end

local me = BG:PlayerWho()
local list = Listed(me)
Check("Nothing finished: every reward is listed", list[100] and list[200] and list[201] and list[400] and list[500])
Check("An item from a boss and a quest lists both: " .. tostring(list[300]), list[300] == "Arugal,Also Drops")

finished = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true }
list = Listed(me)
Check("A finished quest's reward is left out", list[100] == nil)
Check("So are the choices, taken or not", list[200] == nil and list[201] == nil)
Check("An item that also drops stays, under the boss only: " .. tostring(list[300]), list[300] == "Arugal")
Check("A repeatable quest's reward stays", list[400] == "Again")
Check("Two quests of one name: listed until both are done", list[500] == "Chain")
finished[6] = true
Check("...and gone once they are", Listed(me)[500] == nil)

-- Wearing the reward, with nothing known about quests (an inspected player).
local function Wearing(link)
    return { class = "HUNTER", level = 30, Link = function(slot) return slot == 12 and link or nil end }
end
list = Listed(Wearing("|cnIQ3:|Hitem:100::::::::26:1489|h[Seal]|h|r"))
Check("A worn quest reward is left out without quest data", list[100] == nil and list[200] ~= nil)
Check("A worn item that also drops keeps its boss", Listed(Wearing("|Hitem:300::::|h[Drops too]|h"))[300] == "Arugal")

-- Alts: finished quests are saved with the snapshot.
finished = { [1] = true }
BG:SaveSnapshot()
local key = BG:CharKey()
local snap = BetterGearingDB.chars[key]
Check("The snapshot saves finished dungeon quests", snap.questsDone[1] and not snap.questsDone[2])
finished = {}
BG:SaveSnapshot()
Check("Quests not loaded yet at login don't erase them", BetterGearingDB.chars[key].questsDone[1] == true)
BetterGearingDB.chars[key].level = 60
BG:SaveSnapshot()
Check("A new character with an old name starts over", BetterGearingDB.chars[key].questsDone[1] == nil)

BetterGearingDB.chars["Alt-Realm"] = { name = "Alt", class = "HUNTER", spec = "beast_mastery", level = 30,
    faction = "Horde", gear = {}, questsDone = { [2] = true } }
local alt = BG:ResolveTarget({ char = "Alt-Realm" })
list = Listed(alt)
Check("An alt's own finished quests count, not yours", list[200] == nil and list[100] ~= nil)
BetterGearingDB.chars["Alt-Realm"].questsDone = nil
Check("An alt saved before this still lists rewards", Listed(BG:ResolveTarget({ char = "Alt-Realm" }))[200] ~= nil)

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
