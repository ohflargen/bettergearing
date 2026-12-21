<!-- Summary field (under 256 characters), paste into the project's Summary, not the description:
Spec-aware Pawn replacement for WoW Forever. Tooltip verdicts and upgrade arrows for the spec you play, plus a window that finds upgrades in recipes, enchants, dungeon drops and the Auction House, for you, your alts or anyone you inspect.
-->

**Spec-aware gear upgrade advice for World of Warcraft: Forever.** A lightweight Pawn replacement that scores gear only for the spec you are actually playing, detected from your talents. It also finds your next upgrades: which recipes, enchants, dungeon drops and Auction House listings would improve your gear, your alts' gear, or the gear of anyone you inspect.

## Features

- **Tooltip verdict on every piece of gear**: upgrade, worse, about the same, or equipped, with the stat changes that decided it and the gain as a percentage of your whole kit.
- **Staff or one-hander and off hand?** A two-hander is weighed against both hands together. While you hold one, a one-hander or off hand is weighed together with the best partner in your bags, named in the tooltip, against the best you already have: the two-hander, or the best pair your bags already make.
- **Upgrades for your alts**: the tooltip also lists your other characters (same realm and faction) an item would be an upgrade for, judged by each alt's spec, level and gear. In Bagnon, items only an alt gains from get a blue arrow.
- **Upgrade arrows** on Bagnon bag slots, quest rewards, recipes in the profession window, and recipes you haven't learned yet at a profession trainer.
- **Weights that follow your level**: while leveling, spell power counts less for low-rank spells, wands count more for casters, and Agility and crit count less until the talents that use them (Flurry, Deep Wounds, Vengeance...). Each character is scored at its own level.
- **Gear swap window** (`/bgear gear`): one click for your fishing gear and back, the best gear in your bags for any profile of your class, and saved gear sets.
- **The BetterGearing window** lists upgrades in five views: crafted gear, enchants, food and elixirs, dungeon drops, and the Auction House (see below).
- **Crafting help**: see at a glance which recipes are worth making, and for whom.
- **Sensible rules**: items you can't equip, and items whose stats are mostly wasted on your spec (spell power on a hunter), are never suggested.
- **Tunable stat weights** for every class and spec, editable in game with `/bgear`. Its **Spec** button picks the spec to score for, handy before you have talent points.

## Using it while crafting

Open any profession window. Every recipe that makes gear gets a mark right after its name:

| Mark | Meaning |
|---|---|
| Green arrow | An upgrade you can wear now |
| Orange arrow | An upgrade for your other profile only (tank gear while solo, bear gear for a cat druid) |
| Dimmed arrow with a number | Becomes an upgrade at that level (up to 5 levels ahead), so you can craft it before you ding |
| **equipped** | You are already wearing this item |
| Nothing | Not an upgrade, or not gear |

Hover a recipe's result for the full verdict: how much better it is, as a percentage of your gear, and which stats changed.

Profession trainers get the same marks on the recipes they teach, so you can see which ones are worth training while you level the profession. Hover one for its verdict.

### Crafting for your alts

Above the recipe search box is a line that reads **Arrows for: *your name***. Click it and pick any of your characters: the arrows switch to that character's upgrades, judged against the gear they wore when they last logged out.

For example, on your leatherworking hunter, pick your druid to see every leatherworking recipe that would improve the druid's gear. Pick yourself again to switch back.

Each character appears in the list after it has logged in once with BetterGearing enabled.

### Crafting for other players

Inspect a player and click the small **BetterGearing icon** in the inspect window's title bar, next to the close button. The BetterGearing window opens beside it, listing your recipes that would be upgrades for them, best first, with how much better each is, or the level they need for it. Hover an entry to see the item, and shift-click it to link it in chat ("I can make you this!"). Their spec is shown at the top: click it to pick another, and your choice is remembered for that player.

BetterGearing learns your recipes when you open a profession window, so open each of your professions once first, on each of your crafters.

### Recipes you don't have

Click **Showing:** under the name to choose which recipes are listed:

- **Your recipes**: what this character can make.
- **Your characters' recipes**: what any of your characters can make, with who can make each. Inspect a plate wearer on your tailor and see what your blacksmith alt could make for them.
- **All professions**: every gear recipe in the game, whether or not you know it, with the skill needed and where it is learned (trainer, vendor, drop, quest). Recipes one of your characters already knows are marked in green.

The full recipe list comes from the **WhatsTraining** addon's data (MIT License, by Sveng), included with BetterGearing; WhatsTraining itself is not needed.

To browse your whole recipe list with their upgrades marked, target them and type `/bgear view target` (add their spec if the addon guessed wrong, for example `/bgear view target holy`), then open your profession window: the arrows show their upgrades, judged against the gear they are wearing right now, and "Arrows for:" shows their name. Players you inspected stay in the **Arrows for:** list, so you can switch back to them later without inspecting again.

## Enchants, food and elixirs

Two more views, from the icons at the window's top right:

- **Enchants** (enchanting icon): enchants that would beat what is already on each piece of their gear, by slot, showing the current enchant and how much better each one is. Perfect for "I can put +5 Stamina on those bracers". Other professions' armor kits, scopes and the like are listed alongside, under each slot they would improve.
- **Consumables** (food icon): food and elixirs whose buffs suit their spec, best first, with the buff each gives.

Both follow **Showing:** like crafted gear, so you can see what you can make, what your characters can make, or everything there is.

## Finding dungeon upgrades

Click the **skull icon** at the window's top right (the hammer goes back to crafted gear). With the **DungeonJournal** addon installed, it lists every dungeon boss drop, trash drop and dungeon quest reward that would be an upgrade, grouped by dungeon from lowest to highest. Dungeons still too high to run start folded, so you see what you can do now; click one to look ahead.

For yourself, click the BetterGearing icon on your character window (or type `/bgear find`). Click the name at the top to switch to any of your characters.

The views are kept apart on purpose: show someone what you can craft or enchant for them, and plan your own dungeon runs separately.

## Shopping the Auction House

At the Auction House, click the **BetterGearing icon** next to the Auction House window's close button (or open the BetterGearing window and click the **coin icon**). It searches the Auction House for weapons and armor around your level (your level plus or minus 1, which you can change) and lists the ones that would be upgrades, by slot, best first, with the lowest buyout. Set a **Max price** in gold to skip anything too expensive. Click a row and the Auction House opens that item, ready to buy. Switch "Upgrades for" to one of your other characters to shop for an alt.

Random-suffix items ("Prairie Ring of the Owl") are judged by the stats of their own suffix, and listings with only a bid (no buyout) are skipped.

## Supported specs

Every class and talent tree has a profile. Protection warriors get separate tanking and solo profiles, chosen automatically by whether you are in a group, and feral druids get cat and bear profiles.

## Commands

| Command | Effect |
|---|---|
| `/bgear` | Open the stat weight window |
| `/bgear status` | Show the detected spec and active profile |
| `/bgear spec <name\|auto>` | Force a spec, or go back to automatic detection (paladins: by weapon, else talents) |
| `/bgear compare <name\|off>` | Also judge gear for a second spec (prot and ret on one paladin): tooltips show both, upgrade lists add its upgrades in orange |
| `/bgear profile <id\|auto>` | Force a profile such as `tank` or `solo` |
| `/bgear news` | Open the "what's new" panel: the newest features and what BetterGearing does |
| `/bgear view <character>` | Judge items for one of your other characters, in tooltips and the recipe list |
| `/bgear view target [spec]` | Inspect your target and judge items for them |
| `/bgear view <class> [spec]` | Show item scores for any spec |
| `/bgear view off` | Go back to judging items for yourself |
| `/bgear find` | Open or close the BetterGearing window (crafted gear, enchants, consumables, dungeon drops, Auction House) |

## Notes

- Bagnon is optional, and needed only for bag arrows. DungeonJournal is optional, and needed only for the dungeon drops window. Disable Pawn to avoid two sets of arrows.
- English client only: stats are read from tooltip text.
- Trinkets and "Use:" / "Chance on hit" effects on gear are not scored, nor are enchants and buffs whose effect isn't a stat (Crusader, run speed).
- Default weights are starting estimates based on leveling stat priorities; tune them to taste with `/bgear`.

Source and issues: [GitHub](https://github.com/ohflargen/bettergearing)
