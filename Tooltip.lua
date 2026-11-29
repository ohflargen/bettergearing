-- BetterGearing: add the upgrade verdict for every profile of the current spec to item tooltips.
local _, BG = ...

local REASONS = {
    unusable = "you can't equip this",
    mismatch = "wrong stats for this spec",
    shield = "needs a one-hander + shield",
    offhand = "can't go with your current weapon",
}

-- Change as a percentage of everything the character wears, or "" when that total is too
-- small to give a meaningful number (fresh characters in starter gear, mostly bare slots).
local MIN_TOTAL_FOR_PERCENT = 5

local function Percent(result, profile, who, sign)
    local total = BG:TotalScore(profile, who)
    if not total or total < MIN_TOTAL_FOR_PERCENT then
        return ""
    end
    return string.format(" (%s%.0f%%)", sign, result.delta / total * 100)
end

local function ProfileLine(link, profile, who, isActive, showName)
    local result = BG:Compare(link, profile, who)
    if result.pending or result.reason == "notgear" then
        return nil
    end
    local name = (showName and profile.short or profile.label) .. (isActive and showName and " (active)" or "")

    if who.noGear and not result.reason then
        -- Spec preview: no gear to compare with, so show the item's own value.
        return name, string.format("|cffaaaaaascore %.1f|r", result.score), BG:DescribeDiffs(result, profile)
    end
    if result.reason == "equipped" then
        return name, "|cffffd100equipped|r"
    end
    if result.reason and not result.delta then
        return name, "|cff999999" .. (REASONS[result.reason] or result.reason) .. "|r"
    end
    if result.reason == "mismatch" then
        return name, "|cff999999" .. REASONS.mismatch .. "|r"
    end

    local text
    if result.better then
        text = string.format("|cff40ff40upgrade +%.1f%s|r", result.delta, Percent(result, profile, who, "+"))
        if result.level then
            text = text .. string.format(" |cffffd100at level %d|r", result.level)
        end
        if result.training then
            text = text .. " |cffffd100once trained|r"
        end
    elseif result.delta > -0.1 then
        text = "|cffaaaaaaabout the same|r"
    else
        text = string.format("|cffff4040worse %.1f%s|r", result.delta, Percent(result, profile, who, ""))
    end
    local why = BG:DescribeDiffs(result, profile)
    if result.partner then
        -- Judged as a pair replacing the two-hander, so say which bag item it was paired with.
        local hand = result.partnerHand == "main" and "main hand" or "off hand"
        local partner = "|cffaaaaaawith " .. result.partner.name .. " in " .. hand .. "|r"
        why = why and (why .. "\n   " .. partner) or partner
    end
    return name, text, why
end

local function AddToTooltip(tooltip, link)
    if not link or not BetterGearingDB then
        return
    end
    local info = BG:GetItem(link)
    if not info or info.notGear then
        return
    end
    local added = false
    local function AddProfiles(profiles, who, active, heading)
        local several = #profiles > 1
        local headed = false
        for _, profile in ipairs(profiles) do
            local name, text, why = ProfileLine(link, profile, who, profile == active, several)
            if name then
                if not added then
                    tooltip:AddLine(" ")
                    added = true
                end
                if heading and not headed then
                    tooltip:AddLine(heading, 1, 0.82, 0)
                    headed = true
                end
                tooltip:AddDoubleLine("|cff33ff99" .. name .. "|r", text)
                if why then
                    tooltip:AddLine("   " .. why, 1, 1, 1)
                end
            end
        end
    end

    AddProfiles(BG:GetProfiles(), BG:PlayerWho(), BG:GetActiveProfile())
    local preview = BG:GetPreview()
    if preview then
        AddProfiles(preview.profiles, preview.who, nil, "For " .. preview.title .. ":")
    end
    if added then
        tooltip:Show()
    end
end

local function LinkFromTooltip(tooltip)
    if tooltip.GetItem then
        local _, link = tooltip:GetItem()
        if link then
            return link
        end
    end
    if TooltipUtil and TooltipUtil.GetDisplayedItem then
        local _, link = TooltipUtil.GetDisplayedItem(tooltip)
        return link
    end
end

--[[ Paired comparisons. Hovering a one-hander while a two-hander is worn, the game shows two
    comparison tooltips: the two-hander ("Equipped") and the bag item it would pair the hovered one
    with ("Equipped With"). On the left side of the screen it puts the two-hander between the
    hovered item and its partner, which reads as if the partner were equipped. Put the partner
    right next to the hovered item instead, with its "Equipped With" tab stretched over both. ]]
local function HasPoint(frame, wanted)
    for i = 1, frame:GetNumPoints() do
        if frame:GetPoint(i) == wanted then
            return true
        end
    end
    return false
end

local function GroupPairedTooltips(manager, primaryShown, secondaryShown)
    local hovered = manager.tooltip
    local shopping = hovered and hovered.shoppingTooltips
    local primary, secondary = shopping and shopping[1], shopping and shopping[2]
    if not secondary or not secondary.CompareHeader then
        return
    end
    local header = secondary.CompareHeader
    local Method = Enum.TooltipComparisonMethod or {}
    local method = manager.compareInfo and manager.compareInfo.method
    local paired = primaryShown and secondaryShown and method ~= nil
        and (method == Method.WithBagMainHandItem or method == Method.WithBagOffHandItem)

    header:ClearAllPoints()
    if not paired then
        header:SetPoint("BOTTOMLEFT", secondary, "TOPLEFT", 0, -1)   -- the game's own place
        return
    end
    -- The game anchors the two-hander's RIGHT to the hovered tooltip when it goes on the left.
    if HasPoint(primary, "RIGHT") then
        -- Left side: [two-hander][partner][hovered] instead of [partner][two-hander][hovered].
        local side = manager.anchorFrame or hovered
        if side.IsEmbedded then
            side = side:GetParent():GetParent()
        end
        secondary:ClearAllPoints()
        secondary:SetPoint("TOP", manager.anchorFrame or hovered, 0, 0)
        secondary:SetPoint("RIGHT", side, "LEFT")
        primary:ClearAllPoints()
        primary:SetPoint("TOPRIGHT", secondary, "TOPLEFT")
        header:SetPoint("BOTTOMLEFT", secondary, "TOPLEFT", 0, -1)
        header:SetPoint("RIGHT", hovered, "RIGHT")
    else
        -- Right side: the game already shows [hovered][partner][two-hander].
        header:SetPoint("BOTTOMRIGHT", secondary, "TOPRIGHT", 0, -1)
        header:SetPoint("LEFT", hovered, "LEFT")
    end
end

if TooltipComparisonManager and TooltipComparisonManager.AnchorShoppingTooltips then
    hooksecurefunc(TooltipComparisonManager, "AnchorShoppingTooltips", function(manager, primaryShown, secondaryShown)
        local ok, err = pcall(GroupPairedTooltips, manager, primaryShown, secondaryShown)
        if not ok and BG.debug then
            BG:Print(err)
        end
    end)
end

local WATCHED = {
    GameTooltip = true, ItemRefTooltip = true,
    ShoppingTooltip1 = true, ShoppingTooltip2 = true,
}

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        local name = tooltip.GetName and tooltip:GetName()
        if name and WATCHED[name] then
            local ok, err = pcall(AddToTooltip, tooltip, LinkFromTooltip(tooltip))
            if not ok and BG.debug then
                BG:Print(err)
            end
        end
    end)
else
    for name in pairs(WATCHED) do
        local tooltip = _G[name]
        if tooltip and tooltip.HookScript then
            pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(self)
                pcall(AddToTooltip, self, LinkFromTooltip(self))
            end)
        end
    end
end
