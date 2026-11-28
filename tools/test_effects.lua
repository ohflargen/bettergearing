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
