-- BetterGearing: tuning window (/bgear). Edit the stat weights of each profile of your spec.
local _, BG = ...

local window
local shownProfile   -- profile being edited
local rows = {}

local function FormatWeight(value)
    local text = string.format("%.3f", value):gsub("0+$", ""):gsub("%.$", "")
    return text
end

-- Text of the Spec button: "Spec: Protection", or "Spec: Retribution (talents)" / "(weapon)" when
-- picked automatically.
local function SpecText()
    local specId, how = BG:GetSpec()
    local text = "Spec: " .. BG:SpecLabel(specId)
    local compare = BG:GetCompareSpec()
    if compare then
        text = text .. " |cffff8c1a+ " .. BG:SpecLabel(compare) .. "|r"
    elseif how ~= "forced" then
        text = text .. " |cffaaaaaa(" .. (how == "weapon" and "weapon" or "talents") .. ")|r"
    end
    return text
end

local function RefreshRows()
    if not window then
        return
    end
    window.specButton:SetText(SpecText())
    -- After a spec change, show the new spec's active profile.
    local profiles = BG:GetProfiles()
    if not tContains(profiles, shownProfile) then
        shownProfile = BG:GetActiveProfile()
    end
    if not shownProfile then
        window.profileButton:SetText("No profile for this spec")
        window.status:SetText("")
        return
    end
    window.profileButton:SetText(shownProfile.label)
    local active = BG:GetActiveProfile()
    window.status:SetText(shownProfile == active and "|cff40ff40Active|r" or "|cffaaaaaaNot active|r")
    local level = UnitLevel("player") or 1
    for _, row in ipairs(rows) do
        local value = BG:GetWeight(shownProfile, row.stat)
        if not row.box:HasFocus() then   -- don't overwrite a weight being typed
            row.box:SetText(FormatWeight(value))
            row.box:SetCursorPosition(0)
        end
        -- The boxes show full weights; a weight your level changes is blue, with the value in a tooltip.
        local now, untilLevel = BG:LevelChange(shownProfile, row.stat, level)
        row.levelNote = now and string.format("At level %d this counts as %s, until level %d.",
            level, FormatWeight(now), untilLevel) or nil
        if BG:IsOverridden(shownProfile, row.stat) then
            row.label:SetTextColor(1, 0.82, 0)      -- changed from default
        elseif now then
            row.label:SetTextColor(0.4, 0.73, 1)    -- different at your level
        elseif value == 0 then
            row.label:SetTextColor(0.5, 0.5, 0.5)   -- ignored stat
        else
            row.label:SetTextColor(1, 1, 1)
        end
    end
end

local function Commit(row)
    local value = tonumber(row.box:GetText())
    if value and shownProfile then
        BG:SetWeight(shownProfile.key, row.stat, value)
    end
    RefreshRows()
end

local function OpenSpecMenu(button)
    local forced = BetterGearingCharDB and BetterGearingCharDB.spec
    local specs = BG:ClassSpecs()
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(button, function(_, root)
            root:CreateTitle("Score gear for")
            local auto = BG:SpecLabel((BG:AutoSpec()))
            root:CreateRadio((BG:SpecFollowsWeapon() and "By weapon, else talents (" or "From talents (") .. auto .. ")",
                function() return BetterGearingCharDB.spec == nil end,
                function()
                    BG:SetSpec(nil)
                    return MenuResponse and MenuResponse.Close
                end)
            root:CreateDivider()
            root:CreateTitle("|cff33ff99Active|r")
            for _, spec in ipairs(specs) do
                root:CreateRadio(spec.label,
                    function() return BetterGearingCharDB.spec == spec.id end,
                    function()
                        BG:SetSpec(spec.id)
                        return MenuResponse and MenuResponse.Close
                    end)
            end
            -- A second spec judged alongside: tooltips show both, upgrade lists include its upgrades.
            root:CreateDivider()
            root:CreateTitle("|cffff8c1aSecondary|r")
            root:CreateRadio("Nothing else",
                function() return BG:GetCompareSpec() == nil end,
                function()
                    BG:SetCompareSpec(nil)
                    return MenuResponse and MenuResponse.Close
                end)
            local main = BG:GetSpec()
            for _, spec in ipairs(specs) do
                if spec.id ~= main and #BG:ProfilesFor(select(2, UnitClass("player")), spec.id) > 0 then
                    root:CreateRadio(spec.label,
                        function() return BG:GetCompareSpec() == spec.id end,
                        function()
                            BG:SetCompareSpec(spec.id)
                            return MenuResponse and MenuResponse.Close
                        end)
                end
            end
        end)
        return
    end
    -- No menu system: step from talents through each spec and back.
    local nextIndex = 1
    for index, spec in ipairs(specs) do
        if spec.id == forced then
            nextIndex = index + 1
        end
    end
    BG:SetSpec(specs[nextIndex] and specs[nextIndex].id or nil)
end

local function Build()
    window = CreateFrame("Frame", "BetterGearingTuneFrame", UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(470, 540)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BetterGearingTuneFrame")

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("BetterGearing - stat weights")

    local specButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    specButton:SetSize(210, 24)
    specButton:SetPoint("TOPLEFT", 16, -34)
    specButton:SetScript("OnClick", OpenSpecMenu)
    specButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine("Spec to score gear for")
        GameTooltip:AddLine("Click to pick a spec, or \"From talents\" to follow your talent points. "
            .. "Saved for this character.", 1, 1, 1, true)
        GameTooltip:AddLine("\"Secondary\" judges gear for a second spec too: tooltips show both verdicts, "
            .. "and upgrades only it gains from are listed in orange.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    specButton:SetScript("OnLeave", GameTooltip_Hide)
    window.specButton = specButton

    local profileButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    profileButton:SetSize(150, 24)
    profileButton:SetPoint("LEFT", specButton, "RIGHT", 6, 0)
    profileButton:SetScript("OnClick", function()
        -- Cycle through the profiles of the current spec.
        local profiles = BG:GetProfiles()
        for index, profile in ipairs(profiles) do
            if profile == shownProfile then
                shownProfile = profiles[index % #profiles + 1]
                break
            end
        end
        RefreshRows()
    end)
    window.profileButton = profileButton

    local status = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("LEFT", profileButton, "RIGHT", 10, 0)
    window.status = status

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 18, -62)
    hint:SetWidth(430)
    hint:SetJustifyH("LEFT")
    hint:SetText("Value of one point of each stat (percent stats: per 1%). 0 = ignored. Press Enter to apply. Gold = changed from default, blue = different at your level.")

    local explain = window:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    explain:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -6)
    explain:SetWidth(430)
    explain:SetJustifyH("LEFT")
    explain:SetText("An item's score is each of its stats times that stat's weight, added up. In tooltips, "
        .. "upgrade/worse is the score change versus what you wear in that slot, and the % is that change "
        .. "against the score of all your worn gear. Scores only compare within one profile.")

    local top = 40      -- room for the explanation above the rows
    local perColumn = math.ceil(#BG.STAT_ORDER / 2)
    for index, stat in ipairs(BG.STAT_ORDER) do
        local column = index > perColumn and 1 or 0
        local line = (index - 1) % perColumn
        local row = { stat = stat }

        row.label = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.label:SetPoint("TOPLEFT", 22 + column * 222, -96 - top - line * 25)
        row.label:SetText(BG.STAT_LABELS[stat])

        row.box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
        row.box:SetSize(52, 20)
        row.box:SetPoint("TOPLEFT", 158 + column * 222, -92 - top - line * 25)
        row.box:SetAutoFocus(false)
        row.box:SetMaxLetters(7)
        row.box:SetScript("OnEnterPressed", function(self)
            self:ClearFocus()
            Commit(row)
        end)
        row.box:SetScript("OnEscapePressed", function(self)
            RefreshRows()   -- restore the saved value first so losing focus doesn't commit the edit
            self:ClearFocus()
        end)
        row.box:SetScript("OnEditFocusLost", function()
            Commit(row)
        end)
        row.box:SetScript("OnEnter", function(self)
            if row.levelNote then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(BG.STAT_LABELS[stat])
                GameTooltip:AddLine(row.levelNote, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        row.box:SetScript("OnLeave", GameTooltip_Hide)
        rows[#rows + 1] = row
    end

    local reset = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("BOTTOMLEFT", 16, 14)
    reset:SetText("Reset this profile")
    reset:SetScript("OnClick", function()
        if shownProfile then
            BG:ResetWeights(shownProfile.key)
            RefreshRows()
        end
    end)

    -- Upgrades for your other characters (Alts.lua), account-wide.
    local alts = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
    alts:SetSize(24, 24)
    alts:SetPoint("LEFT", reset, "RIGHT", 12, 0)
    local altsLabel = alts:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    altsLabel:SetPoint("LEFT", alts, "RIGHT", 2, 0)
    altsLabel:SetText("Show upgrades for my alts")
    alts:SetScript("OnClick", function(self)
        BG:SetAltsOn(self:GetChecked() and true or false)
    end)
    alts:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Show upgrades for my alts")
        GameTooltip:AddLine("Item tooltips list your other characters the item would be an upgrade for, "
            .. "and bag arrows turn blue for items that are only an upgrade for an alt (green, for this "
            .. "character, wins). Items bound to this character are left out. Each alt is judged by its "
            .. "spec, level and gear as of its last login.", 1, 1, 1, true)
        GameTooltip:AddLine("Deleted a character? Remove it with the \"My alts...\" button.", 0.3, 0.6, 1, true)
        GameTooltip:Show()
    end)
    alts:SetScript("OnLeave", GameTooltip_Hide)

    -- Your saved characters, when each was last played, and Forget for deleted ones.
    local altsButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    altsButton:SetSize(90, 24)
    altsButton:SetPoint("BOTTOMRIGHT", -16, 14)
    altsButton:SetText("My alts...")
    altsButton:SetScript("OnClick", function(self)
        local list = BG:AltList()
        if not (MenuUtil and MenuUtil.CreateContextMenu) then
            BG:AltsCommand("")      -- no menu system: the list in chat
            return
        end
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle("Your alts (last played)")
            if #list == 0 then
                root:CreateTitle("|cff999999None yet: log in on each alt once.|r")
            end
            for _, alt in ipairs(list) do
                local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[alt.class]
                local name = (color and color.colorStr and ("|c" .. color.colorStr) or "") .. alt.name .. "|r"
                local entry = root:CreateButton(string.format("%s |cffaaaaaa%d %s, %s%s|r", name, alt.level, alt.label,
                    BG:LastPlayedText(alt.lastSeen), alt.checked and "" or ", not checked"))
                -- Which specs it's checked for: its talent spec always, others ticked here.
                entry:CreateTitle("Check gear for")
                for _, spec in ipairs(alt.specs) do
                    if spec.main then
                        entry:CreateTitle(string.format("|cffffffff%s|r |cff999999(its talents)|r", spec.label))
                    else
                        local on = spec.on
                        entry:CreateCheckbox(spec.label, function() return on end, function()
                            on = not on
                            BG:SetAltSpec(alt.key, spec.id, on)
                        end)
                    end
                end
                entry:CreateDivider()
                entry:CreateButton("|cffff4040Forget " .. alt.name .. "|r (deleted character)", function()
                    BG:ForgetAlt(alt.key)
                    return MenuResponse and MenuResponse.Close
                end)
            end
        end)
    end)
    altsButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine("My alts")
        GameTooltip:AddLine("The characters BetterGearing knows, with when each was last played. "
            .. "Point at one to tick more specs to check gear for (Protection as well as Retribution, say), "
            .. "or to Forget a deleted character.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    altsButton:SetScript("OnLeave", GameTooltip_Hide)

    window:SetScript("OnShow", function()
        alts:SetChecked(BG:AltsOn())
        RefreshRows()
    end)
end

-- A spec change from the Spec button, /bgear spec or new talent points: show it.
BG:OnChanged(function()
    if window and window:IsShown() then
        RefreshRows()
    end
end)

function BG:ToggleTuneWindow()
    local profiles = self:GetProfiles()
    if #profiles == 0 then
        local specId = self:GetSpec()
        self:Print("no profile for your spec yet (" .. tostring(specId) .. "). Available: " .. self:ListSpecs()
            .. ". Use /bgear spec <name> to force one.")
        return
    end
    if not window then
        Build()
        window:Hide()
    end
    if window:IsShown() then
        window:Hide()
        return
    end
    -- Start on the active profile; keep the previous choice if it still belongs to this spec.
    local keep = false
    for _, profile in ipairs(profiles) do
        if profile == shownProfile then
            keep = true
        end
    end
    if not keep then
        shownProfile = self:GetActiveProfile()
    end
    window:Show()
end
