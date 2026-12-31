-- BetterGearing: judge items for another character ("preview"), for example while crafting
-- or shopping for an alt, or for another player you inspected. Every character saves a snapshot of its class, spec, level and worn
-- gear account-wide, so any of your characters can compare items against another one's gear.
local _, BG = ...

local function CharKey()
    return UnitName("player") .. "-" .. (GetRealmName() or "")
end

-- "Name-Realm" of the logged-in character, the key for account-wide per-character data.
function BG:CharKey()
    return CharKey()
end

local function SpecLabel(classFile, specId)
    local classData = BG.SPECS[classFile]
    local spec = classData and classData.specs[specId]
    local className = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile] or classFile
    return (spec and spec.label or tostring(specId)) .. " " .. className
end

--[[ Specs you picked for other players, by their GUID (account-wide), so you set it once per
    person: their talents can't always be read, and the talents say nothing about tank vs dps gear. ]]
function BG:RememberedSpec(guid)
    local specs = BetterGearingDB and BetterGearingDB.specFor
    return specs and guid and specs[guid]
end

function BG:RememberSpec(guid, spec)
    if not (BetterGearingDB and guid) then
        return
    end
    BetterGearingDB.specFor = BetterGearingDB.specFor or {}
    BetterGearingDB.specFor[guid] = spec
    -- Keep an active preview of the same player in step.
    local preview = BetterGearingCharDB.preview
    for _, snap in ipairs({ preview and preview.inspect, BetterGearingCharDB.lastInspect }) do
        if snap and snap.guid == guid then
            snap.spec, snap.specHow = spec, "chosen"
        end
    end
    self:Changed()
end

-- Dungeon quests this character has finished (Sources.lua), added to those saved before: right
-- after login the game may not know them yet. A lower level than saved is a new character that
-- took the name of a deleted one, so it starts over.
local function QuestsDone(level)
    local done = BG.FinishedDungeonQuests and BG:FinishedDungeonQuests() or {}
    local old = BetterGearingDB.chars[CharKey()]
    if old and old.questsDone and (old.level or 1) <= level then
        for questID in pairs(old.questsDone) do
            done[questID] = true
        end
    end
    return done
end

function BG:SaveSnapshot()
    if not BetterGearingDB then
        return
    end
    local who = self:PlayerWho()
    local gear = {}
    for _, slot in ipairs(self.GEAR_SLOTS) do
        gear[slot] = who.Link(slot)
    end
    BetterGearingDB.chars[CharKey()] = {
        name = UnitName("player"), class = who.class, spec = (self:GetSpec()),
        level = who.level, dualWield = who.dualWield, gear = gear,
        compareSpec = self:GetCompareSpec(),        -- Alts.lua: judged for this spec too
        faction = UnitFactionGroup("player"),       -- Alts.lua: only same-faction alts can get mail
        lastSeen = time(),                          -- Alts.lua: "last played" in the alts list
        questsDone = QuestsDone(who.level),         -- Sources.lua: no rewards from finished quests
    }
end

-- Spec, level, gear and profile changes all go through BG:Changed().
BG:OnChanged(function()
    BG:SaveSnapshot()
end)

--[[ BG:GetPreview() -> nil, or { who, profiles, title }
    who is shaped like BG:PlayerWho() (see Score.lua).
]]
function BG:GetPreview()
    local preview = BetterGearingCharDB and BetterGearingCharDB.preview
    if not preview then
        return nil
    end
    if preview.char then
        local snap = BetterGearingDB.chars[preview.char]
        if not snap or preview.char == CharKey() then
            return nil
        end
        local profiles = self:AltProfiles(preview.char)      -- every spec ticked for it (Alts.lua)
        if #profiles == 0 then
            return nil
        end
        local gear = snap.gear or {}
        return {
            who = {
                class = snap.class, level = snap.level or 1, dualWield = snap.dualWield,
                Link = function(slot) return gear[slot] end,
            },
            profiles = profiles,
            title = string.format("%s (%d %s)", snap.name, snap.level or 1, self:AltSpecText(preview.char)),
        }
    end
    if preview.inspect then
        -- Another player, as they were when you inspected them.
        local snap = preview.inspect
        local profiles = self:ProfilesFor(snap.class, snap.spec)
        if #profiles == 0 then
            return nil
        end
        local gear = snap.gear or {}
        return {
            who = {
                class = snap.class, level = snap.level or 1, dualWield = snap.dualWield,
                Link = function(slot) return gear[slot] end,
            },
            profiles = profiles,
            title = string.format("%s (%d %s, inspected)", snap.name, snap.level or 1, SpecLabel(snap.class, snap.spec)),
        }
    end
    local profiles = self:ProfilesFor(preview.class, preview.spec)
    if #profiles == 0 then
        return nil
    end
    return {
        who = {
            class = preview.class, level = 999, noGear = true,
            dualWield = self.DUAL_WIELD_CLASSES[preview.class] or false,
            Link = function() return nil end,
        },
        profiles = profiles,
        title = SpecLabel(preview.class, preview.spec),
    }
end

-- Whose upgrades the recipe list marks: the previewed character when there is gear to compare
-- with, otherwise nil (the logged-in character). Returns { who, profiles, active, title }.
function BG:ArrowTarget()
    local preview = self:GetPreview()
    if not preview or preview.who.noGear then
        return nil
    end
    return { who = preview.who, profiles = preview.profiles, active = preview.profiles[1], title = preview.title }
end

local function Set(preview, message)
    BetterGearingCharDB.preview = preview
    if preview and preview.inspect then
        BetterGearingCharDB.lastInspect = preview.inspect   -- stays pickable after the preview ends
    end
    if message then
        BG:Print(message)
    end
    BG:Changed()
end

local function ClassColored(classFile, text)
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    return color and color.colorStr and ("|c" .. color.colorStr .. text .. "|r") or text
end

--[[ Choices for the recipe list's character picker, in display order:
    { label, selected = bool, Select = function } for you, each saved character with a profile,
    and the last player you inspected.
]]
function BG:PreviewChoices()
    local preview = BetterGearingCharDB and BetterGearingCharDB.preview
    local here = CharKey()
    local choices = {}
    local _, myClass = UnitClass("player")
    table.insert(choices, {
        label = ClassColored(myClass, UnitName("player")) .. " (you)",
        selected = self:ArrowTarget() == nil,
        Select = function() Set(nil) end,
    })

    local chars = {}
    for key, snap in pairs(BetterGearingDB.chars) do
        if key ~= here and #self:ProfilesFor(snap.class, snap.spec) > 0 then
            table.insert(chars, { key = key, snap = snap })
        end
    end
    table.sort(chars, function(a, b) return (a.snap.name or a.key) < (b.snap.name or b.key) end)
    for _, entry in ipairs(chars) do
        local key, snap = entry.key, entry.snap
        table.insert(choices, {
            label = string.format("%s (%d %s)", ClassColored(snap.class, snap.name or key), snap.level or 1,
                SpecLabel(snap.class, snap.spec)),
            selected = preview ~= nil and preview.char == key,
            Select = function() Set({ char = key }) end,
        })
    end

    local inspected = BetterGearingCharDB.lastInspect
    if inspected and #self:ProfilesFor(inspected.class, inspected.spec) > 0 then
        table.insert(choices, {
            label = string.format("%s (%d %s, inspected)", ClassColored(inspected.class, inspected.name),
                inspected.level or 1, SpecLabel(inspected.class, inspected.spec)),
            selected = preview ~= nil and preview.inspect ~= nil and preview.inspect.guid == inspected.guid,
            Select = function() Set({ inspect = inspected }) end,
            inspected = true,
        })
    end
    return choices
end

--[[ Inspecting another player.
    NotifyInspect asks the server for their gear and talents; INSPECT_READY says it arrived.
    Item links can trail the event slightly, so missing slots that show an icon are read again.
]]
local pending      -- { guid, unit, spec (chosen by you, or nil), tries }

-- The game sometimes keeps a value secret (another player's GUID, in a dungeon fight for one).
-- Comparing a secret value is an error, so check first.
function BG:Readable(value)
    return not (issecretvalue and issecretvalue(value))
end

-- A unit's GUID, or nil while there is none or the game hides it.
function BG:GUIDOf(unit)
    local guid = UnitGUID(unit)
    return self:Readable(guid) and guid or nil
end

local function SpecList(classFile)
    local specs = {}
    for id in pairs(BG.SPECS[classFile] and BG.SPECS[classFile].specs or {}) do
        table.insert(specs, id)
    end
    table.sort(specs)
    return table.concat(specs, ", ")
end

local function ReadInspect()
    local job = pending
    if not job then
        return
    end
    local unit = job.unit
    if BG:GUIDOf(unit) ~= job.guid then
        pending = nil
        BG:Print("lost the inspected player (target changed). Try again.")
        return
    end
    local gear, missing = {}, false
    for _, slot in ipairs(BG.GEAR_SLOTS) do
        gear[slot] = GetInventoryItemLink(unit, slot)
        if not gear[slot] and GetInventoryItemTexture and GetInventoryItemTexture(unit, slot) then
            missing = true
        end
    end
    if missing and job.tries < 6 then
        job.tries = job.tries + 1
        C_Timer.After(0.5, function()
            if pending == job then
                ReadInspect()
            end
        end)
        return
    end
    pending = nil

    local name = UnitName(unit)
    local _, classFile = UnitClass(unit)
    local spec, how = job.spec or BG:RememberedSpec(job.guid), "chosen"
    if not spec then
        spec, how = BG:SpecFromTalents(classFile, true)
    end
    if not spec or #BG:ProfilesFor(classFile, spec) == 0 then
        BG:Print(name .. "'s class has no profiles yet.")
        return
    end
    local snap = {
        guid = job.guid, name = name, class = classFile, spec = spec, specHow = how,
        level = UnitLevel(unit) or 1, dualWield = BG.DUAL_WIELD_CLASSES[classFile] or false, gear = gear,
    }
    local message = "previewing items for " .. name .. " (" .. SpecLabel(classFile, spec) .. "), compared with their gear right now."
    if how == "default" then
        message = message .. " |cffffd100Couldn't read their talents, so the spec is a guess.|r Pick theirs with /bgear view target <spec>: "
            .. SpecList(classFile) .. "."
    end
    Set({ inspect = snap }, message)
end

-- Inspect a player and make them the preview. spec: optional spec id you choose for them.
function BG:InspectPreview(unit, spec)
    unit = unit or "target"
    if not UnitExists(unit) or not UnitIsPlayer(unit) then
        self:Print("target a player first.")
        return
    end
    if UnitIsUnit(unit, "player") then
        self:Print("that is you.")
        return
    end
    local guid = self:GUIDOf(unit)
    if not guid then
        self:Print("the game is hiding who that player is right now. Try again after the fight.")
        return
    end
    local _, classFile = UnitClass(unit)
    if spec and not (self.SPECS[classFile] and self.SPECS[classFile].specs[spec]) then
        self:Print("unknown spec for " .. UnitName(unit) .. ". Specs: " .. SpecList(classFile))
        return
    end

    -- A spec you name is remembered for this player. Changing the spec of the player already
    -- being previewed needs no new inspect.
    if spec then
        local current = BetterGearingCharDB.preview and BetterGearingCharDB.preview.inspect
        local sameAsPreview = current and current.guid == guid
        self:RememberSpec(guid, spec)
        if sameAsPreview then
            self:Print("previewing " .. current.name .. " as " .. SpecLabel(classFile, spec) .. ".")
            return
        end
    end

    if not (CanInspect and CanInspect(unit)) then
        self:Print("can't inspect " .. UnitName(unit) .. " from here. Get closer and try again.")
        return
    end
    local job = { guid = guid, unit = unit, spec = spec, tries = 0 }
    pending = job
    NotifyInspect(unit)
    C_Timer.After(4, function()
        if pending == job and job.tries == 0 then
            pending = nil
            self:Print("no inspect answer for " .. (UnitName(unit) or "that player") .. ". Get closer and try again.")
        end
    end)
end

-- Is this unit the player being previewed?
function BG:IsInspectPreview(unit)
    local current = BetterGearingCharDB and BetterGearingCharDB.preview and BetterGearingCharDB.preview.inspect
    local guid = current ~= nil and unit ~= nil and self:GUIDOf(unit) or nil
    return guid ~= nil and guid == current.guid
end

local inspectEvents = CreateFrame("Frame")
inspectEvents:RegisterEvent("INSPECT_READY")
inspectEvents:SetScript("OnEvent", function(_, _, guid)
    if pending and BG:Readable(guid) and guid == pending.guid then
        ReadInspect()
    end
end)

local function ListCharacters()
    local here = CharKey()
    local names = {}
    for key, snap in pairs(BetterGearingDB.chars) do
        if key ~= here then
            table.insert(names, string.format("%s (%d %s)", snap.name, snap.level or 1, SpecLabel(snap.class, snap.spec)))
        end
    end
    table.sort(names)
    return #names > 0 and table.concat(names, ", ") or "none yet - log in on each character once to save it"
end

-- /bgear view [character | class [spec] | off]   (input already lowercased)
function BG:PreviewCommand(rest)
    if rest == "" then
        local preview = self:GetPreview()
        self:Print("previewing: " .. (preview and preview.title or "nobody") .. ".")
        self:Print("usage: /bgear view <character> | target [spec] | <class> [spec] | off. Saved characters: " .. ListCharacters())
        return
    end
    if rest == "off" then
        Set(nil, "preview off.")
        return
    end
    local targetSpec = rest:match("^target%s*([%a_]*)$")
    if targetSpec then
        self:InspectPreview("target", targetSpec ~= "" and targetSpec or nil)
        return
    end

    for key, snap in pairs(BetterGearingDB.chars) do
        if key:lower() == rest or (snap.name or ""):lower() == rest then
            if key == CharKey() then
                self:Print("that is the character you are playing.")
                return
            end
            if #self:ProfilesFor(snap.class, snap.spec) == 0 then
                self:Print(snap.name .. " has no spec with a profile yet.")
                return
            end
            Set({ char = key }, "previewing items for " .. snap.name .. " (" .. SpecLabel(snap.class, snap.spec)
                .. "), compared with their gear as of their last login.")
            return
        end
    end

    local className, specId = rest:match("^(%a+)%s*([%a_]*)$")
    local classFile = className and className:upper()
    local classData = classFile and self.SPECS[classFile]
    if classData then
        specId = (specId ~= "" and specId) or classData.default
        if classData.specs[specId] then
            Set({ class = classFile, spec = specId }, "previewing items for " .. SpecLabel(classFile, specId)
                .. " (scores only - no gear to compare with).")
        else
            local specs = {}
            for id in pairs(classData.specs) do
                table.insert(specs, id)
            end
            table.sort(specs)
            self:Print("unknown spec. " .. className .. " specs: " .. table.concat(specs, ", "))
        end
        return
    end
    self:Print("no saved character or class called '" .. rest .. "'. Saved characters: " .. ListCharacters())
end

--[[ Whose upgrades the gear finder shows, independent of the preview. A target description is
    { me = true }, { char = "Name-Realm" } or { inspect = snapshot } (as ReadInspect saves it).
    BG:ResolveTarget(desc) -> who, profiles (the first one is the main one), label; or nil. ]]
function BG:ResolveTarget(desc)
    if not desc or desc.me then
        local active = self:GetActiveProfile()
        if not active then
            return nil
        end
        local profiles = { active }
        for _, profile in ipairs(self:GetProfiles()) do
            if profile ~= active then
                table.insert(profiles, profile)
            end
        end
        local _, classFile = UnitClass("player")
        return self:PlayerWho(), profiles, string.format("%s (%d %s)", ClassColored(classFile, UnitName("player")),
            UnitLevel("player") or 1, SpecLabel(classFile, (self:GetSpec()))
            .. (self:GetCompareSpec() and (" + " .. self:SpecLabel(self:GetCompareSpec())) or ""))
    end
    local snap = desc.inspect or (desc.char and BetterGearingDB.chars[desc.char])
    if not snap then
        return nil
    end
    local remembered = desc.inspect and self:RememberedSpec(snap.guid)
    local spec = remembered or snap.spec
    local profiles = desc.char and self:AltProfiles(desc.char) or self:ProfilesFor(snap.class, spec)
    if #profiles == 0 then
        return nil
    end
    local gear = snap.gear or {}
    local questsDone = desc.char and snap.questsDone
    local who = {
        class = snap.class, level = snap.level or 1, dualWield = snap.dualWield,
        Link = function(slot) return gear[slot] end,
        QuestDone = questsDone and function(questID) return questsDone[questID] end or nil,
    }
    local note = ""
    if desc.inspect then
        local how = remembered and "chosen" or snap.specHow
        note = ", " .. (how == "chosen" and "your pick" or how == "default" and "spec is a guess" or "inspected")
    end
    return who, profiles, string.format("%s (%d %s%s)", ClassColored(snap.class, snap.name or "?"), snap.level or 1,
        desc.char and self:AltSpecText(desc.char) or SpecLabel(snap.class, spec), note)
end

-- Players you inspected are only kept for the session: at login (not on /reload) the last one is
-- forgotten, and a preview of one ends. Specs you picked for players (specFor) are kept.
local sessionStart = CreateFrame("Frame")
sessionStart:RegisterEvent("PLAYER_ENTERING_WORLD")
sessionStart:SetScript("OnEvent", function(self, _, isInitialLogin)
    self:UnregisterAllEvents()
    if not (isInitialLogin and BetterGearingCharDB) then
        return
    end
    BetterGearingCharDB.lastInspect = nil
    if BetterGearingCharDB.preview and BetterGearingCharDB.preview.inspect then
        BetterGearingCharDB.preview = nil
        BG:Changed()
    end
end)

-- Keep an inspected player pickable later (the profession window's "Arrows for:" and the
-- BetterGearing window's menu) without making them the preview.
function BG:RememberInspect(snap)
    if BetterGearingCharDB and snap and snap.guid then
        BetterGearingCharDB.lastInspect = snap
    end
end

-- Same description? (for marking the selected entry in the finder's menu)
function BG:SameTarget(a, b)
    if not (a and b) then
        return false
    end
    if a.me or b.me then
        return a.me == b.me
    end
    if a.char or b.char then
        return a.char == b.char
    end
    return a.inspect.guid == b.inspect.guid
end

-- Choices for the finder's "Upgrades for" menu: you, your other characters, the last player you
-- inspected, and extra (the target being shown) when it is none of those. { desc, label } each.
function BG:TargetChoices(extra)
    local choices = {}
    local function Add(desc)
        for _, choice in ipairs(choices) do
            if self:SameTarget(choice.desc, desc) then
                return
            end
        end
        local who, _, label = self:ResolveTarget(desc)
        if who then
            table.insert(choices, { desc = desc, label = label })
        end
    end
    Add({ me = true })
    local keys = {}
    for key in pairs(BetterGearingDB.chars) do
        if key ~= CharKey() then
            table.insert(keys, key)
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        Add({ char = key })
    end
    if BetterGearingCharDB.lastInspect then
        Add({ inspect = BetterGearingCharDB.lastInspect })
    end
    if extra then
        Add(extra)
    end
    return choices
end
