-- BetterGearing: the BetterGearing window. For you, one of your characters, or a player you
-- inspect, it lists upgrades in two views, switched with the icons at its top right:
--   crafted  : gear that can be crafted (Recipes.lua), grouped by profession: your recipes, all your
--              characters' recipes, or every recipe there is ("Showing:" picks which)
--   enchants : enchants that beat the one on the item worn in that slot (Enchants.lua), by slot
--   consumables: food and elixirs whose buff suits their spec (Enchants.lua), food then elixirs
--   dungeons : dungeon drops and dungeon quest rewards from DungeonJournal (Sources.lua), grouped by
--              dungeon, lowest first; dungeons still too high for them start folded
--   auction  : Auction House listings within a level range and price limit (Auction.lua), by slot;
--              searching needs the Auction House open
-- Opened by the small icon in the character and inspect windows' title bars (Inspect.lua), or /bgear find.
local _, BG = ...

local WIDTH, HEIGHT = 420, 540
local ROW_HEIGHT = 30
local LIST_TOP = 84             -- room for the Auction House view's filter bar below the view icons
local RENDER_INTERVAL = 0.25    -- while checking items, redraw at most this often

local MODES = {
    craft = {
        title = "BetterGearing - Crafted Gear",
        icon = "Interface\\Icons\\INV_Hammer_20",
        tipTitle = "Crafted gear",
        tip = "Recipes that would be upgrades: yours, your characters', or every profession's.",
    },
    enchants = {
        title = "BetterGearing - Enchants",
        icon = "Interface\\Icons\\Trade_Engraving",
        tipTitle = "Enchants",
        tip = "Enchants that would beat what is on their gear now, by slot, and other professions' armor kits, scopes and the like.",
        noun = { "group", "groups" },
        none = "No enchants would improve %s's gear right now.",
    },
    consumables = {
        title = "BetterGearing - Consumables",
        icon = "Interface\\Icons\\INV_Misc_Food_15",
        tipTitle = "Food and elixirs",
        tip = "Food and elixirs whose buffs suit their spec, best first.",
        noun = { "kind", "kinds" },
        none = "No food or elixirs suit %s right now.",
    },
    dungeons = {
        title = "BetterGearing - Dungeon Drops",
        icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
        tipTitle = "Dungeon drops",
        tip = "Dungeon drops and quest rewards that would be upgrades (from DungeonJournal).",
        hint = "Boss drops, trash drops and quest rewards, wearable now or within 5 levels. From DungeonJournal.",
    },
    auction = {
        title = "BetterGearing - Auction House",
        icon = "Interface\\Icons\\INV_Misc_Coin_02",
        tipTitle = "Auction House",
        tip = "Auction House listings that would be upgrades, within a level range and price limit, by slot. Searching needs the Auction House open.",
        noun = { "slot", "slots" },
    },
}
local MODE_ORDER = { "craft", "enchants", "consumables", "dungeons", "auction" }

-- Auction House groups (slots) in the order of the character window.
local AUCTION_SLOT_ORDER = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CLOAK = 4, INVTYPE_CHEST = 5,
    INVTYPE_ROBE = 5, INVTYPE_WRIST = 6, INVTYPE_HAND = 7, INVTYPE_WAIST = 8, INVTYPE_LEGS = 9,
    INVTYPE_FEET = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12, INVTYPE_2HWEAPON = 13,
    INVTYPE_WEAPON = 14, INVTYPE_WEAPONMAINHAND = 15, INVTYPE_WEAPONOFFHAND = 16, INVTYPE_SHIELD = 17,
    INVTYPE_HOLDABLE = 18, INVTYPE_RANGED = 19, INVTYPE_RANGEDRIGHT = 19, INVTYPE_THROWN = 19,
    INVTYPE_RELIC = 20,
}

--[[ The Auction House view's search: the listings found (candidates for BG:ScanItems), for which
    level range, and how the search is going. levels = { min, max, desc } (desc = whose they are:
    a new target starts from their level +-1). state: "idle", "searching", "done" or "failed". ]]
local auction = { state = "idle", found = 0 }
local levels

-- Enchant groups in the order of the character window's slots.
local SLOT_ORDER = { Head = 1, Shoulder = 2, Back = 3, Chest = 4, Wrist = 5, Hands = 6, Legs = 7, Feet = 8,
    Weapon = 9, ["Two-Hand Weapon"] = 10, Shield = 11, Ranged = 12 }
local KIND_ICONS = { Food = "Interface\\Icons\\INV_Misc_Food_15", Elixirs = "Interface\\Icons\\INV_Potion_01" }

local SCOPES = {
    { key = "mine", label = "Your recipes", tip = "Recipes this character knows." },
    { key = "chars", label = "Your characters' recipes", tip = "Recipes any of your characters knows, with who can make each." },
    { key = "all", label = "All professions", tip = "Every gear recipe, whether or not you know it, with the skill needed and where it is learned." },
}

local PROFESSION_ICONS = {
    Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    Leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
    Tailoring = "Interface\\Icons\\Trade_Tailoring",
    Engineering = "Interface\\Icons\\Trade_Engineering",
    Enchanting = "Interface\\Icons\\Trade_Engraving",
    Alchemy = "Interface\\Icons\\Trade_Alchemy",
}

local window
local host                      -- the window it was opened beside; closing that closes this
local hookedHosts = {}
local rows = {}
local modeButtons = {}
local target = { me = true }    -- whose upgrades (see BG:ResolveTarget)
local who, profiles
local results, scanning, checked, total = {}, false, 0, 0
local unread = {}               -- candidates the last scan gave up on: their data never arrived
local keepUntilDone = false     -- a refresh: keep showing the old list until the new one is complete
local lines = {}                -- what the list shows: { group } headers and { entry, from } items
local collapsed = {}            -- group name -> folded (true) or unfolded (false) by a click; see IsFolded
local offset = 0
local lastRender = 0
local toggledListeners = {}
local Render, Start

local KIND_PREFIX = { quest = "Quest: ", shared = "Rare drop: ", trash = "" }

local function Mode()
    local mode = BetterGearingDB and BetterGearingDB.finderMode
    return MODES[mode] and mode or "craft"
end

local function Scope()
    local scope = BetterGearingDB and BetterGearingDB.craftScope
    return (scope == "chars" or scope == "all") and scope or "mine"
end

local function ScopeLabel()
    for _, scope in ipairs(SCOPES) do
        if scope.key == Scope() then
            return scope.label
        end
    end
end

--[[ Notifications for the title-bar icons (lit while the window shows their character). ]]
function BG:OnFinderToggled(fn)
    table.insert(toggledListeners, fn)
end

local function Toggled()
    for _, fn in ipairs(toggledListeners) do
        pcall(fn)
    end
end

-- Is the window open for this target description?
function BG:FinderShows(desc)
    return window ~= nil and window:IsShown() and self:SameTarget(desc, target)
end

-- The target shown while the window is open, else nil.
function BG:FinderTarget()
    return window and window:IsShown() and target or nil
end

-- The view the window shows, or opens with: "craft", "enchants", "consumables", "dungeons", "auction".
function BG:FinderMode()
    return Mode()
end

local function ItemInfo(link)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, _, _, _, _, _, equipLoc, icon = GetInfo(link)
    return name, quality, equipLoc, icon
end

--[[ Grouping: by dungeon, or by profession ]]

-- A dungeon they can't run yet (its level range starts above them) starts folded; a click on its
-- header unfolds it. collapsed[name] holds those clicks: true = folded, false = unfolded.
local function TooHigh(group)
    return group.info.minLevel ~= nil and who ~= nil and group.info.minLevel > (who.level or 1)
end

local function IsFolded(group)
    local choice = collapsed[group.name]
    if choice == nil then
        return TooHigh(group)
    end
    return choice
end

local function DungeonSourceText(sources)
    local parts = {}
    for _, source in ipairs(sources) do
        parts[#parts + 1] = (KIND_PREFIX[source.kind] or "") .. source.from
    end
    return table.concat(parts, ", ")
end

-- Who can make a crafted item, or how to learn it, depending on the list shown.
local function CraftSourceText(candidate)
    local scope = Scope()
    if scope == "mine" then
        return ""
    end
    local known = {}
    if candidate.mine then
        known[1] = "you"
    end
    for _, name in ipairs(candidate.crafters or {}) do
        known[#known + 1] = name
    end
    if #known > 0 then
        return "|cff40ff40" .. (scope == "all" and "Known by " or "") .. table.concat(known, ", ") .. "|r"
    end
    local text = candidate.skill and ("Skill " .. candidate.skill) or ""
    if candidate.sources then
        text = text .. (text ~= "" and ", " or "") .. candidate.sources
    end
    return text
end

-- The groups a result belongs to: { name, from } each. An item that drops in several dungeons
-- belongs to each of them.
local function GroupsOf(entry)
    local candidate = entry.candidate or {}
    local mode = Mode()
    if mode == "craft" then
        return { { name = candidate.profession or "?", from = CraftSourceText(candidate) } }
    elseif mode == "enchants" then
        -- Enchanting's enchants and other professions' armor kits, scopes... together, by slot.
        local now = entry.currentText and ("now: " .. entry.currentText:gsub("^Enchanted: ", "")) or "not enchanted"
        local from = CraftSourceText(candidate)
        if candidate.item and candidate.profession then
            -- Say which profession makes it (the row's icon shows it too).
            from = candidate.profession .. (from ~= "" and (", " .. from) or "")
        end
        return { { name = entry.slotLabel, from = from, suffix = " |cff999999(" .. now .. ")|r" } }
    elseif mode == "consumables" then
        return { { name = candidate.profession == "Cooking" and "Food" or "Elixirs", from = CraftSourceText(candidate) } }
    elseif mode == "auction" then
        local _, _, equipLoc = ItemInfo(entry.link)
        local from = candidate.price and BG:MoneyText(candidate.price) or ""
        if candidate.quantity and candidate.quantity > 1 then
            from = from .. " (" .. candidate.quantity .. " listed)"
        end
        return { { name = equipLoc and _G[equipLoc] or "Other", from = from,
            order = AUCTION_SLOT_ORDER[equipLoc] } }
    end
    local perDungeon, order = {}, {}
    for _, source in ipairs(candidate.sources or {}) do
        if not perDungeon[source.dungeon] then
            perDungeon[source.dungeon] = {}
            order[#order + 1] = source.dungeon
        end
        table.insert(perDungeon[source.dungeon], source)
    end
    local groups = {}
    for _, dungeon in ipairs(order) do
        groups[#groups + 1] = { name = dungeon, from = DungeonSourceText(perDungeon[dungeon]) }
    end
    return groups
end

local function GroupInfo(name)
    local mode = Mode()
    if mode == "craft" then
        return { icon = PROFESSION_ICONS[name] }
    elseif mode == "enchants" then
        return { icon = MODES.enchants.icon }
    elseif mode == "consumables" then
        return { icon = KIND_ICONS[name] }
    elseif mode == "auction" then
        return { icon = MODES.auction.icon }
    end
    return BG:DungeonInfo(name) or {}
end

-- Dungeons lowest first; enchants by slot; food before elixirs; professions this character has
-- first, then by name.
local function GroupBefore(a, b)
    local mode = Mode()
    if mode == "enchants" then
        -- Slots in character-window order.
        local aOrder, bOrder = SLOT_ORDER[a.name] or 99, SLOT_ORDER[b.name] or 99
        if aOrder ~= bOrder then
            return aOrder < bOrder
        end
        return a.name < b.name
    elseif mode == "consumables" then
        return a.name == "Food" and b.name ~= "Food"
    elseif mode == "auction" then
        local aOrder, bOrder = a.order or 99, b.order or 99
        if aOrder ~= bOrder then
            return aOrder < bOrder
        end
        return a.name < b.name
    elseif mode == "craft" then
        if a.mine ~= b.mine then
            return a.mine
        end
        return a.name < b.name
    end
    local aLevel, bLevel = a.info.minLevel or 999, b.info.minLevel or 999
    if aLevel ~= bLevel then
        return aLevel < bLevel
    end
    return a.name < b.name
end

-- Dungeons at their level without a single upgrade get a header too, so that "nothing for you
-- there" doesn't look like a dungeon the list forgot. Only once everything is checked.
local function AddEmptyDungeons(groups, byName)
    if Mode() ~= "dungeons" or not who or (scanning and not keepUntilDone) then
        return
    end
    local missed = {}
    for _, candidate in ipairs(unread) do
        local counted = {}
        for _, source in ipairs(candidate.sources or {}) do
            if not counted[source.dungeon] then
                counted[source.dungeon] = true
                missed[source.dungeon] = (missed[source.dungeon] or 0) + 1
            end
        end
    end
    for _, info in ipairs(BG:DungeonsAtLevel(who.level or 1)) do
        if not byName[info.name] then
            groups[#groups + 1] = { name = info.name, info = info, items = {}, empty = true, unread = missed[info.name] or 0 }
        end
    end
end

-- Returns the number of groups with upgrades.
local function BuildLines()
    local groups, byName = {}, {}
    for _, entry in ipairs(results) do
        for _, membership in ipairs(GroupsOf(entry)) do
            local group = byName[membership.name]
            if not group then
                group = { name = membership.name, info = GroupInfo(membership.name), items = {}, mine = false,
                    suffix = membership.suffix, order = membership.order }
                byName[membership.name] = group
                groups[#groups + 1] = group
            end
            group.items[#group.items + 1] = { entry = entry, from = membership.from, effect = membership.effect or entry.effect }
            if entry.candidate and entry.candidate.mine then
                group.mine = true
            end
        end
    end
    for _, group in ipairs(groups) do
        table.sort(group.items, function(a, b) return BG:UpgradeBefore(a.entry, b.entry) end)
    end
    local filled = #groups
    AddEmptyDungeons(groups, byName)
    table.sort(groups, GroupBefore)
    lines = {}
    for _, group in ipairs(groups) do
        lines[#lines + 1] = { group = group }
        if not IsFolded(group) then
            for _, item in ipairs(group.items) do
                lines[#lines + 1] = item
            end
        end
    end
    return filled
end

-- Level range colored like quest difficulty, but for the character shown (GetQuestDifficultyColor
-- only knows the logged-in one): red well above them, orange, yellow, green, gray once outgrown.
local function LevelRangeText(info)
    if not info.minLevel then
        return ""
    end
    local high = info.maxLevel or info.minLevel
    local level = who and who.level or UnitLevel("player")
    local color
    if info.minLevel - level >= 5 then
        color = "ff4040"
    elseif info.minLevel - level >= 3 then
        color = "ff8c1a"
    elseif high >= level then
        color = "ffd100"
    elseif high >= level - 5 then
        color = "40c040"
    else
        color = "999999"
    end
    return " |cff" .. color .. info.minLevel .. "-" .. high .. "|r"
end

--[[ Drawing ]]

local function TargetName()
    local snap = target.inspect or (target.char and BetterGearingDB.chars[target.char])
    if snap then
        return snap.name or "them"
    end
    return "you"
end

local function MessageAndStatus(groups)
    local name = TargetName()
    if not who then
        return "No profile for this character's spec yet.", ""
    end
    local mode = Mode()
    local craft = mode == "craft"
    if craft and Scope() == "mine" and not BG:HasCraftableGear() then
        return "No gear recipes saved for this character yet. Open each of your profession windows once so BetterGearing can learn them.", ""
    end
    if craft and Scope() == "chars" and not BG:HasCraftableGear(true) then
        return "No recipes saved yet. Log in on each of your crafters and open their profession windows once.", ""
    end
    if mode == "dungeons" and not BG:HasDungeonData() then
        return "Dungeon drops come from the DungeonJournal addon (ForeverDungeonJournal). Install and enable it to use this view.", ""
    end
    local noun = MODES[mode].noun or (craft and { "profession", "professions" } or { "dungeon", "dungeons" })
    if mode == "auction" then
        if auction.state == "searching" then
            return "Searching the Auction House...",
                auction.found > 0 and string.format("%d items found so far...", auction.found) or ""
        end
        if auction.state == "failed" and #results == 0 then
            return auction.failure or "The Auction House search failed.", ""
        end
        if auction.state == "idle" and #results == 0 then
            if not BG:AuctionOpen() then
                return "Open the Auction House to search it for upgrades for " .. name .. ".", ""
            end
            return "Set the levels and price above, then click Search.", ""
        end
    end
    local status = ""
    if scanning then
        status = string.format("Checking: %d of %d...", checked, total)
    elseif #results > 0 then
        status = string.format("%d %s in %d %s.", #results, #results == 1 and "upgrade" or "upgrades", groups,
            groups == 1 and noun[1] or noun[2])
        if mode == "auction" then
            status = status .. (BG:AuctionOpen() and " Click to find in the Auction House." or " Auction House closed.")
        else
            status = status .. " Shift-click to link."
        end
    end
    if #results == 0 then
        if scanning then
            return "Checking...", status
        end
        if mode == "auction" then
            local count = #(auction.candidates or {})
            local range = string.format("levels %d to %d%s", levels and levels.min or 0, levels and levels.max or 0,
                BetterGearingDB.auctionMaxPrice and " within your price limit" or "")
            if count == 0 then
                return "No weapons or armor with a buyout are listed for " .. range .. ".", status
            end
            return string.format("None of the %d %s for %s are upgrades for %s.", count,
                count == 1 and "item listed" or "items listed", range, name), status
        end
        if MODES[mode].none then
            local message = string.format(MODES[mode].none, name)
            if Scope() ~= "all" then
                message = message .. " Pick \"All professions\" under Showing to include recipes you don't know."
            end
            return message, status
        end
        if craft then
            return "None of these recipes are upgrades for " .. name .. " right now.", status
        end
        local none = "No dungeon drops or quest rewards are upgrades for " .. name .. " right now."
        if #unread > 0 then
            none = "No upgrades for " .. name .. " among the items that were checked."
        end
        if #lines > 0 then
            return nil, none        -- (the dungeons without upgrades are listed: keep off them)
        end
        return none, status
    end
    return nil, status
end

-- Name, icon and color code for a result row: an item, or an enchant (a spell).
local function RowLook(entry)
    if entry.spell then
        return entry.name or "?", BG:SpellIcon(entry.spell), "|cff1eff00", ""
    end
    local name, quality, equipLoc, icon = ItemInfo(entry.link)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    -- (the Auction House view's groups are slots already)
    local slot = Mode() ~= "consumables" and Mode() ~= "auction" and equipLoc and _G[equipLoc] or ""
    local candidate = entry.candidate
    if Mode() == "enchants" and candidate and candidate.item then
        -- Armor kits and the like, among the enchants: show which profession makes them.
        icon = PROFESSION_ICONS[candidate.profession] or icon
    end
    return name or "?", icon, color and color.hex or "|cffffffff", slot
end

local function RowLink(entry)
    return entry.spell and BG:SpellLink(entry.spell) or entry.link
end

function Render()
    if not window then
        return
    end
    lastRender = GetTime()
    local groups = BuildLines()
    local visible = #rows
    offset = math.max(0, math.min(offset, #lines - visible))
    for index, row in ipairs(rows) do
        local line = lines[index + offset]
        row.line = line
        if not line then
            row:Hide()
        elseif line.entry then
            local entry = line.entry
            local name, icon, color, slot = RowLook(entry)
            row.band:Hide()
            row.icon:SetTexture(icon)
            row.icon:SetAlpha(entry.level and 0.5 or 1)
            row.icon:SetPoint("LEFT", 14, 0)
            row.name:SetFontObject("GameFontHighlightSmall")
            row.name:SetText(color .. name .. "|r")
            -- (not ipairs: it would stop at a missing effect and drop the price or source after it)
            local parts, all = {}, { slot, line.effect, line.from }
            for i = 1, 3 do
                local part = all[i]
                if part and part ~= "" then
                    parts[#parts + 1] = part
                end
            end
            row.detail:SetText(table.concat(parts, " - "))
            row.gain:SetText(BG:FormatGain(entry, who))
            row:Show()
        else
            local group = line.group
            row.band:Show()
            row.icon:SetTexture(group.info.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.icon:SetAlpha(1)
            row.icon:SetPoint("LEFT", 2, 0)
            row.name:SetFontObject("GameFontNormal")
            local fold = group.empty and "" or IsFolded(group) and "+ " or "- "
            row.name:SetText(fold .. group.name .. LevelRangeText(group.info) .. (group.suffix or ""))
            row.detail:SetText("")
            local count = #group.items
            if not group.empty then
                row.gain:SetText(count .. (count == 1 and " upgrade" or " upgrades"))
            elseif group.unread > 0 then
                row.gain:SetText("|cff999999" .. group.unread .. " not checked|r")
            else
                row.gain:SetText("|cff999999no upgrades|r")
            end
            row:Show()
        end
    end

    local message, status = MessageAndStatus(groups)
    window.message:SetText(message or "")
    window.message:SetShown(message ~= nil)
    if #unread > 0 and not scanning then
        -- (a few: most likely items the game doesn't have, which reopening won't change)
        status = #unread .. (#unread == 1 and " item" or " items")
            .. (#unread < 10 and " couldn't be checked. " or " didn't load: reopen to retry. ") .. status
    end
    if #lines > visible then
        status = status .. " Scroll for more."
    end
    window.footer:SetText(status)
end

--[[ Filling the lists ]]

local function OnScan(list, done, nowChecked, nowTotal, nowUnread)
    checked, total, scanning = nowChecked, nowTotal, not done
    if done then
        unread = nowUnread or {}
    end
    if keepUntilDone and not done then
        if GetTime() - lastRender >= RENDER_INTERVAL then
            Render()
        end
        return
    end
    keepUntilDone = false
    results = list
    if done or GetTime() - lastRender >= RENDER_INTERVAL then
        Render()
    end
end

local function UpdateModeButtons()
    for key, button in pairs(modeButtons) do
        local on = key == Mode()
        button.icon:SetDesaturated(not on)
        button.icon:SetAlpha(on and 1 or 0.6)
        button.glow:SetShown(on)
    end
end

local function FitText(button, text, maxWidth)
    local label = button.text
    label:SetWidth(0)
    label:SetFontObject(button.font)
    label:SetText(text)
    if label:GetStringWidth() > maxWidth then
        label:SetFontObject(button.smallFont)
        if label:GetStringWidth() > maxWidth then
            label:SetWidth(maxWidth)
        end
    end
    button:SetWidth(math.min(label:GetStringWidth(), maxWidth) + 18)
end

--[[ The Auction House view ]]

-- The level range for the target shown: their level +-1 until you change it.
local function AuctionLevels()
    if not levels or not BG:SameTarget(levels.desc, target) then
        local level = who and who.level or UnitLevel("player") or 1
        levels = { min = math.max(1, level - 1), max = level + 1, desc = target }
    end
    return levels
end

-- Score the listings found against the target's gear, keeping those within the price limit.
local function ScoreAuctions(keepScroll)
    keepUntilDone = keepScroll and #results > 0
    if not keepUntilDone then
        results = {}
    end
    BG:ResetSuffixReport()
    local candidates = BG:AuctionCandidates(auction.raw, BetterGearingDB.auctionMaxPrice)
    auction.candidates = candidates
    -- Items above their level count up to the top of the range ("at 21").
    local lookahead = math.max(0, levels.max - (who.level or 1))
    BG:ScanItems(candidates, who, profiles, function(list, done, nowChecked, nowTotal, nowUnread)
        OnScan(list, done, nowChecked, nowTotal, nowUnread)
        -- Suffixes whose link couldn't be worked out: look up a listing of each, then score again.
        if done and window:IsShown() and Mode() == "auction" then
            BG:LookUpSuffixes(function(found)
                if found > 0 and window:IsShown() and Mode() == "auction" then
                    ScoreAuctions(true)
                end
            end)
        end
    end, function(candidate, w, p)
        return BG:EvaluateAuction(candidate, w, p, lookahead)
    end)
end

local function SearchAuctions()
    local range = AuctionLevels()
    BG:StopScan()
    results, unread, scanning = {}, {}, false
    auction.state, auction.found, auction.failure = "searching", 0, nil
    local started = BG:SearchAuctions(range.min, range.max, function(found, failure)
        if failure then
            auction.state, auction.failure = "failed", failure
        else
            auction.state, auction.raw = "done", found
            auction.searched = { min = range.min, max = range.max }
        end
        if window and window:IsShown() and Mode() == "auction" then
            if not failure then
                ScoreAuctions()
            end
            Render()
        end
    end, function(count)
        auction.found = count
        if window and window:IsShown() and GetTime() - lastRender >= RENDER_INTERVAL then
            Render()
        end
    end)
    if not started then
        auction.state = "idle"
    end
end

-- Fill the Auction House view: score what was found for this level range, or search.
local function StartAuction(keepScroll)
    local range = AuctionLevels()
    window.auctionBar:Update()
    if auction.state == "searching" then
        return
    end
    local searched = auction.searched
    if auction.raw and searched and searched.min == range.min and searched.max == range.max then
        ScoreAuctions(keepScroll)
    elseif BG:AuctionOpen() then
        SearchAuctions()
    else
        auction.state, results = "idle", {}
    end
end

-- (Re)fill the window for the current target and view. keepScroll: a refresh of the same list.
function Start(keepScroll)
    local label
    who, profiles, label = BG:ResolveTarget(target)
    if not who and not target.me then
        target, collapsed = { me = true }, {}
        who, profiles, label = BG:ResolveTarget(target)
    end
    local mode = Mode()
    window.title:SetText(MODES[mode].title)
    FitText(window.target, "Upgrades for " .. (label or "?"), WIDTH - 50 - #MODE_ORDER * 30)
    UpdateModeButtons()
    window.auctionBar:SetShown(mode == "auction")
    if mode == "auction" then
        window.hint:Hide()
        window.scope:Hide()
    elseif mode ~= "dungeons" then
        window.hint:Hide()
        FitText(window.scope, "Showing: " .. ScopeLabel(), WIDTH - 40)
        window.scope:Show()
    else
        window.scope:Hide()
        window.hint:SetText(MODES[mode].hint)
        window.hint:Show()
    end
    if not keepScroll then
        offset = 0
    end
    BG:StopScan()
    keepUntilDone = keepScroll and #results > 0
    if not keepUntilDone then
        results, unread = {}, {}
    end
    scanning, checked, total = false, 0, 0
    if who then
        if mode == "craft" then
            BG:ScanItems(BG:CraftCandidates(Scope()), who, profiles, OnScan)
        elseif mode == "enchants" then
            -- Enchanting's enchants, then other professions' items (armor kits, scopes...).
            local candidates = BG:EnchantCandidates(Scope())
            for _, candidate in ipairs(BG:ItemEnchantCandidates(Scope())) do
                candidates[#candidates + 1] = candidate
            end
            BG:ScanItems(candidates, who, profiles, OnScan, function(candidate, w, p)
                if candidate.item then
                    return BG:EvaluateItemEnchant(candidate, w, p)
                end
                return BG:EvaluateEnchant(candidate, w, p)
            end)
        elseif mode == "consumables" then
            BG:ScanItems(BG:ConsumableCandidates(Scope()), who, profiles, OnScan,
                function(candidate, w, p) return BG:EvaluateConsumable(candidate, w, p) end)
        elseif mode == "auction" then
            StartAuction(keepScroll)
        else
            BG:ScanDungeons(who, profiles, OnScan)
        end
        -- (the first batch runs right away and sets scanning)
    end
    Render()
    Toggled()
end

--[[ Building the window ]]

local function OpenTargetMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Show upgrades for")
        local dividedInspected = false
        for _, choice in ipairs(BG:TargetChoices(target)) do
            -- Your characters first, then players you inspected, apart.
            if choice.desc.inspect and not dividedInspected then
                dividedInspected = true
                root:CreateDivider()
            end
            root:CreateRadio(choice.label, function() return BG:SameTarget(choice.desc, target) end, function()
                if not BG:SameTarget(choice.desc, target) then
                    target, collapsed = choice.desc, {}
                    Start()
                end
                return MenuResponse and MenuResponse.Close
            end)
        end
        -- Yourself: a second spec to list upgrades for as well (in orange, with its name).
        if target.me then
            local main = BG:GetSpec()
            local _, classFile = UnitClass("player")
            local others = {}
            for _, spec in ipairs(BG:ClassSpecs()) do
                if spec.id ~= main and #BG:ProfilesFor(classFile, spec.id) > 0 then
                    others[#others + 1] = spec
                end
            end
            if #others > 0 then
                root:CreateDivider()
                root:CreateTitle("|cffff8c1aSecondary|r")
                root:CreateRadio("Nothing else", function() return BG:GetCompareSpec() == nil end, function()
                    BG:SetCompareSpec(nil)
                    return MenuResponse and MenuResponse.Close
                end)
                for _, spec in ipairs(others) do
                    root:CreateRadio(spec.label, function() return BG:GetCompareSpec() == spec.id end, function()
                        BG:SetCompareSpec(spec.id)
                        return MenuResponse and MenuResponse.Close
                    end)
                end
            end
        end
        -- An inspected player's spec: their talents can't always be read, and say nothing about
        -- tank vs damage gear. Your pick is remembered for that player.
        local snap = target.inspect
        local classData = snap and BG.SPECS[snap.class]
        if classData then
            local current = BG:RememberedSpec(snap.guid)
            root:CreateDivider()
            root:CreateTitle("Judge " .. (snap.name or "them") .. " as")
            for _, specId in ipairs(classData.tabs) do
                local spec = classData.specs[specId]
                if spec then
                    root:CreateRadio(spec.label, function() return current == specId end, function()
                        BG:RememberSpec(snap.guid, specId)
                        return MenuResponse and MenuResponse.Close
                    end)
                end
            end
            root:CreateRadio("Read from their talents", function() return current == nil end, function()
                BG:RememberSpec(snap.guid, nil)
                return MenuResponse and MenuResponse.Close
            end)
        end
    end)
end

local function OpenScopeMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Show recipes")
        for _, scope in ipairs(SCOPES) do
            local button = root:CreateRadio(scope.label, function() return Scope() == scope.key end, function()
                if Scope() ~= scope.key then
                    BetterGearingDB.craftScope = scope.key
                    collapsed = {}
                    Start()
                end
                return MenuResponse and MenuResponse.Close
            end)
            if button and button.SetTooltip then
                button:SetTooltip(function(tooltip)
                    tooltip:AddLine(scope.label)
                    tooltip:AddLine(scope.tip, 1, 1, 1, true)
                end)
            end
        end
    end)
end

-- A line of text with a small down-arrow after it that opens a menu.
local function CreateMenuLine(font, smallFont, onClick, tipTitle, tipText)
    local button = CreateFrame("Button", nil, window)
    button:SetHeight(18)
    button.font, button.smallFont = font, smallFont
    button.text = button:CreateFontString(nil, "OVERLAY", font)
    button.text:SetPoint("LEFT")
    button.text:SetJustifyH("LEFT")
    button.text:SetWordWrap(false)
    local arrow = button:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(12, 12)
    arrow:SetPoint("LEFT", button.text, "RIGHT", 2, -1)
    arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine(tipTitle)
        GameTooltip:AddLine(type(tipText) == "function" and tipText() or tipText, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    return button
end

local function CreateRow(index)
    local row = CreateFrame("Button", nil, window)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 12, -LIST_TOP - (index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", -12, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.band = row:CreateTexture(nil, "BACKGROUND")
    row.band:SetAllPoints()
    row.band:SetColorTexture(1, 0.82, 0, 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 2, 0)
    row.gain = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.gain:SetPoint("RIGHT", -2, 0)
    row.gain:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.gain, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.detail:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
    row.detail:SetPoint("RIGHT", row.gain, "LEFT", -4, 0)
    row.detail:SetJustifyH("LEFT")
    row.detail:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        local line = self.line
        if not line then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if line.entry and line.entry.spell then
            GameTooltip:SetSpellByID(line.entry.spell)
        elseif line.entry then
            GameTooltip:SetHyperlink(line.entry.link)
        end
        if line.entry then
            -- The row's "Known by ..." is cut off when several characters know the recipe.
            local candidate = line.entry.candidate
            local known = {}
            if candidate and candidate.mine then
                known[1] = "you"
            end
            for _, name in ipairs(candidate and candidate.crafters or {}) do
                known[#known + 1] = name
            end
            if #known > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Known by " .. table.concat(known, ", "), 0.25, 1, 0.25, true)
            end
            if Mode() == "auction" and candidate and candidate.price then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Lowest buyout: " .. BG:MoneyText(candidate.price), 1, 1, 1)
                if BG:AuctionOpen() then
                    GameTooltip:AddLine("Click to find it in the Auction House.", 0.25, 1, 0.25)
                end
            end
        else
            GameTooltip:AddLine(line.group.name)
            if line.group.empty then
                GameTooltip:AddLine(line.group.unread > 0
                    and "Some of its items weren't checked: the game sent no data for them. Close and reopen this window to try again."
                    or "Everything it drops was checked. Nothing beats what is worn now.", 1, 1, 1, true)
                GameTooltip:Show()
                return
            end
            if TooHigh(line.group) then
                GameTooltip:AddLine("Too high to run yet.", 1, 0.25, 0.25)
            end
            GameTooltip:AddLine("Click to " .. (IsFolded(line.group) and "show" or "hide") .. " its items.", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local line = self.line
        if not line then
            return
        end
        if line.entry then
            local link = RowLink(line.entry)
            if link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
                HandleModifiedItemClick(link)
            elseif Mode() == "auction" and line.entry.candidate then
                BG:ShowAuction(line.entry.candidate.browseResult)
            end
        elseif not line.group.empty then
            collapsed[line.group.name] = not IsFolded(line.group)
            Render()
        end
    end)
    return row
end

local function CreateModeButton(key, index)
    local info = MODES[key]
    local button = CreateFrame("Button", nil, window)
    button:SetSize(24, 24)
    button:SetPoint("TOPRIGHT", -14 - (#MODE_ORDER - index) * 30, -30)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexture(info.icon)
    button.glow = button:CreateTexture(nil, "OVERLAY")
    button.glow:SetPoint("TOPLEFT", -4, 4)
    button.glow:SetPoint("BOTTOMRIGHT", 4, -4)
    button.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    button.glow:SetBlendMode("ADD")
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnClick", function()
        if Mode() ~= key then
            BetterGearingDB.finderMode = key
            Start()
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
        GameTooltip:AddLine(info.tipTitle)
        GameTooltip:AddLine(info.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    modeButtons[key] = button
end

--[[ The Auction House view's filters: "Levels [19] to [21]  Max price [  ] g  [Search]".
    Enter in a box applies it (searching again only when the levels changed); Search always
    searches again, for listings that changed since. ]]
local function CreateAuctionBar()
    local bar = CreateFrame("Frame", nil, window)
    bar:SetHeight(22)
    bar:Hide()

    local function Label(text, anchor, x)
        local label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetText(text)
        if anchor then
            label:SetPoint("LEFT", anchor, "RIGHT", x, 0)
        else
            label:SetPoint("LEFT", 0, 0)
        end
        return label
    end

    local function Box(anchor, width, letters)
        local box = CreateFrame("EditBox", nil, bar, "InputBoxTemplate")
        box:SetSize(width, 18)
        box:SetPoint("LEFT", anchor, "RIGHT", 10, 0)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetMaxLetters(letters)
        box:SetJustifyH("CENTER")
        return box
    end

    local function Apply()
        local range = AuctionLevels()
        local low = tonumber(bar.minBox:GetText()) or range.min
        local high = tonumber(bar.maxBox:GetText()) or range.max
        low, high = math.max(1, math.min(low, high)), math.max(1, math.max(low, high))
        range.min, range.max = low, high
        local gold = tonumber(bar.priceBox:GetText())
        BetterGearingDB.auctionMaxPrice = gold and gold > 0 and gold * 10000 or nil
        bar.minBox:ClearFocus()
        bar.maxBox:ClearFocus()
        bar.priceBox:ClearFocus()
    end

    local levelsLabel = Label("Levels")
    bar.minBox = Box(levelsLabel, 28, 2)
    local toLabel = Label("to", bar.minBox, 4)
    bar.maxBox = Box(toLabel, 28, 2)
    local priceLabel = Label("Max price", bar.maxBox, 12)
    bar.priceBox = Box(priceLabel, 52, 6)
    Label("g", bar.priceBox, 3)

    bar.search = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    bar.search:SetSize(70, 20)
    bar.search:SetPoint("RIGHT", 0, 0)
    bar.search:SetText("Search")
    bar.search:SetScript("OnClick", function()
        Apply()
        BG:StopAuctionSearch()
        auction.state, auction.searched = "idle", nil
        Start()
    end)
    bar.search:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
        GameTooltip:AddLine("Search the Auction House")
        GameTooltip:AddLine(BG:AuctionOpen() and "Weapons and armor needing a level in this range, with a buyout. Leave Max price empty for no limit."
            or "Open the Auction House first.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    bar.search:SetScript("OnLeave", GameTooltip_Hide)

    for _, box in ipairs({ bar.minBox, bar.maxBox, bar.priceBox }) do
        box:SetScript("OnEnterPressed", function()
            Apply()
            Start()
        end)
        box:SetScript("OnEscapePressed", function(self)
            self:ClearFocus()
            bar:Update()
        end)
    end

    function bar:Update()
        local range = AuctionLevels()
        local price = BetterGearingDB.auctionMaxPrice
        for box, text in pairs({ [self.minBox] = range.min, [self.maxBox] = range.max,
            [self.priceBox] = price and math.floor(price / 10000) or "" }) do
            if not box:HasFocus() then
                box:SetText(tostring(text))
                box:SetCursorPosition(0)
            end
        end
        self.search:SetEnabled(BG:AuctionOpen())
    end

    return bar
end

local function Build()
    window = CreateFrame("Frame", "BetterGearingFinderFrame", UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH")
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self.moved = true      -- stay where you put it from now on (this session)
    end)
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 2
        Render()
    end)
    window:Hide()
    tinsert(UISpecialFrames, "BetterGearingFinderFrame")

    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    window.title:SetPoint("TOP", 0, -5)

    -- "Upgrades for <name> (level spec)": click to pick whose, and an inspected player's spec.
    window.target = CreateMenuLine("GameFontNormal", "GameFontNormalSmall", OpenTargetMenu, "Whose upgrades", function()
        return "Click to pick yourself, one of your characters, or a player you inspected"
            .. (target.inspect and ", or the spec to judge this player as." or ".")
    end)
    window.target:SetPoint("TOPLEFT", 14, -34)

    -- Crafted view: "Showing: <which recipes>".
    window.scope = CreateMenuLine("GameFontHighlightSmall", "GameFontHighlightSmall", OpenScopeMenu, "Which recipes",
        "Click to show your recipes, all your characters' recipes, or every profession's. Items are wearable now or within 5 levels.")
    window.scope:SetPoint("TOPLEFT", 16, -56)

    for index, key in ipairs(MODE_ORDER) do
        CreateModeButton(key, index)
    end

    window.auctionBar = CreateAuctionBar()
    window.auctionBar:SetPoint("TOPLEFT", 16, -58)
    window.auctionBar:SetPoint("RIGHT", -14, 0)

    window.hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    window.hint:SetPoint("TOPLEFT", 16, -58)
    window.hint:SetPoint("RIGHT", -16, 0)
    window.hint:SetJustifyH("LEFT")

    window.message = window:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    window.message:SetPoint("TOPLEFT", 16, -LIST_TOP - 10)
    window.message:SetPoint("RIGHT", -16, 0)
    window.message:SetJustifyH("LEFT")

    -- Opens the gear swap window (GearWindow.lua): fishing gear, best gear, saved sets.
    window.gearButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    window.gearButton:SetSize(84, 20)
    window.gearButton:SetPoint("BOTTOMRIGHT", -10, 6)
    window.gearButton:SetText("Gear swap")
    window.gearButton:SetScript("OnClick", function()
        BG:ToggleGearWindow()
    end)
    window.gearButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
        GameTooltip:AddLine("Gear swap")
        GameTooltip:AddLine("Fishing gear on and off, the best gear for a profile, and saved gear sets, in one click.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    window.gearButton:SetScript("OnLeave", GameTooltip_Hide)

    window.footer = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    window.footer:SetPoint("BOTTOMLEFT", 14, 10)
    window.footer:SetPoint("RIGHT", window.gearButton, "LEFT", -6, 0)
    window.footer:SetJustifyH("LEFT")

    local count = math.floor((HEIGHT - LIST_TOP - 30) / ROW_HEIGHT)
    for index = 1, count do
        rows[index] = CreateRow(index)
    end

    window:SetScript("OnHide", function()
        BG:StopScan()
        if auction.state == "searching" then
            BG:StopAuctionSearch()
            auction.state = "idle"
        end
        scanning, keepUntilDone = false, false
        Toggled()
    end)
end

--[[ Placement beside another window, past the small tabs sticking out of its right edge
     (the character and inspect windows have some; this client's names for them are unknown,
     so they are found by position: small, roughly square frames at the right edge). ]]
local function OuterRight(frame)
    local right = frame:GetRight()
    if not right then
        return nil
    end
    local outer = right
    local function Scan(parent, depth)
        for _, child in ipairs({ parent:GetChildren() }) do
            if child:IsShown() then
                local left, width, height = child:GetLeft(), child:GetWidth(), child:GetHeight()
                if left and left >= right - 12 and width and width > 0 and width < 80
                    and height and height > 0 and height < 80 and height <= width * 1.5 then
                    outer = math.max(outer, child:GetRight() or outer)
                elseif depth < 2 then
                    Scan(child, depth + 1)
                end
            end
        end
    end
    Scan(frame, 1)
    return outer
end

local function PlaceBeside(frame)
    local outer = OuterRight(frame)
    if not outer then
        return
    end
    window:ClearAllPoints()
    window:SetPoint("TOPLEFT", frame, "TOPRIGHT", outer - frame:GetRight() + 4, 0)
end

--[[ BG:OpenFinder(desc, besideFrame, mode), all optional.
    Show the window for desc ({ me = true }, { char = key } or { inspect = snapshot }; default: the
    last one shown), beside besideFrame unless you have dragged the window somewhere yourself,
    in view mode (default: the last one shown). It closes along with besideFrame. ]]
function BG:OpenFinder(desc, besideFrame, mode)
    if not window then
        Build()
    end
    if desc and not self:SameTarget(desc, target) then
        collapsed = {}      -- folds follow the character's level, so start over for someone else
    end
    target = desc or target
    if MODES[mode] then
        BetterGearingDB.finderMode = mode
    end
    host = besideFrame
    if besideFrame then
        if not window.moved then
            PlaceBeside(besideFrame)
        end
        if not hookedHosts[besideFrame] then
            hookedHosts[besideFrame] = true
            besideFrame:HookScript("OnHide", function()
                if host == besideFrame and window:IsShown() then
                    window:Hide()
                end
            end)
        end
    end
    window:Show()
    Start()
end

-- Newer data for the target being shown (an inspected player's gear arriving late): refill the
-- lists without moving or scrolling.
function BG:RefreshFinderTarget(desc)
    if self:FinderShows(desc) then
        target = desc
        Start(true)
    end
end

function BG:CloseFinder()
    if window then
        window:Hide()
    end
end

function BG:ToggleFinder()
    if window and window:IsShown() then
        window:Hide()
    else
        self:OpenFinder()
    end
end

-- The Auction House opened (listings may have changed since the last visit: search again) or
-- closed (keep showing what was found, but there is nothing to click through to).
BG:OnAuctionToggled(function()
    if not (window and window:IsShown() and Mode() == "auction") then
        return
    end
    if BG:AuctionOpen() then
        auction.state, auction.searched = "idle", nil
        Start()
    else
        if auction.state == "searching" then
            auction.state = "idle"
        end
        window.auctionBar:Update()
        Render()
    end
end)

-- Gear, spec, weights or recipes changed: fill the lists again, after things settle.
local pendingRestart = false
BG:OnChanged(function()
    if not (window and window:IsShown()) or pendingRestart then
        return
    end
    pendingRestart = true
    C_Timer.After(1, function()
        pendingRestart = false
        if window:IsShown() then
            Start(true)
        end
    end)
end)
