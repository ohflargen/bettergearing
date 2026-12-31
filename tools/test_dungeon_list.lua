-- Offline test of the Dungeon drops window: items that load late, dungeons without upgrades, and
-- players whose identity the game hides. Run from the BetterGearing folder:
--     luajit tools/test_dungeon_list.lua
dofile("tools/wow_stubs.lua")
time = function() return 1 end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

-- Timers run by hand, on a clock.
local now, timers = 0, {}
GetTime = function() return now end
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }
local function RunUntil(finish)
    while true do
        local first
        for i, timer in ipairs(timers) do
            if timer.at <= finish and (not first or timer.at < timers[first].at) then first = i end
        end
        if not first then break end
        local timer = table.remove(timers, first)
        now = math.max(now, timer.at)
        timer.fn()
    end
    now = finish
end

-- Frames that remember their text, scripts and visibility; everything else does nothing.
local frames = {}
local function Frame()
    local self = { shown = true, scripts = {} }
    self.SetText = function(_, text) self.text_ = text end
    self.GetText = function() return self.text_ end
    self.Show = function() self.shown = true end
    self.Hide = function() self.shown = false end
    self.SetShown = function(_, on) self.shown = on and true or false end
    self.IsShown = function() return self.shown end
    self.SetScript = function(_, name, fn) self.scripts[name] = fn end
    self.RegisterEvent = function(_, event) if event == "ITEM_DATA_LOAD_RESULT" then self.loads = true end end
    self.CreateTexture = Frame
    self.CreateFontString = Frame
    self.GetStringWidth = function() return 10 end
    frames[#frames + 1] = self
    return setmetatable(self, { __index = function(_, key)
        if type(key) == "string" and key:match("^Get") then return function() return 0 end end
        if type(key) == "string" and key:match("^%u") then return function() end end
    end })
end
CreateFrame = Frame
UIParent, GameTooltip = Frame(), Frame()
UISpecialFrames = {}
GameTooltip_Hide = function() end

ForeverDungeonJournal_NS = { DB = {
    ["Has Upgrade"] = { level = "20-30", bosses = { { name = "A", loot = { { 1, "Good" } } } } },
    ["Nothing Here"] = { level = "24-32", bosses = { { name = "B", loot = { { 2, "Bad" } } } } },
    ["Never Loads"] = { level = "28-35", bosses = { { name = "C", loot = { { 3, "Lost" }, { 3, "Lost" } } } } },
    ["Too High"] = { level = "40-50", bosses = { { name = "D", loot = { { 2, "Bad" } } } } },
    ["Outgrown"] = { level = "10-18", bosses = { { name = "E", loot = { { 2, "Bad" } } } } },
} }

local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua", "Preview.lua", "Alts.lua",
    "RecipeData.lua", "Recipes.lua", "Enchants.lua", "Sources.lua", "Auction.lua", "Finder.lua" })
BG.Print = function() end

--[[ Scanning ]]

-- Item id arrives at arrives[id] seconds; nil = never.
local arrives = {}
BG.BestUpgrade = function(_, link)
    local id = tonumber(link:match("%a+:(%d+)"))
    if not arrives[id] or now < arrives[id] then return "pending" end
    return id % 2 == 1 and { delta = id } or nil
end
local function Scan(count)
    local candidates = {}
    for id = 1, count do candidates[id] = { id = id } end
    local out = {}
    BG:ScanItems(candidates, {}, {}, function(list, done, checked, total, unread)
        if done then out = { results = #list, checked = checked, total = total, unread = unread, at = now } end
    end)
    RunUntil(now + 300)
    return out
end

-- 200 items, 5 a second: the last arrive after 40 seconds, long past the old 8.
local start = now
for id = 1, 200 do arrives[id] = start + math.ceil(id / 5) end
local out = Scan(200)
Check("Items that keep arriving are all checked: " .. tostring(out.checked), out.checked == 200 and #out.unread == 0)
Check("...and the upgrades among them found: " .. tostring(out.results), out.results == 100)

start = now
for id = 1, 200 do arrives[id] = id <= 197 and start or nil end
out = Scan(200)
Check("Items that never arrive are reported: " .. #out.unread, #out.unread == 3 and out.checked == 197)
Check("...without waiting much longer than before: " .. (out.at - start) .. " s", out.at - start <= 10)

arrives = {}
start = now
out = Scan(5)
Check("Nothing arriving at all still ends", #out.unread == 5 and out.at - start <= 10)

-- A game that knows what it has and answers at most 150 requests a second, dropping the rest.
do
    local here, second, answered, most, perSecond = {}, -1, 0, 0, 0
    C_Item.IsItemDataCachedByID = function(id) return here[id] == true end
    local oldRequest = C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID = function(id)
        if math.floor(now) ~= second then second, answered, perSecond = math.floor(now), 0, 0 end
        perSecond = perSecond + 1
        most = math.max(most, perSecond)
        if perSecond > 150 then here = {} return end
        answered = answered + 1
        here[id] = true
    end
    local oldBest, looked = BG.BestUpgrade, 0
    BG.BestUpgrade = function(_, link)
        local id = tonumber(link:match("%a+:(%d+)"))
        if not here[id] then looked = looked + 1 return "pending" end
        return nil
    end
    out = Scan(2600)
    Check("2600 items, asked for a little at a time, all arrive: " .. tostring(out.checked), out.checked == 2600 and #out.unread == 0)
    Check("...never more than 100 requests a second: " .. most, most <= 100)
    Check("...and none looked at before it was asked for: " .. looked, looked == 0)
    -- One the game says it doesn't have: the list doesn't hang on it.
    here, second, looked = {}, -1, 0
    local answer = C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID = function(id)
        if id ~= 7 then answer(id) end
        for _, frame in ipairs(frames) do
            if frame.scripts.OnEvent and frame.loads then frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", id, id ~= 7) end
        end
    end
    start = now
    out = Scan(90)
    Check("A refused item is reported: " .. #out.unread, out.checked == 89 and #out.unread == 1 and out.unread[1].id == 7)
    Check("...and given up on fast: " .. (out.at - start) .. " s", out.at - start <= 3)
    BG.BestUpgrade, C_Item.RequestLoadItemDataByID, C_Item.IsItemDataCachedByID = oldBest, oldRequest, nil
end

--[[ Dungeons at a level ]]

local function Names(level)
    local names = {}
    for _, info in ipairs(BG:DungeonsAtLevel(level)) do names[#names + 1] = info.name end
    table.sort(names)
    return table.concat(names, ",")
end
Check("Dungeons at 24: " .. Names(24), Names(24) == "Has Upgrade,Nothing Here")
Check("Dungeons at 30: " .. Names(30), Names(30) == "Has Upgrade,Never Loads,Nothing Here")

--[[ The window (the stub character is level 30) ]]

BG.BestUpgrade = function(_, link)
    local id = tonumber(link:match("%a+:(%d+)"))
    if id == 3 then return "pending" end
    return id == 1 and { delta = 5 } or nil
end
BG.FormatGain = function() return "+5" end
ITEMS[1] = { "Good", 1, "" }
BetterGearingDB.finderMode = "dungeons"

-- The list's rows as { [name without colors] = right-hand text }, and all visible text.
local function Shown()
    local byName, all = {}, {}
    for _, frame in ipairs(frames) do
        if rawget(frame, "gain") and frame.shown and frame.name.text_ then
            local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
            byName[Plain(frame.name.text_)] = Plain(frame.gain.text_)
        end
        if frame.shown and frame.text_ then all[#all + 1] = tostring(frame.text_) end
    end
    return byName, table.concat(all, "\n")
end
BG:OpenFinder({ me = true }, nil, "dungeons")
local rows = Shown()
Check("Empty dungeons wait until everything is checked", rows["Nothing Here 24-32"] == nil and rows["- Has Upgrade 20-30"] == "1 upgrade")
RunUntil(now + 60)
local text
rows, text = Shown()
Check("A dungeon with an upgrade", rows["- Has Upgrade 20-30"] == "1 upgrade")
Check("A dungeon without one says so: " .. tostring(rows["Nothing Here 24-32"]), rows["Nothing Here 24-32"] == "no upgrades")
Check("A dungeon whose items didn't load says that: " .. tostring(rows["Never Loads 28-35"]), rows["Never Loads 28-35"] == "1 not checked")
Check("Dungeons at other levels stay out", not text:find("Too High", 1, true) and not text:find("Outgrown", 1, true))
Check("The footer counts only dungeons with upgrades", text:find("1 upgrade in 1 dungeon.", 1, true) ~= nil)
Check("The footer mentions the item that didn't load", text:find("1 item couldn't be checked.", 1, true) ~= nil)

for _, frame in ipairs(frames) do
    if rawget(frame, "gain") and frame.shown and frame.line and frame.line.group and frame.line.group.empty then
        frame.scripts.OnEnter(frame)
        frame.scripts.OnClick(frame)
    end
end
Check("Pointing at and clicking an empty dungeon changes nothing", Shown()["Nothing Here 24-32"] == "no upgrades")

BG.BestUpgrade = function() return nil end
BG:CloseFinder()
BG:OpenFinder({ me = true }, nil, "dungeons")
RunUntil(now + 60)
rows, text = Shown()
Check("No upgrades anywhere: the dungeons are still listed", rows["Has Upgrade 20-30"] == "no upgrades")
Check("...with the explanation in the footer", text:find("No dungeon drops or quest rewards are upgrades for", 1, true) ~= nil)

BG:OpenFinder({ me = true }, nil, "consumables")
RunUntil(now + 60)
Check("Other views don't list dungeons", Shown()["Has Upgrade 20-30"] == nil)

--[[ Players the game hides ]]

local SECRET = setmetatable({}, { __eq = function() error("compared a secret") end })
issecretvalue = function(value) return rawequal(value, SECRET) end
local guid = "Player-1"
UnitGUID = function() return guid end
Check("A readable GUID", BG:GUIDOf("target") == "Player-1")
guid = SECRET
Check("A hidden GUID reads as none", BG:GUIDOf("target") == nil)
BetterGearingCharDB.preview = { inspect = { guid = "Player-1" } }
Check("A hidden player is not the one previewed", BG:IsInspectPreview("target") == false)

InspectFrame = Frame()
UnitExists, UnitIsPlayer, UnitIsUnit = function() return true end, function() return true end, function() return false end
hooksecurefunc = function() end
local before = #frames
assert(loadfile("Inspect.lua"))("BetterGearing", BG)
local ready
for i = before + 1, #frames do ready = ready or frames[i].scripts.OnEvent end
local opened, refreshed = 0, 0
BG.FinderTarget = function() return { inspect = { guid = "Player-1" } } end
BG.OpenFinder = function(_, desc) assert(not issecretvalue(desc.inspect.guid)) opened = opened + 1 end
BG.RefreshFinderTarget = function() refreshed = refreshed + 1 end
BG.RememberInspect = function() end
BG.SpecFromTalents = function() return "marksmanship", "talents" end
local ok = pcall(ready, nil, "INSPECT_READY", SECRET)
RunUntil(now + 1)
Check("A hidden inspect raises no error and opens nothing", ok and opened == 0 and refreshed == 0)
guid = "Player-1"
RunUntil(now + 1)
Check("...and is picked up once the game shows who it is", refreshed == 1 and opened == 0)
guid = "Player-2"
ready(nil, "INSPECT_READY", "Player-2")
RunUntil(now + 1)
Check("Inspecting someone else switches to them", opened == 1)

-- Every GUID comparison must go through BG:GUIDOf.
for _, file in ipairs({ "Preview.lua", "Inspect.lua", "Finder.lua" }) do
    local handle = assert(io.open(file, "r"))
    local count = select(2, handle:read("*a"):gsub("UnitGUID%(", ""))
    handle:close()
    Check(file .. " reads GUIDs only through GUIDOf", count == (file == "Preview.lua" and 1 or 0))
end

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
