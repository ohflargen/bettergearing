-- BetterGearing: core namespace, saved variables, events, slash commands.
local ADDON, BG = ...
_G.BetterGearing = BG

BG.callbacks = {}

-- Anything that changes what counts as an upgrade (spec, profile, weights,
-- equipped gear) calls BG:Changed() so bags and caches refresh.
function BG:OnChanged(fn)
    table.insert(self.callbacks, fn)
end

function BG:Changed()
    for _, fn in ipairs(self.callbacks) do
        pcall(fn)
    end
end

--[[ Color an upgrade arrow: green as drawn for the active profile, orange for another one
    (other = true). The arrow textures are green, and tinting green orange only darkens it, so
    the texture is made gray first. ]]
-- kind: true or "other" = orange (another profile of yours), "alt" = blue (only for another
-- character, Alts.lua), anything else = the arrow's own green.
function BG:ColorArrow(texture, kind)
    local other, alt = kind == true or kind == "other", kind == "alt"
    if texture.SetDesaturated then
        texture:SetDesaturated((other or alt) and true or false)
    end
    if other then
        texture:SetVertexColor(1, 0.6, 0.1)
    elseif alt then
        texture:SetVertexColor(0.3, 0.6, 1)
    else
        texture:SetVertexColor(1, 1, 1)
    end
end

function BG:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99BetterGearing|r: " .. tostring(msg))
end

local function InitDB()
    BG.freshInstall = BetterGearingDB == nil   -- first time on this account (News.lua's welcome)
    BetterGearingDB = BetterGearingDB or {}
    BetterGearingDB.weights = BetterGearingDB.weights or {}   -- [profileKey][stat] = override
    BetterGearingDB.chars = BetterGearingDB.chars or {}       -- ["Name-Realm"] = snapshot (Preview.lua)
    BetterGearingCharDB = BetterGearingCharDB or {}
    -- BetterGearingCharDB.spec        : manual spec override (nil = automatic: weapon for paladins, else talents)
    -- BetterGearingCharDB.compareSpec : second spec judged alongside (nil = none)
    -- BetterGearingCharDB.profileMode : "auto" or a profile id such as "tank" / "solo"
    -- BetterGearingCharDB.preview     : nil, { char = "Name-Realm" } or { class = "MAGE", spec = "arcane" }
    -- BetterGearingCharDB.gearSets    : saved gear sets, BetterGearingCharDB.fishing: what fishing gear replaced,
    --                                   BetterGearingCharDB.gearProfile: profile "Best gear" equips for (GearSwap.lua)
    BetterGearingCharDB.profileMode = BetterGearingCharDB.profileMode or "auto"
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:RegisterEvent("CHARACTER_POINTS_CHANGED")
pcall(frame.RegisterEvent, frame, "PLAYER_TALENT_UPDATE")
pcall(frame.RegisterEvent, frame, "ACTIVE_TALENT_GROUP_CHANGED")
pcall(frame.RegisterEvent, frame, "TRAIT_CONFIG_UPDATED")   -- WoW Forever's talent window

-- Spec / group / zone / weapon changes: refresh and say so only when the active profile really changed.
local lastProfileKey
local function CheckProfile(quiet)
    local profile = BG:GetActiveProfile()
    local key = profile and profile.key or "none"
    if key ~= lastProfileKey then
        if lastProfileKey and profile and not quiet then
            BG:Print("now scoring gear for " .. profile.label .. ".")
        end
        lastProfileKey = key
        BG:Changed()
    end
end

-- A weapon swap fires one event per slot (two-hander off, then one-hander and shield on), so the
-- spec is checked once, shortly after the last one: no "now scoring" line for the halfway state.
local weaponCheckPending
local function CheckProfileSoon()
    if weaponCheckPending then
        return
    end
    weaponCheckPending = true
    C_Timer.After(0.5, function()
        weaponCheckPending = nil
        CheckProfile()
    end)
end

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then
            InitDB()
        end
        return
    end
    if not BetterGearingDB then
        return
    end
    if event ~= "PLAYER_EQUIPMENT_CHANGED" then
        BG:ForgetTalents()
    end
    if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" then
        BG:Changed()
        if event == "PLAYER_EQUIPMENT_CHANGED" and BG:SpecFollowsWeapon() then
            CheckProfileSoon()
        end
        return
    end
    CheckProfile(event == "PLAYER_ENTERING_WORLD")
    if event == "PLAYER_ENTERING_WORLD" then
        -- talents may not have arrived yet
        C_Timer.After(3, function()
            BG:ForgetTalents()
            CheckProfile(true)
        end)
    end
end)

SLASH_BETTERGEARING1 = "/bgear"
SLASH_BETTERGEARING2 = "/bettergearing"
SlashCmdList["BETTERGEARING"] = function(input)
    local cmd, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    local raw = rest or ""      -- as typed, for gear set names
    rest = raw:lower()

    if cmd == "" or cmd == "tune" then
        BG:ToggleTuneWindow()
    elseif cmd == "status" then
        local specId, how = BG:GetSpec()
        local profile = BG:GetActiveProfile()
        BG:Print("spec: " .. tostring(specId) .. " (" .. how .. "); profile mode: " .. BetterGearingCharDB.profileMode
            .. "; active profile: " .. (profile and profile.label or "none - no profile for this spec yet"))
        local preview = BG:GetPreview()
        if preview then
            BG:Print("previewing items for " .. preview.title .. " (/bgear view off to stop)")
        end
        local hooked, seen, arrows = BG:BagStatus()
        BG:Print("Bagnon hook: " .. (hooked and "installed" or "|cffff4040NOT installed|r") .. "; item buttons seen: " .. seen .. "; arrows showing: " .. arrows)
    elseif cmd == "spec" then
        BG:SetSpec(rest)
    elseif cmd == "compare" then
        -- /bgear compare <spec|off> : judge gear for a second spec as well
        if rest == "" then
            local compare = BG:GetCompareSpec()
            BG:Print(compare and ("also comparing " .. BG:SpecLabel(compare) .. ". /bgear compare off to stop.")
                or ("not comparing a second spec. /bgear compare <spec>: " .. BG:ListSpecs()))
        else
            BG:SetCompareSpec(rest)
        end
    elseif cmd == "profile" then
        if rest == "" or rest == "auto" then
            BetterGearingCharDB.profileMode = "auto"
        else
            BetterGearingCharDB.profileMode = rest
        end
        local profile = BG:GetActiveProfile()
        BG:Print("profile mode " .. BetterGearingCharDB.profileMode .. "; active: " .. (profile and profile.label or "none"))
        BG:Changed()
    elseif cmd == "news" or cmd == "whatsnew" then
        BG:ShowNews(true)
    elseif cmd == "find" or cmd == "dungeons" then
        BG:ToggleFinder()
    elseif cmd == "gear" then
        BG:ToggleGearWindow()
    elseif cmd == "fish" or cmd == "fishing" or cmd == "best" or cmd == "save" or cmd == "wear"
        or cmd == "equip" or cmd == "delete" or cmd == "sets" then
        BG:GearCommand(cmd, raw)
    elseif cmd == "view" then
        BG:PreviewCommand(rest)
    elseif cmd == "set" then
        -- /bgear set <stat> <value>   (applies to the active profile)
        local stat, value = rest:match("^(%S+)%s+(%-?[%d%.]+)$")
        local profile = BG:GetActiveProfile()
        if not profile then
            BG:Print("no active profile.")
        elseif not stat or not BG.STAT_LABELS[stat] then
            BG:Print("usage: /bgear set <stat> <value>. Stats: " .. BG:ListStats())
        else
            BG:SetWeight(profile.key, stat, tonumber(value))
            BG:Print(profile.label .. ": " .. BG.STAT_LABELS[stat] .. " = " .. value)
        end
    elseif cmd == "reset" then
        local profile = BG:GetActiveProfile()
        if profile then
            BG:ResetWeights(profile.key)
            BG:Print(profile.label .. " weights reset to defaults.")
        end
    elseif cmd == "alts" then
        -- /bgear alts [on|off|forget <name>] : upgrades for your other characters (Alts.lua)
        BG:AltsCommand(rest)
    elseif cmd == "unread" then
        -- Tooltip lines on worn and carried gear that weren't read (for other client languages).
        BG:ShowUnread()
    elseif cmd == "ah" then
        -- /bgear ah <part of a name> : how the Auction House view sees matching listings
        BG:DebugAuction(rest)
    elseif cmd == "debug" then
        -- /bgear debug [item link]  : dump the parsed stats of an item
        local link = input:match("(|c.-|h|r)")
        if not link then
            BG:Print("usage: /bgear debug [shift-click an item link]")
            return
        end
        local info = BG:GetItem(link)
        if not info then
            BG:Print("item not cached yet, try again.")
            return
        end
        BG:Print(link .. " slot=" .. tostring(info.equipLoc) .. " usable=" .. tostring(not info.unusable))
        for stat, value in pairs(info.stats) do
            BG:Print("  " .. (BG.STAT_LABELS[stat] or stat) .. " = " .. value)
        end
        for _, line in ipairs(info.unparsed) do
            BG:Print("  |cffff8800not understood:|r " .. line)
        end
        for _, line in ipairs(info.unread or {}) do
            BG:Print("  |cffff8800not read:|r " .. line)
        end
        if info.enchantText then
            local stats = BG:ParseEffectText(info.enchantText)
            BG:Print("  enchant: " .. info.enchantText .. " -> " .. (stats and BG:DescribeStats(stats) or "|cffff8800not understood|r"))
        end
        -- Food, elixirs, armor kits: how their "Use:" text is read.
        local use = BG:ItemUseText(link)
        if use and use ~= "" then
            local stats = BG:ParseEffectText(use)
            BG:Print("  use: " .. use)
            BG:Print("    -> " .. (stats and BG:DescribeStats(stats) or "|cffff8800no stats understood|r"))
        end
    else
        BG:Print("commands: /bgear (tuning window), status, spec <name|auto>, compare <spec|off>, profile <id|auto>, view <character|class spec|off>, find (upgrades window), gear (gear swap window), fish, best [profile], save|wear|delete <set>, sets, set <stat> <value>, reset, alts [on|off|forget <name>], news, unread, debug [link]")
    end
end
