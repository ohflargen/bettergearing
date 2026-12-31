-- BetterGearing: a small icon in the title bars of the character window and the inspect window,
-- next to the close button. It opens the BetterGearing window (Finder.lua) beside that window,
-- for you or for the player you inspect; a second click closes it. Lit while it is open for them.
-- The Auction House window gets one too, which opens the BetterGearing window in its Auction House view.
local _, BG = ...

local ICON = "Interface\\AddOns\\BetterGearing\\Icon"

local function InspectedUnit()
    return InspectFrame and InspectFrame.unit or "target"
end

-- The window's border art and title bar sit on their own high frame levels; stay above them
-- (re-checked on every show, since the window's levels change when it is raised).
local function Lift(button, frame, close)
    local level = frame:GetFrameLevel()
    for _, part in ipairs({ close, frame.NineSlice, frame.TitleContainer, frame.PortraitContainer }) do
        if part and part.GetFrameLevel then
            level = math.max(level, part:GetFrameLevel())
        end
    end
    button:SetFrameStrata(frame:GetFrameStrata())
    button:SetFrameLevel(level + 2)
end

--[[ MakeButton(frame, closeButton, GetTarget, tooltip, mode)
    GetTarget() returns the target description for the window (see BG:ResolveTarget), or nil plus
    a message when there is no one to show. With mode, the button opens the window in that view
    and is lit while the window shows that view (for anyone); without, it keeps the window's view
    and is lit while the window shows its target. ]]
local function MakeButton(frame, close, GetTarget, tooltip, mode)
    local function Shows(desc)
        if mode then
            return BG:FinderTarget() ~= nil and BG:FinderMode() == mode
        end
        return desc ~= nil and BG:FinderShows(desc)
    end

    local button = CreateFrame("Button", nil, frame)
    button:SetSize(18, 18)
    if close then
        button:SetPoint("RIGHT", close, "LEFT", -2, 0)
    else
        button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -3)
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

    local function Update()
        if not frame:IsShown() then
            return
        end
        Lift(button, frame, close)
        local on = Shows(GetTarget())
        button.icon:SetDesaturated(not on)
        button.icon:SetAlpha(on and 1 or 0.85)
        button.glow:SetShown(on)
    end

    button:SetScript("OnClick", function()
        local desc, problem = GetTarget()
        if not desc then
            if problem then
                BG:Print(problem)
            end
            return
        end
        if Shows(desc) then
            BG:CloseFinder()
        else
            if desc.inspect then
                BG:RememberInspect(desc.inspect)
            end
            BG:OpenFinder(desc, frame, mode)
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("BetterGearing")
        GameTooltip:AddLine(tooltip, 1, 1, 1, true)
        GameTooltip:AddLine("Click to " .. (button.glow:IsShown() and "close." or "open."), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    frame:HookScript("OnShow", Update)
    BG:OnFinderToggled(Update)
    Update()
    return button
end

--[[ Inspect window ]]

-- The inspected player as the window's target, with their gear read now. Their spec here is the
-- one from their talents; one you picked for them is applied on top (BG:ResolveTarget).
-- Second return: true when some slot shows an item whose link has not arrived yet, or (with no
-- snapshot) when the game is hiding who they are for now.
local function InspectSnapshot()
    local unit = InspectedUnit()
    if not (UnitExists(unit) and UnitIsPlayer(unit)) or UnitIsUnit(unit, "player") then
        return nil
    end
    local guid = BG:GUIDOf(unit)
    local _, classFile = UnitClass(unit)
    if not guid or not BG:Readable(classFile) or not BG:Readable(UnitName(unit)) or not BG:Readable(UnitLevel(unit)) then
        return nil, true
    end
    local gear, missing = {}, false
    for _, slot in ipairs(BG.GEAR_SLOTS) do
        gear[slot] = GetInventoryItemLink(unit, slot)
        if not gear[slot] and GetInventoryItemTexture and GetInventoryItemTexture(unit, slot) then
            missing = true
        end
    end
    local spec, how = BG:SpecFromTalents(classFile, true)
    return {
        guid = guid, name = UnitName(unit), class = classFile, spec = spec, specHow = how,
        level = UnitLevel(unit) or 1, dualWield = BG.DUAL_WIELD_CLASSES[classFile] or false, gear = gear,
    }, missing
end

local function InspectTarget()
    local snap, hidden = InspectSnapshot()
    if not snap then
        return nil, hidden and "the game is hiding who this player is right now. Try again after the fight." or "no player to show."
    end
    return { inspect = snap }
end

-- Their gear and talents arrive with INSPECT_READY, sometimes after the window is open, and item
-- links can trail it slightly. While the BetterGearing window shows an inspected player, keep it in
-- step: refill it for the same player, or switch to the one now in the inspect window.
local tries = 0
local function FollowInspect()
    local shown = BG:FinderTarget()
    if not (shown and shown.inspect and InspectFrame and InspectFrame:IsShown()) then
        return
    end
    local snap, missing = InspectSnapshot()
    if snap then
        local desc = { inspect = snap }
        if snap.guid == shown.inspect.guid then
            BG:RefreshFinderTarget(desc)
        else
            BG:RememberInspect(snap)
            BG:OpenFinder(desc, InspectFrame)
        end
    end
    if missing and tries < 6 then
        tries = tries + 1
        C_Timer.After(0.5, FollowInspect)
    end
end

local inspectReady = CreateFrame("Frame")
inspectReady:RegisterEvent("INSPECT_READY")
inspectReady:SetScript("OnEvent", function(_, _, guid)
    -- When either is hidden there is no telling whose data this is: read the inspect window again
    -- (FollowInspect looks at who is in it).
    local shown = BG:GUIDOf(InspectedUnit())
    if not shown or not BG:Readable(guid) or guid == shown then
        tries = 0
        C_Timer.After(0.1, FollowInspect)
    end
end)

local inspectButton
local function BuildInspect()
    if inspectButton or not InspectFrame then
        return inspectButton ~= nil
    end
    inspectButton = MakeButton(InspectFrame, InspectFrame.CloseButton or _G.InspectFrameCloseButton, function()
        return InspectTarget()
    end, "Show which of your recipes, and which dungeon drops, would be upgrades for this player.")
    return true
end

--[[ Character window ]]

local characterButton
local function BuildCharacter()
    if characterButton or not CharacterFrame then
        return characterButton ~= nil
    end
    characterButton = MakeButton(CharacterFrame, CharacterFrame.CloseButton or _G.CharacterFrameCloseButton, function()
        return { me = true }
    end, "Show which of your recipes, and which dungeon drops, would be upgrades for you or your other characters.")
    return true
end

--[[ Auction House window: opens the window in its Auction House view, for whoever it shows now
     (you when it is closed). ]]

local auctionButton
local function BuildAuction()
    local ahFrame = _G.AuctionHouseFrame
    if auctionButton or not ahFrame then
        return auctionButton ~= nil
    end
    auctionButton = MakeButton(ahFrame, ahFrame.CloseButton or _G.AuctionHouseFrameCloseButton, function()
        return BG:FinderTarget() or { me = true }
    end, "Show which Auction House listings would be upgrades for you or your other characters.", "auction")
    return true
end

-- Blizzard_InspectUI loads on demand, the first time you inspect someone, and
-- Blizzard_AuctionHouseUI the first time you visit the Auction House.
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self)
    local okInspect, inspectDone = pcall(BuildInspect)
    local okCharacter, characterDone = pcall(BuildCharacter)
    local okAuction, auctionDone = pcall(BuildAuction)
    if okInspect and inspectDone and okCharacter and characterDone and okAuction and auctionDone then
        self:UnregisterAllEvents()
    end
end)
