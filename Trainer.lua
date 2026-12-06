-- BetterGearing: upgrade arrows on a profession trainer's recipe list, for recipes you haven't
-- learned yet, so you can pick which ones to train and craft while leveling the profession.
-- Same marks as the profession window (Crafting.lua): green arrow = upgrade for the active profile,
-- orange = for your other profile, dimmed with a level = an upgrade once you reach that level,
-- "equipped" = you wear it already. Hovering a recipe adds the verdict to its tooltip (Tooltip.lua).
-- While previewing another character (the "Arrows for" picker), the marks are for them.
local _, BG = ...

local ARROW_ATLAS = "bags-greenarrow"
local LOOKAHEAD_LEVELS = 5
local SOON_ALPHA = 0.4
local INDEX_KEYS = { "index", "skillIndex", "serviceIndex", "trainerIndex", "id" }
local LABEL_KEYS = { "name", "Name", "Text", "text", "Label", "label", "ButtonText" }

local spellToItem      -- recipe spell ID -> item ID, from RecipeData.lua, built on first use
local hooked, scrollBox
local owner = {}

local function ItemFromRecipeSpell(spellID)
    if not spellToItem then
        spellToItem = {}
        for _, recipes in pairs(BG.RECIPE_DATA or {}) do
            for _, recipe in ipairs(recipes) do
                spellToItem[recipe[1]] = recipe[3]
            end
        end
    end
    return spellToItem[spellID]
end

local function LinkFor(item)
    if not item then
        return nil
    end
    local _, link = GetItemInfo(item)
    return link or ("item:" .. item)
end

--[[ BG:TrainerServiceLink(index) -> link of the item a trainer service makes, or nil
    (a spell, a header, or a recipe that makes no gear). ]]
function BG:TrainerServiceLink(index)
    if not index then
        return nil
    end
    if GetTrainerServiceItemLink then
        local ok, link = pcall(GetTrainerServiceItemLink, index)
        if ok and type(link) == "string" and link:find("item:") then
            return link
        end
    end
    local data
    if C_TooltipInfo and C_TooltipInfo.GetTrainerService then
        local ok, result = pcall(C_TooltipInfo.GetTrainerService, index)
        data = ok and type(result) == "table" and result or nil
    end
    if not (data and data.id) then
        return nil
    end
    if Enum and Enum.TooltipDataType and data.type == Enum.TooltipDataType.Item then
        return LinkFor(data.id)
    end
    local item = ItemFromRecipeSpell(data.id)
    if item then
        return LinkFor(item)
    end
    return self:RecipeOutputLink(data.id)
end

local function Widgets(row)
    local widgets = row.BetterGearingTrainer
    if not widgets then
        widgets = {}
        widgets.arrow = row:CreateTexture(nil, "OVERLAY", nil, 7)
        widgets.arrow:SetSize(14, 14)
        if not (widgets.arrow.SetAtlas and pcall(widgets.arrow.SetAtlas, widgets.arrow, ARROW_ATLAS)) then
            widgets.arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
            widgets.arrow:SetTexCoord(0, 1, 1, 0)   -- flip the down arrow to point up
        end
        widgets.level = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        widgets.level:SetTextColor(1, 0.82, 0)
        widgets.level:SetPoint("LEFT", widgets.arrow, "RIGHT", 1, 0)
        widgets.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        widgets.text:SetTextColor(1, 0.82, 0)
        widgets.text:SetText("equipped")
        row.BetterGearingTrainer = widgets
    end
    return widgets
end

local function HideWidgets(row)
    local widgets = row.BetterGearingTrainer
    if widgets then
        widgets.arrow:Hide()
        widgets.level:Hide()
        widgets.text:Hide()
    end
end

-- The row's name text: a known field, else the first font string with text in it.
local function RowLabel(row)
    for _, key in ipairs(LABEL_KEYS) do
        local region = row[key]
        if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "FontString" then
            return region
        end
    end
    for _, region in ipairs({ row:GetRegions() }) do
        if region:GetObjectType() == "FontString" and region ~= (row.BetterGearingTrainer or {}).level
            and region ~= (row.BetterGearingTrainer or {}).text and (region:GetText() or "") ~= "" then
            return region
        end
    end
end

local function ServiceName(index)
    if type(index) ~= "number" or index < 1 then
        return nil
    end
    local ok, name, serviceType = pcall(GetTrainerServiceInfo, index)
    if ok and name and serviceType ~= "header" then
        return name
    end
end

--[[ Which trainer service a row shows. The element data is tried first (a number, or a table with
    an index field), then the row's ID; each is checked against the row's name text. Failing that,
    the service is found by name. ]]
local function ServiceIndex(row, data, label)
    local text = label and label:GetText()
    local candidates = {}
    if type(data) == "number" then
        candidates[#candidates + 1] = data
    elseif type(data) == "table" then
        for _, key in ipairs(INDEX_KEYS) do
            if type(data[key]) == "number" then
                candidates[#candidates + 1] = data[key]
            end
        end
    end
    if row.GetID then
        candidates[#candidates + 1] = row:GetID()
    end
    for _, index in ipairs(candidates) do
        local name = ServiceName(index)
        if name and (not text or text == "" or text:find(name, 1, true)) then
            return index
        end
    end
    if text and text ~= "" then
        for index = 1, GetNumTrainerServices() do
            local name = ServiceName(index)
            if name and text:find(name, 1, true) then
                return index
            end
        end
    end
end

local function Place(region, label)
    local width = math.min(label:GetStringWidth() or 0, label:GetWidth() or 0)
    region:ClearAllPoints()
    region:SetPoint("LEFT", label, "LEFT", width + 3, 0)
end

-- Returns false when the item data is not loaded yet.
local function Decorate(row, data)
    if data and type(data) == "table" and data.GetData then
        data = data:GetData()
    end
    local target = BetterGearingDB and BG:ArrowTarget()
    local active = target and target.active or (BetterGearingDB and BG:GetActiveProfile())
    local label = RowLabel(row)
    local tradeskill = not IsTradeskillTrainer or IsTradeskillTrainer()
    local index = active and label and tradeskill and ServiceIndex(row, data, label)
    local link = index and BG:TrainerServiceLink(index)
    if not link then
        HideWidgets(row)
        return true
    end

    local state, soonLevel, equipped = false, nil, false
    local ok, result = pcall(BG.Compare, BG, link, active, target and target.who)
    if ok and result.pending then
        state = nil
    elseif ok and result.reason == "equipped" then
        equipped = true
    else
        local okState, arrowState, soon = pcall(BG.ArrowState, BG, link, LOOKAHEAD_LEVELS, target)
        if okState then
            state, soonLevel = arrowState, soon
        end
    end

    if not (state or equipped) then
        HideWidgets(row)
        return state ~= nil
    end
    local widgets = Widgets(row)
    widgets.arrow:SetShown(state and true or false)
    widgets.level:SetShown(state and soonLevel and true or false)
    widgets.text:SetShown(equipped)
    if state then
        widgets.arrow:SetVertexColor(1, state == "other" and 0.55 or 1, state == "other" and 0.1 or 1)
        widgets.arrow:SetAlpha(soonLevel and SOON_ALPHA or 1)
        if soonLevel then
            widgets.level:SetText(soonLevel)
        end
        Place(widgets.arrow, label)
    else
        Place(widgets.text, label)
    end
    return true
end

local retryQueued = false
local Refresh

local function QueueRetry()
    if retryQueued then
        return
    end
    retryQueued = true
    C_Timer.After(0.5, function()
        retryQueued = false
        Refresh()
    end)
end

local function Run(row, data)
    local ok, ready = pcall(Decorate, row, data)
    if not ok and BG.debug then
        BG:Print("trainer: " .. tostring(ready))
    end
    return ok and not ready
end

-- The trainer's list: a ScrollBox on this client; the numbered buttons of older clients as a fallback.
local function FindScrollBox()
    local frame = ClassTrainerFrame
    if not frame then
        return nil
    end
    if frame.ScrollBox and frame.ScrollBox.ForEachFrame then
        return frame.ScrollBox
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child.ForEachFrame then
            return child
        end
    end
end

function Refresh()
    if not (ClassTrainerFrame and ClassTrainerFrame:IsVisible()) then
        return
    end
    local pending = false
    if scrollBox then
        scrollBox:ForEachFrame(function(row, node)
            if Run(row, node or (row.GetElementData and row:GetElementData())) then
                pending = true
            end
        end)
    else
        for i = 1, 40 do
            local row = _G["ClassTrainerSkill" .. i]
            if not row then
                break
            end
            if row:IsShown() and Run(row, nil) then
                pending = true
            end
        end
    end
    if pending then
        QueueRetry()
    end
end

local function Hook()
    if hooked or not ClassTrainerFrame then
        return hooked
    end
    hooked = true
    scrollBox = FindScrollBox()
    if scrollBox and scrollBox.RegisterCallback and ScrollBoxListMixin and ScrollBoxListMixin.Event then
        scrollBox:RegisterCallback(ScrollBoxListMixin.Event.OnInitializedFrame, function(_, row, node)
            if Run(row, node) then
                QueueRetry()
            end
        end, owner)
    end
    if ClassTrainerFrame_Update then
        hooksecurefunc("ClassTrainerFrame_Update", Refresh)
    end
    ClassTrainerFrame:HookScript("OnShow", function()
        C_Timer.After(0, Refresh)
    end)
    Refresh()
    return true
end

local queued = false
BG:OnChanged(function()
    if queued then
        return
    end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        Refresh()
    end)
end)

-- Blizzard_TrainerUI loads the first time a trainer is visited.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TRAINER_SHOW")
frame:RegisterEvent("TRAINER_UPDATE")
frame:SetScript("OnEvent", function(_, event)
    pcall(Hook)
    if hooked and (event == "TRAINER_SHOW" or event == "TRAINER_UPDATE") then
        C_Timer.After(0, Refresh)
    end
end)
