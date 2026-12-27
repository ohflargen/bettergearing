-- BetterGearing: where gear comes from, for the gear finder.
-- Dungeon boss loot, trash drops, shared rare drops and dungeon quest rewards are read at runtime
-- from the DungeonJournal addon (ForeverDungeonJournal) when it is installed; nothing is copied.
local _, BG = ...

local LOOKAHEAD_LEVELS = 5      -- same as the recipe list and the inspect panel
local BATCH = 50                -- items checked per frame
local MAX_ROUNDS = 8            -- passes over items whose data had not arrived yet

local function Journal()
    local ns = _G.ForeverDungeonJournal_NS
    if type(ns) == "table" and type(ns.DB) == "table" then
        return ns
    end
end

function BG:HasDungeonData()
    return Journal() ~= nil
end

local function LevelRange(text)
    local low, high = tostring(text or ""):match("(%d+)%s*%-%s*(%d+)")
    return tonumber(low), tonumber(high)
end

--[[ Built once:
    items[itemID]    = { { dungeon, from, kind, quests }, ... }   kind: "boss" | "trash" | "shared" | "quest"
                       quests: IDs of the one-time quests giving it (nil: not a quest, or repeatable)
    dungeons[name]   = { name, minLevel, maxLevel, icon }
    ids              = every item ID, in no particular order
    Quest rewards of the other faction are left out. Their data format belongs to DungeonJournal,
    so anything unexpected is skipped rather than trusted. ]]
local data

local function Build()
    local ns = Journal()
    if not ns then
        return nil
    end
    local faction = UnitFactionGroup("player")
    local items, dungeons, ids = {}, {}, {}
    local function Add(id, dungeon, from, kind, questID)
        id = tonumber(id)
        if not id or id <= 0 then
            return
        end
        local list = items[id]
        if not list then
            list = {}
            items[id] = list
            ids[#ids + 1] = id
        end
        for _, source in ipairs(list) do
            if source.dungeon == dungeon and source.from == from then
                -- Another quest of the same name (a chain): it counts until all of them are done.
                if source.quests and questID then
                    table.insert(source.quests, questID)
                else
                    source.quests = nil
                end
                return
            end
        end
        list[#list + 1] = { dungeon = dungeon, from = from, kind = kind, quests = questID and { questID } or nil }
    end
    local function Each(list)
        return ipairs(type(list) == "table" and list or {})
    end

    for name, dungeon in pairs(ns.DB) do
        if type(name) == "string" and type(dungeon) == "table" then
            local low, high = LevelRange(dungeon.level)
            dungeons[name] = { name = name, minLevel = low, maxLevel = high, icon = dungeon.icon }
            for _, boss in Each(dungeon.bosses) do
                if type(boss) == "table" and not boss.recipeTab then
                    for _, item in Each(boss.loot) do
                        if type(item) == "table" then
                            Add(item[1], name, tostring(boss.name or "?"), boss.trash and "trash" or "boss")
                        end
                    end
                end
            end
            for _, quest in Each(dungeon.quests) do
                if type(quest) == "table" and (quest.faction == nil or quest.faction == "Both" or quest.faction == faction) then
                    for _, key in ipairs({ "rewardItems", "additionalRewardItems" }) do
                        for _, item in Each(quest[key]) do
                            if type(item) == "table" then
                                Add(item[1], name, tostring(quest.name or "a quest"), "quest",
                                    not quest.repeatable and tonumber(quest.id) or nil)
                            end
                        end
                    end
                end
            end
        end
    end
    -- Items with a small chance to drop from many bosses (kept apart by DungeonJournal).
    if type(ns.SHARED_BY_BOSS) == "table" then
        for name, byBoss in pairs(ns.SHARED_BY_BOSS) do
            if dungeons[name] and type(byBoss) == "table" then
                for bossName, list in pairs(byBoss) do
                    for _, item in Each(list) do
                        if type(item) == "table" then
                            Add(item[1], name, tostring(bossName), "shared")
                        end
                    end
                end
            end
        end
    end
    return { items = items, dungeons = dungeons, ids = ids }
end

local function Data()
    if not data then
        local ok, built = pcall(Build)
        data = ok and built or nil
    end
    return data
end

function BG:DungeonInfo(name)
    local all = Data()
    return all and all.dungeons[name]
end

--[[ BG:ScanItems(candidates, who, profiles, onUpdate[, evaluate])
    Checks each candidate for that character, a batch per frame, and tries again later for those
    whose data has not arrived yet. onUpdate(results, done, checked, total) is called as it goes and
    when done. Starting a new scan stops the last one.
    Without evaluate, candidates are items { id, link (optional), ... } judged as gear: each result
    is a BestUpgrade entry plus { id, link, candidate }. With evaluate(candidate, who, profiles),
    which returns "pending", nil, an entry (BG:EvaluateEnchant...) or a list of entries, results are
    those entries plus { candidate }. ]]
local job

function BG:StopScan()
    job = nil
end
BG.StopDungeonScan = BG.StopScan

function BG:ScanItems(candidates, who, profiles, onUpdate, evaluate)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local RequestLoad = C_Item and C_Item.RequestLoadItemDataByID
    local this = { queue = candidates, index = 1, waiting = {}, rounds = 0, results = {}, checked = 0 }
    job = this
    local total = #candidates

    local function Step()
        if job ~= this then
            return
        end
        local last = math.min(this.index + BATCH - 1, #this.queue)
        for i = this.index, last do
            local candidate = this.queue[i]
            local link, best
            if evaluate then
                best = evaluate(candidate, who, profiles)
            else
                link = candidate.link or ("item:" .. candidate.id)
                best = self:BestUpgrade(link, who, profiles, LOOKAHEAD_LEVELS)
            end
            if best == "pending" then
                this.waiting[#this.waiting + 1] = candidate
                if not evaluate and RequestLoad and candidate.id then
                    pcall(RequestLoad, candidate.id)
                end
            else
                this.checked = this.checked + 1
                if best and evaluate then
                    -- One entry, or a list of them (an armor kit: one per slot it improves).
                    for _, entry in ipairs(best[1] and best or { best }) do
                        entry.candidate = candidate
                        this.results[#this.results + 1] = entry
                    end
                elseif best then
                    if not candidate.link then
                        local _, loaded = GetInfo(candidate.id)
                        link = loaded or link
                    end
                    best.id, best.link, best.candidate = candidate.id, link, candidate
                    this.results[#this.results + 1] = best
                end
            end
        end
        this.index = last + 1
        if this.index <= #this.queue then
            pcall(onUpdate, this.results, false, this.checked, total)
            C_Timer.After(0, Step)
            return
        end
        if #this.waiting > 0 and this.rounds < MAX_ROUNDS then
            this.rounds = this.rounds + 1
            this.queue, this.waiting, this.index = this.waiting, {}, 1
            pcall(onUpdate, this.results, false, this.checked, total)
            C_Timer.After(1, Step)
            return
        end
        job = nil
        pcall(onUpdate, this.results, true, this.checked, total)
    end
    Step()
    return true
end

--[[ Finished quests. Their rewards can't be had again, whether taken or turned down, so the
    dungeon list leaves them out. The game only knows the logged-in character's quests; the
    others' are saved in their snapshot (Preview.lua). ]]
function BG:IsQuestDone(questID)
    local check = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    if not check then
        return false
    end
    local ok, done = pcall(check, questID)
    return ok and done == true
end

-- { [questID] = true } for the dungeon quests the logged-in character has finished, for its
-- snapshot. Reads DungeonJournal afresh: snapshots start before its list is needed (Data).
function BG:FinishedDungeonQuests()
    local done = {}
    local ns = Journal()
    for _, dungeon in pairs(ns and ns.DB or {}) do
        local quests = type(dungeon) == "table" and dungeon.quests
        for _, quest in ipairs(type(quests) == "table" and quests or {}) do
            local id = type(quest) == "table" and tonumber(quest.id)
            if id and self:IsQuestDone(id) then
                done[id] = true
            end
        end
    end
    return done
end

local function ItemID(link)
    return tonumber(tostring(link or ""):match("item:(%d+)"))
end

--[[ BG:OpenSources(id, sources, who) -> the sources that character can still get the item from.
    A one-time quest is out once it is finished, or when they wear its reward already (all there
    is to go by for inspected players, and for alts not logged in since quests were saved). ]]
function BG:OpenSources(id, sources, who)
    local wearing = false
    for _, slot in ipairs(self.GEAR_SLOTS) do
        if ItemID(who.Link(slot)) == id then
            wearing = true
        end
    end
    local open = {}
    for _, source in ipairs(sources) do
        local out = false
        if source.quests then
            out = wearing
            if not out and who.QuestDone then
                out = true
                for _, questID in ipairs(source.quests) do
                    out = out and who.QuestDone(questID) and true or false
                end
            end
        end
        if not out then
            open[#open + 1] = source
        end
    end
    return open
end

--[[ BG:ScanDungeons(who, profiles, onUpdate)
    ScanItems over every dungeon item they can still get; each result's candidate carries
    { id, sources }.
    Returns false when DungeonJournal is not installed. ]]
function BG:ScanDungeons(who, profiles, onUpdate)
    local all = Data()
    if not all then
        return false
    end
    local candidates = {}
    for _, id in ipairs(all.ids) do
        local sources = self:OpenSources(id, all.items[id], who)
        if #sources > 0 then
            candidates[#candidates + 1] = { id = id, sources = sources }
        end
    end
    return self:ScanItems(candidates, who, profiles, onUpdate)
end

-- Quest history can arrive a little after login, and a turned-in quest takes a moment to count.
local questEvents = CreateFrame("Frame")
questEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
questEvents:RegisterEvent("QUEST_TURNED_IN")
questEvents:SetScript("OnEvent", function(_, event)
    if event == "QUEST_TURNED_IN" then
        C_Timer.After(1, function() BG:Changed() end)       -- saves the snapshot, refreshes the window
    else
        C_Timer.After(10, function() BG:SaveSnapshot() end)
    end
end)
