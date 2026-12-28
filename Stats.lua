-- BetterGearing: read an item's stats by parsing its tooltip (enUS client text; Locale.lua
-- rewrites other clients' lines into that wording first).
-- Forever shows hit/crit/etc. as green "Equip:" percentages that GetItemStats does not
-- return, so the tooltip is the single source of truth here.
local _, BG = ...

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local cache = {}   -- [link] = info

BG:OnChanged(function()
    -- Usability (red text) depends on level and trained skills, so drop the cache on changes.
    wipe(cache)
end)

--[[ Reading tooltip lines ]]--

local scanTip
local function ScanTip()
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "BetterGearingScanTip", nil, "GameTooltipTemplate")
        scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    end
    return scanTip
end

local function IsRed(r, g, b)
    return r and r > 0.9 and g < 0.25 and b < 0.25
end

local function IsGreen(r, g, b)
    return r and r < 0.25 and g > 0.9 and b < 0.25
end

-- Tooltip line type the client gives to enchant lines, when it exposes one.
local ENCHANT_LINE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent

-- Returns a list of { text, red, green, enchant, rightText, rightRed } or nil when not available yet.
local function ReadLines(link)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
        local data = C_TooltipInfo.GetHyperlink(link)
        if not data or not data.lines then
            return nil
        end
        if TooltipUtil and TooltipUtil.SurfaceArgs then
            pcall(TooltipUtil.SurfaceArgs, data)
        end
        for _, line in ipairs(data.lines) do
            if TooltipUtil and TooltipUtil.SurfaceArgs then
                pcall(TooltipUtil.SurfaceArgs, line)
            end
            local lc, rc = line.leftColor, line.rightColor
            table.insert(lines, {
                enchant = ENCHANT_LINE ~= nil and line.type == ENCHANT_LINE,
                text = line.leftText or "",
                red = lc and IsRed(lc.r, lc.g, lc.b) or false,
                green = lc and IsGreen(lc.r, lc.g, lc.b) or false,
                rightText = line.rightText,
                rightRed = rc and IsRed(rc.r, rc.g, rc.b) or false,
            })
        end
        return lines
    end

    local tip = ScanTip()
    tip:SetOwner(WorldFrame, "ANCHOR_NONE")
    tip:ClearLines()
    tip:SetHyperlink(link)
    local count = tip:NumLines()
    if count == 0 then
        return nil
    end
    for i = 1, count do
        local left = _G["BetterGearingScanTipTextLeft" .. i]
        local right = _G["BetterGearingScanTipTextRight" .. i]
        if left then
            local r, g, b = left:GetTextColor()
            local rightText = right and right:IsShown() and right:GetText() or nil
            local rr, rg, rb
            if rightText then
                rr, rg, rb = right:GetTextColor()
            end
            table.insert(lines, {
                text = left:GetText() or "",
                red = IsRed(r, g, b) or false,
                green = IsGreen(r, g, b) or false,
                rightText = rightText,
                rightRed = rightText and IsRed(rr, rg, rb) or false,
            })
        end
    end
    return lines
end

-- The same tooltip lines for other files (GearSwap.lua reads "Unique" and fishing bonuses from them).
function BG:TooltipLines(link)
    return link and ReadLines(link)
end

--[[ Line patterns (matched against lowercased text) ]]--

local N = "([%d%.]+)"

-- White stat lines.
local PLAIN = {
    { "^%+?" .. N .. " strength$", "str" },
    { "^%+?" .. N .. " agility$", "agi" },
    { "^%+?" .. N .. " stamina$", "sta" },
    { "^%+?" .. N .. " intellect$", "int" },
    { "^%+?" .. N .. " spirit$", "spi" },
    { "^" .. N .. " armor$", "armor" },
    { "^" .. N .. " block$", "blockvalue" },
    { "^%(" .. N .. " damage per second%)$", "weapondps" },
}

-- "Equip:" lines, prefix already removed. Each entry: pattern, stat(s) in capture order.
local EQUIP = {
    { "^improves your chance to hit with all spells and attacks by " .. N .. "%%%.?$", { { "hit", "spellhit" } } },
    { "^improves your chance to hit with spells by " .. N .. "%%%.?$", { "spellhit" } },
    { "^improves your chance to hit by " .. N .. "%%%.?$", { "hit" } },
    { "^improves your chance to get a critical strike with all spells and attacks by " .. N .. "%%%.?$", { { "crit", "spellcrit" } } },
    { "^improves your chance to get a critical strike with spells by " .. N .. "%%%.?$", { "spellcrit" } },
    { "^improves your chance to get a critical strike by " .. N .. "%%%.?$", { "crit" } },
    { "^reduces chance to be dodged or parried by " .. N .. "%%%.?$", { "expertise" } },
    { "^reduces the chance for your attacks to be dodged or parried by " .. N .. "%%%.?$", { "expertise" } },
    { "^%+" .. N .. " ranged attack power%.?$", { "rap" } },
    { "^increases ranged attack power by " .. N .. "%.?$", { "rap" } },
    { "^%+" .. N .. " attack power%.?$", { "ap" } },
    { "^increases attack power by " .. N .. "%.?$", { "ap" } },
    -- Druid weapons: "+N Attack Power in Cat, Bear, and Dire Bear forms only."
    { "^%+" .. N .. " attack power in cat.- forms? only%.?$", { "feralap" } },
    { "^increases attack power by " .. N .. " in cat.- forms? only%.?$", { "feralap" } },
    { "^increases healing done by up to " .. N .. " and damage done by up to " .. N .. " for all magical spells and effects%.?$", { "heal", "spdmg" } },
    { "^increases damage and healing done by magical spells and effects by up to " .. N .. "%.?$", { { "heal", "spdmg" } } },
    { "^increases spell power by " .. N .. "%.?$", { { "heal", "spdmg" } } },
    { "^increases healing done by spells and effects by up to " .. N .. "%.?$", { "heal" } },
    { "^increases healing done by magical spells and effects by up to " .. N .. "%.?$", { "heal" } },
    { "^increases damage done by magical spells and effects by up to " .. N .. "%.?$", { "spdmg" } },
    { "^restores " .. N .. " mana per 5 sec%.?$", { "mp5" } },
    { "^restores " .. N .. " health per 5 sec%.?$", { "hp5" } },
    { "^restores " .. N .. " health every 5 sec%.?$", { "hp5" } },
    { "^increased defense %+" .. N .. "%.?$", { "defense" } },
    { "^increases your chance to dodge an attack by " .. N .. "%%%.?$", { "dodge" } },
    { "^increases your chance to parry an attack by " .. N .. "%%%.?$", { "parry" } },
    { "^increases your chance to block attacks with a shield by " .. N .. "%%%.?$", { "block" } },
    { "^increases the block value of your shield by " .. N .. "%.?$", { "blockvalue" } },
    { "^increases your attack speed and casting speed by " .. N .. "%%%.?$", { { "haste", "spellhaste" } } },
    { "^increases your attack speed by " .. N .. "%%%.?$", { "haste" } },
    { "^increases your casting speed by " .. N .. "%%%.?$", { "spellhaste" } },
}

-- Green "+N Stat" lines that are part of the item itself. Forever prints these bonus stats
-- in green; green primary stats (strength, stamina...) are enchants and are not listed here.
local GREEN = {
    { "^%+" .. N .. " spell power$", { "heal", "spdmg" } },
    { "^%+" .. N .. " healing power$", { "heal" } },
    { "^%+" .. N .. " spell damage$", { "spdmg" } },
    { "^%+" .. N .. " ranged attack power$", { "rap" } },
    { "^%+" .. N .. " attack power$", { "ap" } },
    { "^%+" .. N .. " attack power in cat.- forms? only%.?$", { "feralap" } },
    { "^%+" .. N .. " defense$", { "defense" } },
    { "^%+" .. N .. " block value$", { "blockvalue" } },
    { "^%+" .. N .. " mana per 5 sec%.?$", { "mp5" } },
    { "^%+" .. N .. " health per 5 sec%.?$", { "hp5" } },
}

local function Add(stats, stat, value)
    stats[stat] = (stats[stat] or 0) + value
end

local function ParseLine(text, stats)
    for _, entry in ipairs(PLAIN) do
        local value = text:match(entry[1])
        if value then
            Add(stats, entry[2], tonumber(value))
            return true
        end
    end
    return false
end

local function ParseGreen(text, stats)
    for _, entry in ipairs(GREEN) do
        local value = tonumber((text:match(entry[1])))
        if value then
            for _, stat in ipairs(entry[2]) do
                Add(stats, stat, value)
            end
            return true
        end
    end
    return false
end

local function ParseEquip(text, stats)
    for _, entry in ipairs(EQUIP) do
        local a, b = text:match(entry[1])
        if a then
            local captures = { a, b }
            for i, target in ipairs(entry[2]) do
                local value = tonumber(captures[i])
                if value then
                    if type(target) == "table" then
                        for _, stat in ipairs(target) do
                            Add(stats, stat, value)
                        end
                    else
                        Add(stats, target, value)
                    end
                end
            end
            return true
        end
    end
    return false
end

--[[ Effects described in words: enchant spells ("Permanently enchant bracers to increase Stamina
    by 3."), enchants on items ("+3 Stamina", "Agility +3"), and food and elixir "Use:" text ("...
    become well fed and gain 6 Stamina and Spirit for 15 min.", "Increases agility by 4 for 1 hour.").
    BG:ParseEffectText(text) -> stats table, or nil when nothing in it is scored.
    Health and mana count as the stamina (10 health) and intellect (15 mana) that would give them.
    Extra weapon damage per hit is returned as "weapondamage"; the caller turns it into DPS. ]]
local EFFECT_STATS = {
    strength = { "str" }, agility = { "agi" }, stamina = { "sta" }, intellect = { "int" }, spirit = { "spi" },
    ["all stats"] = { "str", "agi", "sta", "int", "spi" }, ["all attributes"] = { "str", "agi", "sta", "int", "spi" },
    armor = { "armor" }, ["armor value"] = { "armor" },
    ["its damage"] = { "weapondamage" },        -- scopes: "...a bow or gun that increases its damage by 2"
    ["attack power"] = { "ap" }, ["melee attack power"] = { "ap" }, ["ranged attack power"] = { "rap" },
    defense = { "defense" }, ["defense skill"] = { "defense" },
    ["spell power"] = { "heal", "spdmg" }, ["spell damage and healing"] = { "heal", "spdmg" },
    ["damage and healing done by magical spells and effects"] = { "heal", "spdmg" },
    ["healing and spell damage"] = { "heal", "spdmg" }, ["spell damage"] = { "spdmg" },
    ["damage done by spells"] = { "spdmg" }, ["healing"] = { "heal" }, ["healing spells"] = { "heal" },
    ["healing done by spells"] = { "heal" },
    ["block value"] = { "blockvalue" },
    ["mana every 5 seconds"] = { "mp5" }, ["mana per 5 sec"] = { "mp5" }, ["mana every 5 sec"] = { "mp5" },
    ["mana regeneration"] = { "mp5" },
    ["health every 5 seconds"] = { "hp5" }, ["health per 5 sec"] = { "hp5" }, ["health every 5 sec"] = { "hp5" },
    health = { "sta", scale = 0.1 }, ["maximum health"] = { "sta", scale = 0.1 },
    mana = { "int", scale = 1 / 15 }, ["maximum mana"] = { "int", scale = 1 / 15 },
}

local function AddWords(stats, words, value)
    words = strtrim(words):gsub("^your ", ""):gsub("^the player's ", ""):gsub("^the ", ""):gsub("^your ", "")
    local found = false
    -- "Stamina and Spirit", "Strength, Agility and Stamina"
    for word in (words:gsub(",? and ", ",")):gmatch("[^,]+") do
        word = strtrim(word)
        -- "the Attack Power value by 4" (Forever's Forceful and Mystic kits): the stat without "value".
        local targets = EFFECT_STATS[word] or EFFECT_STATS[(word:gsub(" value$", ""))]
        if targets then
            for _, stat in ipairs(targets) do
                Add(stats, stat, value * (targets.scale or 1))
            end
            found = true
        end
    end
    return found
end

--[[ The enchant line on a worn item can hold several bonuses, each with its own number:
    "Enchanted: Stamina +3 and Armor +24" (Heavy Armor Kit), "+3 Stamina and +24 Armor".
    Returns them apart, or nil when the sentence isn't such a list ("+6 Stamina and Spirit"). ]]
local function SplitBonuses(sentence)
    local parts = {}
    for part in (sentence:gsub(",? and ", ","):gsub("[/&]", ",")):gmatch("[^,]+") do
        part = strtrim(part)
        if not (part:find("^%+[%d%.]+ %D+$") or part:find("^%D+ %+[%d%.]+$")) then
            return nil
        end
        parts[#parts + 1] = part
    end
    return #parts > 1 and parts or nil
end

function BG:ParseEffectText(text)
    if not text or text == "" then
        return nil
    end
    local stats, found = {}, false
    local lower = text:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(",(%d)", "%1"):gsub("\n", " ")
    lower = strtrim(lower):gsub("%.$", "")
    local sentences = {}
    for sentence in (lower .. ". "):gmatch("(.-)%.%s") do
        sentence = strtrim(sentence):gsub("^use: ", ""):gsub("^equip: ", ""):gsub("^enchanted: ", "")
        for _, part in ipairs(SplitBonuses(sentence:match("%((%+[%d%.]+ [^)]+)%)") or sentence) or { sentence }) do
            sentences[#sentences + 1] = part
        end
    end
    for _, sentence in ipairs(sentences) do
        -- Armor kits: "increase the armor value of an item worn on the chest, legs, hands or feet by 8"
        sentence = sentence:gsub(" of an item worn on [%a, ]- by ", " by ")
        -- An enchant line with a name: "Reinforced (+8 Armor)"
        sentence = sentence:match("%((%+[%d%.]+ [^)]+)%)") or sentence
        sentence = sentence:gsub(" for %d+ [%a ]+$", ""):gsub(" for 1 hour$", "")
        local value, words
        -- "...to do 2 additional points of damage", "+2 weapon damage"
        value = sentence:match("(%d+) additional points? of damage") or sentence:match("^%+(%d+) weapon damage$")
            or sentence:match("^%+(%d+) damage$")
        if value then
            Add(stats, "weapondamage", tonumber(value))
            found = true
        else
            -- "increase stamina by 3", "increases your agility by 4", "improves ... by up to 30",
            -- "increasing spell damage and healing by up to 25 and stamina by 15"
            local rest = sentence:match("increas%a* (.+)$") or sentence:match("improves? (.+)$")
            local matched = false
            if rest then
                rest = rest:gsub(" by up to ", " by ")
                for clause, amount in rest:gmatch("(.-) by ([%d%.]+)") do
                    clause = clause:gsub("^,? ?and ", "")
                    if AddWords(stats, clause, tonumber(amount)) then
                        matched = true
                    end
                end
            end
            if matched then
                found = true
            else
                -- "adds 6 spell power to an item worn on...", "gain 6 stamina and spirit",
                -- "give +5 health", "+3 agility", "agility +3"
                value, words = sentence:match("adds? %+?([%d%.]+) (.-) to ")
                if not value then
                    value, words = sentence:match("adds? %+?([%d%.]+) (.+)$")
                end
                if not value then
                    value, words = sentence:match("gains? %+?([%d%.]+) (.+)$")
                end
                if not value then
                    value, words = sentence:match("gives? %+?([%d%.]+) additional (.+)$")
                end
                if not value then
                    value, words = sentence:match("gives? %+?([%d%.]+) (.+)$")
                end
                if not value then
                    value, words = sentence:match("^%+([%d%.]+) (.+)$")
                end
                if not value then
                    words, value = sentence:match("^(.-) %+([%d%.]+)$")
                end
                if value and AddWords(stats, words, tonumber(value)) then
                    found = true
                end
            end
        end
    end
    return found and stats or nil
end

-- Weapon skills each class can learn (item subclass id -> classes). Era rules plus Forever's
-- additions (rogue one-handed axes, shaman two-handed axes and maces), as listed by WhatsTraining.
local function Classes(list)
    local set = {}
    for classFile in list:gmatch("%u+") do
        set[classFile] = true
    end
    return set
end
local TRAINABLE_WEAPONS = {
    [0] = Classes("WARRIOR PALADIN HUNTER SHAMAN ROGUE"),                           -- one-handed axes
    [1] = Classes("WARRIOR PALADIN HUNTER SHAMAN"),                                 -- two-handed axes
    [2] = Classes("WARRIOR HUNTER ROGUE"),                                          -- bows
    [3] = Classes("WARRIOR HUNTER ROGUE"),                                          -- guns
    [4] = Classes("WARRIOR PALADIN ROGUE PRIEST SHAMAN DRUID"),                     -- one-handed maces
    [5] = Classes("WARRIOR PALADIN SHAMAN DRUID"),                                  -- two-handed maces
    [6] = Classes("WARRIOR PALADIN HUNTER DRUID"),                                  -- polearms
    [7] = Classes("WARRIOR PALADIN HUNTER ROGUE MAGE WARLOCK"),                     -- one-handed swords
    [8] = Classes("WARRIOR PALADIN HUNTER"),                                        -- two-handed swords
    [10] = Classes("WARRIOR HUNTER PRIEST SHAMAN DRUID WARLOCK MAGE"),              -- staves
    [13] = Classes("WARRIOR HUNTER ROGUE SHAMAN DRUID"),                            -- fist weapons
    [15] = Classes("WARRIOR HUNTER ROGUE PRIEST SHAMAN DRUID WARLOCK MAGE"),        -- daggers
    [16] = Classes("WARRIOR HUNTER ROGUE"),                                         -- thrown
    [18] = Classes("WARRIOR HUNTER ROGUE"),                                         -- crossbows
}
-- Armor type learned at level 40 (armor subclass id: 3 = mail, 4 = plate).
local ARMOR_AT_40 = { HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }

-- Best armor each class can wear (armor subclass: 1 cloth, 2 leather, 3 mail, 4 plate).
local ARMOR_MAX = { MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }
local SHIELD_CLASSES = Classes("WARRIOR PALADIN SHAMAN")
local RELIC_CLASS = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }     -- libram, idol, totem
local WAND_CLASSES = Classes("MAGE PRIEST WARLOCK")

--[[ BG:UsableBy(info, classFile) -> usable, levelNeeded
    Whether a character of another class could use the item. Used for previews, where the red
    tooltip text (which describes the logged-in character) says nothing about the target.
    Weapon skills a trainer can teach count as usable.
]]
function BG:UsableBy(info, classFile)
    local needed = info.reqLevel or 0
    if info.classes then
        local localized = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile] or classFile
        if not info.classes[localized:lower()] then
            return false
        end
    end
    local sub = info.subclassID
    if info.classID == 4 and sub then
        local best = ARMOR_MAX[classFile] or 1
        if sub >= 1 and sub <= 4 then
            if sub > best then
                return false
            end
            if sub >= 3 and sub == best then
                needed = math.max(needed, 40)       -- mail / plate is learned at 40
            end
        elseif sub == 6 and not SHIELD_CLASSES[classFile] then
            return false
        elseif RELIC_CLASS[sub] and RELIC_CLASS[sub] ~= classFile then
            return false
        end
    elseif info.classID == 2 and sub then
        local allowed = TRAINABLE_WEAPONS[sub] or (sub == 19 and WAND_CLASSES)
        if allowed and not allowed[classFile] then
            return false
        end
    end
    return true, needed
end

-- Tooltip lines with numbers that aren't stats (English wording, after BG:EnglishLine).
local NOT_STAT_LINES = {
    "^requires", "^durability", "^sell price", "^item level", "^%(%d+%) set", "^[%d%.]+ %- [%d%.]+",
    "^[%d%.]+ damage", "^%+ ?[%d%.]+ ?%- ?[%d%.]+", "^speed", "^%d+ charges?", "^duration",
    "^cooldown", "^%d+ slot", "^%d+ emplacements?", "^charges?", "^dur[ée]e",
}
local function NotAStat(lower)
    for _, pattern in ipairs(NOT_STAT_LINES) do
        if lower:find(pattern) then
            return true
        end
    end
    return false
end

--[[ Profession tools are weapons with weapon damage, so they could score as an upgrade over a weak
    weapon, but nobody fights with a pickaxe. Items marked info.tool are never judged as upgrades
    (BG:Compare); the fishing gear swap still uses fishing poles. ]]
local TOOLS = {
    [2901] = true,      -- Mining Pick
    [5956] = true,      -- Blacksmith Hammer
    [7005] = true,      -- Skinning Knife
    [6219] = true,      -- Arclight Spanner
}
local FISHING_POLE_CLASS, FISHING_POLE_SUBCLASS = 2, 20

local RANGED_LOC = {
    INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true,
}

-- The "Use:" text of an item (food, elixirs), "" when it has none, nil while not loaded yet.
local useTexts = {}
function BG:ItemUseText(link)
    if useTexts[link] then
        return useTexts[link]
    end
    local lines = ReadLines(link)
    if not lines or #lines == 0 then
        return nil
    end
    local parts = {}
    for _, line in ipairs(lines) do
        local text = strtrim(line.text or "")
        if BG:EnglishLine(text:lower()):find("^use: ") then
            parts[#parts + 1] = text
        end
    end
    useTexts[link] = table.concat(parts, " ")
    return useTexts[link]
end

--[[ Public: BG:GetItem(link)
    Returns nil while the item is not cached by the client yet, otherwise:
    { link, name, equipLoc, minLevel, stats = {..}, unusable = bool, unparsed = {..} }
]]
function BG:GetItem(link)
    if not link then
        return nil
    end
    local cached = cache[link]
    if cached then
        return cached
    end

    local name, _, _, _, minLevel, _, _, _, equipLoc, _, _, classID, subclassID = GetItemInfo(link)
    if not name then
        return nil
    end
    local info = {
        link = link, name = name, equipLoc = equipLoc, stats = {}, unparsed = {}, unread = {},
        minLevel = minLevel or 0,       -- for the logged-in character (raised for mail/plate before 40)
        reqLevel = minLevel or 0,       -- as printed on the item
        classID = classID, subclassID = subclassID,
        tool = TOOLS[tonumber(tostring(link):match("item:(%d+)")) or 0]
            or (classID == FISHING_POLE_CLASS and subclassID == FISHING_POLE_SUBCLASS) or nil,
    }
    if not equipLoc or equipLoc == "" or equipLoc == "INVTYPE_BAG" or equipLoc == "INVTYPE_AMMO"
        or equipLoc == "INVTYPE_QUIVER" or equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_TABARD"
        or equipLoc == "INVTYPE_NON_EQUIP_IGNORE" then
        info.notGear = true
        cache[link] = info
        return info
    end

    local lines = ReadLines(link)
    if not lines then
        return nil
    end

    local stats = info.stats
    local hardRed, typeRed = false, false
    for index, line in ipairs(lines) do
        local text = BG:LocalNumbers((line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):gsub(",", "")
        -- Non-English clients: the line in the English wording the patterns below expect.
        local lower = BG:EnglishLine(strtrim(text):lower())
        local speed = BG:EnglishLine(BG:LocalNumbers(tostring(line.rightText or "")):lower()):match("^speed ([%d%.]+)")
        if speed then
            info.speed = tonumber(speed)        -- weapon swing time, for weapon damage enchants
        end

        -- Red text = the character cannot use this (class, proficiency, profession...).
        -- Level and durability are handled separately.
        if index > 1 and not lower:find("^requires level") and not lower:find("^durability") then
            if line.rightRed then
                -- Weapon or armor type the character is not proficient with. The slot name
                -- on the left ("Two-Hand") turns red with it, so check this side first.
                typeRed = true
            elseif line.red then
                hardRed = true      -- class restriction, profession, reputation...
            end
        end

        local classList = lower:match("^classes: (.+)$")
        if classList then
            info.classes = {}
            for className in classList:gmatch("[^,]+") do
                info.classes[strtrim(className)] = true
            end
        elseif lower:find("^equip: ") then
            local body = lower:gsub("^equip: ", "")
            if not ParseEquip(body, stats) then
                -- Spell damage for a single school ("Arcane spells and effects").
                local school, value = body:match("^increases damage done by (%a+) spells and effects by up to ([%d%.]+)%.?$")
                if school and tonumber(value) then
                    Add(stats, "school:" .. school, tonumber(value))
                else
                    table.insert(info.unparsed, text)
                end
            end
        elseif lower:find("^set: ") or lower:find("^use: ") or lower:find("^chance on hit: ") or lower:find("^%(%d+%) set") then -- luacheck: ignore 542
            -- not scored
        elseif line.enchant then
            -- Enchants are not scored with the item, so an enchanted equipped item is compared
            -- fairly against an unenchanted drop. Their text is kept for the enchants list.
            info.enchantText = info.enchantText and (info.enchantText .. ", " .. text) or text
        elseif line.green and lower:find("^%+") then
            -- Green "+N Stat" is either one of the item's own bonus stats (spell power...)
            -- or an enchant; anything not recognised as the former is kept as the enchant.
            if not ParseGreen(lower, stats) then
                info.enchantText = info.enchantText and (info.enchantText .. ", " .. text) or text
            end
        elseif not ParseLine(lower, stats) then
            -- Random-suffix items: "+12 Arcane Spell Damage".
            local value, school = lower:match("^%+?([%d%.]+) (%a+) spell damage$")
            if school and tonumber(value) then
                Add(stats, "school:" .. school, tonumber(value))
            elseif index > 1 and lower:find("%d") and not NotAStat(lower) then
                -- A line with a number that wasn't read: listed by /bgear unread.
                table.insert(info.unread, text)
            end
        end
    end

    if hardRed then
        info.unusable = true
    elseif typeRed then
        local _, classFile = UnitClass("player")
        local level = UnitLevel("player") or 1
        if classID == 2 and TRAINABLE_WEAPONS[subclassID] and TRAINABLE_WEAPONS[subclassID][classFile] then
            info.needsTraining = true           -- a weapon master can teach this
        elseif classID == 4 and ARMOR_AT_40[classFile] == subclassID then
            if level < 40 then
                info.minLevel = math.max(info.minLevel, 40)
            else
                info.needsTraining = true       -- class trainer teaches it at 40
            end
        else
            info.unusable = true
        end
    end

    -- Weapon damage per second goes to the melee or ranged stat depending on the slot.
    if stats.weapondps then
        if RANGED_LOC[equipLoc] then
            stats.rdps = stats.weapondps
        else
            stats.dps = stats.weapondps
        end
        stats.weapondps = nil
    end

    cache[link] = info
    return info
end
