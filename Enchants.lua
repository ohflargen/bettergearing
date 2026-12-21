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

local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }
local BOW_GUN = { [2] = true, [3] = true, [18] = true }     -- bows, guns, crossbows (not wands)
local function IsBowOrGun(item)
    return item.classID == 2 and BOW_GUN[item.subclassID] == true
end

-- Stats with extra weapon damage per hit turned into damage per second for that weapon (ranged
-- damage for a bow or gun).
local function WithDps(stats, item)
    local result = {}
    for stat, value in pairs(stats) do
        result[stat] = value
    end
    if result.weapondamage then
        local stat = item and RANGED[item.equipLoc] and "rdps" or "dps"
        result[stat] = (result[stat] or 0) + result.weapondamage / (item and item.speed or DEFAULT_SPEED)
        result.weapondamage = nil
    end
    return result
end

--[[ Items from other professions that permanently improve a worn item (armor kits, scopes,
    spellthreads...): which slots they go on, read from their "Use:" text. ]]
local ITEM_SLOT_WORDS = {
    { "chest", 5, "Chest" }, { "legs?", 7, "Legs" }, { "pants", 7, "Legs" }, { "leggings", 7, "Legs" },
    { "hands", 10, "Hands" }, { "gloves", 10, "Hands" }, { "feet", 8, "Feet" }, { "boots", 8, "Feet" },
    { "shoulders?", 3, "Shoulder" }, { "head", 1, "Head" }, { "helm", 1, "Head" },
    { "wrists?", 9, "Wrist" }, { "bracers?", 9, "Wrist" }, { "cloak", 15, "Back" },
    { "shield", 17, "Shield", IsShield },
    { "bow", 18, "Ranged", IsBowOrGun }, { "gun", 18, "Ranged", IsBowOrGun }, { "crossbow", 18, "Ranged", IsBowOrGun },
    { "two%-handed", 16, "Two-Hand Weapon", IsTwoHand }, { "weapon", 16, "Weapon", IsMeleeWeapon },
}

local function ItemTargets(lower)
    local targets, used = {}, {}
    for _, word in ipairs(ITEM_SLOT_WORDS) do
        if not used[word[2]] and lower:find("%f[%a]" .. word[1] .. "%f[%A]") then
            used[word[2]] = true
            targets[#targets + 1] = { slot = word[2], label = word[3], fits = word[4] or Any }
        end
    end
    return targets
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

--[[ The slots an enchant would improve: scored against the enchant already on the item worn
    there. targets = { { slot, label, fits }, ... }. Returns "pending", nil, or the best one as
    { delta, profile, other, slotLabel, currentText, effect }; with every = true, a list of one such
    entry per slot it improves. ]]
local function BestSlot(self, stats, targets, who, profiles, every)
    local best
    local list = {}
    for _, target in ipairs(targets) do
        local link = who.Link(target.slot)
        if link then
            local item = self:GetItem(link)
            if not item then
                return "pending"
            end
            if not item.notGear and target.fits(item) then
                local new = WithDps(stats, item)
                local current = WithDps(self:ParseEffectText(item.enchantText) or {}, item)
                local delta, profile, other = BestGain(profiles, function(p)
                    return self:Score({ stats = new }, p, who.level) - self:Score({ stats = current }, p, who.level)
                end)
                local entry = delta and {
                    delta = delta, profile = profile, other = other, slotLabel = target.label,
                    currentText = item.enchantText, effect = self:DescribeStats(new),
                }
                if entry then
                    list[#list + 1] = entry
                end
                if entry and (not best or (best.other and not other) or (best.other == other and delta > best.delta)) then
                    best = entry
                end
            end
        end
    end
    if every then
        return #list > 0 and list or nil
    end
    return best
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
    local targets = {}
    for _, slot in ipairs(kind.slots) do
        targets[#targets + 1] = { slot = slot, label = kind.label, fits = kind.fits }
    end
    local best = BestSlot(self, stats, targets, who, profiles)
    if type(best) == "table" then
        best.spell, best.name = spell, short
    end
    return best
end

--[[ BG:EvaluateItemEnchant(candidate, who, profiles)
    An item from another profession that permanently improves a worn item (armor kit, scope,
    spellthread...): "pending", nil (not one, or no improvement), or a list with one entry per slot
    it improves (see BestSlot), each with { link, level }. ]]
function BG:EvaluateItemEnchant(candidate, who, profiles)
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
    local lower = text:lower()
    if not lower:find("permanent") then
        return nil
    end
    local stats = self:ParseEffectText(text)
    local targets = stats and ItemTargets(lower)
    if not targets or #targets == 0 then
        return nil
    end
    local entries = BestSlot(self, stats, targets, who, profiles, true)
    if type(entries) == "table" then
        for _, entry in ipairs(entries) do
            entry.link = link
            entry.level = (minLevel or 0) > level and minLevel or nil
        end
    end
    return entries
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
        return self:Score({ stats = stats }, p, level)
    end)
    if not delta then
        return nil
    end
    return {
        delta = delta, profile = profile, other = other, link = link,
        level = (minLevel or 0) > level and minLevel or nil, effect = self:DescribeStats(stats),
    }
end
