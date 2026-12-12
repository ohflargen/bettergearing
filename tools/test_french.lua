-- Run from the BetterGearing folder: luajit tools/test_french.lua
-- A frFR client: tooltip lines from a French player's screenshots (2026-12-10), and guessed
-- standard frFR wording, read through BG:GetItem.
dofile("tools/wow_stubs.lua")
GetLocale = function() return "frFR" end

local TOOLTIPS, INFO = {}, {}
C_TooltipInfo = {
    GetHyperlink = function(link)
        local lines = {}
        for _, line in ipairs(TOOLTIPS[link]) do
            local text, right, color = line, nil, nil
            if type(line) == "table" then
                text, right = line[1], line[2]
                color = line.green and { r = 0.1, g = 1, b = 0.1 } or nil
            end
            lines[#lines + 1] = { leftText = text, rightText = right, leftColor = color }
        end
        return { lines = lines }
    end,
}
C_Item.GetItemInfo = function(link)
    local info = INFO[link]
    if not info then return nil end
    return link, link, 2, 30, 20, "", "", 1, info[1], 1, 1, info[2], info[3]
end

local BG = LoadAddon({ "Core.lua", "Profiles.lua", "Locale.lua", "Stats.lua", "Score.lua" })

local failed = 0
local function Check(name, stats, expected, extra)
    local ok = true
    for stat, value in pairs(expected) do
        if math.abs((stats[stat] or 0) - value) > 0.001 then ok = false end
    end
    for stat in pairs(stats) do
        if expected[stat] == nil then ok = false end
    end
    if extra ~= nil and not extra then ok = false end
    if ok then
        print("ok " .. name)
    else
        failed = failed + 1
        local got = {}
        for stat, value in pairs(stats) do got[#got + 1] = stat .. "=" .. value end
        table.sort(got)
        print("FAIL " .. name .. ": got " .. table.concat(got, ", "))
    end
end

local function Item(name, equipLoc, lines, classID, subclassID)
    TOOLTIPS[name], INFO[name] = lines, { equipLoc, classID or 4, subclassID or 3 }
    return BG:GetItem(name)
end

-- Screenshots.
local helm = Item("Heaume de croisé en anneaux argentés", "INVTYPE_HEAD", {
    "Heaume de croisé en anneaux argentés", "Lié", { "Tête", "Mailles" }, "Armure : 163", "+9 Endurance",
    "Équipé : augmente les dégâts et les soins des sorts et effets magiques de 11 au maximum.",
    "Durabilité 65 / 65", "Niveau 20 requis", "<Artisan : Charly Coeurque>",
})
Check("crusader helm", helm.stats, { armor = 163, sta = 9, heal = 11, spdmg = 11 }, #helm.unread == 0 and #helm.unparsed == 0)

local boar = Item("Casque corrompu en anneaux du sanglier", "INVTYPE_HEAD", {
    "Casque corrompu en anneaux du sanglier", "Lié quand équipé", { "Tête", "Mailles" }, "Armure : 171",
    "+9 Force", "+9 Esprit", "Durabilité 60 / 60", "Niveau 29 requis",
})
Check("boar helm", boar.stats, { armor = 171, str = 9, spi = 9 })

local ring = Item("Chevalière de sanglier", "INVTYPE_FINGER", {
    "Chevalière de sanglier", "Lié", "Doigt", "+5 Endurance",
    "Équiper : augmente vos chances de bloquer les attaques avec un bouclier de 1.0%.",
})
Check("boar signet (Forever's Équiper)", ring.stats, { sta = 5, block = 1 })

local chest = Item("Cotte d'anneaux argentés de croisé", "INVTYPE_CHEST", {
    "Cotte d'anneaux argentés de croisé", "Lié", { "Torse", "Mailles" }, "Armure : 208", "+6 Force", "+7 Endurance",
    "Équipé : augmente les dégâts et les soins des sorts et effets magiques de 12 au maximum.",
    "Durabilité 110 / 110", "Niveau 22 requis",
})
Check("crusader chest", chest.stats, { armor = 208, str = 6, sta = 7, heal = 12, spdmg = 12 })

-- Guessed standard wording, and number formats.
local sword = Item("Épée", "INVTYPE_2HWEAPON", {
    "Épée", { "Deux mains", "Épée" }, { "35 - 54 Dégâts", "Vitesse 3,40" }, "(13,1 dégâts par seconde)",
    "+4 Force", "Équipé : Augmente vos chances d'infliger un coup critique de 1%.",
    "Équipé : Augmente vos chances de toucher de 2%.", "Équipé : +20 à la puissance d'attaque.",
}, 2, 8)
Check("sword", sword.stats, { dps = 13.1, str = 4, crit = 1, hit = 2, ap = 20 }, sword.speed == 3.4 and #sword.unread == 0)

local robe = Item("Robe", "INVTYPE_ROBE", {
    "Robe", "Armure : 60", "Équipé : Augmente vos chances de toucher avec des sorts de 1%.",
    "Équipé : Augmente vos chances d'infliger un coup critique avec vos sorts de 1%.",
    "Équipé : Rend 4 points de mana toutes les 5 sec.",
    "Équipé : Augmente les dégâts infligés par les sorts et effets de Feu de 10 au maximum.",
    "Équipé : Augmente les soins prodigués par les sorts et effets de 22 au maximum.",
    { "+12 Puissance des sorts", green = true },
}, 4, 1)
Check("robe", robe.stats, { armor = 60, spellhit = 1, spellcrit = 1, mp5 = 4, ["school:fire"] = 10, heal = 34, spdmg = 12 })

local shield = Item("Bouclier", "INVTYPE_SHIELD", {
    "Bouclier", "Armure : 500", "12 Bloquer", "Équipé : Augmente la valeur de blocage de votre bouclier de 8.",
    "Équipé : Défense augmentée de +5.", "Équipé : Augmente vos chances d'esquiver une attaque de 1%.",
    "Équipé : Augmente vos chances de parer une attaque de 1%.", "Équipé : Une ligne inconnue de 7.",
}, 4, 6)
Check("shield", shield.stats, { armor = 500, blockvalue = 20, defense = 5, dodge = 1, parry = 1 },
    #shield.unparsed == 1)

-- Profession tools are flagged (BG:Compare never judges them): by item ID, and any fishing pole.
local pick = Item("item:2901:::::", "INVTYPE_WEAPON", { "Pioche de mineur", "(4.1 dégâts par seconde)" }, 2, 0)
local pole = Item("item:6256", "INVTYPE_2HWEAPON", { "Canne à pêche", "(3.0 dégâts par seconde)" }, 2, 20)
local axe = Item("item:1234", "INVTYPE_WEAPON", { "Hache", "(4.1 dégâts par seconde)" }, 2, 0)
Check("tools flagged", {}, {}, pick.tool == true and pole.tool == true and axe.tool == nil)

if failed == 0 then
    print("all passed")
else
    print(failed .. " failed")
end
