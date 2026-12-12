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

-- With BetterGearing.debug on, say why an item got no line (once per item every few seconds,
-- since tooltips refresh constantly).
local traced = {}
local function Trace(link, text)
    if not BG.debug then
        return
    end
    local now, key = GetTime(), tostring(link) .. text
    if traced[key] and now - traced[key] < 5 then
        return
    end
    traced[key] = now
    BG:Print(tostring(link) .. ": " .. text)
end

local function ProfileLine(link, profile, who, isActive, showName)
    local result = BG:Compare(link, profile, who)
    if result.pending or result.reason == "notgear" then
        Trace(link, result.pending and ("pending, " .. (result.why or "?")) or "not gear")
        return nil
    end
    -- Name in the class's color (profiles of several classes can show: your own, a previewed alt's),
    -- then "(active)", or "(secondary)" in orange for the compared spec (/bgear compare).
    local name = showName and profile.short or profile.label
    local classColor = RAID_CLASS_COLORS and RAID_CLASS_COLORS[profile.class]
    name = (classColor and classColor.colorStr and ("|c" .. classColor.colorStr) or "|cff33ff99") .. name .. "|r"
    if isActive and showName then
        name = name .. " |cff33ff99(active)|r"
    elseif profile.spec == BG:GetCompareSpec() and profile.class == select(2, UnitClass("player")) then
        name = name .. " |cffff8c1a(secondary)|r"
    end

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
    if tooltip.betterGearingAdded then
        return      -- already added for this item (several hooks can fire for one tooltip)
    end
    if issecretvalue and issecretvalue(link) then
        return
    end
    if not link or not BetterGearingDB then
        Trace(tooltip:GetName() or "tooltip", "no item link found")
        return
    end
    local info = BG:GetItem(link)
    if not info or info.notGear then
        Trace(link, info and "not gear" or "item data not loaded")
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
                tooltip:AddDoubleLine(name, text)
                if why then
                    -- The stat changes (and the bag partner, on its own line), right-aligned
                    -- under the verdict.
                    for part in (why .. "\n"):gmatch("(.-)\n") do
                        part = strtrim(part)
                        if part ~= "" then
                            tooltip:AddDoubleLine(" ", part, 1, 1, 1, 1, 1, 1)
                        end
                    end
                end
            end
        end
    end

    local profiles = BG:GetProfiles()
    AddProfiles(profiles, BG:PlayerWho(), BG:GetActiveProfile())
    local preview = BG:GetPreview()
    if preview then
        AddProfiles(preview.profiles, preview.who, nil, "For " .. preview.title .. ":")
    end
    if BG:AltsOn() and not BG:TooltipBindsHere(tooltip) then
        -- Your other characters this item is an upgrade for (Alts.lua). The previewed one
        -- already has its own section above.
        local previewed = BetterGearingCharDB.preview and BetterGearingCharDB.preview.char
        local headed = false
        for _, entry in ipairs(BG:AltUpgrades(link) or {}) do
            local target = entry.target
            if target.key ~= previewed then
                local _, text = ProfileLine(link, target.active, target.who, false, false)
                if text then
                    if not added then
                        tooltip:AddLine(" ")
                        added = true
                    end
                    if not headed then
                        tooltip:AddLine("Upgrade for your alts:", 0.3, 0.6, 1)
                        headed = true
                    end
                    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[target.class]
                    local name = (color and color.colorStr and ("|c" .. color.colorStr) or "|cffffffff") .. target.name .. "|r"
                    name = name .. string.format(" |cffaaaaaa(%d %s)|r", target.level, target.active.label)
                    tooltip:AddDoubleLine(name, text)
                end
            end
        end
    end
    if added then
        tooltip.betterGearingAdded = true
        tooltip:Show()
    end
    Trace(link, string.format("%s, %d profiles, %s, tooltip now has %d lines",
        tostring(info.equipLoc), #profiles, added and "lines added" or "nothing added",
        tooltip.NumLines and tooltip:NumLines() or -1))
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
    hovered item and its partner, and the tab makes the partner look equipped. Put the partner
    right next to the hovered item instead, and drop its tab: it is not equipped. ]]
local function HasPoint(frame, wanted)
    for i = 1, frame:GetNumPoints() do
        if frame:GetPoint(i) == wanted then
            return true
        end
    end
    return false
end

--[[ Is this a paired comparison (a two-hander worn, plus the bag item the hovered one would pair
    with)? The retail manager says so in compareInfo.method; otherwise, the second tooltip shows a
    compare header while the first one holds a two-hander. ]]
local function IsPaired(primary, secondary)
    local manager = TooltipComparisonManager
    local Method = Enum.TooltipComparisonMethod or {}
    local method = manager and manager.compareInfo and manager.compareInfo.method
    if method ~= nil and Method.WithBagMainHandItem ~= nil then
        return method == Method.WithBagMainHandItem or method == Method.WithBagOffHandItem, method
    end
    if not (secondary.CompareHeader and secondary.CompareHeader:IsShown()) then
        return false, method
    end
    local _, link = primary:GetItem()
    local equipLoc = link and select(9, ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(link))
    return equipLoc == "INVTYPE_2HWEAPON", method
end

local lastTrace

--[[ Returns true when done (or nothing to do), false when the tooltips have no position yet so
    which side they are on can't be told. ]]
local function GroupPairedTooltips(hovered)
    local shopping = hovered and hovered.shoppingTooltips
    local primary, secondary = shopping and shopping[1], shopping and shopping[2]
    if not primary or not secondary or not hovered:IsShown() then
        return true
    end
    local primaryShown, secondaryShown = primary:IsShown(), secondary:IsShown()
    local paired, method = false, nil
    if primaryShown and secondaryShown then
        paired, method = IsPaired(primary, secondary)
    end
    local primaryLeft, hoveredLeft = primary:GetLeft(), hovered:GetLeft()
    local onLeft = primaryShown and primaryLeft and hoveredLeft and primaryLeft < hoveredLeft
    if BG.debug then
        -- Only when it changes: the game redoes the comparison several times a second.
        local trace = string.format("compare: shown %s/%s, method %s, paired %s, left %s, primary RIGHT %s",
            tostring(primaryShown), tostring(secondaryShown), tostring(method), tostring(paired),
            tostring(onLeft), tostring(HasPoint(primary, "RIGHT")))
        if trace ~= lastTrace then
            lastTrace = trace
            BG:Print(trace)
        end
    end
    if not paired then
        return true
    end
    if not primaryLeft or not hoveredLeft then
        return false
    end
    if secondary.CompareHeader then
        secondary.CompareHeader:Hide()     -- the game shows it again for the next comparison
    end
    -- On the left side the game shows [partner][two-hander][hovered].
    -- Make it [two-hander][partner][hovered]: the worn item first, the two bag items together.
    -- On the right side the game already shows [hovered][partner][two-hander].
    if onLeft then
        secondary:ClearAllPoints()
        secondary:SetPoint("TOPRIGHT", hovered, "TOPLEFT")
        primary:ClearAllPoints()
        primary:SetPoint("TOPRIGHT", secondary, "TOPLEFT")
    end
    return true
end

local function TryGroup(hovered)
    local ok, result = pcall(GroupPairedTooltips, hovered)
    if not ok and BG.debug then
        BG:Print(result)
    end
    return not ok or result
end

--[[ Right after the game has placed the comparison tooltips, in the same frame, so the game's
    own order never shows (it redoes the comparison several times a second while Shift is
    held). Only when the tooltips have no position yet, try again on the next frame. ]]
local function AfterCompare(tooltip)
    local hovered = tooltip
    if hovered and hovered.IsEmbedded and hovered:GetParent() then
        hovered = hovered:GetParent():GetParent() or hovered
    end
    if not TryGroup(hovered) then
        C_Timer.After(0, function()
            TryGroup(hovered)
        end)
    end
end

if TooltipComparisonManager and TooltipComparisonManager.AnchorShoppingTooltips then
    hooksecurefunc(TooltipComparisonManager, "AnchorShoppingTooltips", function(manager)
        AfterCompare(manager.tooltip)
    end)
end
if GameTooltip_ShowCompareItem then
    hooksecurefunc("GameTooltip_ShowCompareItem", function(tooltip)
        AfterCompare(tooltip or GameTooltip)
    end)
end

local WATCHED = {
    GameTooltip = true, ItemRefTooltip = true,
    ShoppingTooltip1 = true, ShoppingTooltip2 = true,
}

local function SafeAdd(tooltip, GetLink)
    local ok, err = pcall(function()
        local link = GetLink()
        if not link or link == "" then
            link = LinkFromTooltip(tooltip)
        end
        AddToTooltip(tooltip, link)
    end)
    if not ok and BG.debug then
        BG:Print(err)
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        local name = tooltip.GetName and tooltip:GetName()
        if name and WATCHED[name] then
            -- The game's own data for this tooltip names the item; bag items may only carry a GUID.
            SafeAdd(tooltip, function()
                local link = data and data.hyperlink
                if (not link or link == "") and data and data.guid and C_Item and C_Item.GetItemLinkByGUID then
                    link = C_Item.GetItemLinkByGUID(data.guid)
                end
                return link
            end)
        else
            Trace(tostring(name), "tooltip not watched")
        end
    end)
end

-- On Forever some item tooltips (bag items shown through Bagnon among them) are filled without
-- going through TooltipDataProcessor, so the post-call above never sees them. Hook the methods
-- that fill item tooltips as well; betterGearingAdded keeps the lines from being added twice,
-- and is reset whenever the tooltip is cleared for the next item.
local SETTERS = {
    SetBagItem = function(bag, slot)
        local GetLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
        return GetLink and GetLink(bag, slot)
    end,
    SetInventoryItem = function(unit, slot) return GetInventoryItemLink(unit, slot) end,
    SetHyperlink = function(link) return link end,
    SetQuestItem = function(kind, index) return GetQuestItemLink and GetQuestItemLink(kind, index) end,
    SetQuestLogItem = function(kind, index) return GetQuestLogItemLink and GetQuestLogItemLink(kind, index) end,
    SetMerchantItem = function(index) return GetMerchantItemLink and GetMerchantItemLink(index) end,
    SetLootItem = function(slot) return GetLootSlotLink and GetLootSlotLink(slot) end,
    -- A trainer's recipe shows the recipe spell; judge the item it makes (Trainer.lua).
    SetTrainerService = function(index) return BG.TrainerServiceLink and BG:TrainerServiceLink(index) end,
}

for name in pairs(WATCHED) do
    local tooltip = _G[name]
    if tooltip and tooltip.HookScript then
        tooltip:HookScript("OnTooltipCleared", function(self)
            self.betterGearingAdded = nil
        end)
        if tooltip:HasScript("OnTooltipSetItem") then
            tooltip:HookScript("OnTooltipSetItem", function(self)
                SafeAdd(self, function() return nil end)
            end)
        end
        for method, Resolve in pairs(SETTERS) do
            if type(tooltip[method]) == "function" then
                hooksecurefunc(tooltip, method, function(self, ...)
                    local args = { ... }
                    SafeAdd(self, function() return Resolve(unpack(args)) end)
                end)
            end
        end
    end
end
