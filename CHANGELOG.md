# BetterGearing

## v0.11.4
<!-- fixes only -->

- **Your spec is read from your talents again.** WoW Forever answers the classic talent functions with nothing, so a character without a spec set by hand was scored for its class's default spec. The same goes for players you inspect. If you set your spec by hand because of this, `/bgear spec auto` goes back to your talents.
- **Dungeon drops no longer misses items that load slowly.** The first time you open it, the game has to fetch a lot of items, and the list gave up on the late ones after about 8 seconds, so a whole dungeon could be missing until you opened it again. It now asks for them a little at a time, dungeons at your level first, keeps going while items still arrive, and says so when some didn't. The other lists wait for late items too.
- **Dungeons at your level are always listed**, with "no upgrades" when nothing there beats your gear.
- Fixed an error when you inspected someone while the game was hiding who they are, which can happen in dungeons.

## v0.11.3
<!-- fixes only -->

- **Armor kits already on your gear are read in full.** Kits with two bonuses ("Stamina +3 and Armor +24") counted for only one of them, so the Enchants view overrated new kits and could list the kit you already have as an upgrade.
- The slot headings in the Enchants view leave out the word "Enchanted:", so more of what is on the item fits.

## v0.11.2
<!-- fixes only -->

- **Dungeon drops leaves out quest rewards you can't get any more.** Rewards from quests a character has finished are no longer listed, whether you took them or not. A ring you got from a quest could be listed as an upgrade over your other ring. Items that also drop from a boss stay listed under that boss. Log in on each alt once so its finished quests are saved; until then, and for players you inspect, only rewards they're wearing are left out.

## v0.11.1
<!-- fixes only -->

Weights updated for the December class tuning hotfixes:

- **Arms Warrior:** Mortal Strike now does 150% weapon damage, so from level 40, when you can take it, melee weapon DPS is worth 7 (was 6). Before 40 it's 6.3, the same as its worth in attack power.
- **Elemental Shaman:** Call of Thunder now halves the mana cost of Lightning Bolt and Chain Lightning, so from level 30, when you can take it, Intellect, mana per 5 and Spirit count less (0.35, 0.8 and 0.15; were 0.5, 1.2 and 0.2). Below 30 they're unchanged.

## v0.11.0

- **Upgrades for your alts.** Hover an item and the tooltip lists your other characters it would be an upgrade for, with the gain ("Vudu (13 Affliction Warlock) upgrade +2.4", or "at level 15" when it's for a few levels later). In Bagnon, items that are only an upgrade for an alt get a blue arrow; green (an upgrade for the character you're on) and orange (your other profile) come first. Items bound to the character you're on are left out, since they can't be mailed, and only alts on the same realm and faction count. Each alt is judged by its spec, level and gear as of its last login, so log in on each alt once. Turn it off with "Show upgrades for my alts" in the stat weights window (`/bgear`) or `/bgear alts off`; `/bgear alts` lists the alts it checks.
- **My alts...** button in the stat weights window: your saved characters with when each was last played. The game doesn't tell addons when a character is deleted, so remove a deleted one there (point at it, pick Forget) or with `/bgear alts forget <name>`. A forgotten character that logs in again is saved again.
- **More than one spec per alt.** An alt is checked for the spec its talents give, plus the second spec it compares (`/bgear spec compare` on that character), plus any spec you tick for it under **My alts...** (or `/bgear alts spec <name> <spec>`). Tooltips show a line for each spec the item helps, and `/bgear view <alt>` and the gear finder use all of its specs.
- **Weights that change while leveling.** Gear is scored for your level, and each alt for its own. Weights you set yourself never change. In the stat weights window, a weight your level changes is blue. Point at its box to see what it's worth now.
  - **Casters and healers:** spells learned before level 20 get only part of the spell power bonus, so spell power and healing count for half below level 12 and three quarters below 20.
  - **Wands:** mages, warlocks, Shadow Priests and Discipline Priests count wand DPS much higher until level 30, since wands do much of the damage while leveling.
  - **Elemental Shamans:** melee weapon DPS counts more below level 20, since shamans melee a lot early on.
  - **Agility and crit before the talents that use them:** for Enhancement Shamans until Flurry (level 25), Arms Warriors until Deep Wounds and Impale (20 and 25), Fury Warriors until Enrage and Flurry (20 and 35) and Retribution Paladins until Vengeance (30). For Assassination Rogues, only crit, until Lethality and Seal Fate (20 and 35). Shamans, warriors and paladins get no attack power from Agility, only crit.
- Enhancement Shaman: melee weapon DPS is worth 6.3 (was 5.5), to match the attack power weight (14 attack power = 1 DPS). A weapon with more DPS now beats one with a little less DPS and a few stats more often.
- Profession tools (Mining Pick, Blacksmith Hammer, Skinning Knife, Arclight Spanner, fishing poles) are no longer judged as gear: no upgrade arrows or verdicts, no place in the upgrade lists, and "Best gear for" won't equip one from your bags. The fishing gear swap still uses fishing poles.

## v0.11.0-beta1

- **Paladins: the weapon picks the spec.** A shield scores gear for Protection, a two-hander for Retribution, anything else goes by your talents. Swap weapons and the arrows and tooltips follow, with a "now scoring gear for ..." line. A spec picked by hand (Spec button or `/bgear spec <name>`) still wins; choose "By weapon, else talents" or `/bgear spec auto` to go back. With Protection or Retribution as the secondary spec, the two swap places, so you always see both.
- **French clients (beta):** item stats are now read from French tooltips ("+9 Endurance", "Armure : 163", "Équipé : augmente les dégâts et les soins des sorts..."), so gear is scored there too. Before, a French client saw every item as "about the same". The addon's own text is still in English. Enchants, food and elixirs aren't read in French yet.
- **`/bgear unread`** lists the stat lines on your worn and carried gear that BetterGearing couldn't read, in a box you can copy from. On a non-English client, send them in so the wording can be added.

## v0.10.0

- **Compare a second spec** (prot and ret on one paladin): pick it under "Secondary" in the Spec button's menu (`/bgear`), in the BetterGearing window's "Upgrades for" menu, or with `/bgear compare <spec|off>`. Tooltips show the verdict for both specs. The upgrade lists (crafted gear, dungeon drops, Auction House) and the recipe and bag arrows count both too, with upgrades that only the second spec gains from in orange, labeled with its name. Gear is still scored for your main spec first. Saved per character.
- **What's new panel**: opens once after logging in on a new install, with what BetterGearing does, and after updates that add features, with what's new. Once per account, never in combat. A checkbox turns it off; `/bgear news` opens it any time.
- Tooltip verdicts name each profile in its class's color, mark the compared spec "(secondary)" in orange, and right-align the stat changes under each verdict.
- Fixed: arrows for an upgrade only for your other profile (or compared spec) were a darker green instead of orange, in the bags, quest rewards, profession window and trainers.
- Fixed: the Spec button and `/bgear spec` messages showed the spec wrongly ("nil protection") because two functions shared a name.

## v0.9.0

- **Gear swap window** (`/bgear gear`, or "Gear swap" at the bottom of the BetterGearing window), with one-click swaps:
  - **Fishing gear**: your fishing pole and the best fishing item per slot from your bags; the same button swaps back (`/bgear fish`).
  - **Best gear for** a profile of your class: the highest-scoring item you can use for each slot, from your bags and what you wear, with two-handers weighed against main hand and off hand pairs and Unique rings and trinkets worn once (`/bgear best [profile]`).
  - **Gear sets**: save what you wear under a name, wear it again or delete it with a click (`/bgear save`, `wear`, `delete <name>`, `/bgear sets`). Saved per character.
- Swaps go one slot at a time, each checked, with a summary in chat. They wait for combat to end, and don't start when your bags lack the free slots they need.
- **Spec button** in the stat weights window (`/bgear`): pick the spec to score gear for, or "From talents" to follow your talent points. Handy before you have talent points, when every character starts out in its class's default spec. Saved per character, the same as `/bgear spec`.
- **Profession trainers** show the same upgrade arrows as the profession window on recipes you haven't learned yet (dimmed with a level when it's an upgrade soon, "equipped" when you wear it), and hovering a recipe adds the upgrade verdict for the item it makes.

## v0.8.1

- The Auction House window has the BetterGearing icon next to its close button too. It opens the BetterGearing window beside it, straight in the Auction House view, and is lit while that view is showing.

## v0.8.0

- Fixed: while you hold a two-hander, a one-hander or off hand is now measured against the best you already have: the two-hander, or the best pair from your bags. Before, it was measured against the two-hander alone, so any off hand, even one with no stats, got the credit for a good one-hander in your bags.
- **Auction House view** (coin icon) in the BetterGearing window: with the Auction House open, the weapons and armor listed there that would be upgrades, by slot, best first, with the lowest buyout. Filters: required level (default: their level plus or minus 1) and a maximum price in gold. Click a row to open the item in the Auction House. Works for your other characters too, through "Upgrades for".
- Fixed: the shift-comparison for a one-hander while you hold a two-hander didn't work on Forever: the bag item it pairs with still sat on the far side with its "Equipped With" tab. It now shows the worn two-hander first, then the bag item, then the item you are looking at, without flickering while Shift is held.
- Fixed: rows in the Crafted gear and Dungeon drops views never showed their second line's source text (who knows the recipe, which boss or quest it comes from).
- Hovering a row in the BetterGearing window lists every character who knows the recipe. The row itself cuts the list short when there are several.

## v0.7.0

- **Armor kits, scopes and more** in the Enchants view, listed with the Enchanting enchants under each slot they would improve, with their profession's icon: items from Leatherworking, Tailoring, Engineering and Blacksmithing that permanently improve a worn item (armor kits, scopes, and spellthreads if Forever has them). Found from the items' own text, so new ones such as Forever's Forceful (attack power) and Mystic (spell power) kits are picked up too.
- Enchants already on gear are read when written with a name, such as "Reinforced (+8 Armor)".
- **One-handers and off hands while you hold a two-hander** are judged as a pair with the best partner in your bags, against the two-hander, and the tooltip names that partner. Before, a one-hander was compared with the whole two-hander on its own, and an off hand wasn't judged at all.
- The game's own shift-comparison for a one-hander while you hold a two-hander now puts the bag item it pairs it with right next to the item you are looking at, without the "Equipped With" tab that made it look equipped.
- Fixed: bag items shown through Bagnon could lose their BetterGearing tooltip lines, because Forever rebuilds those tooltips without the usual tooltip hooks.
- `/bgear debug [item]` also shows how an item's enchant and "Use:" text are read. For troubleshooting, `/run BetterGearing.debug = true` makes tooltips report in chat why an item got no BetterGearing line.

## v0.6.0

- **Enchants view** in the BetterGearing window (enchanting icon at its top right): enchants that would beat the one already on each piece of gear they wear, by slot, with what is on it now and how much better each one is. Weapon damage enchants are counted as DPS for that weapon's speed.
- **Consumables view** (food icon): food and elixirs whose buffs suit their spec, best first, usable now or within 5 levels, with the buff each gives.
- Both follow "Showing:": recipes this character knows, any of your characters knows, or all of them, with the skill needed and where to learn it. Open your Enchanting, Cooking and Alchemy windows once on each character so BetterGearing knows their recipes.
- Tooltips say just "equipped" for items you wear, without their score.

## v0.5.0

- **BetterGearing window**: click the small BetterGearing icon next to the close button of your character window (for you) or the inspect window (for that player). Switch with the "Upgrades for" line at the top to any of your characters or the last player you inspected. Two views, picked with the icons at its top right:
  - **Crafted gear**: recipes that would be upgrades, grouped by profession, best first, with the gain or the level they need. Hover for the item, shift-click to link it in chat ("I can make you this!"). "Showing:" picks the recipes: this character's, all your characters' (with who can make each), or **all professions**, including recipes none of your characters knows, with the skill needed and where it is learned.
  - **Dungeon drops** (needs the DungeonJournal addon): boss drops, trash drops and dungeon quest rewards that would be upgrades, grouped by dungeon from lowest to highest; dungeons still too high to run start folded.
- Pick an inspected player's spec from the "Upgrades for" menu; your pick is remembered per player, also for `/bgear view target <spec>`.
- Your gear recipes are remembered each time you open a profession window, account-wide, so every character can see what the others can make. Log in on each crafter and open its profession windows once.
- The all-professions recipe list comes from the WhatsTraining addon's data (MIT License, by Sveng); thank you.
- `/bgear find` opens the window too.
- Players you inspected are forgotten when you log in, so the pickers only list this session's. Specs you picked for them are kept.
- Changed: the inspect window's icon now opens the BetterGearing window instead of switching tooltips and recipe arrows to that player. For that, use `/bgear view target`, or pick them in the profession window's "Arrows for:" list (players you opened the window for are listed there).

## v0.4.0

- **Character picker in the profession window**: click the "Arrows for:" line above the recipe search box to show recipe arrows for yourself, any of your saved characters, or the last player you inspected.

## v0.3.0

- **Crafting for other players**: inspect someone and click the new BetterGearing icon in the inspect window's title bar (or `/bgear view target`). Tooltips and your profession recipe list then show which of your recipes would be upgrades for them, compared with the gear they wear right now.
- Their spec is read from their talents. Set it yourself with `/bgear view target <spec>`.
- A line above the recipe search box names whose upgrades the arrows show while a preview is on.
- Alt previews (`/bgear view <character>`) now drive the recipe list arrows too.
- Fixed: `/bgear view <class> <spec>` did not accept specs with an underscore, such as `hunter beast_mastery`.

## v0.2.0

- First CurseForge release.
- Items you are already wearing now say **equipped** (in yellow) instead of "about the same", including copies in your bags and recipe results.
- Upgrade arrows after recipe names in the profession window, "equipped" for items you wear, and a dimmed arrow with a level number for recipes that become upgrades within 5 levels.
- The tuning window and README explain how scores, upgrades and percentages work.
