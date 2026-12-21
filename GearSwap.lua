-- BetterGearing: one-click gear swaps for the logged-in character.
--   fishing : put on the fishing pole and other fishing gear from the bags; the same command swaps back
--   sets    : save what you wear under a name and put it back on later (saved per character)
--   best    : the highest-scoring usable item per slot, from the bags and what you wear, for a profile
-- Swaps run one slot at a time, each checked before the next. In combat they wait until it ends.
-- The window for all three is GearWindow.lua.
local _, BG = ...

local MAIN, OFF = 16, 17
local WAIT = 0.1            -- seconds between checks of a swap
local TIMEOUT = 2           -- a swap that hasn't happened by then failed
local BIND_TIMEOUT = 30     -- while the game asks to confirm binding the item

local SLOT_NAMES = {
    [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist", [7] = "Legs",
    [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Ring", [12] = "Ring", [13] = "Trinket",
    [14] = "Trinket", [15] = "Back", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged", [19] = "Tabard",
}

-- Slots a set remembers: the scored gear plus shirt and tabard. Order of the swaps: main hand
-- before off hand, so a two-hander and a one-hander + off hand replace each other cleanly.
local SET_SLOTS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19 }

-- Where an item of each kind goes. Rings and trinkets have two; see PAIRS.
local SINGLE = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5,
    INVTYPE_ROBE = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9,
    INVTYPE_HAND = 10, INVTYPE_CLOAK = 15, INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18,
    INVTYPE_THROWN = 18, INVTYPE_RELIC = 18, INVTYPE_TABARD = 19,
    INVTYPE_2HWEAPON = MAIN, INVTYPE_WEAPON = MAIN, INVTYPE_WEAPONMAINHAND = MAIN,
    INVTYPE_WEAPONOFFHAND = OFF, INVTYPE_HOLDABLE = OFF, INVTYPE_SHIELD = OFF,
}
local PAIRS = { INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 } }

-- The other slot an item could be taken from when it moves within what you wear.
local PARTNER = { [11] = 12, [12] = 11, [13] = 14, [14] = 13, [MAIN] = OFF, [OFF] = MAIN }

--[[ Client API, looked up when used (nil-guarded: older and newer clients name them differently) ]]

local function Container(name)
    return (C_Container and C_Container[name]) or _G[name]
end

local function Instant(link)
    local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not GetInstant or not link then
        return nil
    end
    return GetInstant(link)
end

local function CursorBusy()
    return CursorHasItem and CursorHasItem() or false
end

local function Worn(slot)
    return GetInventoryItemLink("player", slot)
end

local function ItemID(link)
    return link and tonumber(link:match("item:(%-?%d+)"))
end

-- Item ID plus random suffix ("of the Bear"), as in Score.lua: two copies of one item match,
-- two random-suffix items sharing an item ID don't.
local function ItemKey(link)
    local itemString = link and link:match("item:([%-%d:]+)")
    if not itemString then
        return nil
    end
    local fields = { strsplit(":", itemString) }
    return (fields[1] or "") .. ":" .. (fields[7] or "")
end

-- What a set or swap wants in a slot: { id, key, link }.
local function Want(link)
    return { id = ItemID(link), key = ItemKey(link), link = link }
end

local function IsTwoHand(link)
    return select(4, Instant(link)) == "INVTYPE_2HWEAPON"
end

--[[ Bags ]]

local function Bags()
    return 0, NUM_BAG_SLOTS or 4
end

-- Every item in the bags: { bag, slot, link }.
local function BagItems()
    local NumSlots, Link = Container("GetContainerNumSlots"), Container("GetContainerItemLink")
    local list = {}
    if not NumSlots or not Link then
        return list
    end
    local first, last = Bags()
    for bag = first, last do
        for slot = 1, NumSlots(bag) or 0 do
            local link = Link(bag, slot)
            if link then
                list[#list + 1] = { bag = bag, slot = slot, link = link }
            end
        end
    end
    return list
end

-- Bags that take any item (profession bags can't hold gear).
local function PlainBag(bag)
    local NumFree = Container("GetContainerNumFreeSlots")
    if not NumFree then
        return false, 0
    end
    local free, family = NumFree(bag)
    return (family == nil or family == 0), free or 0
end

local function FreeBagSlots()
    local total = 0
    local first, last = Bags()
    for bag = first, last do
        local plain, free = PlainBag(bag)
        if plain then
            total = total + free
        end
    end
    return total
end

local function EmptyBagSlot()
    local NumSlots, Link = Container("GetContainerNumSlots"), Container("GetContainerItemLink")
    local first, last = Bags()
    for bag = first, last do
        local plain, free = PlainBag(bag)
        if plain and free > 0 then
            for slot = 1, NumSlots(bag) or 0 do
                if not Link(bag, slot) then
                    return bag, slot
                end
            end
        end
    end
end

--[[ Swapping. A job: { label, wants = { [slot] = want | false }, onDone }.
    want false = take off what is in the slot (only fishing's swap back does that); a slot not in
    wants is left as it is. When it runs it becomes a list of steps, one per slot that differs. ]]

local job, queued
local token = 0

local function Matches(link, want)
    return link ~= nil and type(want) == "table" and ItemKey(link) == want.key
end

-- Rings and trinkets may sit in either of their two slots: when the one wanted in one slot is
-- already worn in the other, swap what the two slots want instead of moving it across.
local function Normalize(wants)
    for _, pair in ipairs({ { 11, 12 }, { 13, 14 } }) do
        local a, b = pair[1], pair[2]
        local wa, wb = wants[a], wants[b]
        local ca, cb = Worn(a), Worn(b)
        if wa ~= nil and wb ~= nil and not Matches(ca, wa) and not Matches(cb, wb)
            and (Matches(cb, wa) or Matches(ca, wb)) then
            wants[a], wants[b] = wb, wa
        end
    end
end

local function BuildSteps(wants)
    Normalize(wants)
    local steps = {}
    for _, slot in ipairs(SET_SLOTS) do
        local want = wants[slot]
        if want == false then
            if Worn(slot) then
                steps[#steps + 1] = { slot = slot, want = false }
            end
        elseif want and not Matches(Worn(slot), want) then
            -- A two-hander already worn makes the off hand's want moot.
            if not (slot == OFF and wants[MAIN] and IsTwoHand(wants[MAIN].link)) then
                steps[#steps + 1] = { slot = slot, want = want }
            end
        end
    end
    return steps
end

-- Does this step put an item into the bags without taking one out? (Taking off an item, or a
-- two-hander that pushes the off hand out, or an off hand that pushes a two-hander out.)
local function NeedsBagSlot(step)
    if step.want == false then
        return Worn(step.slot) ~= nil
    end
    if step.slot == MAIN and IsTwoHand(step.want.link) and Worn(OFF) then
        return true
    end
    if step.slot == OFF and Worn(MAIN) and IsTwoHand(Worn(MAIN)) then
        return true
    end
    return false
end

-- Free bag slots a whole swap needs, following the hands through it: a two-hander going on pushes
-- the off hand into the bags, an off hand going on pushes a two-hander out, unless a step before it
-- already changed what is in the main hand. (Items coming out of the bags into an empty slot would
-- free a slot; that isn't counted, so the answer may be one or two high, never low.)
local function BagSlotsNeeded(steps, first)
    local need = 0
    local mainTwoHand = Worn(MAIN) ~= nil and IsTwoHand(Worn(MAIN))
    local offWorn = Worn(OFF) ~= nil
    for index = first, #steps do
        local step = steps[index]
        local link = step.want and step.want.link
        if step.slot == MAIN then
            if not link then
                need = need + (Worn(MAIN) and 1 or 0)
                mainTwoHand = false
            elseif IsTwoHand(link) then
                need = need + (offWorn and 1 or 0)
                mainTwoHand, offWorn = true, false
            else
                mainTwoHand = false
            end
        elseif step.slot == OFF then
            if not link then
                need = need + (offWorn and 1 or 0)
                offWorn = false
            else
                need = need + (mainTwoHand and 1 or 0)
                mainTwoHand, offWorn = false, true
            end
        elseif not link then
            need = need + (Worn(step.slot) and 1 or 0)
        end
    end
    return need
end

-- Where the wanted item is now: the exact copy in the bags, another copy in the bags, or worn in
-- the partner slot (a one-hander moving between hands) when that slot doesn't want it itself.
local function Locate(want, slot)
    local sameKey
    for _, item in ipairs(BagItems()) do
        if item.link == want.link then
            return item
        end
        if not sameKey and ItemKey(item.link) == want.key then
            sameKey = item
        end
    end
    if sameKey then
        return sameKey
    end
    local partner = PARTNER[slot]
    local partnerLink = partner and Worn(partner)
    local partnerWant = partner and job and job.wants[partner]
    if Matches(partnerLink, want) and not Matches(partnerLink, partnerWant) then
        return { worn = partner, link = partnerLink }
    end
end

local function Describe(slot, link)
    return (SLOT_NAMES[slot] or slot) .. ": " .. (link or "?")
end

local function Finish()
    local done = job
    job = nil
    local parts = {}
    for _, step in ipairs(done.ok) do
        parts[#parts + 1] = step.want and Describe(step.slot, step.want.link) or ((SLOT_NAMES[step.slot] or step.slot) .. " taken off")
    end
    if #parts > 0 then
        BG:Print(done.label .. ": " .. table.concat(parts, ", "))
    elseif #done.failed == 0 then
        BG:Print(done.label .. ": nothing to change.")
    end
    for _, failure in ipairs(done.failed) do
        BG:Print("|cffff4040could not swap|r " .. Describe(failure.step.slot, failure.step.want and failure.step.want.link
            or "take off") .. " (" .. failure.why .. ")")
    end
    if done.note then
        BG:Print(done.note)
    end
    if done.onDone then
        pcall(done.onDone, done)
    end
end

local Next

local function Fail(why)
    local step = job.steps[job.index]
    ClearCursor()
    job.failed[#job.failed + 1] = { step = step, why = why }
    job.index = job.index + 1
    Next()
end

local function Swapped(step)
    if CursorBusy() then
        return false
    end
    if step.want == false then
        return Worn(step.slot) == nil
    end
    return GetInventoryItemID("player", step.slot) == step.want.id and Matches(Worn(step.slot), step.want)
end

local function BindPopup()
    return StaticPopup_Visible and (StaticPopup_Visible("EQUIP_BIND") or StaticPopup_Visible("AUTOEQUIP_BIND")
        or StaticPopup_Visible("EQUIP_BIND_TRADEABLE")) and true or false
end

local function Poll(mine)
    if not job or mine ~= token then
        return
    end
    local step = job.steps[job.index]
    if Swapped(step) then
        job.ok[#job.ok + 1] = step
        job.index = job.index + 1
        Next()
        return
    end
    job.waited = job.waited + WAIT
    local limit = TIMEOUT
    if BindPopup() then
        limit = BIND_TIMEOUT
        if not job.bindNoted then
            job.bindNoted = true
            BG:Print("confirm the bind popup to wear " .. (step.want and step.want.link or "it") .. ", or cancel it to skip.")
        end
    end
    if job.waited >= limit then
        Fail(BindPopup() and "not confirmed" or "the game did not swap it")
        return
    end
    C_Timer.After(WAIT, function() Poll(mine) end)
end

-- Start the swap of the current step; Poll checks it happened.
local function Attempt(step)
    ClearCursor()
    if NeedsBagSlot(step) and FreeBagSlots() < 1 then
        return "bags full"
    end
    local PickupBag = Container("PickupContainerItem")
    if step.want == false then
        local bag, slot = EmptyBagSlot()
        if not bag or not PickupBag then
            return "bags full"
        end
        PickupInventoryItem(step.slot)
        if not CursorBusy() then
            return "could not pick it up"
        end
        PickupBag(bag, slot)
        return nil
    end
    local source = Locate(step.want, step.slot)
    if not source then
        return "not in your bags"
    end
    if EquipCursorItem then
        if source.worn then
            PickupInventoryItem(source.worn)
        elseif PickupBag then
            PickupBag(source.bag, source.slot)
        end
        if not CursorBusy() then
            ClearCursor()
            return "could not pick it up (locked?)"
        end
        EquipCursorItem(step.slot)
    else
        local EquipByName = (C_Item and C_Item.EquipItemByName) or EquipItemByName
        if not EquipByName then
            return "no way to equip on this client"
        end
        EquipByName(source.link, step.slot)
    end
    return nil
end

function Next()
    if not job then
        return
    end
    local step = job.steps[job.index]
    if not step then
        Finish()
        return
    end
    if InCombatLockdown() then
        -- Combat started halfway: carry on with the rest afterwards.
        queued, job = job, nil
        BG:Print("combat started: the rest of the swap waits until it ends.")
        return
    end
    job.waited, job.bindNoted = 0, false
    token = token + 1
    local why = Attempt(step)
    if why then
        Fail(why)
        return
    end
    local mine = token
    C_Timer.After(WAIT, function() Poll(mine) end)
end

local function Run(newJob)
    if job then
        BG:Print("still swapping gear, try again in a moment.")
        return false
    end
    if InCombatLockdown() then
        if queued then
            BG:Print("replaced the swap waiting for combat to end.")
        end
        queued = newJob
        BG:Print(newJob.label .. ": in combat, swapping when combat ends.")
        return true
    end
    newJob.steps = newJob.steps or BuildSteps(newJob.wants)
    newJob.index = newJob.index or 1
    newJob.ok, newJob.failed = newJob.ok or {}, newJob.failed or {}
    -- Never leave something on the floor of a full bag: check the whole swap first.
    local need = BagSlotsNeeded(newJob.steps, newJob.index)
    local free = FreeBagSlots()
    if need > free then
        BG:Print(newJob.label .. ": needs " .. need .. " free bag slot" .. (need == 1 and "" or "s")
            .. ", you have " .. free .. ". Nothing was swapped.")
        return false
    end
    job = newJob
    Next()
    return true
end

local combatWatcher = CreateFrame("Frame")
combatWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
combatWatcher:SetScript("OnEvent", function()
    if queued and not job then
        local waiting = queued
        queued = nil
        BG:Print(waiting.label .. ": combat over, swapping now.")
        Run(waiting)
    end
end)

function BG:GearSwapBusy()
    return job ~= nil or queued ~= nil
end

--[[ Reading items ]]

local uniqueCache = {}
local function IsUnique(link)
    if uniqueCache[link] == nil then
        local lines = BG:TooltipLines(link)
        if not lines then
            return false        -- not loaded yet: ask again next time
        end
        local unique = false
        for index, line in ipairs(lines) do
            if index > 1 and (line.text or ""):find("^Unique") then
                unique = true
            end
        end
        uniqueCache[link] = unique
    end
    return uniqueCache[link]
end

-- Everything worn and in the bags that the character can wear now:
-- { link, info, key, id, unique, worn = slot or nil }. Second return: items not loaded yet.
local function Wearables()
    local list, pending = {}, 0
    local level = UnitLevel("player") or 1
    local function Add(link, worn)
        local info = BG:GetItem(link)
        if not info then
            pending = pending + 1
            local id = ItemID(link)
            if id and C_Item and C_Item.RequestLoadItemDataByID then
                pcall(C_Item.RequestLoadItemDataByID, id)
            end
            return
        end
        if info.notGear or info.unusable or info.needsTraining or (info.minLevel or 0) > level then
            return
        end
        list[#list + 1] = { link = link, info = info, key = ItemKey(link), id = ItemID(link),
            unique = IsUnique(link), worn = worn }
    end
    for _, slot in ipairs(BG.GEAR_SLOTS) do
        local link = Worn(slot)
        if link then
            Add(link, slot)
        end
    end
    for _, item in ipairs(BagItems()) do
        local loc = select(4, Instant(item.link))
        if loc and loc ~= "" and loc ~= "INVTYPE_BAG" and loc ~= "INVTYPE_AMMO" and loc ~= "INVTYPE_QUIVER"
            and loc ~= "INVTYPE_NON_EQUIP_IGNORE" then
            Add(item.link, nil)
        end
    end
    return list, pending
end

--[[ Fishing gear ]]

local FISHING_POLE_CLASS, FISHING_POLE_SUBCLASS = 2, 20

-- Fishing bonus of a wearable item from its "Equip: Increased Fishing +5." line; a fishing pole
-- always counts (any pole beats no pole in the main hand). nil when it gives none.
local function FishingBonus(link)
    local bonus, found = 0, false
    for index, line in ipairs(BG:TooltipLines(link) or {}) do
        local lower = BG:EnglishLine((line.text or ""):lower())
        if index > 1 and lower:find("fishing") and not lower:find("^requires") and not lower:find("^use:") then
            local number = lower:match("fishing[^%d]-(%d+)") or lower:match("(%d+)[^%d]-fishing")
            bonus = bonus + (tonumber(number) or 1)
            found = true
        end
    end
    local _, _, _, _, _, classID, subclassID = Instant(link)
    if classID == FISHING_POLE_CLASS and subclassID == FISHING_POLE_SUBCLASS then
        bonus, found = bonus + 1000, true
    end
    return found and bonus or nil
end

local function SwapBackFishing()
    local saved = BetterGearingCharDB.fishing
    local wants = {}
    for slot, want in pairs(saved) do
        wants[tonumber(slot)] = want
    end
    return Run({
        label = "Fishing gear off", wants = wants,
        onDone = function(done)
            for _, step in ipairs(done.ok) do
                saved[step.slot] = nil
            end
            -- Slots already back to normal had no step: forget those too.
            for slot, want in pairs(saved) do
                if (want == false and not Worn(slot)) or (want and Matches(Worn(slot), want)) then
                    saved[slot] = nil
                end
            end
            if next(saved) == nil then
                BetterGearingCharDB.fishing = nil
            else
                BG:Print("some gear is still off; use the fishing button again to retry.")
            end
            BG:GearWindowRefresh()
        end,
    })
end

--[[ BG:ToggleFishingGear()
    Puts on the best fishing item per slot from the bags (pole, hat, boots...), remembering what it
    replaced; called again, puts that back. ]]
function BG:ToggleFishingGear()
    if BetterGearingCharDB.fishing then
        return SwapBackFishing()
    end
    local items, pending = Wearables()
    local best = {}     -- [slot] = { candidate, bonus }
    local function Offer(slot, candidate, bonus)
        if not best[slot] or bonus > best[slot].bonus then
            best[slot] = { candidate = candidate, bonus = bonus }
            return true
        end
    end
    for _, candidate in ipairs(items) do
        local bonus = FishingBonus(candidate.link)
        local loc = candidate.info.equipLoc
        if bonus then
            if PAIRS[loc] then
                -- Best two: a better one pushes the first slot's down to the second.
                local a, b = PAIRS[loc][1], PAIRS[loc][2]
                local old = best[a]
                if Offer(a, candidate, bonus) then
                    if old then
                        Offer(b, old.candidate, old.bonus)
                    end
                else
                    Offer(b, candidate, bonus)
                end
            elseif SINGLE[loc] then
                Offer(SINGLE[loc], candidate, bonus)
            end
        end
    end

    local wants, replaced = {}, {}
    for slot, pick in pairs(best) do
        local current = Worn(slot)
        local currentBonus = current and FishingBonus(current) or 0
        if pick.bonus > currentBonus and not Matches(current, Want(pick.candidate.link)) then
            wants[slot] = Want(pick.candidate.link)
        end
    end
    if wants[MAIN] and IsTwoHand(wants[MAIN].link) then
        wants[OFF] = nil
    end
    for slot in pairs(wants) do
        replaced[slot] = Worn(slot) and Want(Worn(slot)) or false
    end
    if wants[MAIN] and IsTwoHand(wants[MAIN].link) and Worn(OFF) then
        replaced[OFF] = Want(Worn(OFF))     -- the pole pushes the off hand into the bags
    end
    if next(wants) == nil then
        if next(best) == nil then
            self:Print("no fishing gear found in your bags" .. (pending > 0 and " (some items not loaded yet, try again)." or "."))
        else
            self:Print("you already wear your best fishing gear.")
        end
        return false
    end
    BetterGearingCharDB.fishing = replaced
    local started = Run({
        label = "Fishing gear on", wants = wants,
        note = "Use the fishing button or /bgear fish again to swap back.",
        onDone = function(done)
            if #done.ok == 0 then
                BetterGearingCharDB.fishing = nil
            end
            BG:GearWindowRefresh()
        end,
    })
    if not started then
        BetterGearingCharDB.fishing = nil      -- nothing was swapped, so nothing to swap back
    end
    return started
end

function BG:WearingFishingGear()
    return BetterGearingCharDB ~= nil and BetterGearingCharDB.fishing ~= nil
end

-- Once a set or the best gear goes on, what fishing replaced isn't the gear to go back to anymore.
local function ForgetFishing(started)
    if started and BetterGearingCharDB.fishing then
        BetterGearingCharDB.fishing = nil
        BG:GearWindowRefresh()
    end
    return started
end

--[[ Saved sets: BetterGearingCharDB.gearSets[name] = { [slot] = { id, key, link } }.
    Empty slots aren't saved, so wearing a set leaves those slots as they are. ]]

local function Sets()
    BetterGearingCharDB.gearSets = BetterGearingCharDB.gearSets or {}
    return BetterGearingCharDB.gearSets
end

-- The saved name matching name (any case), or nil.
local function FindSet(name)
    local lower = (name or ""):lower()
    for saved in pairs(Sets()) do
        if saved:lower() == lower then
            return saved
        end
    end
end

function BG:GearSetNames()
    local names = {}
    for name in pairs(Sets()) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

function BG:GearSet(name)
    local saved = FindSet(name)
    return saved and Sets()[saved]
end

function BG:SaveGearSet(name)
    name = strtrim(name or "")
    if name == "" then
        self:Print("give the set a name: /bgear save <name>")
        return false
    end
    name = FindSet(name) or name    -- saving over a set keeps its name's spelling
    local set, count = {}, 0
    for _, slot in ipairs(SET_SLOTS) do
        local link = Worn(slot)
        if link then
            set[slot] = Want(link)
            count = count + 1
        end
    end
    Sets()[name] = set
    self:Print("saved " .. count .. " items as \"" .. name .. "\".")
    self:GearWindowRefresh()
    return true
end

function BG:DeleteGearSet(name)
    local saved = FindSet(name)
    if not saved then
        self:Print("no set called \"" .. tostring(name) .. "\".")
        return false
    end
    Sets()[saved] = nil
    self:Print("deleted \"" .. saved .. "\".")
    self:GearWindowRefresh()
    return true
end

function BG:WearGearSet(name)
    local saved = FindSet(name)
    if not saved then
        self:Print("no set called \"" .. tostring(name) .. "\". Sets: "
            .. (#self:GearSetNames() > 0 and table.concat(self:GearSetNames(), ", ") or "none yet"))
        return false
    end
    local wants = {}
    for slot, want in pairs(Sets()[saved]) do
        wants[tonumber(slot)] = want
    end
    return ForgetFishing(Run({ label = "Set \"" .. saved .. "\"", wants = wants }))
end

--[[ Best gear for a profile ]]

local TIE = 0.001       -- what you already wear wins a tie

local MAIN_LOCS = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }

local function FitsOffHand(loc, profile, dualWield)
    if profile.needShield then
        return loc == "INVTYPE_SHIELD"
    end
    if loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND" then
        return dualWield and true or false
    end
    return loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_SHIELD"
end

--[[ BG:PlanBestGear(candidates, profile, dualWield[, level])
    candidates: items the character can wear now, { info, key, id, unique, worn = slot or nil }, each
    physical copy once. Picks the highest-scoring item per slot; rings and trinkets as the best two
    (never two copies of a Unique item); a two-hander against the best main hand + off hand pair.
    Returns picks = { [slot] = candidate } (no off hand when the pick is a two-hander), and the total
    score of the picks. ]]
function BG:PlanBestGear(candidates, profile, dualWield, level)
    local function Value(candidate)
        return self:Score(candidate.info, profile, level) + (candidate.worn and TIE or 0)
    end
    local picks, total = {}, 0
    local bySlot, byPair = {}, {}
    local twoHand, mains, offs = nil, {}, {}
    for _, candidate in ipairs(candidates) do
        local loc = candidate.info.equipLoc
        local value = Value(candidate)
        candidate.value = value
        if loc == "INVTYPE_2HWEAPON" then
            if not profile.needShield and (not twoHand or value > twoHand.value) then
                twoHand = candidate
            end
        elseif PAIRS[loc] then
            byPair[loc] = byPair[loc] or {}
            table.insert(byPair[loc], candidate)
        elseif SINGLE[loc] == MAIN or SINGLE[loc] == OFF then
            if MAIN_LOCS[loc] then
                mains[#mains + 1] = candidate
            end
            if FitsOffHand(loc, profile, dualWield) then
                offs[#offs + 1] = candidate
            end
        elseif SINGLE[loc] then
            local slot = SINGLE[loc]
            if not bySlot[slot] or value > bySlot[slot].value then
                bySlot[slot] = candidate
            end
        end
    end
    for slot, candidate in pairs(bySlot) do
        picks[slot] = candidate
        total = total + candidate.value
    end

    for loc, list in pairs(byPair) do
        table.sort(list, function(a, b) return a.value > b.value end)
        local first, second = list[1], nil
        for index = 2, #list do
            local other = list[index]
            if not (other.id == first.id and (other.unique or first.unique)) then
                second = other
                break
            end
        end
        picks[PAIRS[loc][1]], picks[PAIRS[loc][2]] = first, second
        total = total + first.value + (second and second.value or 0)
    end

    -- Hands: every main hand (or none) with every off hand (or none), against the best two-hander.
    local bestPair, bestPairValue = nil, nil
    for m = 0, #mains do
        local main = mains[m]
        for o = 0, #offs do
            local off = offs[o]
            if (main or off) and main ~= off then
                local value = (main and main.value or 0) + (off and off.value or 0)
                if not bestPairValue or value > bestPairValue then
                    bestPair, bestPairValue = { main = main, off = off }, value
                end
            end
        end
    end
    if twoHand and (not bestPairValue or twoHand.value >= bestPairValue) then
        picks[MAIN] = twoHand
        total = total + twoHand.value
    elseif bestPair then
        picks[MAIN], picks[OFF] = bestPair.main, bestPair.off
        total = total + bestPairValue
    end
    return picks, total
end

-- Every profile of your class, your spec's first.
function BG:ClassProfiles()
    local _, classFile = UnitClass("player")
    local classData = self.SPECS[classFile]
    local list = {}
    for _, profile in ipairs(self:GetProfiles()) do
        list[#list + 1] = profile
    end
    for _, specId in ipairs(classData and classData.tabs or {}) do
        for _, profile in ipairs(self:ProfilesFor(classFile, specId)) do
            if not tContains(list, profile) then
                list[#list + 1] = profile
            end
        end
    end
    return list
end

-- The profile "Best gear" equips for: the one picked in the gear window, else the active one.
function BG:GearProfile()
    local key = BetterGearingCharDB and BetterGearingCharDB.gearProfile
    for _, profile in ipairs(self:ClassProfiles()) do
        if profile.key == key then
            return profile
        end
    end
    return self:GetActiveProfile()
end

function BG:SetGearProfile(profile)
    BetterGearingCharDB.gearProfile = profile and profile.key or nil
    self:GearWindowRefresh()
end

-- A profile of your class from text: its key, a spec ("holy"), a profile id ("tank") or part of its label.
function BG:FindClassProfile(text)
    text = strtrim(text or ""):lower()
    if text == "" then
        return self:GearProfile()
    end
    local profiles = self:ClassProfiles()
    local _, classFile = UnitClass("player")
    for _, profile in ipairs(profiles) do
        if profile.key:lower() == text then
            return profile
        end
    end
    local first = self:ProfilesFor(classFile, text)[1]
    if first then
        return first
    end
    for _, profile in ipairs(profiles) do
        if profile.id == text then
            return profile
        end
    end
    for _, profile in ipairs(profiles) do
        if profile.label:lower():find(text, 1, true) then
            return profile
        end
    end
end

function BG:EquipBestGear(profile)
    profile = profile or self:GearProfile()
    if not profile then
        self:Print("no profile for your spec, nothing to score with.")
        return false
    end
    local player = self:PlayerWho()
    local dualWield = player.dualWield
    local all, pending = Wearables()
    -- Profession tools in the bags (pickaxe, fishing pole) are never picked as gear; one that is
    -- worn stays a candidate, so its slot isn't emptied.
    local items = {}
    for _, candidate in ipairs(all) do
        if candidate.worn or not candidate.info.tool then
            items[#items + 1] = candidate
        end
    end
    local picks, total = self:PlanBestGear(items, profile, dualWield, player.level)
    local wants = {}
    for slot, candidate in pairs(picks) do
        wants[slot] = Want(candidate.link)
    end
    local before = self:TotalScore(profile)
    local note
    if before then
        note = string.format("%s score %.1f -> %.1f.", profile.label, before, total)
    end
    if pending > 0 then
        note = (note and note .. " " or "") .. pending .. " item" .. (pending == 1 and " was" or "s were")
            .. " not loaded yet and left out; try again in a moment."
    end
    return ForgetFishing(Run({ label = "Best for " .. profile.label, wants = wants, note = note,
        onDone = function() BG:GearWindowRefresh() end }))
end

-- Until GearWindow.lua is loaded (and when it is never built), refreshing it is nothing.
function BG:GearWindowRefresh()
    if self.RefreshGearWindow then
        self:RefreshGearWindow()
    end
end

--[[ Slash commands (Core.lua hands these over): fish, best [profile], save <name>, wear <name>,
    delete <name>, sets. raw keeps the set name's case. ]]
function BG:GearCommand(cmd, raw)
    if cmd == "fish" or cmd == "fishing" then
        self:ToggleFishingGear()
    elseif cmd == "best" then
        local profile = self:FindClassProfile(raw)
        if not profile then
            self:Print("no profile matching \"" .. raw .. "\". Yours: " .. self:ProfileNames())
            return
        end
        self:EquipBestGear(profile)
    elseif cmd == "save" then
        self:SaveGearSet(raw)
    elseif cmd == "wear" or cmd == "equip" then
        self:WearGearSet(raw)
    elseif cmd == "delete" then
        self:DeleteGearSet(raw)
    elseif cmd == "sets" then
        local names = self:GearSetNames()
        self:Print("gear sets: " .. (#names > 0 and table.concat(names, ", ") or "none yet (/bgear save <name>)"))
    end
end

function BG:ProfileNames()
    local names = {}
    for _, profile in ipairs(self:ClassProfiles()) do
        names[#names + 1] = profile.label
    end
    return table.concat(names, ", ")
end
