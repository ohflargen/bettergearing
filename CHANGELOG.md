# BetterGearing

## Unreleased

- **BetterGearing window**: click the small BetterGearing icon next to the close button of your character window (for you) or the inspect window (for that player). Switch with the "Upgrades for" line at the top to any of your characters or the last player you inspected. Two views, picked with the icons at its top right:
  - **Crafted gear**: recipes that would be upgrades, grouped by profession, best first, with the gain or the level they need. Hover for the item, shift-click to link it in chat ("I can make you this!"). "Showing:" picks the recipes: this character's, all your characters' (with who can make each), or **all professions**, including recipes none of your characters knows, with the skill needed and where it is learned.
  - **Dungeon drops** (needs the DungeonJournal addon): boss drops, trash drops and dungeon quest rewards that would be upgrades, grouped by dungeon from lowest to highest; dungeons still too high to run start folded.
- Pick an inspected player's spec from the "Upgrades for" menu; your pick is remembered per player, also for `/bgear view target <spec>`.
- Your gear recipes are remembered each time you open a profession window, now account-wide, so every character can see what the others can make. Recipes saved by an earlier version move over by themselves.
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
