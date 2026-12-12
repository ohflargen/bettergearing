-- BetterGearing: is a carried item an upgrade for one of your other characters?
-- Each character's snapshot (class, spec, level, worn gear; see Preview.lua) is judged against.
-- Tooltips list the alts an item is an upgrade for, and bag arrows turn blue for items that are
-- only an upgrade for an alt (green, for the character you're on, wins). Items bound to this
-- character are left out, since they can't be mailed. On by default; /bgear alts off, or the
-- checkbox in the stat weights window, turns it off (account-wide).
local _, BG = ...

local LOOKAHEAD_LEVELS = 5      -- same as the recipe list: upgrades within 5 levels count, "at level N"

function BG:AltsOn()
    return BetterGearingDB ~= nil and not BetterGearingDB.altsOff
end

local targets       -- built once per session: other characters' snapshots don't change meanwhile

function BG:SetAltsOn(on)
    BetterGearingDB.altsOff = (not on) or nil
    targets = nil
    self:Print(on and "showing upgrades for your other characters in tooltips and bag arrows (blue)."
        or "not showing upgrades for your other characters.")
    self:Changed()
end

--[[ Specs an alt is judged for: the one its talents gave at its last login, the second spec it
    compares (/bgear spec compare, saved in its snapshot), and any you ticked for it in the
    My alts menu. Ticks are kept account-wide in BetterGearingDB.altSpecs[key][specId]: true adds a
    spec, false drops the compared one. The talent spec is always in. ]]
local function ClassTabs(classFile)
    local classData = BG.SPECS[classFile]
    local list = {}
    for _, specId in ipairs(classData and classData.tabs or {}) do
        if classData.specs[specId] then
            list[#list + 1] = specId
        end
    end
    return list
end

-- BG:AltSpecIds(key) -> spec ids with profiles, the talent spec first, then talent-tab order.
function BG:AltSpecIds(key)
    local snap = BetterGearingDB and BetterGearingDB.chars and BetterGearingDB.chars[key]
    if not (snap and snap.class) then
        return {}
    end
    local picks = BetterGearingDB.altSpecs and BetterGearingDB.altSpecs[key] or {}
    local list = {}
    if #self:ProfilesFor(snap.class, snap.spec) > 0 then
        list[1] = snap.spec
    end
    for _, specId in ipairs(ClassTabs(snap.class)) do
        local wanted = picks[specId]
        if wanted == nil then
            wanted = specId == snap.compareSpec
        end
        if wanted and specId ~= snap.spec and #self:ProfilesFor(snap.class, specId) > 0 then
            list[#list + 1] = specId
        end
    end
    return list
end

-- All profiles of an alt's specs, the talent spec's first (for /bgear view and the gear finder).
function BG:AltProfiles(key)
    local snap = BetterGearingDB.chars[key]
    local profiles = {}
    for _, specId in ipairs(self:AltSpecIds(key)) do
        for _, profile in ipairs(self:ProfilesFor(snap.class, specId)) do
            profiles[#profiles + 1] = profile
        end
    end
    return profiles
end

-- Tick or untick a spec for an alt. The talent spec can't be unticked.
function BG:SetAltSpec(key, specId, on)
    local snap = BetterGearingDB.chars[key]
    if not snap or specId == snap.spec then
        return false
    end
    BetterGearingDB.altSpecs = BetterGearingDB.altSpecs or {}
    BetterGearingDB.altSpecs[key] = BetterGearingDB.altSpecs[key] or {}
    BetterGearingDB.altSpecs[key][specId] = on and true or false
    targets = nil
    self:Changed()
    return true
end

local function SpecName(classFile, specId)
    local classData = BG.SPECS[classFile]
    local spec = classData and classData.specs[specId]
    return spec and spec.label or tostring(specId)
end

-- "Retribution + Protection": the specs an alt is checked for.
function BG:AltSpecText(key)
    local snap = BetterGearingDB.chars[key]
    local labels = {}
    for _, specId in ipairs(self:AltSpecIds(key)) do
        labels[#labels + 1] = SpecName(snap.class, specId)
    end
    return #labels > 0 and table.concat(labels, " + ") or tostring(snap and snap.spec or "?")
end

--[[ BG:AltTargets() -> list of { key, name, class, level, spec, who, profiles, active }, one per
    spec an alt is judged for, highest level first. Only characters on this realm and faction (the
    ones you can mail to), with a profile for the spec. ]]
function BG:AltTargets()
    if targets then
        return targets
    end
    targets = {}
    if not (BetterGearingDB and BetterGearingDB.chars) then
        return targets
    end
    local me, realm, faction = self:CharKey(), GetRealmName() or "", UnitFactionGroup("player")
    for key, snap in pairs(BetterGearingDB.chars) do
        local sameRealm = key:match("^[^%-]+%-(.*)$") == realm
        local sameFaction = not snap.faction or snap.faction == faction
        if key ~= me and sameRealm and sameFaction and snap.class then
            local gear = snap.gear or {}
            local who = {
                class = snap.class, level = snap.level or 1, dualWield = snap.dualWield,
                Link = function(slot) return gear[slot] end,
            }
            for order, specId in ipairs(self:AltSpecIds(key)) do
                local profiles = self:ProfilesFor(snap.class, specId)
                targets[#targets + 1] = {
                    key = key, name = snap.name or key, class = snap.class, level = snap.level or 1,
                    spec = specId, order = order, who = who,
                    profiles = profiles, active = profiles[1],
                }
            end
        end
    end
    table.sort(targets, function(a, b)
        if a.level ~= b.level then
            return a.level > b.level
        elseif a.name ~= b.name then
            return a.name < b.name
        end
        return a.order < b.order
    end)
    return targets
end

--[[ Managing the list. The game doesn't tell addons when a character is deleted, so its snapshot
    stays until it's forgotten here (the Alts button in the stat weights window, or
    /bgear alts forget <name>). A forgotten character that logs in again is saved again. ]]

-- "today", "yesterday", "12 days ago", or "before this update" for snapshots without a date.
function BG:LastPlayedText(stamp)
    if not stamp then
        return "before this update"
    end
    local days = math.floor((time() - stamp) / 86400)
    if days <= 0 then
        return "today"
    elseif days == 1 then
        return "yesterday"
    end
    return days .. " days ago"
end

--[[ BG:AltList() -> every saved character except this one, most recently played first:
    { key, name, class, level, label, lastSeen, checked, specs } (label: its specs, "Retribution +
    Protection"; checked = judged for upgrades, false for another realm or faction or a spec without
    a profile; specs = { id, label, on, main } for each spec of its class, for the menu ticks). ]]
function BG:AltList()
    local checked = {}
    for _, target in ipairs(self:AltTargets()) do
        checked[target.key] = true
    end
    local list, me = {}, self:CharKey()
    for key, snap in pairs(BetterGearingDB and BetterGearingDB.chars or {}) do
        if key ~= me then
            local on, labels = {}, {}
            for _, specId in ipairs(self:AltSpecIds(key)) do
                on[specId] = true
                labels[#labels + 1] = SpecName(snap.class, specId)
            end
            local specs = {}
            for _, specId in ipairs(ClassTabs(snap.class)) do
                specs[#specs + 1] = { id = specId, label = SpecName(snap.class, specId),
                    on = on[specId] or false, main = specId == snap.spec }
            end
            list[#list + 1] = {
                key = key, name = snap.name or key, class = snap.class, level = snap.level or 1,
                label = #labels > 0 and table.concat(labels, " + ") or tostring(snap.spec or "?"),
                lastSeen = snap.lastSeen, checked = checked[key] or false, specs = specs,
            }
        end
    end
    table.sort(list, function(a, b)
        if (a.lastSeen or 0) ~= (b.lastSeen or 0) then
            return (a.lastSeen or 0) > (b.lastSeen or 0)
        end
        return a.name < b.name
    end)
    return list
end

function BG:ForgetAlt(key)
    local snap = BetterGearingDB.chars[key]
    if not snap or key == self:CharKey() then
        return false
    end
    BetterGearingDB.chars[key] = nil
    if BetterGearingDB.altSpecs then
        BetterGearingDB.altSpecs[key] = nil
    end
    targets = nil
    local preview = BetterGearingCharDB.preview
    if preview and preview.char == key then
        BetterGearingCharDB.preview = nil
    end
    self:Print("forgot " .. (snap.name or key) .. ". It's saved again if you log in on it.")
    self:Changed()
    return true
end

-- /bgear alts [on|off|forget <name>|spec <name> <spec>]
function BG:AltsCommand(rest)
    if rest == "on" or rest == "off" then
        return self:SetAltsOn(rest == "on")
    end
    local specName, specWord = rest:match("^spec%s+(%S+)%s*(%S*)$")
    if specName then
        for _, alt in ipairs(self:AltList()) do
            if alt.name:lower() == specName then
                local ids = {}
                for _, spec in ipairs(alt.specs) do
                    ids[#ids + 1] = spec.id
                    if specWord ~= "" and (spec.id == specWord or spec.label:lower() == specWord) then
                        if spec.main then
                            return self:Print(alt.name .. "'s talents are " .. spec.label .. ", so that one is always checked.")
                        end
                        self:SetAltSpec(alt.key, spec.id, not spec.on)
                        return self:Print(alt.name .. ": " .. (spec.on and "no longer checking " or "also checking ")
                            .. spec.label .. ". Now checking " .. self:AltSpecText(alt.key) .. ".")
                    end
                end
                return self:Print("usage: /bgear alts spec " .. alt.name .. " <spec>, one of: " .. table.concat(ids, ", ")
                    .. ". Now checking " .. alt.label .. ".")
            end
        end
        return self:Print("no saved character named \"" .. specName .. "\". /bgear alts lists them.")
    end
    local forget = rest:match("^forget%s+(.+)$")
    if forget then
        for _, alt in ipairs(self:AltList()) do
            if alt.name:lower() == strtrim(forget) then
                return self:ForgetAlt(alt.key)
            end
        end
        return self:Print("no saved character named \"" .. forget .. "\". /bgear alts lists them.")
    end
    self:Print("upgrades for alts are " .. (self:AltsOn() and "on" or "off") .. " (/bgear alts on|off). Your saved characters:")
    local list = self:AltList()
    if #list == 0 then
        self:Print("  none yet. Log in on each alt once so it's saved.")
    end
    for _, alt in ipairs(list) do
        self:Print(string.format("  %s (%d %s), last played %s%s", alt.name, alt.level, alt.label,
            self:LastPlayedText(alt.lastSeen), alt.checked and "" or " |cff999999(not checked: another realm or faction)|r"))
    end
    if #list > 0 then
        self:Print("More specs for one: /bgear alts spec <name> <spec>. Deleted one? /bgear alts forget <name>. "
            .. "Or use the My alts button in /bgear.")
    end
end

--[[ Binding."Soulbound", "Binds when picked up" and quest items can't go to another character;
    Bind on Equip, account-bound and unbound items can. ]]
local function BindsHere(text)
    return text ~= nil and text ~= "" and (text == ITEM_SOULBOUND or text == ITEM_BIND_ON_PICKUP or text == ITEM_BIND_QUEST)
end

-- From the lines of a tooltip on screen, which show this copy's binding (lines 2 to 4).
function BG:TooltipBindsHere(tooltip)
    local name = tooltip and tooltip.GetName and tooltip:GetName()
    if not name then
        return false
    end
    for i = 2, 4 do
        local line = _G[name .. "TextLeft" .. i]
        if line and BindsHere(line:GetText()) then
            return true
        end
    end
    return false
end

-- From the item link only: "Binds when picked up" items. nil while the item isn't loaded.
local pickupBound = {}
local function LinkBindsHere(link)
    if pickupBound[link] == nil then
        local lines = BG:TooltipLines(link)
        if not lines then
            return nil
        end
        local bound = false
        for i = 2, math.min(4, #lines) do
            if BindsHere(lines[i].text) then
                bound = true
            end
        end
        pickupBound[link] = bound
    end
    return pickupBound[link]
end

--[[ BG:AltUpgrades(link) -> list of { target, result }, the alts the item is an upgrade for (now,
    or within LOOKAHEAD_LEVELS levels: result.level), or nil while item data isn't loaded. ]]
function BG:AltUpgrades(link)
    local list = {}
    if not link or not self:AltsOn() then
        return list
    end
    for _, target in ipairs(self:AltTargets()) do
        local state = self:ArrowState(link, LOOKAHEAD_LEVELS, target)
        if state == nil then
            return nil
        elseif state == "active" then
            list[#list + 1] = { target = target, result = self:Compare(link, target.active, target.who) }
        end
    end
    return list
end

--[[ Bag arrows: "alt" when the item is an upgrade for an alt and this copy can be mailed, false
    when not, nil while not known yet. bound = the bag's own "is bound" flag when known. ]]
function BG:AltArrowState(link, bound)
    if not link or not self:AltsOn() or #self:AltTargets() == 0 then
        return false
    end
    if bound == nil then
        bound = LinkBindsHere(link)
        if bound == nil then
            return nil
        end
    end
    if bound then
        return false
    end
    local list = self:AltUpgrades(link)
    if list == nil then
        return nil
    end
    return #list > 0 and "alt" or false
end
