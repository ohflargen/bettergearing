-- BetterGearing: read tooltips from non-English clients.
-- Stats.lua matches English tooltip text. On a French client each lowercased tooltip line is
-- first rewritten into the English wording Stats.lua knows, so the parsers stay the same.
-- The French wording is partly confirmed from a frFR player's screenshots (2026-12-10) and partly
-- guessed from standard frFR WoW text; /bgear unread lists what still isn't read.
local _, BG = ...

local LOCALE = GetLocale and GetLocale() or "enUS"
BG.LOCALE = LOCALE

local N = "([%d%.]+)"

-- Accented capitals stay capitals after string.lower (it only knows ASCII), so fold the ones
-- that start French tooltip lines, and turn typographic apostrophes and non-breaking spaces
-- into plain ones.
local FOLD = {
    ["\195\137"] = "\195\169",      -- É -> é
    ["\195\136"] = "\195\168",      -- È -> è
    ["\195\138"] = "\195\170",      -- Ê -> ê
    ["\195\128"] = "\195\160",      -- À -> à
    ["\195\135"] = "\195\167",      -- Ç -> ç
    ["\195\148"] = "\195\180",      -- Ô -> ô
    ["\195\142"] = "\195\174",      -- Î -> î
}
local function Fold(text)
    text = text:gsub("\195[\128-\159]", FOLD)
    text = text:gsub("\226\128\153", "'"):gsub("\226\128\175", " "):gsub("\194\160", " ")
    return (text:gsub("%s+", " "))
end

--[[ Numbers: French writes "1,5" for 1.5 and may group thousands with a (non-breaking) space.
    Called on the raw line before Stats.lua strips English thousands commas. ]]
function BG:LocalNumbers(text)
    if LOCALE ~= "frFR" or not text then
        return text
    end
    text = text:gsub("(%d)\194\160(%d%d%d)", "%1%2"):gsub("(%d)\226\128\175(%d%d%d)", "%1%2")
    return (text:gsub("(%d),(%d)", "%1.%2"))
end

--[[ French ]]--

local PRIMARY_FR = {
    force = "strength", ["agilité"] = "agility", endurance = "stamina",
    intelligence = "intellect", esprit = "spirit",
}

local SCHOOLS_FR = {
    arcanes = "arcane", arcane = "arcane", feu = "fire", givre = "frost", nature = "nature",
    ombre = "shadow", ["sacré"] = "holy",
}

-- Green "+N <stat>" bonus lines (Forever) and their English wording.
local GREEN_FR = {
    { "^%+" .. N .. " puissance des sorts$", "+%s spell power" },
    { "^%+" .. N .. " puissance de soins?$", "+%s healing power" },
    { "^%+" .. N .. " soins$", "+%s healing power" },
    { "^%+" .. N .. " dégâts des sorts$", "+%s spell damage" },
    { "^%+" .. N .. " puissance d'attaque à distance$", "+%s ranged attack power" },
    { "^%+" .. N .. " puissance d'attaque en forme.*$", "+%s attack power in cat form only" },
    { "^%+" .. N .. " puissance d'attaque$", "+%s attack power" },
    { "^%+" .. N .. " défense$", "+%s defense" },
    { "^%+" .. N .. " valeur de blocage$", "+%s block value" },
    { "^%+" .. N .. " mana toutes les 5 sec.*$", "+%s mana per 5 sec" },
    { "^%+" .. N .. " mana par 5 sec.*$", "+%s mana per 5 sec" },
    { "^%+" .. N .. " points? de vie toutes les 5 sec.*$", "+%s health per 5 sec" },
    { "^%+" .. N .. " vie toutes les 5 sec.*$", "+%s health per 5 sec" },
}

local function Has(text, ...)
    for i = 1, select("#", ...) do
        if not text:find((select(i, ...)), 1, true) then
            return false
        end
    end
    return true
end

local function School(body)
    for word, english in pairs(SCHOOLS_FR) do
        if body:find("%f[%a\128-\255]" .. word .. "%f[^%a\128-\255]") then
            return english
        end
    end
end

--[[ An "Équipé :" sentence (prefix removed) as the English sentence Stats.lua's EQUIP list
    matches, or nil when it isn't recognised. Matched on key words rather than whole sentences,
    because Forever's own percentage lines ("Équiper : augmente vos chances de bloquer les
    attaques avec un bouclier de 1.0%.") don't always follow Blizzard's wording. ]]
local function EquipFR(body)
    local pct = body:match(N .. " ?%%")
    if pct then
        local spells = Has(body, "sort")
        local attacks = Has(body, "attaque")
        local both = spells and attacks
        if Has(body, "esquiv") and Has(body, "paré") then
            return "reduces the chance for your attacks to be dodged or parried by " .. pct .. "%"
        elseif Has(body, "critique") then
            if both then
                return "improves your chance to get a critical strike with all spells and attacks by " .. pct .. "%"
            end
            return "improves your chance to get a critical strike" .. (spells and " with spells" or "") .. " by " .. pct .. "%"
        elseif Has(body, "toucher") then
            if both then
                return "improves your chance to hit with all spells and attacks by " .. pct .. "%"
            end
            return "improves your chance to hit" .. (spells and " with spells" or "") .. " by " .. pct .. "%"
        elseif Has(body, "esquiver") then
            return "increases your chance to dodge an attack by " .. pct .. "%"
        elseif Has(body, "parer") then
            return "increases your chance to parry an attack by " .. pct .. "%"
        elseif Has(body, "bloquer") then
            return "increases your chance to block attacks with a shield by " .. pct .. "%"
        elseif Has(body, "vitesse") then
            local melee = Has(body, "attaque")
            local cast = Has(body, "incantation")
            if melee and cast then
                return "increases your attack speed and casting speed by " .. pct .. "%"
            elseif cast then
                return "increases your casting speed by " .. pct .. "%"
            end
            return "increases your attack speed by " .. pct .. "%"
        end
        return nil
    end

    local numbers = {}
    for number in body:gmatch(N) do
        numbers[#numbers + 1] = number
    end
    local first = numbers[1]
    if not first then
        return nil
    end
    if Has(body, "pêche") then
        return "increased fishing +" .. first
    elseif Has(body, "puissance d'attaque") then
        if Has(body, "félin") or Has(body, "ours") then
            return "increases attack power by " .. first .. " in cat forms only"
        elseif Has(body, "distance") then
            return "increases ranged attack power by " .. first
        end
        return "increases attack power by " .. first
    elseif Has(body, "valeur de blocage") then
        return "increases the block value of your shield by " .. first
    elseif Has(body, "défense") then
        return "increased defense +" .. first
    elseif Has(body, "mana") and Has(body, "5 sec") then
        return "restores " .. first .. " mana per 5 sec"
    elseif Has(body, "vie") and Has(body, "5 sec") then
        return "restores " .. first .. " health per 5 sec"
    elseif Has(body, "puissance des sorts") then
        return "increases spell power by " .. first
    elseif Has(body, "soins") and Has(body, "dégâts") then
        if numbers[2] and numbers[2] ~= first then
            -- "...les soins de 22 au maximum et les dégâts de 8 au maximum..."
            local heal, damage = first, numbers[2]
            if body:find("dégâts") < body:find("soins") then
                heal, damage = damage, heal
            end
            return "increases healing done by up to " .. heal .. " and damage done by up to " .. damage
                .. " for all magical spells and effects"
        end
        return "increases damage and healing done by magical spells and effects by up to " .. first
    elseif Has(body, "soins") then
        return "increases healing done by spells and effects by up to " .. first
    elseif Has(body, "dégâts") and Has(body, "sort") then
        local school = School(body)
        if school then
            return "increases damage done by " .. school .. " spells and effects by up to " .. first
        end
        return "increases damage done by magical spells and effects by up to " .. first
    end
    return nil
end

-- Lines that only need their French words swapped: pattern, English replacement.
local LINES_FR = {
    { "^armure ?: ?" .. N .. "$", "%1 armor" },
    { "^" .. N .. " armure$", "%1 armor" },
    { "^" .. N .. " bloquer$", "%1 block" },
    { "^" .. N .. " blocage$", "%1 block" },
    { "^bloquer ?: ?" .. N .. "$", "%1 block" },
    { "^%(" .. N .. " dégâts par seconde%)$", "(%1 damage per second)" },
    { "^niveau " .. N .. " requis", "requires level %1" },
    { "^niveau requis ?:? ?" .. N, "requires level %1" },
    { "^niveau d'objet ?:? ?" .. N, "item level %1" },
    { "^durabilité", "durability" },
    { "^prix de vente", "sell price" },
    { "^nécessite ", "requires " },
    { "^vitesse " .. N .. "$", "speed %1" },
    { "^classes ?: ?", "classes: " },
    { "^%((%d+)%) ensemble", "(%1) set" },
    { "^ensemble ?: ?", "set: " },
    { "^utiliser ?: ?", "use: " },
    { "^chances? quand vous touchez ?: ?", "chance on hit: " },
}

--[[ BG:TranslateFrench(lower) -> the line in English wording when it is recognised, else the
    (folded) French line. Always available so the offline tests can call it. ]]
function BG:TranslateFrench(lower)
    lower = strtrim(Fold(lower))

    -- "Équipé :" (Blizzard) and "Équiper :" (Forever's own lines).
    local body = lower:match("^équipée? ?: ?(.+)$") or lower:match("^équiper ?: ?(.+)$")
    if body then
        body = strtrim(body):gsub("%.$", "")
        local english = EquipFR(body)
        return "equip: " .. (english or body)
    end

    -- "+8 Endurance"
    local value, word = lower:match("^(%+?[%d%.]+) (.+)$")
    if value and PRIMARY_FR[word] then
        return value .. " " .. PRIMARY_FR[word]
    end
    for _, entry in ipairs(GREEN_FR) do
        local number = lower:match(entry[1])
        if number then
            return entry[2]:format(number)
        end
    end
    -- Random-suffix spell damage: "+12 dégâts des sorts de feu"
    local amount, rest = lower:match("^%+?" .. N .. " dégâts des sorts (.+)$")
    local school = rest and School(rest)
    if school then
        return "+" .. amount .. " " .. school .. " spell damage"
    end

    for _, entry in ipairs(LINES_FR) do
        local english, count = lower:gsub(entry[1], entry[2], 1)
        if count > 0 then
            return english
        end
    end
    return lower
end

--[[ BG:EnglishLine(lower) -> a lowercased tooltip line in the English wording Stats.lua reads.
    Unchanged on English clients. ]]
function BG:EnglishLine(lower)
    if LOCALE == "frFR" and lower then
        return self:TranslateFrench(lower)
    end
    return lower
end

--[[ /bgear unread: tooltip lines on worn and carried gear that weren't read, in a box the
    player can copy from, so missing wording can be reported and added. ]]

local copyFrame
local function ShowCopyText(title, text)
    if not copyFrame then
        local frame = CreateFrame("Frame", "BetterGearingCopyFrame", UIParent, "BasicFrameTemplateWithInset")
        frame:SetSize(560, 400)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.title:SetPoint("TOP", 0, -5)
        local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -30)
        scroll:SetPoint("BOTTOMRIGHT", -32, 12)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontNormal)
        box:SetWidth(500)
        box:SetScript("OnEscapePressed", function() frame:Hide() end)
        scroll:SetScrollChild(box)
        frame.box = box
        tinsert(UISpecialFrames, "BetterGearingCopyFrame")
        copyFrame = frame
    end
    copyFrame.title:SetText(title)
    copyFrame.box:SetText(text)
    copyFrame:Show()
    copyFrame.box:SetFocus()
    copyFrame.box:HighlightText()
end

function BG:ShowUnread()
    local GetLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
    local NumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local links = {}
    for slot = 1, 19 do
        links[#links + 1] = GetInventoryItemLink("player", slot)
    end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, NumSlots(bag) or 0 do
            links[#links + 1] = GetLink(bag, slot)
        end
    end

    local out, seen, items, pending = {}, {}, 0, 0
    for _, link in ipairs(links) do
        local info = self:GetItem(link)
        if info == nil then
            pending = pending + 1
        elseif not info.notGear then
            items = items + 1
            local lines = {}
            for _, list in ipairs({ info.unparsed, info.unread or {} }) do
                for _, line in ipairs(list) do
                    if not seen[line] then
                        seen[line] = true
                        lines[#lines + 1] = "    " .. line
                    end
                end
            end
            if #lines > 0 then
                out[#out + 1] = (info.name or "?") .. ":"
                for _, line in ipairs(lines) do
                    out[#out + 1] = line
                end
            end
        end
    end

    local header = ("BetterGearing %s, client %s, %d items checked%s."):format(
        C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("BetterGearing", "Version") or "?",
        LOCALE, items, pending > 0 and (", " .. pending .. " not loaded yet (run it again)") or "")
    if #out == 0 then
        out[1] = "Every stat line was read."
    end
    ShowCopyText("BetterGearing: lines not read (Ctrl+C to copy)", header .. "\n\n" .. table.concat(out, "\n"))
end
