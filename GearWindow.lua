-- BetterGearing: the gear swap window (/bgear gear, or the "Gear swap" button in the BetterGearing
-- window). Fishing gear on and off, the best gear for a profile, and saved gear sets (GearSwap.lua).
local _, BG = ...

local WIDTH, HEIGHT = 320, 420
local ROW_HEIGHT = 22
local LIST_TOP = 186

local window
local rows = {}
local offset = 0

local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function Button(parent, width, text, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function Heading(text, y)
    local heading = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    heading:SetPoint("TOPLEFT", 16, y)
    heading:SetText(text)
    return heading
end

-- Items of a saved set, for its row's tooltip.
local SLOT_ORDER = { 1, 2, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

local function CreateRow(index)
    local row = CreateFrame("Button", nil, window)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 12, -LIST_TOP - (index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", -12, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.delete = Button(row, 22, "x", function(self)
        BG:DeleteGearSet(self:GetParent().setName)
    end)
    row.delete:SetHeight(18)
    row.delete:SetPoint("RIGHT", -2, 0)
    Tip(row.delete, "Delete set", "Forget this set. The items stay where they are.")
    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.count:SetPoint("RIGHT", row.delete, "LEFT", -6, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function(self)
        BG:WearGearSet(self.setName)
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.setName)
        local set = BG:GearSet(self.setName) or {}
        for _, slot in ipairs(SLOT_ORDER) do
            local want = set[slot]
            if want then
                GameTooltip:AddLine(want.link or ("item " .. tostring(want.id)), 1, 1, 1)
            end
        end
        GameTooltip:AddLine("Click to wear it. Slots it has no item for are left as they are.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    return row
end

local function CycleProfile(step)
    local profiles = BG:ClassProfiles()
    if #profiles == 0 then
        return
    end
    local current = BG:GearProfile()
    local index = 1
    for i, profile in ipairs(profiles) do
        if profile == current then
            index = i
        end
    end
    BG:SetGearProfile(profiles[(index - 1 + step) % #profiles + 1])
end

local function SaveTyped()
    local name = strtrim(window.nameBox:GetText() or "")
    if name ~= "" and BG:SaveGearSet(name) then
        window.nameBox:SetText("")
    end
    window.nameBox:ClearFocus()
end

local function Build()
    window = CreateFrame("Frame", "BetterGearingGearFrame", UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(WIDTH, HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH")
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:EnableMouseWheel(true)
    window:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta
        BG:RefreshGearWindow()
    end)
    window:Hide()
    tinsert(UISpecialFrames, "BetterGearingGearFrame")

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("BetterGearing - Gear swap")

    -- Fishing
    Heading("Fishing", -32)
    window.fish = Button(window, 130, "Fishing gear", function()
        BG:ToggleFishingGear()
        BG:RefreshGearWindow()
    end)
    window.fish:SetPoint("TOPLEFT", 16, -50)
    Tip(window.fish, "Fishing gear", function()
        return BG:WearingFishingGear() and "Put back the gear the fishing gear replaced."
            or "Put on your fishing pole and the best fishing item for each slot from your bags. Click again to swap back."
    end)
    window.fishStatus = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    window.fishStatus:SetPoint("LEFT", window.fish, "RIGHT", 10, 0)
    window.fishStatus:SetPoint("RIGHT", -16, 0)
    window.fishStatus:SetJustifyH("LEFT")

    -- Best gear for a profile
    Heading("Best gear for", -84)
    window.profile = Button(window, 196, "", function(_, mouse)
        CycleProfile(mouse == "RightButton" and -1 or 1)
    end)
    window.profile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    window.profile:SetPoint("TOPLEFT", 16, -102)
    Tip(window.profile, "Profile", "Click for the next profile of your class, right-click for the previous one.")
    window.best = Button(window, 80, "Equip", function()
        BG:EquipBestGear(BG:GearProfile())
    end)
    window.best:SetPoint("LEFT", window.profile, "RIGHT", 6, 0)
    Tip(window.best, "Equip best gear", "Wear the highest-scoring item for each slot from your bags and what you wear now, "
        .. "for this profile. Items you can't use yet are skipped; the swap stops before your bags would overflow.")

    -- Saved sets
    Heading("Gear sets", -136)
    window.nameBox = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    window.nameBox:SetSize(196, 20)
    window.nameBox:SetPoint("TOPLEFT", 22, -154)
    window.nameBox:SetAutoFocus(false)
    window.nameBox:SetMaxLetters(32)
    window.nameBox:SetScript("OnEnterPressed", SaveTyped)
    window.nameBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    window.save = Button(window, 80, "Save", SaveTyped)
    window.save:SetPoint("LEFT", window.nameBox, "RIGHT", 6, 0)
    Tip(window.save, "Save current gear", "Save what you wear now under the name typed on the left. A set with that name is replaced.")

    window.message = window:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    window.message:SetPoint("TOPLEFT", 16, -LIST_TOP - 6)
    window.message:SetPoint("RIGHT", -16, 0)
    window.message:SetJustifyH("LEFT")
    window.message:SetText("No sets yet. Type a name above and click Save.")

    window.footer = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    window.footer:SetPoint("BOTTOMLEFT", 14, 10)
    window.footer:SetPoint("RIGHT", -14, 0)
    window.footer:SetJustifyH("LEFT")

    local count = math.floor((HEIGHT - LIST_TOP - 30) / ROW_HEIGHT)
    for index = 1, count do
        rows[index] = CreateRow(index)
    end

    window:SetScript("OnShow", function()
        BG:RefreshGearWindow()
    end)
end

function BG:RefreshGearWindow()
    if not (window and window:IsShown()) then
        return
    end
    local fishing = self:WearingFishingGear()
    window.fish:SetText(fishing and "Swap back" or "Fishing gear")
    window.fishStatus:SetText(fishing and "|cff40ff40Fishing gear on|r" or "")
    local profile = self:GearProfile()
    window.profile:SetText(profile and profile.label or "No profile")
    window.best:SetEnabled(profile ~= nil)

    local names = self:GearSetNames()
    offset = math.max(0, math.min(offset, #names - #rows))
    for index, row in ipairs(rows) do
        local name = names[index + offset]
        row.setName = name
        if name then
            local items = 0
            for _ in pairs(self:GearSet(name) or {}) do
                items = items + 1
            end
            row.text:SetText(name)
            row.count:SetText(items .. (items == 1 and " item" or " items"))
            row:Show()
        else
            row:Hide()
        end
    end
    window.message:SetShown(#names == 0)
    local status = "Click a set to wear it. Swaps wait while you are in combat."
    if #names > #rows then
        status = status .. " Scroll for more."
    end
    window.footer:SetText(status)
end

function BG:ToggleGearWindow()
    if not window then
        Build()
    end
    window:SetShown(not window:IsShown())
end
