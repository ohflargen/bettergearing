-- Offline test of judging a one-hander or off hand against a worn two-hander, paired with the
-- best partner in the bags. Run from the BetterGearing folder: luajit tools/test_pairs.lua
dofile("tools/wow_stubs.lua")
local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Stats.lua", "Score.lua" })

-- A level 20 holy priest with a staff, as in the screenshot that asked for this.
local items = {
    staff = { link = "staff", name = "Staff", equipLoc = "INVTYPE_2HWEAPON", stats = { heal = 14, spdmg = 14, sta = 7 }, minLevel = 0 },
    scepter = { link = "scepter", name = "Trogg Scepter", equipLoc = "INVTYPE_WEAPONMAINHAND", stats = { heal = 33, spdmg = 11, spi = 4 }, minLevel = 13 },
    orb = { link = "orb", name = "Nightglow Concoction", equipLoc = "INVTYPE_HOLDABLE", stats = { spi = 3 }, minLevel = 0 },
    bigOrb = { link = "bigOrb", name = "Big Orb", equipLoc = "INVTYPE_HOLDABLE", stats = { spi = 6, int = 4 }, minLevel = 0 },
    highOrb = { link = "highOrb", name = "Orb of Later", equipLoc = "INVTYPE_HOLDABLE", stats = { spi = 40 }, minLevel = 30 },
    shield = { link = "shield", name = "Shield", equipLoc = "INVTYPE_SHIELD", stats = { sta = 50 }, minLevel = 0, unusable = true },
}
BG.GetItem = function(_, link) return items[link] end

local worn = { [16] = "staff" }
local bag = {}
local who = {
    isPlayer = true, class = "PRIEST", level = 20, dualWield = false,
    Link = function(slot) return worn[slot] end,
    BagLinks = function() return bag end,
}
local profile = BG:ProfilesFor("PRIEST", "holy")[1]
assert(profile, "no holy priest profile")

local failed = 0
local function Check(label, ok)
    print((ok and "ok   " or "FAIL ") .. label)
    if not ok then failed = failed + 1 end
end

-- Nothing in the bags: the scepter alone is still judged against the staff, the orb can't be.
local r = BG:Compare("scepter", profile, who)
Check("Scepter alone vs staff, no partner", r.delta ~= nil and r.partner == nil)
local alone = r.delta
Check("Off hand alone next to a staff: " .. tostring(r.reason), BG:Compare("orb", profile, who).reason == "offhand")

-- The orb in the bags: the scepter is judged as scepter + orb against the staff.
bag = { "orb", "highOrb", "shield" }
r = BG:Compare("scepter", profile, who)
Check("Scepter paired with the orb from the bags, in the off hand", r.partner == items.orb and r.partnerHand == "off")
Check("Pair gains the orb's spirit over the scepter alone", r.delta > alone and r.diffs.spi == 7)
Check("Orb of Later (level 30) and an unusable shield are not partners", r.partner ~= items.highOrb and r.partner ~= items.shield)

-- The best partner wins.
bag = { "orb", "bigOrb" }
r = BG:Compare("scepter", profile, who)
Check("Best partner picked: " .. tostring(r.partner and r.partner.name), r.partner == items.bigOrb)

-- The other way round: an off hand paired with a one-hander from the bags.
bag = { "scepter" }
r = BG:Compare("orb", profile, who)
Check("Orb paired with the scepter from the bags: " .. tostring(r.delta), r.partner == items.scepter and r.partnerHand == "main" and r.upgrade == true)

-- Not wearing a two-hander: nothing changes.
worn = { [16] = "scepter" }
r = BG:Compare("bigOrb", profile, who)
Check("With a one-hander worn, the off hand is judged alone", r.partner == nil and r.delta ~= nil)

-- Other characters have no bags to look in.
worn = { [16] = "staff" }
who.BagLinks = nil
Check("No bag list, no pairing", BG:Compare("orb", profile, who).reason == "offhand")

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
