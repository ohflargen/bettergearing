-- BetterGearing: "what's new" panel. Opens once per account after login: on a new install with the
-- main features, after an update with that version's new features. /bgear news opens it any time.
local _, BG = ...

local LINK = "https://www.curseforge.com/projects/1830475"

-- A line asking players for something (testers, feedback), shown above the link. nil = none.
local ASK = nil

-- The main features, for a new install. { text, where } each.
local WELCOME = {
    { "Upgrade verdicts in every gear tooltip, for the spec you play, with the stat changes that decided it.",
        "Hover any piece of gear." },
    { "Upgrade arrows on your bags (Bagnon), quest rewards, the profession window and trainers. {green} for your active spec, {orange} for your secondary one.",
        "Shown automatically." },
    { "The BetterGearing window: crafted gear, enchants, food and elixirs, dungeon drops and the Auction House, upgrades only, best first. Works for your alts and inspected players too.",
        "The small icon by the character window's close button, or /bgear find." },
    { "Gear swap: fishing gear on and off, the best gear in your bags for a spec, and saved gear sets, in one click.",
        "/bgear gear" },
    { "Your spec, a secondary spec to compare, and every stat weight, changeable in game.",
        "/bgear" },
}

-- New features per version, newest first. Versions with only fixes need no entry: no panel then.
local NEWS = {
    {
        version = "0.11.0",
        items = {
            { "Upgrades for your alts: the tooltip lists your other characters an item would be an upgrade for, and bag arrows turn |cff66bbffblue|r for items only an alt gains from.",
                "Hover any piece of gear. My alts... in /bgear; or /bgear alts" },
            { "Weights follow your level: early on, spell power, Agility and crit count less until the talents and spells that use them, and wands count more for casters. A weight your level changes is shown in blue.",
                "/bgear, point at a blue weight" },
            { "Paladins: a shield scores gear for Protection, a two-hander for Retribution.",
                "/bgear spec auto" },
            { "French clients: item stats are read from French tooltips.",
                "/bgear unread lists lines it couldn't read" },
        },
    },
    {
        version = "0.10.0",
        items = {
            { "Secondary spec: judge gear for a second spec too (prot and ret on one paladin). Tooltips show both verdicts, and upgrade lists add its upgrades in orange.",
                "/bgear, Spec button, \"Secondary\"; or /bgear compare <spec>" },
            { "Tooltip verdicts name each spec in its class's color and line the stat changes up on the right.",
                "Hover any piece of gear." },
            { "This panel, once per update.",
                "/bgear news" },
        },
    },
}

local window

-- Layout, in pixels: the contents' left edge and width, where the first line starts, the text's
-- indent after the dash, the gray "where" line's indent, and the space above a heading.
local LEFT, BODY_WIDTH, TOP = 20, 440, 36
local DASH_INDENT, WHERE_INDENT, HEADING_GAP = 12, 36, 12
-- The logo at the top right: its size and top edge. The first heading sits level with its middle
-- and the items start below it, so text never runs under it.
local LOGO_SIZE, LOGO_TOP = 44, 30

-- "v0.10.0", "0.10.0-beta1" -> 0, 10, 0 as one comparable number; nil when not a version.
local function VersionNumber(text)
    local major, minor, patch = tostring(text or ""):match("^v?(%d+)%.(%d+)%.?(%d*)")
    if not major then
        return nil
    end
    return tonumber(major) * 1000000 + tonumber(minor) * 1000 + (tonumber(patch) or 0)
end

-- This copy's version; a copy not built by the packager ("@project-version@") counts as the newest
-- entry above, so the panel can be tried before a release.
local function CurrentVersion()
    local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local version = GetMetadata and GetMetadata("BetterGearing", "Version")
    if VersionNumber(version) then
        return (version:gsub("^v", ""))
    end
    return NEWS[1] and NEWS[1].version or "0.0.0"
end

--[[ The panel's contents: a list of { heading } and { text, where }. news: "none", "newest" (the
    newest version's features), or a version seen before (every version's features since). Then
    the main features when welcome is set. ]]
local function BuildText(news, welcome)
    local parts = {}
    local seen = VersionNumber(news) or 0
    local current = VersionNumber(CurrentVersion()) or 0
    local newestShown = false
    for _, entry in ipairs(NEWS) do
        local number = VersionNumber(entry.version) or 0
        local wanted = false
        if number <= current then
            if news == "newest" then
                wanted = not newestShown
                newestShown = true
            elseif news ~= "none" then
                wanted = number > seen
            end
        end
        if wanted then
            parts[#parts + 1] = { heading = "New in " .. entry.version }
            for _, item in ipairs(entry.items) do
                parts[#parts + 1] = { text = item[1], where = item[2] }
            end
        end
    end
    if welcome then
        parts[#parts + 1] = { heading = "What BetterGearing does" }
        for _, item in ipairs(WELCOME) do
            parts[#parts + 1] = { text = item[1], where = item[2] }
        end
    end
    return parts
end

local function Build()
    window = CreateFrame("Frame", "BetterGearingNewsFrame", UIParent, "BasicFrameTemplateWithInset")
    window:SetWidth(480)
    window:SetPoint("CENTER", 0, 60)
    window:SetFrameStrata("DIALOG")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BetterGearingNewsFrame")

    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    window.title:SetPoint("TOP", 0, -5)

    window.logo = window:CreateTexture(nil, "ARTWORK")
    window.logo:SetSize(LOGO_SIZE, LOGO_SIZE)
    window.logo:SetPoint("TOPRIGHT", -LEFT, -LOGO_TOP)
    window.logo:SetTexture("Interface\\AddOns\\BetterGearing\\Icon")

    window.strings = {}   -- font strings for the contents, reused each time it opens

    window.ask = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    window.ask:SetWidth(BODY_WIDTH)
    window.ask:SetJustifyH("LEFT")

    -- The link, selected and ready to copy (addons can't open web pages).
    local linkLabel = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    linkLabel:SetPoint("BOTTOMLEFT", 20, 62)
    linkLabel:SetText("Comments, ideas and bug reports, on CurseForge (Ctrl+C to copy):")
    local box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    box:SetSize(434, 20)
    box:SetPoint("BOTTOMLEFT", 26, 38)
    box:SetAutoFocus(false)
    box:SetText(LINK)
    box:SetCursorPosition(0)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(LINK)
            self:HighlightText()
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        window:Hide()
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    local check = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("BOTTOMLEFT", 16, 8)
    check:SetScript("OnClick", function(self)
        BetterGearingDB.newsOff = self:GetChecked() and true or nil
    end)
    local checkLabel = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    checkLabel:SetPoint("LEFT", check, "RIGHT", 2, 0)
    checkLabel:SetText("Don't show this after updates (/bgear news still opens it)")
    window.check = check

    local close = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    close:SetSize(90, 22)
    close:SetPoint("BOTTOMRIGHT", -16, 10)
    close:SetText("Got it")
    close:SetScript("OnClick", function() window:Hide() end)
end

local function HasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

--[[ {green} and {orange} in the text: the color word in its color, then the arrow drawn in that
    color. Arrows inside text can only be tinted, and tinting the green bag arrow orange only
    darkens it, so the orange one is the loot toast's orange arrow, or none on a client without it. ]]
local function Markup(text)
    -- (the bag arrow has more empty space around it, so it's drawn larger to look the same size)
    local green = HasAtlas("bags-greenarrow") and " |A:bags-greenarrow:20:20|a"
        or " |TInterface\\Buttons\\UI-MicroStream-Green:14:14|t"
    local orange = HasAtlas("loottoast-arrow-orange") and " |A:loottoast-arrow-orange:13:13|a" or ""
    text = text:gsub("{green}", "|cff40ff40Green|r" .. green)
    text = text:gsub("{orange}", "|cffff8c1aorange|r" .. orange)
    return text
end

-- One font string from the pool, placed at (x, -y) inside the window, width wide; returns it.
local function Place(index, x, y, width, text, r, g, b)
    local fs = window.strings[index]
    if not fs then
        fs = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetJustifyH("LEFT")
        fs:SetSpacing(2)
        window.strings[index] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", LEFT + x, -y)
    fs:SetWidth(width)
    fs:SetTextColor(r, g, b)
    fs:SetText(text)
    fs:Show()
    return fs
end

-- Lay the contents out: a dash, then the text wrapping under its own first letter, then where to
-- find it in gray, indented a little further.
local function Open(parts)
    if not window then
        Build()
    end
    window.title:SetText("BetterGearing " .. CurrentVersion())
    for _, fs in ipairs(window.strings) do
        fs:Hide()
    end
    local used, y = 0, TOP
    for index, part in ipairs(parts) do
        if part.heading then
            if index > 1 then
                y = y + HEADING_GAP
            end
            used = used + 1
            if index == 1 then
                local fs = Place(used, 0, y, BODY_WIDTH - LOGO_SIZE - 8, part.heading, 0.2, 1, 0.6)
                local height = fs:GetStringHeight()
                fs:SetPoint("TOPLEFT", LEFT, -(LOGO_TOP + (LOGO_SIZE - height) / 2))
                y = LOGO_TOP + LOGO_SIZE + 4
            else
                y = y + Place(used, 0, y, BODY_WIDTH, part.heading, 0.2, 1, 0.6):GetStringHeight() + 2
            end
        else
            used = used + 1
            Place(used, 0, y, DASH_INDENT, "-", 1, 0.82, 0)
            used = used + 1
            y = y + Place(used, DASH_INDENT, y, BODY_WIDTH - DASH_INDENT, Markup(part.text), 1, 1, 1):GetStringHeight() + 1
            used = used + 1
            y = y + Place(used, WHERE_INDENT, y, BODY_WIDTH - WHERE_INDENT, part.where, 0.67, 0.67, 0.67)
                :GetStringHeight() + 4
        end
    end
    window.ask:ClearAllPoints()
    window.ask:SetPoint("TOPLEFT", LEFT, -(y + 10))
    window.ask:SetText(ASK or "")
    window.ask:SetShown(ASK ~= nil)
    if ASK then
        y = y + 10 + window.ask:GetStringHeight()
    end
    window.check:SetChecked(BetterGearingDB.newsOff and true or false)
    window:SetHeight(math.floor(y + 96 + 0.5))
    window:Show()
end

--[[ BG:ShowNews(manual)
    manual = true (/bgear news): the newest version's features and the main features, always.
    Otherwise, after login: once per version for the whole account, and only when there's news. ]]
function BG:ShowNews(manual)
    if not BetterGearingDB then
        return
    end
    if manual then
        Open(BuildText("newest", true))
        return
    end
    local seen = BetterGearingDB.newsSeen
    local current = CurrentVersion()
    BetterGearingDB.newsSeen = current
    if BetterGearingDB.newsOff then
        return
    end
    if not seen then
        -- New install: the main features. Already using BetterGearing before the panel existed:
        -- what's new as well, since they've never seen either.
        Open(BuildText(self.freshInstall and "none" or "newest", true))
        return
    end
    if (VersionNumber(current) or 0) > (VersionNumber(seen) or 0) then
        local parts = BuildText(seen, false)
        if #parts > 0 then
            Open(parts)
        end
    end
end

-- A few seconds after logging in, and never in combat.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_ENTERING_WORLD" then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        C_Timer.After(5, function()
            if InCombatLockdown() then
                self:RegisterEvent("PLAYER_REGEN_ENABLED")
            else
                BG:ShowNews(false)
            end
        end)
    elseif event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        BG:ShowNews(false)
    end
end)
