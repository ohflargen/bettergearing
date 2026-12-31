-- Offline test of the spec coming from WoW Forever's talent tree, where the classic talent
-- functions return nothing. Run from the BetterGearing folder: luajit tools/test_talent_spec.lua
dofile("tools/wow_stubs.lua")
local class = "SHAMAN"
UnitClass = function() return class, class end
GetNumTalents = function() end
GetTalentInfo = function() end

-- [configID] = { { posX, points }, ... }; real positions from saved characters
local trees = {}
local reads = 0
C_ClassTalents = { GetActiveConfigID = function() return 7 end }
C_Traits = {
    GetConfigInfo = function(id) return trees[id] and { treeIDs = { id } } end,
    GetTreeNodes = function(id)
        local nodes = {}
        for index in ipairs(trees[id]) do nodes[index] = index end
        return nodes
    end,
    GetNodeInfo = function(id, node)
        reads = reads + 1
        return { posX = trees[id][node][1], ranksPurchased = trees[id][node][2] }
    end,
}

local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua" })
BG.Print = function() end

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end
local function Spec()
    local specId, how = BG:GetSpec()
    return tostring(specId) .. "/" .. tostring(how)
end

Check("Talents not there yet: class default, " .. Spec(), Spec() == "enhancement/default")
trees[7] = { { 1620, 5 }, { 5620, 1 }, { 9080, 0 } }
Check("...and read once they are: " .. Spec(), Spec() == "elemental/talents")

local before = reads
for _ = 1, 50 do BG:GetSpec() end
Check("Not read again for every item", reads == before)

trees[7] = { { 1620, 5 }, { 5620, 5 }, { 6220, 5 }, { 9080, 1 } }
BG:ForgetTalents()
Check("After a talent change: " .. Spec(), Spec() == "enhancement/talents")

BG:SetSpec("restoration")
Check("Set by hand still wins", Spec() == "restoration/forced")
BG:SetSpec("auto")

trees[7] = { { 1620, 0 }, { 5620, 0 } }
BG:ForgetTalents()
Check("No points spent: class default, " .. Spec(), Spec() == "enhancement/default")

-- an inspected player has their own tree
trees[-1] = { { 1020, 2 }, { 9080, 10 } }
local specId, how = BG:SpecFromTalents("WARRIOR", true)
Check("Inspected warrior: " .. tostring(specId) .. "/" .. tostring(how), specId == "protection" and how == "talents")
trees[-1] = nil
specId, how = BG:SpecFromTalents("WARRIOR", true)
Check("Unreadable inspected player: a guess", how == "default")

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
