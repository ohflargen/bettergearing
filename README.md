# BetterGearing

Spec-aware gear upgrade advice for World of Warcraft: Forever. A replacement for Pawn that only scores gear for the spec you are actually playing.

## What it does

- **Scores gear for your current spec**, detected from your talent points. The **Spec** button in the tuning window (`/bgear`) picks one instead, for example before you have talent points, and "From talents" goes back to detecting it.
- **Tooltip verdict** on every piece of gear: upgrade, worse, about the same, or equipped, with the stat changes that decided it.
- **Upgrade arrows** on Bagnon bag slots, on quest reward buttons, and after recipe names in the profession window. Recipes for an item you already wear show "equipped" instead, and a dimmed arrow with a level number marks a recipe that becomes an upgrade at that level (up to 5 levels ahead). Profession trainers get the same marks on the recipes they teach, and hovering one there adds the verdict for the item it makes, so you can pick which recipes to train while leveling a profession.
  - Green: an upgrade for your active profile.
  - Orange: an upgrade only for your other profile (for example a tanking piece while you are solo).
- **Sanity rules before scoring**: items you cannot equip, and items whose stats are mostly wasted on your spec (spell power on a hunter), are never suggested.
- **Tunable weights**: every stat weight can be changed in game and is saved account-wide.
- **Previews for other characters**: while crafting or shopping for an alt, `/bgear view <name>` adds that character's verdict to tooltips, compared with the gear they wore when last logged in. Each character is remembered once it has logged in with BetterGearing enabled. While a preview is on, the recipe list's arrows are for that character too.
- **Character picker in the profession window**: the "Arrows for:" line above the recipe search box is clickable. Pick yourself, any of your saved characters, or the last player you inspected, and the recipe arrows switch to them (for example, see what your leatherworker can make for your druid).
- **Crafting for other players**: `/bgear view target` inspects your target and makes them the preview: tooltips and your recipe list then show which of your recipes would be upgrades for them, and the "Arrows for:" picker above the recipe search box shows whose upgrades the arrows are for. Their spec is read from their talents; if it can't be, or they play another spec, set it with `/bgear view target <spec>` (for example `holy`). `/bgear view off` goes back to your own upgrades.
- **BetterGearing window**: click the small BetterGearing icon next to the close button of your character window (for you), the inspect window (for that player) or the Auction House window (straight to the Auction House view), or type `/bgear find`. It opens beside that window and lists upgrades, wearable now or within 5 levels, in five views picked with the icons at its top right:
  - **Crafted gear**: recipes that would be upgrades, grouped by profession, best first, with the gain or the level they need. "Showing:" picks which recipes: this character's, all your characters' (with who can make each), or all professions (every gear recipe, with the skill needed and where it is learned, and who of yours already knows it). Recipes are learned each time a character opens a profession window and are saved account-wide, so log in on each crafter and open each profession once.
  - **Enchants**: enchants that would beat the one already on each piece of gear they wear, grouped by slot, showing what is on it now. The enchant's description and the current enchant on the item are read as stats and scored with the same weights; extra weapon damage per hit counts as DPS for that weapon's speed. Enchants with effects that aren't stats (Crusader, run speed) aren't scored. Items from other professions that permanently improve a worn item (Leatherworking armor kits, Engineering scopes, Tailoring spellthreads if Forever has them) are listed with them under each slot they would improve, with their profession's icon. They are recognized from their "Use:" text ("Permanently increase the armor value of an item worn on..."), so new ones are picked up without an update.
  - **Consumables**: food and elixirs whose buff suits their spec, best first, usable now or within 5 levels, with the buff each gives. The buff is read from the item's "Use:" text. Health and mana buffs count as the stamina or intellect that would give them; healing and mana potions aren't buffs and aren't listed.
  - **Dungeon drops**: boss drops, trash drops and dungeon quest rewards (except from quests they have finished), grouped by dungeon from lowest to highest. Dungeons still too high for them start folded; click a dungeon to fold or unfold it. The data comes from the DungeonJournal (ForeverDungeonJournal) addon, which must be installed; BetterGearing reads it in game and ships none of it.
  - **Auction House** (coin icon): with the Auction House open, weapons and armor listed there that would be upgrades, grouped by slot, best first, with the lowest buyout. "Levels" sets the required-level range searched, by default their level plus or minus 1 (items above their level show "at 21"); "Max price" in gold drops anything dearer (empty: no limit). Listings with only a bid are left out. Press Enter in a box to apply it, or Search to look again for new listings. Click a row to open that item in the Auction House, ready to buy. It works for your other characters too, so you can shop for an alt.

  Click "Upgrades for" at the top to switch to any of your characters or the last player you inspected, or to pick an inspected player's spec (remembered per player). Hover a row for the item, shift-click to link it in chat. Crafted gear, Enchants and Consumables all follow "Showing:" (this character's recipes, your characters', or all), so open your Enchanting, Cooking and Alchemy windows once on each character too.
- **Gear swap window** (`/bgear gear`, or "Gear swap" at the bottom of the BetterGearing window), for the character you are logged in on:
  - **Fishing gear**: puts on your fishing pole and the item with the highest fishing bonus for each slot, from your bags. The same button (now "Swap back") puts back what they replaced.
  - **Best gear for** a profile of your class (click to pick, right-click to go back): equips the highest-scoring item you can use now for each slot, from your bags and what you wear. A two-hander is weighed against the best main hand and off hand pair; rings and trinkets are the best two, never two copies of a Unique one. Shield tanks only get one-handers and shields.
  - **Gear sets**: type a name and click Save to remember what you wear (saved per character); click a set to wear it again, or its x to delete it. Slots that were empty when you saved are left as they are.
  - Items are swapped one slot at a time and each swap is checked; anything that couldn't be swapped is named in chat, with a short summary of what changed. In combat the swap waits until combat ends. A swap that would need more free bag slots than you have doesn't start. Equipping an item that binds asks you first, as usual.
- **Upgrade percentages** are measured against everything you wear, not just the item being replaced, so a small gain over a starter item is not shown as +200%.

## How scoring works

Each profile gives every stat a weight: how much one point of that stat is worth to the spec (for percent stats such as crit, one percent). An item's **score** is each of its stats multiplied by its weight, added up. For example, with agility at 1.0, attack power at 0.5 and stamina at 0.1, an item with +10 agility, +20 attack power and +5 stamina scores 10 + 10 + 0.5 = 20.5.

The tooltip turns that into a verdict:

- **upgrade +X / worse -X**: the item's score minus the score of what it would replace. For rings, trinkets and one-handers that can go in two slots, it is compared against whichever slot gains the most.
- **Two-handers** are compared against your main hand and off hand together. While you hold a two-hander, a one-hander or off hand is compared as a pair with the best partner for the other hand in your bags (usable now), and the tooltip names it ("with Nightglow Concoction in off hand"). The pair is measured against the best you already have: the two-hander, or the best pair your bags already make without the item. Without a partner, a one-hander is compared with the two-hander alone and an off hand can't be judged.
- **The percentage**: that difference against the total score of all your worn gear, so a small gain over a nearly worthless starter item is not shown as +200%.
- **about the same**: less than 0.1 worse and not enough better to count (more than 0.1, and more than 1% of what it replaces).
- **equipped**: you are already wearing this item (another copy counts too).

Scores are relative numbers with no fixed scale, and only mean something within one profile: the same item scores differently for a tank and a damage dealer. Weights can be changed in the tuning window (`/bgear`) and are saved account-wide.

## Supported specs

Every class and talent tree has a profile:

| Class | Specs | Profiles |
|---|---|---|
| Druid | Balance, Restoration | One each |
| Druid | Feral | Cat (default), Bear (`/bgear profile bear` while tanking) |
| Hunter | Beast Mastery, Marksmanship, Survival | One each |
| Mage | Arcane, Fire, Frost | One each |
| Paladin | Holy, Protection, Retribution | One each |
| Priest | Discipline, Holy, Shadow | One each |
| Rogue | Assassination, Combat, Subtlety | One each |
| Shaman | Elemental, Enhancement, Restoration | One each |
| Warlock | Affliction, Demonology, Destruction | One each |
| Warrior | Arms, Fury | One each |
| Warrior | Protection | Tanking (in a group or dungeon), Solo (otherwise) |

Profiles live in `Profiles.lua`.

## Install

Install from [CurseForge](https://www.curseforge.com/projects/1830475), or copy this folder into `World of Warcraft\_forever_\Interface\AddOns\` as `BetterGearing`. Disable Pawn. Bagnon is optional but needed for bag arrows; DungeonJournal is optional but needed for the dungeon drops window.

## Releasing

1. Add the new version's notes to the top of `CHANGELOG.md`; they become the CurseForge and GitHub release notes.
2. Commit, then push a tag that starts with `v`:

```
git tag v0.3.0
git push origin main v0.3.0
```

A GitHub Action (`.github/workflows/release.yml`) runs the [BigWigs packager](https://github.com/BigWigsMods/packager), which builds the zip, stamps the tag into the toc's `@project-version@`, uploads it to CurseForge (project 1830475, using the `CF_API_KEY` repository secret) and attaches it to a GitHub release. Tags containing `alpha` or `beta` are uploaded as alpha or beta files.

The CurseForge project description is not uploaded by the packager. Its text lives in `CURSEFORGE.md`; paste it into the project's description editor (Markdown) when it changes.

## Recipe data

`RecipeData.lua` (every gear, food and elixir recipe and every enchant, for the "All professions" lists) is generated from the [WhatsTraining](https://www.curseforge.com/projects/324944) addon's Forever recipe lists, by Sveng, used under the MIT License (included in the file). When WhatsTraining adds recipes, regenerate it from this folder with WhatsTraining installed next to it:

```
python3 tools/gen_recipes.py ../WhatsTraining RecipeData.lua
```

## Tests

Offline tests for the enchant, food and elixir scoring and for weapon pairs run with LuaJIT (Lua 5.1, as in the game) from this folder, using stand-ins for the WoW API (`tools/wow_stubs.lua`):

```
luajit tools/test_effects.lua
luajit tools/test_enchants.lua
luajit tools/test_pairs.lua
```

## Commands

| Command | Effect |
|---|---|
| `/bgear` | Open the weight tuning window |
| `/bgear status` | Show the detected spec, active profile and Bagnon hook state |
| `/bgear spec <name\|auto>` | Force a spec, or go back to automatic detection (paladins: by weapon, else talents) |
| `/bgear compare <name\|off>` | Also judge gear for a second spec (prot and ret on one paladin): tooltips show both, upgrade lists add its upgrades in orange |
| `/bgear profile <id\|auto>` | Force a profile such as `tank` or `solo` |
| `/bgear news` | Open the "what's new" panel: the newest features and what BetterGearing does |
| `/bgear view <character>` | Also judge items for one of your other characters, against their gear |
| `/bgear view target [spec]` | Inspect your target and judge items for them, against the gear they wear now. Give a spec if their talents can't be read |
| `/bgear view <class> [spec]` | Also show item scores for any spec, such as `mage arcane` |
| `/bgear view off` | Stop previewing |
| `/bgear find` | Open or close the BetterGearing window (crafted gear, enchants, consumables, dungeon drops, Auction House) |
| `/bgear gear` | Open or close the gear swap window |
| `/bgear fish` | Put on your fishing gear, or put back what it replaced |
| `/bgear best [profile]` | Equip the best gear for a profile, such as `holy` or `tank` (default: the one picked in the gear swap window, else the active one) |
| `/bgear save <name>` | Save what you wear as a gear set |
| `/bgear wear <name>` | Wear a saved gear set |
| `/bgear delete <name>` | Delete a saved gear set |
| `/bgear sets` | List your saved gear sets |
| `/bgear set <stat> <value>` | Change one weight on the active profile |
| `/bgear reset` | Reset the active profile to default weights |
| `/bgear debug [item link]` | List the stats read from an item, and how its enchant and "Use:" text are read |

## Limitations

- English client only: stats are read from tooltip text.
- Trinkets, "Use:" effects and "Chance on hit" effects on gear are not scored, nor are enchants and buffs whose effect isn't a stat.
- Hit keeps its full value past the cap; lower the weight by hand once capped.
- Default weights are starting estimates based on published leveling stat priorities, not simulations.
