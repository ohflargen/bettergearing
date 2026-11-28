-- BetterGearing: remember the gear your professions can make, so it can be judged for anyone
-- (the inspect window's "you can craft" panel) while the profession window is closed.
-- Saved per character: BetterGearingCharDB.recipes[professionName][recipeID] = item link.
local _, BG = ...

local NOT_GEAR = {
    [""] = true, INVTYPE_BAG = true, INVTYPE_AMMO = true, INVTYPE_QUIVER = true, INVTYPE_BODY = true,
    INVTYPE_TABARD = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
}

-- Link of the item a recipe makes, or nil when the client has not loaded it yet.
function BG:RecipeOutputLink(recipeID)
    if not (C_TradeSkillUI and recipeID) then
        return nil
    end
    if C_TradeSkillUI.GetRecipeOutputItemData then
        local ok, output = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID)
        if ok and output and output.hyperlink then
            return output.hyperlink
        end
    end
    if C_TradeSkillUI.GetRecipeItemLink then
        local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, recipeID)
        if ok and type(link) == "string" and link:find("item:") then
            return link
        end
    end
end

local function EquipLoc(link)
    local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not GetInstant then
        return nil
    end
    local ok, _, _, _, equipLoc = pcall(GetInstant, link)
    return ok and equipLoc or nil
end

local function ProfessionName()
    for _, getter in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
        if C_TradeSkillUI[getter] then
            local ok, info = pcall(C_TradeSkillUI[getter])
            local name = ok and info and (info.parentProfessionName or info.professionName)
            if name and name ~= "" then
                return name
            end
        end
    end
end

-- True while the open profession window shows someone else's (a linked or guild profession).
local function NotYours()
    for _, check in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
        if C_TradeSkillUI[check] then
            local ok, result = pcall(C_TradeSkillUI[check])
            if ok and result then
                return true
            end
        end
    end
    return false
end

local function Scan()
    if not (BetterGearingCharDB and C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) or NotYours() then
        return
    end
    local profession = ProfessionName()
    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if not profession or not ok or type(ids) ~= "table" or #ids == 0 then
        return
    end
    local gear, missing = {}, false
    for _, recipeID in ipairs(ids) do
        local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
        if okInfo and info and info.learned ~= false then
            local link = BG:RecipeOutputLink(recipeID)
            local equipLoc = link and EquipLoc(link)
            if link and equipLoc and not NOT_GEAR[equipLoc] then
                gear[recipeID] = link
            elseif not link then
                missing = true
            end
        end
    end
    BetterGearingCharDB.recipes = BetterGearingCharDB.recipes or {}
    local before = BetterGearingCharDB.recipes[profession]
    BetterGearingCharDB.recipes[profession] = gear
    if not before then
        BG:Changed()   -- first scan of this profession: let an open inspect panel pick it up
    end
    return missing
end

-- Has this character saved any craftable gear yet?
function BG:HasCraftableGear()
    for _, gear in pairs(BetterGearingCharDB and BetterGearingCharDB.recipes or {}) do
        if next(gear) then
            return true
        end
    end
    return false
end

--[[ BG:BestUpgrade(link, who, profiles, lookahead)
    Is this item an upgrade for that character? Returns "pending" while item data is still loading,
    nil when it is not an upgrade, else { delta, level, profile, other }:
      level : the required level when they are below it (at most lookahead levels away)
      other : true when it is an upgrade only for a profile after the first (tank vs solo, bear vs cat)
]]
function BG:BestUpgrade(link, who, profiles, lookahead)
    for index, profile in ipairs(profiles) do
        local result = self:Compare(link, profile, who)
        if result.pending then
            return "pending"
        end
        local reachable = not result.level
            or (lookahead and result.level - (who.level or 1) <= lookahead)
        if not result.reason and result.better and not result.training and reachable then
            return { delta = result.delta, level = result.level, profile = profile, other = index > 1 }
        end
    end
    return nil
end

-- Sort order for upgrade lists: wearable now first (largest gain first), then upcoming by level.
function BG:UpgradeBefore(a, b)
    if (a.level ~= nil) ~= (b.level ~= nil) then
        return a.level == nil
    end
    if a.level and a.level ~= b.level then
        return a.level < b.level
    end
    return a.delta > b.delta
end

--[[ BG:CraftableFor(who, profiles, lookahead)
    Your saved recipes that are upgrades for that character. Returns list, pending:
      { link, profession, delta, level, profile, other } (see BestUpgrade), sorted by UpgradeBefore.
    pending = true when some items are not loaded yet (call again shortly).
]]
function BG:CraftableFor(who, profiles, lookahead)
    local list, seen, pending = {}, {}, false
    for profession, gear in pairs(BetterGearingCharDB and BetterGearingCharDB.recipes or {}) do
        for _, link in pairs(gear) do
            if not seen[link] then
                seen[link] = true
                local best = self:BestUpgrade(link, who, profiles, lookahead)
                if best == "pending" then
                    pending = true
                elseif best then
                    best.link, best.profession = link, profession
                    table.insert(list, best)
                end
            end
        end
    end
    table.sort(list, function(a, b) return self:UpgradeBefore(a, b) end)
    return list, pending
end

-- Scan shortly after the recipe list settles; retry once if some outputs were not loaded yet.
local queued = false
local function Queue(delay)
    if queued then
        return
    end
    queued = true
    C_Timer.After(delay or 0.5, function()
        queued = false
        local ok, missing = pcall(Scan)
        if ok and missing then
            C_Timer.After(2, function() pcall(Scan) end)
        end
    end)
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "NEW_RECIPE_LEARNED" }) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function()
    Queue()
end)
