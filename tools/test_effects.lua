-- Run from the BetterGearing folder: luajit tools/test_effects.lua
-- Loads Stats.lua with minimal WoW stubs and checks BG:ParseEffectText on real description styles.
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
Enum = {}
CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
local BG = { OnChanged = function() end }
assert(loadfile("Stats.lua"))(nil, BG)

local cases = {
    { "Permanently enchant bracers to increase Stamina by 3.", { sta = 3 } },
    { "Permanently enchant chest armor to give +5 health.", { sta = 0.5 } },
    { "Permanently enchant a cloak to give 1 additional armor.", { armor = 1 } },
    { "Permanently enchant chest armor to increase all stats by 1.", { str = 1, agi = 1, sta = 1, int = 1, spi = 1 } },
    { "Permanently enchant a two-handed melee weapon to increase Intellect by 3.", { int = 3 } },
    { "Permanently enchant a melee weapon to do 2 additional points of damage.", { weapondamage = 2 } },
    { "Permanently enchant gloves to increase mining skill by 2.", nil },
    { "Permanently enchant boots to slightly increase run speed.", nil },
    { "Use: Restores 294 health over 21 sec. Must remain seated while eating. If you spend at least 10 seconds eating you will become well fed and gain 6 Stamina and Spirit for 15 min.", { sta = 6, spi = 6 } },
    { "Use: Increases agility by 4 for 1 hour.", { agi = 4 } },
    { "Use: Increases spell damage by up to 18 for 30 min.", { spdmg = 18 } },
    { "Use: Increases the player's maximum health by 120 for 1 hour.", { sta = 12 } },
    { "Use: Restores 700 to 900 health.", nil },
    { "+3 Agility", { agi = 3 } },
    { "Stamina +5", { sta = 5 } },
    { "+2 Weapon Damage", { weapondamage = 2 } },
    { "Crusader", nil },
    { "Use: Permanently increase the armor value of an item worn on the chest, legs, hands or feet by 24. Only one enchantment may be used per item.", { armor = 24 } },
    { "Use: Attaches a permanent scope to a bow or gun that increases its damage by 3.", { weapondamage = 3 } },
    { "Reinforced (+24 Armor)", { armor = 24 } },
    -- A kit already on a worn item, as Forever's tooltip shows it, and other two-stat wordings.
    { "Enchanted: Stamina +3 and Armor +24", { sta = 3, armor = 24 } },
    { "Enchanted: Attack Power +4 and Armor +16", { ap = 4, armor = 16 } },
    { "Enchanted: Spell Power +2 and Armor +16", { heal = 2, spdmg = 2, armor = 16 } },
    { "Enchanted: Agility +1", { agi = 1 } },
    { "+3 Stamina and +24 Armor", { sta = 3, armor = 24 } },
    { "+3 Stamina, +24 Armor", { sta = 3, armor = 24 } },
    { "+3 Stamina/+24 Armor", { sta = 3, armor = 24 } },
    { "Reinforced (+3 Stamina and +24 Armor)", { sta = 3, armor = 24 } },
    { "+6 Stamina and Spirit", { sta = 6, spi = 6 } },
    { "Enchanted: Mining +2 and Stamina +3", { sta = 3 } },
    { "Use: Permanently adds 6 spell power to an item worn on the chest, legs, hands or feet. Only one enchantment may be used per item.", { heal = 6, spdmg = 6 } },
    { "Use: Permanently increase the spell power of an item worn on the chest, legs, hands or feet by 6.", { heal = 6, spdmg = 6 } },
    { "Use: Permanently adds +6 Spell Power to leg armor.", { heal = 6, spdmg = 6 } },
    -- Forever's Forceful and Mystic kits (text from metabot.gg).
    { "Use: Permanently increase the Attack Power value by 4 and the armor value by 16 of an item worn on the chest, legs, hands, or feet.", { ap = 4, armor = 16 } },
    { "Use: Permanently increase the Spell Power value by 2 and the armor value by 16 of an item worn on the chest, legs, hands, or feet.", { heal = 2, spdmg = 2, armor = 16 } },
    { "Use: Attaches an Iron Spike to your shield that deals damage every time you block with it.", nil },
    { "Use: Permanently embroider your pants, increasing spell damage and healing by up to 25 and Stamina by 15.", { heal = 25, spdmg = 25, sta = 15 } },
}

local failed = 0
for _, case in ipairs(cases) do
    local got = BG:ParseEffectText(case[1])
    local ok = true
    if case[2] == nil then
        ok = got == nil
    else
        ok = got ~= nil
        for stat, value in pairs(case[2]) do
            if not got or math.abs((got[stat] or 0) - value) > 0.001 then ok = false end
        end
        for stat in pairs(got or {}) do
            if case[2][stat] == nil then ok = false end
        end
    end
    local shown = {}
    for stat, value in pairs(got or {}) do shown[#shown + 1] = stat .. "=" .. value end
    print((ok and "ok   " or "FAIL ") .. case[1]:sub(1, 70) .. "  -> " .. (got and table.concat(shown, " ") or "nil"))
    if not ok then failed = failed + 1 end
end
print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
