-- luacheck settings for BetterGearing. Run from this folder: luacheck *.lua
-- Catches accidental globals, misspelled WoW API names and unused locals before release.
-- When the addon starts using a new WoW function or frame, add it to read_globals below.
std = "lua51"
max_line_length = false
exclude_files = { "tools/**" }   -- the offline tests stub the WoW API with globals on purpose

ignore = {
    "212",   -- unused argument: WoW callbacks (self, event, ...) often ignore some
    "43.",   -- a local shadowing an upvalue: harmless and common here
}

-- Globals the addon writes: its saved variables and its slash command.
globals = {
    "BetterGearingDB", "BetterGearingCharDB",
    "SLASH_BETTERGEARING1", "SLASH_BETTERGEARING2",
    "SlashCmdList",
}

-- WoW API, Blizzard frames and Lua extras the addon reads.
read_globals = {
    -- Lua extras WoW provides
    "strsplit", "strtrim", "tContains", "tinsert", "wipe", "issecretvalue",

    -- API namespaces
    "C_AddOns", "C_AuctionHouse", "C_ClassTalents", "C_Container", "C_Item", "C_QuestLog", "C_Spell", "C_Texture",
    "C_Timer", "C_TooltipInfo", "C_TradeSkillUI", "C_Traits", "Constants", "Enum",

    -- API functions
    "CanInspect", "ClearCursor", "CreateFrame", "CursorHasItem", "EquipCursorItem",
    "EquipItemByName", "GetAddOnMetadata", "GetContainerItemLink", "GetContainerNumSlots",
    "GetInventoryItemID", "GetInventoryItemLink", "GetInventoryItemTexture", "GetItemInfo",
    "GetItemInfoInstant", "GetLootSlotLink", "GetMerchantItemLink", "GetMoneyString",
    "GetNumTalents", "GetNumTrainerServices", "GetQuestItemLink", "GetQuestLogItemLink",
    "GetRealmName", "GetSpellDescription", "GetSpellInfo", "GetSpellLink", "GetTalentInfo",
    "GetTalentTabInfo", "GetTime", "GetTrainerServiceInfo", "GetTrainerServiceItemLink",
    "HandleModifiedItemClick", "InCombatLockdown", "IsInGroup", "IsInInstance",
    "IsModifiedClick", "IsQuestFlaggedCompleted", "IsTradeskillTrainer", "NotifyInspect", "PickupInventoryItem",
    "StaticPopup_Visible", "UnitClass", "UnitExists", "UnitFactionGroup", "UnitGUID",
    "UnitIsPlayer", "UnitIsUnit", "UnitLevel", "UnitName", "hooksecurefunc",

    -- Blizzard UI functions, mixins and utilities
    "ClassTrainerFrame_Update", "GameTooltip_Hide", "GameTooltip_ShowCompareItem",
    "MenuResponse", "MenuUtil", "ScrollBoxListMixin", "TooltipComparisonManager",
    "TooltipDataProcessor", "TooltipUtil",

    -- Blizzard frames
    "AuctionHouseFrame", "AuctionHouseFrameDisplayMode", "CharacterFrame", "ClassTrainerFrame",
    "GameTooltip", "InspectFrame", "ProfessionsFrame", "QuestFrame", "QuestInfoFrame",
    "UIParent", "UISpecialFrames", "WorldFrame", "GetLocale", "ChatFontNormal",
    "ITEM_SOULBOUND", "ITEM_BIND_ON_PICKUP", "ITEM_BIND_QUEST", "time",

    -- Blizzard constants and tables
    "DEFAULT_CHAT_FRAME", "ITEM_QUALITY_COLORS", "LOCALIZED_CLASS_NAMES_MALE", "NUM_BAG_SLOTS",
    "RAID_CLASS_COLORS",
}
