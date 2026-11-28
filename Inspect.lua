-- BetterGearing: on the inspect window,
--   an icon button that makes the inspected player the preview, so tooltips and the recipe list
--   judge items for them, and
--   a "You can craft for <name>" panel beside the window listing your recipes that are upgrades
--   for them, against the gear they wear now.
local _, BG = ...

local button

local function InspectedUnit()
    return InspectFrame and InspectFrame.unit or "target"
end

local ICON = "Interface\\AddOns\\BetterGearing\\Icon"

-- The window's border art and title bar sit on their own high frame levels; stay above them
-- (re-checked on every show, since the window's levels change when it is raised).
local function Lift()
    local level = InspectFrame:GetFrameLevel()
    for _, part in ipairs({ InspectFrame.CloseButton or _G.InspectFrameCloseButton, InspectFrame.NineSlice,
        InspectFrame.TitleContainer, InspectFrame.PortraitContainer }) do
        if part and part.GetFrameLevel then
            level = math.max(level, part:GetFrameLevel())
        end
    end
    button:SetFrameStrata(InspectFrame:GetFrameStrata())
    button:SetFrameLevel(level + 2)
end

-- Gray while off, full color while this player is the preview.
local function UpdateButton()
    if not button then
        return
    end
    Lift()
    local on = BG:IsInspectPreview(InspectedUnit())
    button.icon:SetDesaturated(not on)
    button.icon:SetAlpha(on and 1 or 0.75)
    button.glow:SetShown(on)
end

--[[ The "You can craft" panel ]]

local LOOKAHEAD_LEVELS = 5          -- same as the recipe list's dimmed arrows
local MIN_TOTAL_FOR_PERCENT = 5     -- same as tooltips
local ROW_HEIGHT = 30
local LIST_TOP = 72
local panel
local rows = {}
local entries = {}
local offset = 0
local sideTab                       -- our tab under the window's side tabs; opens and closes the panel
local tries = 0
local Refresh

local function ClassColored(classFile, text)
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    return color and color.colorStr and ("|c" .. color.colorStr .. text .. "|r") or text
end

local function ItemInfo(link)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, _, _, _, _, _, equipLoc, icon = GetInfo(link)
    return name, quality, equipLoc, icon
end

-- The inspected player as a "who" (see Score.lua), with their gear read now. Also returns
-- true when some slot shows an item whose link has not arrived yet.
local function InspectedWho(unit)
    if not (UnitExists(unit) and UnitIsPlayer(unit)) or UnitIsUnit(unit, "player") then
        return nil
    end
    local _, classFile = UnitClass(unit)
    local gear, missing = {}, false
    for _, slot in ipairs(BG.GEAR_SLOTS) do
        gear[slot] = GetInventoryItemLink(unit, slot)
        if not gear[slot] and GetInventoryItemTexture and GetInventoryItemTexture(unit, slot) then
            missing = true
        end
    end
    return {
        class = classFile, level = UnitLevel(unit) or 1, dualWield = BG.DUAL_WIELD_CLASSES[classFile] or false,
        Link = function(slot) return gear[slot] end,
    }, missing
end

-- Their spec: the one you picked for them, else from their talents. Returns specId, how.
local function InspectedSpec(unit, classFile)
    local remembered = BG:RememberedSpec(UnitGUID(unit))
    if remembered then
        return remembered, "chosen"
    end
    return BG:SpecFromTalents(classFile, true)
end

local SPEC_HOW = { talents = "from talents", chosen = "your pick", default = "a guess" }

local function OpenSpecMenu(owner)
    local unit = InspectedUnit()
    local guid = UnitGUID(unit)
    local _, classFile = UnitClass(unit)
    local classData = BG.SPECS[classFile]
    if not (classData and guid and MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local current = BG:RememberedSpec(guid)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Judge items for " .. (UnitName(unit) or "them") .. " as")
        for _, specId in ipairs(classData.tabs) do
            local spec = classData.specs[specId]
            if spec then
                root:CreateRadio(spec.label, function() return current == specId end, function()
                    BG:RememberSpec(guid, specId)
                    return MenuResponse and MenuResponse.Close
                end)
            end
        end
        root:CreateDivider()
        root:CreateRadio("Read from their talents", function() return current == nil end, function()
            BG:RememberSpec(guid, nil)
            return MenuResponse and MenuResponse.Close
        end)
    end)
end

local function GainText(entry)
    if entry.level then
        return "|cffffd100at " .. entry.level .. "|r"
    end
    local text = string.format("+%.1f", entry.delta)
    local total = BG:TotalScore(entry.profile, panel.who)
    if total and total >= MIN_TOTAL_FOR_PERCENT then
        text = text .. string.format(" (+%.0f%%)", entry.delta / total * 100)
    end
    if entry.other then
        return "|cffff8c1a" .. text .. "|r\n|cffff8c1a" .. (entry.profile.short or entry.profile.label) .. "|r"
    end
    return "|cff40ff40" .. text .. "|r"
end

local function Render()
    local visible = #rows
    offset = math.max(0, math.min(offset, #entries - visible))
    for index, row in ipairs(rows) do
        local entry = entries[index + offset]
        row.entry = entry
        if entry then
            local name, quality, equipLoc, icon = ItemInfo(entry.link)
            local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            row.icon:SetTexture(icon)
            row.icon:SetAlpha(entry.level and 0.5 or 1)
            row.name:SetText((color and color.hex or "|cffffffff") .. (name or "?") .. "|r")
            local slot = equipLoc and _G[equipLoc] or ""
            row.detail:SetText(entry.profession .. (slot ~= "" and (" - " .. slot) or ""))
            row.gain:SetText(GainText(entry))
            row:Show()
        else
            row:Hide()
        end
    end
    if #entries > visible then
        panel.footer:SetFormattedText("%d-%d of %d (scroll for more). Shift-click to link.",
            offset + 1, math.min(offset + visible, #entries), #entries)
    else
        panel.footer:SetText(#entries > 0 and "Shift-click an item to link it in chat." or "")
    end
end

local function QueueRetry()
    if tries >= 10 then
        return
    end
    tries = tries + 1
    C_Timer.After(0.5, function()
        if Refresh then
            Refresh()
        end
    end)
end

--[[ Placement: the inspect window has tabs sticking out of its right edge. Find them (whatever
     this client names them), put our tab under the lowest, and the panel to the right of all. ]]

local function SideTabs()
    local found = {}
    local right = InspectFrame:GetRight()
    if not right then
        return found
    end
    local function Scan(parent, depth)
        for _, child in ipairs({ parent:GetChildren() }) do
            if child ~= panel and child ~= sideTab and child:IsShown() then
                -- A tab is small and roughly square; a tall strip there is a container holding them.
                local left, width, height = child:GetLeft(), child:GetWidth(), child:GetHeight()
                if left and left >= right - 12 and width and width > 0 and width < 80
                    and height and height > 0 and height < 80 and height <= width * 1.5 then
                    found[#found + 1] = child
                elseif depth < 2 then
                    Scan(child, depth + 1)
                end
            end
        end
    end
    Scan(InspectFrame, 1)
    table.sort(found, function(a, b) return (a:GetTop() or 0) > (b:GetTop() or 0) end)
    return found
end

local function Layout()
    if not (sideTab and InspectFrame:GetRight()) then
        return
    end
    local tabs = SideTabs()
    local lowest = tabs[#tabs]
    sideTab:ClearAllPoints()
    if lowest then
        local gap = 12
        local above = tabs[#tabs - 1]
        if above and above:GetBottom() and lowest:GetTop() then
            gap = math.max(0, above:GetBottom() - lowest:GetTop())
        end
        local width, height = lowest:GetSize()
        sideTab:SetSize(width, height)
        sideTab:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", 0, -gap)
    else
        sideTab:SetSize(32, 32)
        sideTab:SetPoint("TOPLEFT", InspectFrame, "TOPRIGHT", 0, -48)
    end
    local outer = InspectFrame:GetRight()
    for _, tab in ipairs(tabs) do
        outer = math.max(outer, tab:GetRight() or outer)
    end
    outer = math.max(outer, InspectFrame:GetRight() + sideTab:GetWidth())
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", InspectFrame, "TOPRIGHT", outer - InspectFrame:GetRight() + 4, 0)
end

local function PanelWanted()
    return not BetterGearingDB.craftPanelClosed
end

function Refresh()
    if not (panel and InspectFrame and InspectFrame:IsShown() and BetterGearingDB) then
        return
    end
    local unit = InspectedUnit()
    local who, missing = InspectedWho(unit)
    local spec, how, profiles
    if who and BG:HasCraftableGear() then
        spec, how = InspectedSpec(unit, who.class)
        profiles = spec and BG:ProfilesFor(who.class, spec)
    end
    if not (profiles and #profiles > 0) then
        panel:Hide()
        sideTab:Hide()
        return
    end
    sideTab:Show()
    Layout()
    sideTab:SetChecked(PanelWanted())
    if not PanelWanted() then
        panel:Hide()
        return
    end
    panel.who = who
    local name = UnitName(unit) or "?"
    panel.name:SetText("You can craft for " .. ClassColored(who.class, name))
    panel.spec.text:SetText(string.format("as %d %s (%s)", who.level, BG:SpecLabel(who.class, spec), SPEC_HOW[how] or how))
    panel.spec:SetWidth(panel.spec.text:GetStringWidth() + 16)

    local list, pending = BG:CraftableFor(who, profiles, LOOKAHEAD_LEVELS)
    entries = list
    if #list > 0 then
        panel.message:Hide()
    else
        panel.message:SetText(pending and "Loading item data..."
            or ("None of your recipes are upgrades for " .. name .. " right now."))
        panel.message:Show()
    end
    Render()
    panel:Show()
    if pending or missing then
        QueueRetry()
    end
end

local function CreateRow(index)
    local row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 12, -LIST_TOP - (index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", -12, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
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
        if self.entry then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.entry.link)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        if self.entry and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
            HandleModifiedItemClick(self.entry.link)
        end
    end)
    return row
end

local function BuildPanel()
    panel = CreateFrame("Frame", "BetterGearingCraftPanel", InspectFrame, "BasicFrameTemplateWithInset")
    panel:SetSize(300, InspectFrame:GetHeight())
    panel:SetPoint("TOPLEFT", InspectFrame, "TOPRIGHT", 2, 0)
    panel:EnableMouseWheel(true)
    panel:Hide()

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("BetterGearing")

    panel.name = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.name:SetPoint("TOPLEFT", 14, -32)
    panel.name:SetPoint("RIGHT", -14, 0)
    panel.name:SetJustifyH("LEFT")

    -- "as 28 Holy Priest (from talents)": click to pick their spec.
    local spec = CreateFrame("Button", nil, panel)
    spec:SetHeight(16)
    spec:SetPoint("TOPLEFT", 14, -50)
    spec.text = spec:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    spec.text:SetPoint("LEFT")
    spec.arrow = spec:CreateTexture(nil, "OVERLAY")
    spec.arrow:SetSize(12, 12)
    spec.arrow:SetPoint("LEFT", spec.text, "RIGHT", 2, -1)
    spec.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    spec:SetScript("OnClick", OpenSpecMenu)
    spec:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine("Their spec")
        GameTooltip:AddLine("Click to pick the spec to judge items for. Your pick is remembered for this player.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    spec:SetScript("OnLeave", GameTooltip_Hide)
    panel.spec = spec

    panel.message = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.message:SetPoint("TOPLEFT", 16, -LIST_TOP - 10)
    panel.message:SetPoint("RIGHT", -16, 0)
    panel.message:SetJustifyH("LEFT")

    panel.footer = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.footer:SetPoint("BOTTOMLEFT", 14, 10)
    panel.footer:SetPoint("RIGHT", -14, 0)
    panel.footer:SetJustifyH("LEFT")

    local count = math.max(4, math.floor((panel:GetHeight() - LIST_TOP - 30) / ROW_HEIGHT))
    for index = 1, count do
        rows[index] = CreateRow(index)
    end

    panel:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta
        Render()
    end)
    if panel.CloseButton then
        panel.CloseButton:HookScript("OnClick", function()
            BetterGearingDB.craftPanelClosed = true
            Refresh()
        end)
    end

    -- A side tab like the window's own, under them: opens and closes the panel (remembered).
    sideTab = CreateFrame("CheckButton", nil, InspectFrame)
    sideTab:SetSize(32, 32)
    sideTab:Hide()
    local tabArt = sideTab:CreateTexture(nil, "BACKGROUND")
    tabArt:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    tabArt:SetSize(64, 64)
    tabArt:SetPoint("TOPLEFT", -3, 11)
    sideTab:SetNormalTexture(ICON)
    sideTab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    -- SetCheckedTexture takes no blend mode, and drawn normally this glow's black middle hides the icon.
    sideTab:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
    sideTab:GetCheckedTexture():SetBlendMode("ADD")
    sideTab:SetScript("OnClick", function()
        BetterGearingDB.craftPanelClosed = not BetterGearingDB.craftPanelClosed or nil
        offset = 0
        Refresh()
    end)
    sideTab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("BetterGearing: you can craft")
        GameTooltip:AddLine("Show which of your recipes would be upgrades for this player.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    sideTab:SetScript("OnLeave", GameTooltip_Hide)

    InspectFrame:HookScript("OnShow", function()
        offset, tries = 0, 0
        Refresh()
        -- Blizzard may place its side tabs after this; place ours again once they have settled.
        C_Timer.After(0, Refresh)
    end)
    Refresh()
end

-- Their gear and talents arrive with INSPECT_READY, sometimes after the window is already open.
local inspectReady = CreateFrame("Frame")
inspectReady:RegisterEvent("INSPECT_READY")
inspectReady:SetScript("OnEvent", function(_, _, guid)
    if panel and guid == UnitGUID(InspectedUnit()) then
        tries = 0
        C_Timer.After(0.1, Refresh)
    end
end)

BG:OnChanged(function()
    if Refresh then
        Refresh()
    end
end)

local function Build()
    if button or not InspectFrame then
        return button ~= nil
    end
    -- A small square in the title bar, just left of the close button.
    button = CreateFrame("Button", nil, InspectFrame)
    button:SetSize(18, 18)
    local close = InspectFrame.CloseButton or _G.InspectFrameCloseButton
    if close then
        button:SetPoint("RIGHT", close, "LEFT", -2, 0)
    else
        button:SetPoint("TOPRIGHT", InspectFrame, "TOPRIGHT", -28, -3)
    end
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexture(ICON)
    button.glow = button:CreateTexture(nil, "OVERLAY")
    button.glow:SetPoint("TOPLEFT", -3, 3)
    button.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    button.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    button.glow:SetBlendMode("ADD")
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnClick", function()
        local unit = InspectedUnit()
        if BG:IsInspectPreview(unit) then
            BG:PreviewCommand("off")
        else
            BG:InspectPreview(unit)
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local on = BG:IsInspectPreview(InspectedUnit())
        GameTooltip:AddLine("BetterGearing gear preview" .. (on and " |cff40ff40(on)|r" or ""))
        GameTooltip:AddLine("Judge items for this player against the gear they wear now: "
            .. "tooltips and your profession recipe list show their upgrades.", 1, 1, 1, true)
        GameTooltip:AddLine(on and "Click to stop." or "Click to start.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    InspectFrame:HookScript("OnShow", UpdateButton)
    UpdateButton()
    BuildPanel()
    return true
end

BG:OnChanged(UpdateButton)

-- Blizzard_InspectUI loads on demand, the first time you inspect someone.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self)
    local ok, built = pcall(Build)
    if ok and built then
        self:UnregisterAllEvents()
    end
end)
