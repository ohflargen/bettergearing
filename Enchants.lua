-- BetterGearing: scoring enchants, food and elixirs for a character, for the BetterGearing window.
--   Enchants: an enchant spell's description ("Permanently enchant bracers to increase Stamina by 3")
--   is scored against the enchant already on the item worn in that slot, with the same weights.
--   Food and elixirs: the buff in the item's "Use:" text is scored on its own (nothing is replaced).
-- Candidates come from Recipes.lua (BG:EnchantCandidates, BG:ConsumableCandidates); both evaluators
-- plug into BG:ScanItems (Sources.lua), which retries while spell or item data is loading.
local _, BG = ...

local LOOKAHEAD_LEVELS = 5          -- same as gear: consumables usable now or within 5 levels
local DEFAULT_SPEED = 2.6           -- swing time assumed for a weapon whose speed is unknown

--[[ Spells ]]

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(id)
    end
    return GetSpellInfo and (GetSpellInfo(id)) or nil
end

function BG:SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(id)
    end
    return GetSpellInfo and select(3, GetSpellInfo(id)) or nil
end

function BG:SpellLink(id)
    if C_Spell and C_Spell.GetSpellLink then
        return C_Spell.GetSpellLink(id)
    end
    return GetSpellLink and GetSpellLink(id) or nil
end

local function SpellDescription(id)
    if C_Spell and C_Spell.GetSpellDescription then
        return C_Spell.GetSpellDescription(id)
    end
    return GetSpellDescription and GetSpellDescription(id) or nil
end

local function RequestSpell(id)
    if C_Spell and C_Spell.RequestLoadSpellData then
        pcall(C_Spell.RequestLoadSpellData, id)
    end
end

--[[ Which slot an enchant goes on, from its name: "Enchant Bracer - Minor Stamina".
    fits(item) says whether the item worn there can take it. ]]
local function Any()
    return true
end

local function IsShield(item)
    return item.classID == 4 and item.subclassID == 6
end

local function IsTwoHand(item)
    return item.equipLoc == "INVTYPE_2HWEAPON"
end

local MELEE = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true }
local function IsMeleeWeapon(item)
    return MELEE[item.equipLoc] == true
end

local ENCHANT_SLOTS = {
    bracer = { slots = { 9 }, label = "Wrist", fits = Any },
    bracers = { slots = { 9 }, label = "Wrist", fits = Any },
    chest = { slots = { 5 }, label = "Chest", fits = Any },
    cloak = { slots = { 15 }, label = "Back", fits = Any },
    boots = { slots = { 8 }, label = "Feet", fits = Any },
    gloves = { slots = { 10 }, label = "Hands", fits = Any },
    head = { slots = { 1 }, label = "Head", fits = Any },
    legs = { slots = { 7 }, label = "Legs", fits = Any },
    shoulder = { slots = { 3 }, label = "Shoulder", fits = Any },
    shield = { slots = { 17 }, label = "Shield", fits = IsShield },
    ["2h weapon"] = { slots = { 16 }, label = "Two-Hand Weapon", fits = IsTwoHand },
    ["two-handed weapon"] = { slots = { 16 }, label = "Two-Hand Weapon", fits = IsTwoHand },
    weapon = { slots = { 16, 17 }, label = "Weapon", fits = IsMeleeWeapon },
}

-- Returns the slot entry and the enchant's short name ("Minor Stamina"), or nil.
local function EnchantKind(name)
    local what, short = (name or ""):match("^Enchant (.-) %- (.+)$")
    if not what then
        return nil
    end
    return ENCHANT_SLOTS[what:lower()], short
end

-- Stats with extra weapon damage per hit turned into damage per second for that weapon.
local function WithDps(stats, item)
    local result = {}
    for stat, value in pairs(stats) do
        result[stat] = value
    end
    if result.weapondamage then
        result.dps = (result.dps or 0) + result.weapondamage / (item and item.speed or DEFAULT_SPEED)
        result.weapondamage = nil
    end
    return result
end

-- Short "+3 Agi, +6 Sta" text for a stats table.
function BG:DescribeStats(stats)
    local stat_names = {}
    for stat in pairs(stats or {}) do
        stat_names[#stat_names + 1] = stat
    end
    table.sort(stat_names)
    local parts = {}
    for _, stat in ipairs(stat_names) do
        local value = stats[stat]
        local number = (value == math.floor(value)) and tostring(value) or string.format("%.1f", value)
        local short = self.STAT_SHORT and self.STAT_SHORT[stat] or stat
        parts[#parts + 1] = "+" .. number .. (short:sub(1, 1) == "%" and "" or " ") .. short
    end
    return table.concat(parts, ", ")
end

-- First profile for which gain is worth showing: returns delta, profile, other.
local function BestGain(profiles, Gain)
    for index, profile in ipairs(profiles) do
        local delta = Gain(profile)
        if delta and delta > 0.1 then
            return delta, profile, index > 1
        end
    end
end

--[[ BG:EvaluateEnchant(candidate, who, profiles)
    "pending" while data loads, nil when it is no improvement for any slot they wear, else
    { delta, profile, other, spell, name, slotLabel, currentText, effect }. ]]
function BG:EvaluateEnchant(candidate, who, profiles)
    local spell = candidate.spell
    local name = SpellName(spell)
    local description = SpellDescription(spell)
    if not name or not description or description == "" then
        RequestSpell(spell)
        return "pending"
    end
    local kind, short = EnchantKind(name)
    local stats = kind and self:ParseEffectText(description)
    if not stats then
        return nil
    end
    local best
    for _, slot in ipairs(kind.slots) do
        local link = who.Link(slot)
        if link then
            local item = self:GetItem(link)
            if not item then
                return "pending"
            end
            if not item.notGear and kind.fits(item) then
                local new = WithDps(stats, item)
                local current = WithDps(self:ParseEffectText(item.enchantText) or {}, item)
                local delta, profile, other = BestGain(profiles, function(p)
                    return self:Score({ stats = new }, p) - self:Score({ stats = current }, p)
                end)
                if delta and (not best or (best.other and not other) or (best.other == other and delta > best.delta)) then
                    best = {
                        delta = delta, profile = profile, other = other, spell = spell, name = short,
                        slotLabel = kind.label, currentText = item.enchantText, effect = self:DescribeStats(new),
                    }
                end
            end
        end
    end
    return best
end

--[[ BG:EvaluateConsumable(candidate, who, profiles)
    "pending" while the item loads, nil when its buff is worth nothing to them or it is more than
    5 levels away, else { delta, level, profile, other, link, effect }. ]]
function BG:EvaluateConsumable(candidate, who, profiles)
    local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, _, _, minLevel = GetInfo(candidate.id)
    if not name then
        if C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, candidate.id)
        end
        return "pending"
    end
    local level = who.level or 1
    if (minLevel or 0) > level + LOOKAHEAD_LEVELS then
        return nil
    end
    local text = self:ItemUseText(link)
    if text == nil then
        return "pending"
    end
    local stats = self:ParseEffectText(text)
    if not stats then
        return nil
    end
    stats = WithDps(stats, nil)
    local delta, profile, other = BestGain(profiles, function(p)
        return self:Score({ stats = stats }, p)
    end)
    if not delta then
        return nil
    end
    return {
        delta = delta, profile = profile, other = other, link = link,
        level = (minLevel or 0) > level and minLevel or nil, effect = self:DescribeStats(stats),
    }
end
