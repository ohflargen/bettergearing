-- BetterGearing: score items against a profile and compare with equipped gear.
local _, BG = ...

local SIMPLE_SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local MAIN, OFF = 16, 17

BG.DUAL_WIELD_CLASSES = { HUNTER = true, ROGUE = true, WARRIOR = true }

-- Every slot that holds scored gear (no shirt or tabard).
BG.GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function CanDualWield()
    if type(_G.CanDualWield) == "function" then
        local ok, result = pcall(_G.CanDualWield)
        if ok then
            return result and true or false
        end
    end
    local _, classFile = UnitClass("player")
    return BG.DUAL_WIELD_CLASSES[classFile] or false
end

-- Links of the one-handers, off-hand items and shields in the player's bags, the possible partners
-- for a one-hander or off hand that would replace a two-hander. Kept until the bags change.
local HAND_LOCS = {
    INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_HOLDABLE = true, INVTYPE_SHIELD = true,
}
local bagHands

local function ScanBagHands()
    local Container = C_Container or {}
    local NumSlots = Container.GetContainerNumSlots or GetContainerNumSlots
    local ItemLink = Container.GetContainerItemLink or GetContainerItemLink
    local Instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local list = {}
    if not NumSlots or not ItemLink or not Instant then
        return list
    end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, NumSlots(bag) or 0 do
            local link = ItemLink(bag, slot)
            if link then
                local loc = select(4, Instant(link))
                if HAND_LOCS[loc] then
                    list[#list + 1] = link
                end
            end
        end
    end
    return list
end

-- A failed scan only means no pairing; it must never take the tooltip line down with it.
local function SafeScan()
    local ok, list = pcall(ScanBagHands)
    if not ok and BG.debug then
        BG:Print(list)
    end
    return ok and list or {}
end

local function BagHandLinks()
    bagHands = bagHands or SafeScan()
    return bagHands
end

BG:OnChanged(function()
    bagHands = nil
end)

-- Rescore when a weapon or off hand comes into or leaves the bags: it can change which pair is best.
local bagWatcher = CreateFrame("Frame")
bagWatcher:RegisterEvent("BAG_UPDATE_DELAYED")
bagWatcher:SetScript("OnEvent", function()
    if not BetterGearingDB then
        return
    end
    local old = bagHands and table.concat(bagHands, ",")
    local new = SafeScan()
    bagHands = new
    if old and old ~= table.concat(new, ",") then
        BG:Changed()
    end
end)

--[[ "Who": whose gear an item is judged against.
    The logged-in character by default; Preview.lua builds the same shape for other characters.
      class, level, dualWield
      Link(slot)  : link of the item worn in that slot, or nil
      QuestDone(id) : has the character finished that quest? nil when unknown (inspected players)
      BagLinks()  : links of the one-handers, off hands and shields in their bags (logged-in character only)
      isPlayer    : the logged-in character (red tooltip text then decides usability)
      noGear      : nothing is known about the gear (a spec preview), only raw scores make sense
]]
function BG:PlayerWho()
    local _, classFile = UnitClass("player")
    return {
        isPlayer = true, class = classFile, level = UnitLevel("player") or 1, dualWield = CanDualWield(),
        Link = function(slot) return GetInventoryItemLink("player", slot) end,
        BagLinks = BagHandLinks,
        QuestDone = function(questID) return BG:IsQuestDone(questID) end,
    }
end

-- BG:Score(info, profile[, level]): with a level, weights for a character of that level (byLevel
-- in Profiles.lua).
function BG:Score(info, profile, level)
    local total = 0
    for stat, value in pairs(info.stats) do
        total = total + value * self:GetWeight(profile, stat, level)
    end
    return total
end

-- "Wrong stats" rule: true when most of the item's stat budget sits in stats this
-- profile barely values (for example spell power on a hunter). A stat counts as wasted
-- when its weight per budget point is under 10% of the profile's best stat.
function BG:IsMismatch(info, profile)
    local best = 0
    for stat, budget in pairs(self.STAT_BUDGET) do
        local efficiency = self:GetWeight(profile, stat) / budget
        if efficiency > best then
            best = efficiency
        end
    end
    if best <= 0 then
        return false
    end
    -- Spell power counts as both healing and spell damage. Judge that shared part once,
    -- by whichever of the two this profile values more, so a healer's spell power is not
    -- half "wasted" (and neither is a caster's).
    local skipStat, skipValue
    local heal, spdmg = info.stats.heal or 0, info.stats.spdmg or 0
    if heal > 0 and spdmg > 0 then
        local healWorth = self:GetWeight(profile, "heal") / self.STAT_BUDGET.heal
        local dmgWorth = self:GetWeight(profile, "spdmg") / self.STAT_BUDGET.spdmg
        skipStat = healWorth > dmgWorth and "spdmg" or "heal"
        skipValue = math.min(heal, spdmg)
    end

    local useful, wasted = 0, 0
    for stat, value in pairs(info.stats) do
        local budget = self.STAT_BUDGET[stat] or (stat:find("^school:") and 0.7)
        if stat == skipStat then
            value = value - skipValue
        end
        -- Stamina is on almost everything and never makes an item wrong for a spec.
        if budget and stat ~= "sta" and value > 0 then
            local points = value * budget
            if self:GetWeight(profile, stat) / budget < best * 0.1 then
                wasted = wasted + points
            else
                useful = useful + points
            end
        end
    end
    return wasted >= 3 and wasted > useful
end

-- Equipped item info for a slot: info table, false when the slot is empty, nil when not cached yet.
local function Equipped(slot, who)
    local link = who.Link(slot)
    if not link then
        return false
    end
    return BG:GetItem(link)
end

-- Score of everything the character wears, or nil while some of it is not cached yet.
-- Upgrade percentages are measured against this, not against the single item replaced:
-- at low level that item often scores almost nothing and the percentage explodes.
function BG:TotalScore(profile, who)
    who = who or self:PlayerWho()
    local total = 0
    for _, slot in ipairs(self.GEAR_SLOTS) do
        local equipped = Equipped(slot, who)
        if equipped == nil then
            return nil
        end
        if equipped then
            total = total + self:Score(equipped, profile, who.level)
        end
    end
    return total
end

-- Gain text for an upgrade entry (see BG:BestUpgrade): "+2.1 (+4%)" in green, in orange with the
-- profile's name when it is an upgrade only for another profile, or "at 23" when they are too low.
local MIN_TOTAL_FOR_PERCENT = 5
function BG:FormatGain(entry, who)
    if entry.level then
        return "|cffffd100at " .. entry.level .. "|r"
    end
    local text = string.format("+%.1f", entry.delta)
    local total = self:TotalScore(entry.profile, who)
    if total and total >= MIN_TOTAL_FOR_PERCENT then
        text = text .. string.format(" (+%.0f%%)", entry.delta / total * 100)
    end
    if entry.other then
        return "|cffff8c1a" .. text .. "|r\n|cffff8c1a" .. (entry.profile.short or entry.profile.label) .. "|r"
    end
    return "|cff40ff40" .. text .. "|r"
end

-- Item ID plus random suffix ("of the Bear"), ignoring enchants, gems and the per-copy unique ID,
-- so a crafting recipe result or a bag copy matches the same item being worn.
local function ItemKey(link)
    local itemString = link and link:match("item:([%-%d:]+)")
    if not itemString then
        return link
    end
    local fields = { strsplit(":", itemString) }
    return (fields[1] or "") .. ":" .. (fields[7] or "")
end

local function IsWeaponLoc(loc)
    return loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_WEAPONMAINHAND"
end

-- Which sets of equipped slots could this item replace? Returns options, blockedReason.
local function ReplaceOptions(info, profile, who)
    local loc = info.equipLoc
    local simple = SIMPLE_SLOTS[loc]
    if simple then
        local options = {}
        for _, slot in ipairs(simple) do
            table.insert(options, { slot })
        end
        return options
    end

    local main, off = Equipped(MAIN, who), Equipped(OFF, who)
    if main == nil or off == nil then
        return nil, "pending"
    end
    local mainIsTwoHand = main and main.equipLoc == "INVTYPE_2HWEAPON"

    if loc == "INVTYPE_2HWEAPON" then
        if profile.needShield then
            return nil, "shield"
        end
        return { { MAIN, OFF } }
    elseif loc == "INVTYPE_WEAPONMAINHAND" then
        return { { MAIN } }
    elseif loc == "INVTYPE_WEAPON" then
        local options = { { MAIN } }
        if not profile.needShield and not mainIsTwoHand and who.dualWield
            and (off == false or IsWeaponLoc(off.equipLoc)) then
            table.insert(options, { OFF })
        end
        return options
    elseif loc == "INVTYPE_WEAPONOFFHAND" then
        if profile.needShield then
            return nil, "shield"
        end
        if mainIsTwoHand or not who.dualWield then
            return nil, "offhand"
        end
        return { { OFF } }
    elseif loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" then
        -- Next to a two-hander only as half of a pair with a one-hander (see TwoHandPair).
        if mainIsTwoHand then
            return nil, "offhand"
        end
        return { { OFF } }
    end
    return nil, "notgear"
end

local MAIN_HAND_LOCS = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }

-- Can an item of this kind go in the off hand next to a one-hander?
local function FitsOffHand(loc, profile, who)
    if profile.needShield then
        return loc == "INVTYPE_SHIELD"
    end
    if loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND" then
        return who.dualWield and true or false
    end
    return loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_SHIELD"
end

-- Bag items that could go in a hand right now (loaded, usable, level reached), except `link`.
local function UsableBagHands(link, who)
    local list = {}
    for _, other in ipairs(who.BagLinks()) do
        local item = other ~= link and BG:GetItem(other)
        if item and not item.notGear and not item.tool and not item.unusable and not item.needsTraining
            and (item.minLevel or 0) <= (who.level or 1) then
            list[#list + 1] = item
        end
    end
    return list
end

--[[ While a two-hander is worn, a one-hander or off hand only replaces it together with a partner
    for the other hand. Pairs the item with the best partner in the bags that can be used now, and
    measures that pair against the best they already have: the two-hander, or a pair they could make
    from their bags without this item (otherwise any off hand would get the credit for a good
    one-hander in the bags, and the other way round).
    Returns { delta, base, diffs, partner = info, partnerHand, against = { info... } }, or nil when
    there is no two-hander or partner. ]]
local function TwoHandPair(info, link, profile, who)
    if not who.BagLinks then
        return nil
    end
    local main = Equipped(MAIN, who)
    if not main or main.equipLoc ~= "INVTYPE_2HWEAPON" then
        return nil
    end
    local asMain = MAIN_HAND_LOCS[info.equipLoc]
    local asOff = FitsOffHand(info.equipLoc, profile, who)
    if not asMain and not asOff then
        return nil
    end
    local hands = UsableBagHands(link, who)
    local level = who.level

    -- What they have now: the two-hander, or the best pair from the bags alone.
    local base, against = BG:Score(main, profile, level), { main }
    for _, first in ipairs(hands) do
        if MAIN_HAND_LOCS[first.equipLoc] then
            for _, second in ipairs(hands) do
                if second ~= first and FitsOffHand(second.equipLoc, profile, who) then
                    local score = BG:Score(first, profile, level) + BG:Score(second, profile, level)
                    if score > base then
                        base, against = score, { first, second }
                    end
                end
            end
        end
    end

    local itemScore = BG:Score(info, profile, level)
    local best
    for _, partner in ipairs(hands) do
        -- Which hand the partner would go in (off hand first when either works).
        local hand
        if asMain and FitsOffHand(partner.equipLoc, profile, who) then
            hand = "off"
        elseif asOff and MAIN_HAND_LOCS[partner.equipLoc] then
            hand = "main"
        end
        local delta = hand and itemScore + BG:Score(partner, profile, level) - base
        if delta and (not best or delta > best.delta) then
            best = { delta = delta, base = base, partner = partner, partnerHand = hand, against = against }
        end
    end
    if best then
        local diffs = {}
        for _, source in ipairs({ info, best.partner }) do
            for stat, value in pairs(source.stats) do
                diffs[stat] = (diffs[stat] or 0) + value
            end
        end
        for _, source in ipairs(against) do
            for stat, value in pairs(source.stats) do
                diffs[stat] = (diffs[stat] or 0) - value
            end
        end
        best.diffs = diffs
    end
    return best
end

--[[ BG:Compare(link, profile[, who])
    Returns a result table:
      pending   : true when item data is not loaded yet
      reason    : nil when comparable, else "notgear" | "equipped" | "unusable" | "mismatch" | "shield" | "offhand"
      level     : required level when the character is too low (still compared)
      score, base, delta, diffs = { stat = change }
      partner   : while a two-hander is worn, the item from the bags this one-hander or off hand
                  is paired with to replace it (delta and diffs are for the pair), else nil
      partnerHand : "main" or "off", the hand the partner would go in
      upgrade   : true when it should get an arrow for this profile
      whoLevel  : the character's level the weights were taken at (for DescribeDiffs)
]]
function BG:Compare(link, profile, who)
    who = who or self:PlayerWho()
    local info = self:GetItem(link)
    if not info then
        return { pending = true, why = "item data not loaded" }
    end
    if info.notGear or info.tool then
        return { reason = "notgear" }      -- profession tools are never judged as gear (Stats.lua)
    end

    local result = { score = self:Score(info, profile, who.level), whoLevel = who.level }
    local usable, needLevel, training
    if who.isPlayer then
        usable, needLevel, training = not info.unusable, info.minLevel, info.needsTraining
    else
        -- Red tooltip text describes the logged-in character, so judge by class rules instead.
        usable, needLevel = self:UsableBy(info, who.class)
    end
    if not usable then
        result.reason = "unusable"
        return result
    end

    local options, blocked = ReplaceOptions(info, profile, who)
    if blocked == "pending" then
        return { pending = true, why = "worn weapon data not loaded" }
    end
    local pair = TwoHandPair(info, link, profile, who)
    if not options and not pair then
        result.reason = blocked
        return result
    end

    -- Swapping an item for another copy of itself is no change, so skip slots already holding it.
    -- When every option is such a slot the item counts as equipped. A second copy of a ring or
    -- one-hander can still be compared against the other ring or weapon slot.
    local key = ItemKey(link)
    local best
    for _, slots in ipairs(options or {}) do
        local base, diffs, same = 0, {}, false
        for stat, value in pairs(info.stats) do
            diffs[stat] = value
        end
        for _, slot in ipairs(slots) do
            local equipped = Equipped(slot, who)
            if equipped == nil then
                return { pending = true, why = "worn item in slot " .. slot .. " not loaded" }
            end
            if equipped then
                if equipped.link == link then
                    result.reason = "equipped"
                    return result
                end
                if ItemKey(equipped.link) == key then
                    same = true
                end
                base = base + self:Score(equipped, profile, who.level)
                for stat, value in pairs(equipped.stats) do
                    diffs[stat] = (diffs[stat] or 0) - value
                end
            end
        end
        local delta = result.score - base
        if not same and (not best or delta > best.delta) then
            best = { delta = delta, base = base, diffs = diffs }
        end
    end
    -- Replacing a two-hander with this item and a partner from the bags.
    if pair and (not best or pair.delta > best.delta) then
        best = pair
    end
    if not best then
        result.reason = "equipped"
        return result
    end

    result.delta, result.base, result.diffs = best.delta, best.base, best.diffs
    result.partner, result.partnerHand = best.partner, best.partnerHand

    if self:IsMismatch(info, profile) then
        result.reason = "mismatch"
        return result
    end
    if needLevel > who.level then
        result.level = needLevel
    end
    result.better = best.delta > math.max(0.1, best.base * 0.01)
    result.training = training or nil
    result.upgrade = result.better and not result.level and not result.training
    return result
end

-- Short "why" text for a comparison: the stat changes that matter most to the profile.
function BG:DescribeDiffs(result, profile, maxParts)
    if not result.diffs then
        return nil
    end
    local parts = {}
    for stat, change in pairs(result.diffs) do
        local weighted = change * self:GetWeight(profile, stat, result.whoLevel)
        if math.abs(weighted) > 0.05 then
            table.insert(parts, { stat = stat, change = change, weighted = weighted })
        end
    end
    table.sort(parts, function(a, b) return math.abs(a.weighted) > math.abs(b.weighted) end)
    local texts = {}
    for i = 1, math.min(maxParts or 4, #parts) do
        local part = parts[i]
        local amount = math.abs(part.change)
        local number = (amount == math.floor(amount)) and tostring(amount) or string.format("%.1f", amount)
        local short = self.STAT_SHORT[part.stat] or (part.stat:gsub("^school:(.+)$", "%1 spell dmg"))
        local glue = short:sub(1, 1) == "%" and "" or " "
        local color = part.change > 0 and "|cff40ff40+" or "|cffff4040-"
        table.insert(texts, color .. number .. glue .. short .. "|r")
    end
    return #texts > 0 and table.concat(texts, ", ") or nil
end

-- Is this comparison worth an arrow? Returns counts, soonLevel. With lookahead, an upgrade that only
-- waits on its required level counts too when that level is at most lookahead levels away
-- (soonLevel = that level).
local function ArrowWorthy(result, lookahead, level)
    if result.upgrade then
        return true, nil
    end
    if lookahead and result.better and result.level and not result.training
        and result.level - level <= lookahead then
        return true, result.level
    end
    return false, nil
end

--[[ Arrow state: nil = not known yet, false = no arrow,
    "active" = upgrade for the active profile, "other" = upgrade only for another profile of this spec.
    Second return value: the required level when it is an upgrade only once the character reaches
    that level (only with lookahead, used by the recipe list).
]]
function BG:BagState(link, lookahead)
    return self:ArrowState(link, lookahead)
end

--[[ BG:ArrowState(link, lookahead[, target])
    Same as BagState, for any character. target = { who, profiles, active } (see BG:ArrowTarget);
    defaults to the logged-in character.
]]
function BG:ArrowState(link, lookahead, target)
    local who, profiles, active
    if target then
        who, profiles, active = target.who, target.profiles, target.active
    else
        who, profiles, active = self:PlayerWho(), self:GetProfiles(), self:GetActiveProfile()
    end
    if not active or not link then
        return false
    end
    local result = self:Compare(link, active, who)
    if result.pending then
        return nil
    end
    if result.reason == "notgear" or result.reason == "unusable" or result.reason == "equipped" then
        return false
    end
    local level = who.level or 1
    local counts, soon = ArrowWorthy(result, lookahead, level)
    if counts then
        return "active", soon
    end
    for _, profile in ipairs(profiles) do
        if profile ~= active then
            local other = self:Compare(link, profile, who)
            if other.pending then
                return nil
            end
            counts, soon = ArrowWorthy(other, lookahead, level)
            if counts then
                return "other", soon
            end
        end
    end
    return false
end
