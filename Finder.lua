-- BetterGearing: the BetterGearing window. For you, one of your characters, or a player you
-- inspect, it lists upgrades in two views, switched with the icons at its top right:
--   crafted  : your saved recipes (Recipes.lua) that would be upgrades for them
--   dungeons : dungeon drops and dungeon quest rewards from DungeonJournal (Sources.lua), grouped by
--              dungeon, lowest first; dungeons still too high for them start folded
-- Opened by the small icon in the character and inspect windows' title bars (Inspect.lua), or /bgear find.
local _, BG = ...

local WIDTH, HEIGHT = 420, 540
local ROW_HEIGHT = 30
local LIST_TOP = 78
local LOOKAHEAD_LEVELS = 5      -- same as the recipe list's dimmed arrows
local RENDER_INTERVAL = 0.25    -- while scanning dungeons, redraw at most this often

local MODES = {
    craft = {
        title = "BetterGearing - crafted gear",
        icon = "Interface\\Icons\\INV_Hammer_20",
        tipTitle = "Crafted gear",
        tip = "Your recipes that would be upgrades.",
        hint = "Your recipes, wearable now or within 5 levels. Shift-click an item to link it in chat.",
    },
    dungeons = {
        title = "BetterGearing - dungeon drops",
        icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
        tipTitle = "Dungeon drops",
        tip = "Dungeon drops and quest rewards that would be upgrades (from DungeonJournal).",
        hint = "Boss drops, trash drops and quest rewards, wearable now or within 5 levels. From DungeonJournal.",
    },
}
local MODE_ORDER = { "craft", "dungeons" }

local window
local host                      -- the window it was opened beside; closing that closes this
local hookedHosts = {}
local rows = {}
local modeButtons = {}
local target = { me = true }    -- whose upgrades (see BG:ResolveTarget)
local who, profiles
local generation = 0            -- bumped by every Start, so stale timers stop
local craftEntries, craftPending, craftTries = {}, false, 0
local results, scanning, checked, total = {}, false, 0, 0
local lines = {}                -- what the list shows
local collapsed = {}            -- dungeon name -> folded (true) or unfolded (false) by a click; see IsFolded
local offset = 0
local lastRender = 0
local toggledListeners = {}
local Render, Start

local KIND_PREFIX = { quest = "Quest: ", shared = "Rare drop: ", trash = "" }

local function Mode()
    return BetterGearingDB and BetterGearingDB.finderMode == "dungeons" and "dungeons" or "craft"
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

local function ItemInfo(link)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, _, _, _, _, _, equipLoc, icon = GetInfo(link)
    return name, quality, equipLoc, icon
end

--[[ Dungeon view ]]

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

local function SourceText(sources)
    local parts = {}
    for _, source in ipairs(sources) do
        parts[#parts + 1] = (KIND_PREFIX[source.kind] or "") .. source.from
    end
    return table.concat(parts, ", ")
end

-- Group the results by dungeon, lowest dungeon first. An item that drops in several dungeons
-- appears in each. Returns the number of dungeons.
local function BuildDungeonLines()
    local groups, byName = {}, {}
    for _, entry in ipairs(results) do
        local perDungeon = {}
        for _, source in ipairs(entry.sources or {}) do
            local list = perDungeon[source.dungeon]
            if not list then
                list = {}
                perDungeon[source.dungeon] = list
            end
            list[#list + 1] = source
        end
        for dungeon, sources in pairs(perDungeon) do
            local group = byName[dungeon]
            if not group then
                group = { name = dungeon, info = BG:DungeonInfo(dungeon) or {}, items = {} }
                byName[dungeon] = group
                groups[#groups + 1] = group
            end
            group.items[#group.items + 1] = { entry = entry, from = SourceText(sources) }
        end
    end
    for _, group in ipairs(groups) do
        table.sort(group.items, function(a, b) return BG:UpgradeBefore(a.entry, b.entry) end)
    end
    table.sort(groups, function(a, b)
        local aLevel, bLevel = a.info.minLevel or 999, b.info.minLevel or 999
        if aLevel ~= bLevel then
            return aLevel < bLevel
        end
        return a.name < b.name
    end)
    lines = {}
    for _, group in ipairs(groups) do
        lines[#lines + 1] = { group = group }
        if not IsFolded(group) then
            for _, item in ipairs(group.items) do
                lines[#lines + 1] = { entry = item.entry, from = item.from }
            end
        end
    end
    return #groups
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

--[[ Crafted view ]]

local function BuildCraftLines()
    lines = {}
    for _, entry in ipairs(craftEntries) do
        lines[#lines + 1] = { entry = entry, from = entry.profession }
    end
end

--[[ Drawing ]]

local function TargetName()
    local snap = target.inspect or (target.char and BetterGearingDB.chars[target.char])
    if snap then
        return snap.name or "them"
    end
    return "you"
end

local function MessageAndStatus(dungeons)
    local name = TargetName()
    if not who then
        return "No profile for this character's spec yet.", ""
    end
    if Mode() == "craft" then
        if not BG:HasCraftableGear() then
            return "No gear recipes saved for this character yet. Open each of your profession windows once so BetterGearing can learn them.", ""
        end
        if #craftEntries == 0 then
            return craftPending and "Loading item data..." or ("None of your recipes are upgrades for " .. name .. " right now."), ""
        end
        local count = #craftEntries
        return nil, count .. (count == 1 and " recipe is an upgrade." or " recipes are upgrades.")
    end
    if not BG:HasDungeonData() then
        return "Dungeon drops come from the DungeonJournal addon (ForeverDungeonJournal). Install and enable it to use this view.", ""
    end
    local status = ""
    if scanning then
        status = string.format("Checking items: %d of %d...", checked, total)
    elseif #results > 0 then
        status = string.format("%d upgrades in %d dungeons. Click a dungeon to fold it.", #results, dungeons)
    end
    if #results == 0 then
        return scanning and "Checking dungeon items..." or ("No dungeon drops or quest rewards are upgrades for " .. name .. " right now."), status
    end
    return nil, status
end

function Render()
    if not window then
        return
    end
    lastRender = GetTime()
    local dungeons = 0
    if Mode() == "craft" then
        BuildCraftLines()
    else
        dungeons = BuildDungeonLines()
    end
    local visible = #rows
    offset = math.max(0, math.min(offset, #lines - visible))
    for index, row in ipairs(rows) do
        local line = lines[index + offset]
        row.line = line
        if not line then
            row:Hide()
        elseif line.entry then
            local entry = line.entry
            local name, quality, equipLoc, icon = ItemInfo(entry.link)
            local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            local indent = Mode() == "dungeons" and 14 or 2
            row.band:Hide()
            row.icon:SetTexture(icon)
            row.icon:SetAlpha(entry.level and 0.5 or 1)
            row.icon:SetPoint("LEFT", indent, 0)
            row.name:SetFontObject("GameFontHighlightSmall")
            row.name:SetText((color and color.hex or "|cffffffff") .. (name or "?") .. "|r")
            local slot = equipLoc and _G[equipLoc] or ""
            row.detail:SetText(line.from .. (slot ~= "" and (" - " .. slot) or ""))
            row.gain:SetText(BG:FormatGain(entry, who))
            row:Show()
        else
            local group = line.group
            row.band:Show()
            row.icon:SetTexture(group.info.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.icon:SetAlpha(1)
            row.icon:SetPoint("LEFT", 2, 0)
            row.name:SetFontObject("GameFontNormal")
            row.name:SetText((IsFolded(group) and "+ " or "- ") .. group.name .. LevelRangeText(group.info))
            row.detail:SetText("")
            local count = #group.items
            row.gain:SetText(count .. (count == 1 and " upgrade" or " upgrades"))
            row:Show()
        end
    end

    local message, status = MessageAndStatus(dungeons)
    window.message:SetText(message or "")
    window.message:SetShown(message ~= nil)
    if #lines > visible then
        status = status .. " Scroll for more."
    end
    window.footer:SetText(status)
end

--[[ Filling the lists ]]

local function RefreshCraft(gen)
    if gen ~= generation or not window:IsShown() then
        return
    end
    craftEntries, craftPending = BG:CraftableFor(who, profiles, LOOKAHEAD_LEVELS)
    Render()
    if craftPending and craftTries < 10 then
        craftTries = craftTries + 1
        C_Timer.After(0.5, function() RefreshCraft(gen) end)
    end
end

local function OnScan(list, done, nowChecked, nowTotal)
    results, checked, total, scanning = list, nowChecked, nowTotal, not done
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

local function SetTargetText(label)
    local text = window.target.text
    local maxWidth = WIDTH - 110
    text:SetWidth(0)
    text:SetFontObject("GameFontNormal")
    text:SetText("Upgrades for " .. (label or "?"))
    if text:GetStringWidth() > maxWidth then
        text:SetFontObject("GameFontNormalSmall")
        if text:GetStringWidth() > maxWidth then
            text:SetWidth(maxWidth)
        end
    end
    window.target:SetWidth(math.min(text:GetStringWidth(), maxWidth) + 18)
end

-- (Re)fill the window for the current target and view. keepScroll: a refresh of the same list.
function Start(keepScroll)
    generation = generation + 1
    local label
    who, profiles, label = BG:ResolveTarget(target)
    if not who and not target.me then
        target, collapsed = { me = true }, {}
        who, profiles, label = BG:ResolveTarget(target)
    end
    local mode = Mode()
    window.title:SetText(MODES[mode].title)
    window.hint:SetText(MODES[mode].hint)
    SetTargetText(label)
    UpdateModeButtons()
    if not keepScroll then
        offset = 0
    end
    BG:StopDungeonScan()
    scanning = false
    if mode == "craft" then
        craftEntries, craftPending, craftTries = {}, false, 0
        if who then
            RefreshCraft(generation)
        else
            Render()
        end
    else
        results, checked, total = {}, 0, 0
        if who then
            BG:ScanDungeons(who, profiles, OnScan)   -- its first batch runs now and sets scanning
        end
        Render()
    end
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
        if line.entry then
            GameTooltip:SetHyperlink(line.entry.link)
        else
            GameTooltip:AddLine(line.group.name)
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
            if IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
                HandleModifiedItemClick(line.entry.link)
            end
        else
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
    local targetButton = CreateFrame("Button", nil, window)
    targetButton:SetHeight(18)
    targetButton:SetPoint("TOPLEFT", 14, -34)
    targetButton.text = targetButton:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    targetButton.text:SetPoint("LEFT")
    targetButton.text:SetJustifyH("LEFT")
    targetButton.text:SetWordWrap(false)
    local arrow = targetButton:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(12, 12)
    arrow:SetPoint("LEFT", targetButton.text, "RIGHT", 2, -1)
    arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    targetButton:SetScript("OnClick", OpenTargetMenu)
    targetButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine("Whose upgrades")
        GameTooltip:AddLine("Click to pick yourself, one of your characters, or a player you inspected"
            .. (target.inspect and ", or the spec to judge this player as." or "."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    targetButton:SetScript("OnLeave", GameTooltip_Hide)
    window.target = targetButton

    for index, key in ipairs(MODE_ORDER) do
        CreateModeButton(key, index)
    end

    window.hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    window.hint:SetPoint("TOPLEFT", 16, -58)
    window.hint:SetPoint("RIGHT", -16, 0)
    window.hint:SetJustifyH("LEFT")

    window.message = window:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    window.message:SetPoint("TOPLEFT", 16, -LIST_TOP - 10)
    window.message:SetPoint("RIGHT", -16, 0)
    window.message:SetJustifyH("LEFT")

    window.footer = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    window.footer:SetPoint("BOTTOMLEFT", 14, 10)
    window.footer:SetPoint("RIGHT", -14, 0)
    window.footer:SetJustifyH("LEFT")

    local count = math.floor((HEIGHT - LIST_TOP - 30) / ROW_HEIGHT)
    for index = 1, count do
        rows[index] = CreateRow(index)
    end

    window:SetScript("OnHide", function()
        generation = generation + 1
        BG:StopDungeonScan()
        scanning = false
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

--[[ BG:OpenFinder(desc, besideFrame), both optional.
    Show the window for desc ({ me = true }, { char = key } or { inspect = snapshot }; default: the
    last one shown), beside besideFrame unless you have dragged the window somewhere yourself.
    It closes along with besideFrame. ]]
function BG:OpenFinder(desc, besideFrame)
    if not window then
        Build()
    end
    if desc and not self:SameTarget(desc, target) then
        collapsed = {}      -- folds follow the character's level, so start over for someone else
    end
    target = desc or target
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
