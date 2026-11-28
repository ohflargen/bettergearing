-- BetterGearing: the gear your characters can craft, and every gear recipe there is.
--   Each character's learned gear recipes are saved account-wide whenever a profession window opens:
--     BetterGearingDB.recipes["Name-Realm"][professionName][recipeID] = item link
--   so any character can see what the others can make. RecipeData.lua lists every recipe in the
--   game (from WhatsTraining) for the "All professions" list.
local _, BG = ...

local NOT_GEAR = {
    [""] = true, INVTYPE_BAG = true, INVTYPE_AMMO = true, INVTYPE_QUIVER = true, INVTYPE_BODY = true,
    INVTYPE_TABARD = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true,
}

local SOURCE_WORDS = { t = "trainer", v = "vendor", q = "quest", d = "drop", c = "crafted", w = "found", x = "discovery" }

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

-- Equip slot of an item link or ID, known without asking the server.
local function EquipLoc(item)
    local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not GetInstant then
        return nil
    end
    local ok, _, _, _, equipLoc = pcall(GetInstant, item)
    return ok and equipLoc or nil
end

local function IsGear(item)
    local equipLoc = EquipLoc(item)
    return equipLoc ~= nil and not NOT_GEAR[equipLoc]
end

local function ItemID(link)
    return tonumber(link and link:match("item:(%d+)"))
end

-- All characters' saved recipes. The first call after an update moves this character's recipes
-- from where older versions kept them (per character) into the account-wide table.
local function AllSaved()
    if not BetterGearingDB then
        return {}
    end
    BetterGearingDB.recipes = BetterGearingDB.recipes or {}
    if BetterGearingCharDB and BetterGearingCharDB.recipes then
        BetterGearingDB.recipes[BG:CharKey()] = BetterGearingCharDB.recipes
        BetterGearingCharDB.recipes = nil
    end
    return BetterGearingDB.recipes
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
    if not (BetterGearingDB and C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) or NotYours() then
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
            if link and IsGear(link) then
                gear[recipeID] = link
            elseif not link then
                missing = true
            end
        end
    end
    local saved = AllSaved()
    local key = BG:CharKey()
    saved[key] = saved[key] or {}
    local before = saved[key][profession]
    saved[key][profession] = gear
    if not before then
        BG:Changed()   -- first scan of this profession: let an open window pick it up
    end
    return missing
end

-- Has this character saved any craftable gear yet? (any of your characters with anyone = true)
function BG:HasCraftableGear(anyone)
    local saved = AllSaved()
    for key, professions in pairs(saved) do
        if anyone or key == self:CharKey() then
            for _, gear in pairs(professions) do
                if next(gear) then
                    return true
                end
            end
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

--[[ BG:CraftCandidates(scope) -> list of { id, link, profession, crafters, skill, sources, mine }
    Gear that could be crafted, for BG:ScanItems. scope:
      "mine"  : recipes this character knows
      "chars" : recipes any of your characters knows
      "all"   : every gear recipe there is, whether or not one of your characters knows it
    crafters = names of your characters who know the recipe (empty when none do); mine = this
    character knows it. skill and sources (words) come from the recipe list, for "all". ]]
function BG:CraftCandidates(scope)
    local list, byItem = {}, {}
    local here = self:CharKey()
    local function Get(id, profession)
        local candidate = byItem[id]
        if not candidate then
            candidate = { id = id, profession = profession, crafters = {}, mine = false }
            byItem[id] = candidate
            list[#list + 1] = candidate
        end
        return candidate
    end

    for key, professions in pairs(AllSaved()) do
        if scope ~= "mine" or key == here then
            local snap = BetterGearingDB.chars[key]
            local name = snap and snap.name or key:match("^[^-]+") or key
            for profession, gear in pairs(professions) do
                for _, link in pairs(gear) do
                    local id = ItemID(link)
                    if id then
                        local candidate = Get(id, profession)
                        candidate.link = candidate.link or link
                        if key == here then
                            candidate.mine = true
                        elseif not tContains(candidate.crafters, name) then
                            table.insert(candidate.crafters, name)
                        end
                    end
                end
            end
        end
    end

    if scope == "all" then
        for profession, recipes in pairs(self.RECIPE_DATA or {}) do
            for _, recipe in ipairs(recipes) do
                local id = recipe[3]
                if IsGear(id) then
                    local candidate = Get(id, profession)
                    if not candidate.skill then
                        candidate.skill = recipe[2]
                        local words = {}
                        for code in tostring(recipe[4] or ""):gmatch(".") do
                            words[#words + 1] = SOURCE_WORDS[code]
                        end
                        candidate.sources = #words > 0 and table.concat(words, ", ") or nil
                    end
                end
            end
        end
    end
    return list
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
