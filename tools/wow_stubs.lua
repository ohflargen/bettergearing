-- Minimal stand-ins for the WoW API, enough to load BetterGearing's files outside the game
-- for the offline tests in this folder. Tests fill SPELLS[id] = { name, description } and
-- ITEMS[id] = { name, requiredLevel, useText }.
SPELLS, ITEMS = {}, {}

local function Inert()
    return setmetatable({}, { __index = function() return function() end end })
end

strtrim = function(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
strsplit = function(sep, text)
    local parts = {}
    for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do parts[#parts + 1] = part end
    return unpack(parts)
end
tContains = function(list, value)
    for _, v in ipairs(list) do if v == value then return true end end
    return false
end
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
Enum = {}
CreateFrame = function() return Inert() end
hooksecurefunc = function() end
C_Timer = { After = function() end }
UnitName = function() return "Tester" end
GetRealmName = function() return "Realm" end
UnitClass = function() return "Hunter", "HUNTER" end
UnitLevel = function() return 30 end
UnitFactionGroup = function() return "Horde" end
IsInGroup = function() return false end
IsInInstance = function() return false end
GetNumTalents = function() return 0 end
GetTalentTabInfo = function() return nil end
GetInventoryItemLink = function() return nil end
LOCALIZED_CLASS_NAMES_MALE = { HUNTER = "Hunter" }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) print(text) end }
SlashCmdList = {}

C_Spell = {
    GetSpellName = function(id) return SPELLS[id] and SPELLS[id][1] end,
    GetSpellDescription = function(id) return SPELLS[id] and SPELLS[id][2] end,
    GetSpellTexture = function() return 1 end,
    RequestLoadSpellData = function() end,
}
C_Item = {
    GetItemInfo = function(id)
        local item = ITEMS[id]
        if not item then return nil end
        return item[1], "link:" .. id, 1, 1, item[2]
    end,
    RequestLoadItemDataByID = function() end,
}
GetItemInfo = C_Item.GetItemInfo
C_TooltipInfo = {
    GetHyperlink = function(link)
        local id = tonumber(tostring(link):match("link:(%d+)"))
        local item = id and ITEMS[id]
        if not item then return nil end
        return { lines = { { leftText = item[1] }, { leftText = item[3] } } }
    end,
}

-- Load addon files in order, sharing one namespace table; returns it.
function LoadAddon(files)
    local BG = {}
    for _, file in ipairs(files) do
        assert(loadfile(file))("BetterGearing", BG)
    end
    BetterGearingDB = { weights = {}, chars = {} }
    BetterGearingCharDB = { profileMode = "auto" }
    return BG
end
