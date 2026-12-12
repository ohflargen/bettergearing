-- BetterGearing: drive Bagnon's upgrade arrow.
-- Green arrow  = upgrade for the active profile.
-- Orange arrow = upgrade only for your other profile (e.g. a tanking piece while solo).
-- Blue arrow   = upgrade only for one of your other characters (Alts.lua).
local _, BG = ...

local buttons = setmetatable({}, { __mode = "k" })   -- item buttons we have seen

-- Is this bag slot's copy bound to the character? nil when the button doesn't say.
local function IsBound(button)
    local info = button.info
    if info and info.isBound ~= nil then
        return info.isBound and true or false
    end
    local GetInfo = C_Container and C_Container.GetContainerItemInfo
    if GetInfo and button.GetBag and button.GetID then
        local ok, data = pcall(function() return GetInfo(button:GetBag(), button:GetID()) end)
        if ok and type(data) == "table" and data.isBound ~= nil then
            return data.isBound and true or false
        end
    end
    return nil
end

local function UpdateButton(button)
    local icon = button.UpgradeIcon
    if not icon then
        return
    end
    local link = button.info and button.info.hyperlink
    local state = false
    if link and BetterGearingDB then
        local ok, result = pcall(BG.BagState, BG, link)
        state = ok and result
        if not ok then
            state = false
        end
        if state == false then
            -- Not an upgrade here: is it one for an alt? (blue)
            local okAlt, altState = pcall(BG.AltArrowState, BG, link, IsBound(button))
            state = okAlt and altState
            if not okAlt then
                state = false
            end
        end
    end
    icon:SetShown(state and true or false)
    BG:ColorArrow(icon, state)
    return state
end

local function Hook()
    local Item
    for _, name in ipairs({ "BagBrother", "Bagnon", "Bagnonium" }) do
        local bagAddon = _G[name]
        if type(bagAddon) == "table" and type(bagAddon.Item) == "table" then
            Item = bagAddon.Item
            break
        end
    end
    if not Item or Item.BetterGearingHooked then
        return Item ~= nil
    end
    Item.BetterGearingHooked = true
    BG.bagHooked = true

    function Item:UpdateUpgradeIcon()
        buttons[self] = true
        if UpdateButton(self) == nil and self.Delay then
            self:Delay(0.5, "UpdateUpgradeIcon")   -- item data not loaded yet, retry
        end
    end
    return true
end

-- For /bgear status: is the hook in place, how many bag buttons were seen, how many show an arrow.
function BG:BagStatus()
    local seen, arrows = 0, 0
    for button in pairs(buttons) do
        seen = seen + 1
        if button.UpgradeIcon and button.UpgradeIcon:IsShown() then
            arrows = arrows + 1
        end
    end
    return self.bagHooked and true or false, seen, arrows
end

local function RefreshAll()
    for button in pairs(buttons) do
        if button:IsVisible() then
            if button.UpdateUpgradeIcon then
                button:UpdateUpgradeIcon()
            else
                UpdateButton(button)
            end
        end
    end
end

-- Coalesce bursts of change events into one refresh.
local queued = false
BG:OnChanged(function()
    if queued then
        return
    end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        RefreshAll()
    end)
end)

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self)
    if Hook() then
        self:UnregisterAllEvents()
    end
end)
