-- Offline test of when the "what's new" panel opens and what it says.
-- Run from the BetterGearing folder: luajit tools/test_news.lua
dofile("tools/wow_stubs.lua")

-- A frame stub that remembers the panel's body text and whether it was shown.
local shown, body
CreateFrame = function()
    local frame = {}
    return setmetatable(frame, { __index = function(_, key)
        if key == "CreateTexture" then
            return function() return setmetatable({}, { __index = function() return function() end end }) end
        elseif key == "CreateFontString" then
            return function()
                local fs = {}
                return setmetatable(fs, { __index = function(_, k)
                    if k == "SetText" then return function(_, text)
                        body = (body or "") .. "\n" .. tostring(text)
                    end end
                    if k == "GetStringHeight" then return function() return 100 end end
                    return function() end
                end })
            end
        elseif key == "Show" then
            return function() shown = true end
        end
        return function() end
    end })
end
UISpecialFrames = {}
InCombatLockdown = function() return false end
local version = "@project-version@"
C_AddOns = { GetAddOnMetadata = function() return version end }

local BG = LoadAddon({ "Core.lua", "News.lua" })
BG.Print = function() end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

local function Run(fresh, seen, off, manual)
    shown, body = false, nil
    BetterGearingDB = { weights = {}, chars = {}, newsSeen = seen, newsOff = off }
    BG.freshInstall = fresh
    BG:ShowNews(manual)
    return shown
end

local function LastBody()
    return body or ""
end

Check("New install opens", Run(true, nil, nil, false))
local text = LastBody()
Check("New install: features, no 'New in'", text:find("What BetterGearing does") and not text:find("New in"))
Check("Seen version saved (unbuilt copy counts as newest)", BetterGearingDB.newsSeen == "0.11.0")

Check("Existing user without the panel before: opens", Run(false, nil, nil, false))
text = LastBody()
Check("  with 'New in 0.11.0' and the features", text:find("New in 0.11.0") and text:find("What BetterGearing does"))

Check("Same version again: stays closed", not Run(false, "0.11.0", nil, false))

version = "v0.10.1"
Check("Fix-only update (no entry): stays closed", not Run(false, "0.10.0", nil, false))
Check("  but remembers 0.10.1", BetterGearingDB.newsSeen == "0.10.1")

version = "v0.10.0"
Check("Update from 0.9.0 opens", Run(false, "0.9.0", nil, false))
text = LastBody()
Check("  with only the news", text:find("New in 0.10.0") and not text:find("What BetterGearing does"))

Check("Turned off: stays closed", not Run(false, "0.9.0", true, false))
Check("  still remembers the version", BetterGearingDB.newsSeen == "0.10.0")
Check("/bgear news opens even when turned off", Run(false, "0.10.0", true, true))

version = "v0.11.0"
Check("Update from 0.10.0 to 0.11.0 opens", Run(false, "0.10.0", nil, false))
text = LastBody()
Check("  with 'New in 0.11.0' only", text:find("New in 0.11.0") and not text:find("New in 0.10.0"))

version = "v0.12.0-beta1"
Check("Beta version parsed, opens nothing new past 0.11.0", not Run(false, "0.11.0", nil, false))

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
