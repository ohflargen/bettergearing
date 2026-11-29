-- BetterGearing: searching the Auction House for gear, for the window's Auction House view
-- (Finder.lua). Forever's client has the modern Auction House: one browse query for weapons and
-- armor within a required-level range returns each item once, with its lowest buyout.
local _, BG = ...

local TIMEOUT = 20              -- seconds without an answer before a search counts as failed

local open = false
local listeners = {}
local search                    -- the search running now: { query, onDone, onProgress, sent, lastHeard }
local frame = CreateFrame("Frame")

-- Is the Auction House open?
function BG:AuctionOpen()
    return open
end

-- fn() runs when the Auction House opens or closes.
function BG:OnAuctionToggled(fn)
    table.insert(listeners, fn)
end

local function Notify()
    for _, fn in ipairs(listeners) do
        pcall(fn)
    end
end

local function Ready()
    return not C_AuctionHouse.IsThrottledMessageSystemReady or C_AuctionHouse.IsThrottledMessageSystemReady()
end

local function Finish(results, failure)
    local done = search
    search = nil
    if done then
        pcall(done.onDone, results, failure)
    end
end

--[[ Random suffixes ("of Spirit"). A search result's itemKey.itemSuffix is not what an item link
    holds: a real listing's link carries a bonus ID instead (Amber Hoop of Spirit: suffix 14310,
    link "item:11968::::::::20:1487:::1:12730"). The two seem a fixed distance apart, so after a
    search one suffixed item's listings are looked up to learn that distance (once per session);
    every link made with it is then checked against the Auction House's name for the item. ]]
local suffixOffset
-- How the last search's suffixed items went, for /bgear ah: { learned, matched, mismatched = { "link names X, AH Y" } }
local suffixReport = { matched = 0, mismatched = {} }

local function Fields(itemString)
    local fields = {}
    for field in (itemString .. ":"):gmatch("([^:]*):") do
        fields[#fields + 1] = field
    end
    return fields
end

-- The bonus ID in a link with exactly one ("item:ID:...:1:12730:..."), else nil.
local function OnlyBonusID(link)
    local itemString = link and link:match("item:([%-%d:]+)")
    local fields = itemString and Fields(itemString)
    if fields and fields[13] == "1" then
        return tonumber(fields[14])
    end
end

--[[ The distance is not the same for every suffix: the two numberings drift apart a little at a
    time (suffix 14330, "of the Bandit", is bonus 12751, one more than the first distance gives, and
    later suffixes drift further). So every suffix whose bonus ID is confirmed (by the link naming
    the right item) is kept, a new suffix starts from the distance of the nearest confirmed one,
    and when its link names the wrong item, the bonus IDs around it are tried. ]]
local MAX_DRIFT = 30
local suffixBonus = {}      -- [suffix] = bonus ID that names it right
local unresolved = {}       -- [suffix] = an itemKey with it, whose bonus ID wasn't found nearby
local lookedUp = {}         -- [suffix] = true once its listings were looked up (this session)

local function BonusLink(itemID, bonus)
    return "item:" .. itemID .. string.rep(":", 12) .. "1:" .. bonus
end

-- Best guess at a suffix's bonus ID: confirmed, else by the nearest confirmed suffix's distance.
local function EstimateBonus(suffix)
    if suffixBonus[suffix] then
        return suffixBonus[suffix]
    end
    local nearest, bonus
    for known, knownBonus in pairs(suffixBonus) do
        if not nearest or math.abs(known - suffix) < math.abs(nearest - suffix) then
            nearest, bonus = known, knownBonus
        end
    end
    if nearest then
        return suffix + (bonus - nearest)
    end
    return suffixOffset and suffix + suffixOffset
end

-- A link for an item with a random suffix, or nil while the distance is unknown.
local function SuffixLink(itemID, suffix)
    local bonus = EstimateBonus(suffix)
    return bonus and BonusLink(itemID, bonus)
end

local function SuffixedResult(results)
    for _, result in ipairs(results) do
        local key = result.itemKey
        if key and key.itemSuffix and key.itemSuffix ~= 0 then
            return result
        end
    end
end

-- All browse results are in: learn the suffix distance first if needed, then hand them over.
local function SendLearnQuery()
    if not search or not search.learnKey or search.learnSent or not Ready() then
        return
    end
    search.learnSent, search.lastHeard = true, GetTime()
    local ok = pcall(C_AuctionHouse.SendSearchQuery, search.learnKey, {}, false)
    if not ok then
        Finish(search.results)      -- suffixed items will be left out
    end
end

local function Complete(results)
    suffixReport.matched, suffixReport.mismatched, suffixReport.corrected = 0, {}, 0
    local suffixed = not suffixOffset and SuffixedResult(results)
    if not suffixed then
        Finish(results)
        return
    end
    search.results, search.learnKey = results, suffixed.itemKey
    pcall(search.onProgress, #results)
    SendLearnQuery()
end

-- The looked-up listings arrived: read the distance from a real link.
local function Learn()
    if not search or not search.learnSent then
        return
    end
    local key = search.learnKey
    local count = C_AuctionHouse.GetNumItemSearchResults(key) or 0
    for index = 1, count do
        local info = C_AuctionHouse.GetItemSearchResultInfo(key, index)
        local bonus = OnlyBonusID(info and info.itemLink)
        if bonus then
            suffixOffset = bonus - key.itemSuffix
            suffixReport.learned = string.format("suffix %d is bonus %d in links: distance %d",
                key.itemSuffix, bonus, suffixOffset)
            break
        end
    end
    if not suffixOffset then
        suffixReport.learned = "could not learn the suffix distance from " .. count .. " listings"
    end
    Finish(search.results)
end

local function Send()
    if not search or search.sent or not Ready() then
        return
    end
    search.sent = true
    search.lastHeard = GetTime()
    local ok, err = pcall(C_AuctionHouse.SendBrowseQuery, search.query)
    if not ok then
        Finish(nil, "The Auction House search could not be sent: " .. tostring(err))
    end
end

-- More results arrived: ask for the rest, or hand them over when they are all in.
local function Collect()
    if not search or not search.sent or search.results then
        return
    end
    search.lastHeard = GetTime()
    if C_AuctionHouse.HasFullBrowseResults() then
        Complete(C_AuctionHouse.GetBrowseResults() or {})
        return
    end
    pcall(search.onProgress, #(C_AuctionHouse.GetBrowseResults() or {}))
    search.wantMore = true
    if Ready() then
        search.wantMore = false
        C_AuctionHouse.RequestMoreBrowseResults()
    end
end

local function Watchdog(this)
    C_Timer.After(5, function()
        if search ~= this then
            return
        end
        Send()      -- not sent yet when the throttle was busy and no "ready" event came
        SendLearnQuery()
        if GetTime() - (this.lastHeard or this.started) > TIMEOUT then
            if this.results then
                Finish(this.results)        -- only the suffix lookup is missing: leave those out
            else
                Finish(nil, "The Auction House did not answer. Try Search again.")
            end
        else
            Watchdog(this)
        end
    end)
end

--[[ BG:SearchAuctions(minLevel, maxLevel, onDone, onProgress)
    Browse the Auction House for weapons and armor that need a level from minLevel to maxLevel.
    onDone(results, failure): results is C_AuctionHouse.GetBrowseResults()'s list
    ({ itemKey, minPrice, totalQuantity, ... }), or nil with failure text. onProgress(count) while
    results are still coming in. Returns false when the Auction House is not open. A new search
    replaces one still running. ]]
function BG:SearchAuctions(minLevel, maxLevel, onDone, onProgress)
    if not open or not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then
        return false
    end
    local classes = Enum and Enum.ItemClass or {}
    search = {
        query = {
            searchString = "", sorts = {}, filters = {},
            minLevel = minLevel, maxLevel = maxLevel,
            itemClassFilters = { { classID = classes.Weapon or 2 }, { classID = classes.Armor or 4 } },
        },
        onDone = onDone, onProgress = onProgress or function() end, started = GetTime(),
    }
    Watchdog(search)
    Send()
    return true
end

function BG:StopAuctionSearch()
    search = nil
end

--[[ BG:AuctionCandidates(results, maxPrice) -> list for BG:ScanItems with BG:EvaluateAuction:
    { id, link, price, quantity, browseResult, itemKey (suffixed items) } for each result with a
    buyout of at most maxPrice (copper; nil = any). Listings with only a bid have no buyout and are
    left out, and so are suffixed items while no link can be made for them. ]]
function BG:AuctionCandidates(results, maxPrice)
    local list = {}
    for _, result in ipairs(results or {}) do
        local key = result.itemKey
        local price = result.minPrice
        if key and key.itemID and price and price > 0 and (not maxPrice or price <= maxPrice) then
            local suffix = key.itemSuffix and key.itemSuffix ~= 0 and key.itemSuffix or nil
            local link = suffix and SuffixLink(key.itemID, suffix) or (not suffix and "item:" .. key.itemID)
            if link then
                list[#list + 1] = {
                    id = key.itemID, link = link, itemKey = suffix and key or nil,
                    price = price, quantity = result.totalQuantity, browseResult = result,
                }
            end
        end
    end
    return list
end

-- For tests: set the suffix distance.
function BG:SetSuffixOffset(offset)
    suffixOffset = offset
end

-- Scoring starts over: count the suffixed items afresh for /bgear ah.
function BG:ResetSuffixReport()
    suffixReport.matched, suffixReport.mismatched, suffixReport.corrected = 0, {}, 0
end

--[[ BG:LookUpSuffixes(onDone): suffixes whose bonus ID wasn't found nearby get one of their
    listings looked up, one after another, to read the bonus ID from its real link. Each suffix is
    tried once per session. onDone(found) afterwards, with how many were found. Returns false when
    there is nothing to look up or the Auction House is closed. ]]
local lookup        -- { queue = { itemKey... }, index, found, onDone, sent, started }

local function LookupNext()
    if not lookup then
        return
    end
    local key = lookup.queue[lookup.index]
    if not key then
        local done = lookup
        lookup = nil
        pcall(done.onDone, done.found)
        return
    end
    if lookup.sent or not open or not Ready() then
        return
    end
    lookup.sent, lookup.started = true, GetTime()
    if not pcall(C_AuctionHouse.SendSearchQuery, key, {}, false) then
        lookup.index, lookup.sent = lookup.index + 1, false
        LookupNext()
        return
    end
    local this, index = lookup, lookup.index
    C_Timer.After(10, function()
        if lookup == this and this.index == index then      -- no answer: skip it
            this.index, this.sent = this.index + 1, false
            LookupNext()
        end
    end)
end

local function LookupResults()
    if not (lookup and lookup.sent) then
        return
    end
    local key = lookup.queue[lookup.index]
    local count = C_AuctionHouse.GetNumItemSearchResults(key) or 0
    if count == 0 and C_AuctionHouse.HasFullItemSearchResults and not C_AuctionHouse.HasFullItemSearchResults(key) then
        return      -- (another update follows with the listings)
    end
    for index = 1, count do
        local info = C_AuctionHouse.GetItemSearchResultInfo(key, index)
        local bonus = OnlyBonusID(info and info.itemLink)
        if bonus then
            suffixBonus[key.itemSuffix] = bonus
            lookup.found = lookup.found + 1
            break
        end
    end
    lookup.index, lookup.sent = lookup.index + 1, false
    LookupNext()
end

function BG:LookUpSuffixes(onDone)
    if not open or lookup or not next(unresolved) then
        return false
    end
    local queue = {}
    for suffix, key in pairs(unresolved) do
        lookedUp[suffix] = true
        queue[#queue + 1] = key
    end
    unresolved = {}
    lookup = { queue = queue, index = 1, found = 0, onDone = onDone or function() end }
    LookupNext()
    return true
end

--[[ BG:EvaluateAuction(candidate, who, profiles, lookahead)
    Like the other lists' items: "pending", nil, or { delta, level, profile, other, id, link }.
    A suffixed item is only judged when its link names the same item the Auction House lists. ]]
function BG:EvaluateAuction(candidate, who, profiles, lookahead)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local function Pending()
        if C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, candidate.id)
        end
        return "pending"
    end
    if candidate.itemKey then
        local key = candidate.itemKey
        local keyInfo = C_AuctionHouse.GetItemKeyInfo(key)
        local name = GetInfo(candidate.link)
        if not keyInfo or not keyInfo.itemName or not name then
            return Pending()
        end
        if name == keyInfo.itemName then
            suffixBonus[key.itemSuffix] = OnlyBonusID(candidate.link)       -- confirmed
        else
            -- Try the best guess now (it may have improved since the link was made), then the
            -- bonus IDs around it: +1, -1, +2, -2...
            local base = EstimateBonus(key.itemSuffix)
            local found
            for step = 0, MAX_DRIFT * 2 do
                local drift = (step % 2 == 1) and (step + 1) / 2 or -step / 2
                local link = BonusLink(key.itemID, base + drift)
                local tryName = GetInfo(link)
                if tryName == nil then
                    return Pending()        -- not loaded yet: try again later
                end
                if tryName == keyInfo.itemName then
                    found = base + drift
                    break
                end
            end
            if not found then
                table.insert(suffixReport.mismatched, string.format("%s (suffix %d): link names it %s",
                    keyInfo.itemName, key.itemSuffix, name))
                if not lookedUp[key.itemSuffix] then
                    unresolved[key.itemSuffix] = key        -- look up a real listing (BG:LookUpSuffixes)
                end
                return nil
            end
            suffixBonus[key.itemSuffix] = found
            candidate.link = BonusLink(key.itemID, found)
            suffixReport.corrected = (suffixReport.corrected or 0) + 1
        end
        suffixReport.matched = suffixReport.matched + 1
    end
    local best = self:BestUpgrade(candidate.link, who, profiles, lookahead)
    if best == "pending" then
        return Pending()
    end
    if best then
        best.id, best.link = candidate.id, select(2, GetInfo(candidate.link)) or candidate.link
    end
    return best
end

-- "12g 50s 3c" with coin icons.
function BG:MoneyText(copper)
    if GetMoneyString then
        local ok, text = pcall(GetMoneyString, copper, true)
        if ok and text then
            return text
        end
    end
    local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
    return (gold > 0 and (gold .. "g ") or "") .. ((gold > 0 or silver > 0) and (silver .. "s ") or "")
        .. (copper % 100) .. "c"
end

--[[ /bgear ah <part of a name>: for troubleshooting, how the Auction House view sees up to 5
    items in the Auction House's current results (run a search first). For you, with your active
    profile. ]]
function BG:DebugAuction(text)
    if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then
        self:Print("no Auction House API.")
        return
    end
    text = (text or ""):lower()
    if text == "" then
        -- /bgear ah alone: how the last search's suffixed items ("of Spirit") went.
        self:Print(suffixReport.learned or "suffix distance not learned yet (search first)")
        self:Print(string.format("suffixed items checked: %d named right (%d after trying nearby bonus IDs), %d left out",
            suffixReport.matched, suffixReport.corrected or 0, #suffixReport.mismatched))
        for index = 1, math.min(5, #suffixReport.mismatched) do
            self:Print("  left out: " .. suffixReport.mismatched[index])
        end
        return
    end
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local profile = self:GetActiveProfile()
    local who = self:PlayerWho()
    local results = C_AuctionHouse.GetBrowseResults() or {}
    local shown = 0
    for _, result in ipairs(results) do
        local key = result.itemKey
        local keyInfo = key and C_AuctionHouse.GetItemKeyInfo(key)
        local keyName = keyInfo and keyInfo.itemName or "?"
        if shown < 5 and keyName:lower():find(text, 1, true) then
            shown = shown + 1
            local candidate = self:AuctionCandidates({ result }, nil)[1]
            local link = candidate and candidate.link or ("item:" .. key.itemID)
            local name, _, _, _, minLevel, _, _, _, equipLoc = GetInfo(link)
            self:Print(string.format("%s: key %d/%d/%d, price %s, link %s", keyName, key.itemID, key.itemLevel or 0,
                key.itemSuffix or 0, tostring(result.minPrice), link))
            self:Print(string.format("  GetItemInfo: %s, %s, level %s", tostring(name), tostring(equipLoc), tostring(minLevel)))
            if C_TooltipInfo and C_TooltipInfo.GetItemKey then
                local data = C_TooltipInfo.GetItemKey(key.itemID, key.itemLevel, key.itemSuffix)
                local lines = {}
                for index, line in ipairs(data and data.lines or {}) do
                    if TooltipUtil and TooltipUtil.SurfaceArgs then
                        pcall(TooltipUtil.SurfaceArgs, line)
                    end
                    -- Each line: its text (and right-hand text), with the line's type number.
                    lines[#lines + 1] = index .. "=" .. tostring(line.leftText)
                        .. (line.rightText and ("/" .. tostring(line.rightText)) or "")
                        .. " [" .. tostring(line.type) .. "]"
                end
                self:Print("  item key tooltip: " .. table.concat(lines, " | "))
            end
            local info = self:GetItem(link)
            if info then
                self:Print(string.format("  read: %s, %s, needs %s%s: %s", tostring(info.name), tostring(info.equipLoc),
                    tostring(info.minLevel), info.unusable and ", unusable" or "", self:DescribeStats(info.stats)))
            else
                self:Print("  read: not loaded yet")
            end
            if profile then
                local r = self:Compare(link, profile, who)
                self:Print(string.format("  compare (%s): reason %s, delta %s, level %s, better %s%s", profile.label,
                    tostring(r.reason), r.delta and string.format("%.1f", r.delta) or "-", tostring(r.level),
                    tostring(r.better), r.pending and (", pending: " .. tostring(r.why)) or ""))
            end
        end
    end
    self:Print(string.format("%d of %d results matched \"%s\".", shown, #results, text))
    -- The first match's own listings: their real links (printed when they arrive).
    for _, result in ipairs(results) do
        local key = result.itemKey
        local keyInfo = key and C_AuctionHouse.GetItemKeyInfo(key)
        if keyInfo and keyInfo.itemName and keyInfo.itemName:lower():find(text, 1, true) then
            self.debugSearchKey = key
            local ok, err = pcall(C_AuctionHouse.SendSearchQuery, key, {}, false)
            self:Print(ok and ("looking up the listings of " .. keyInfo.itemName .. "...") or ("lookup failed: " .. tostring(err)))
            break
        end
    end
end

local function PrintDebugListings()
    local key = BG.debugSearchKey
    if not key then
        return
    end
    BG.debugSearchKey = nil
    local count = C_AuctionHouse.GetNumItemSearchResults(key) or 0
    BG:Print(count .. " listings:")
    for index = 1, math.min(3, count) do
        local info = C_AuctionHouse.GetItemSearchResultInfo(key, index)
        local link = info and info.itemLink
        if link then
            -- The link's raw text (| doubled so chat shows it instead of a clickable link), then the link.
            BG:Print("  " .. link:gsub("|", "||") .. " " .. link)
            local item = BG:GetItem(link)
            BG:Print("    read: " .. (item and BG:DescribeStats(item.stats) or "not loaded yet"))
        end
    end
end

--[[ Show a listing in the Auction House's own window, ready to buy. ]]
function BG:ShowAuction(browseResult)
    local ahFrame = AuctionHouseFrame
    if not (open and ahFrame and browseResult) then
        return false
    end
    if ahFrame.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
        pcall(ahFrame.SetDisplayMode, ahFrame, AuctionHouseFrameDisplayMode.Buy)
    end
    if ahFrame.SelectBrowseResult then
        return (pcall(ahFrame.SelectBrowseResult, ahFrame, browseResult))
    end
    return false
end

frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
for _, event in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "ITEM_SEARCH_RESULTS_UPDATED" }) do
    pcall(frame.RegisterEvent, frame, event)
end

frame:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_SHOW" then
        open = true
        Notify()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        open = false
        lookup = nil
        if search then
            Finish(nil, "The Auction House was closed before the search finished.")
        end
        Notify()
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        if search and not search.sent then
            Send()
        elseif search and search.wantMore then
            search.wantMore = false
            C_AuctionHouse.RequestMoreBrowseResults()
        else
            SendLearnQuery()
            LookupNext()
        end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        pcall(PrintDebugListings)
        pcall(LookupResults)
        local ok, err = pcall(Learn)
        if not ok then
            if BG.debug then
                BG:Print(tostring(err))
            end
            if search and search.results then
                Finish(search.results)
            end
        end
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        if search and search.sent then
            Finish(nil, "The Auction House turned the search down. Try Search again in a moment.")
        end
    else
        Collect()
    end
end)
