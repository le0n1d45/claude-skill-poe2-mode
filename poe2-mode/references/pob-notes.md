# Traps and blind spots

Each of these produced a wrong or useless answer, or nearly did. Read before the first measurement.

## PoB accepts builds the game does not
It will take any line on any item, any number of copies of a limited rune, and more ascendancy points than exist,
then print confident numbers. Real cases from one long session: a body armour with twice the mana it can roll, a staff with seven
modifiers, a crit line that only exists for fire spells renamed to all spells, four prefixes on boots, ten
ascendancy points, one core used in two items. Some of it reached the person as a shopping list.

`scripts/check.lua` (and `P.audit`, which `P.save` runs) catches these. What it reads and does not:
- ILLEGAL on gear you wrote is your mistake. ILLEGAL on the person's real gear means PoB's data is behind the
  game: believe the item and say what PoB may be missing.
- "needs a special source" is a CHECK, not a pass. Essences, alloys, desecration, bloodmarking and rune
  influence each reach only some bases, and the checker does not know which. Confirm one before it goes in a
  shopping list, or use an ordinary roll.
- Items copied from other people's builds are often hand-edited. Audit them too.
- It does not judge whether something can be found or bought, weapon set rules, or whether the loop can be played.
- A multi-stage code has one character level, usually Auto. Put the level in the loadout title ("Maps 80",
  "Level 33") so each stage is checked at its own level.

## Running PoB
- **Re-equipping an item that grants a skill drops that skill's supports.** Set them again afterwards.
- **Comparing anoints**: remove the current "Allocates" line first, or every other choice is measured on top of it.
- **Converting a build to another element**: do not rename lines. Check the modifier exists for the new element.
- **Rune names keep their apostrophes.** XML writes them as `&apos;` or `&#x27;`; unescape, never strip. PoB
  silently ignores a rune it does not recognise when it rebuilds the item.
- **One build load per process.** A second load silently keeps the first build. The helper refuses it; start a new process for each build. (This once led to a 0-byte save file.)
- **Back up before overwriting** (`old/` folder), and write each new version from the backup so a rerun does not stack changes.
- **Custom modifiers**: replacing them wipes lines the build relies on. Use `addMods`, which appends.
- **Triggered parts and exports**: the planner export names the gem that owns the selected part. Left on a triggered part (shockwaves from a support), it listed the support as the skill and dropped the real one. `save` and `planner` restore the selection; `diff` against the previous file catches this kind of thing.
- Loading takes a while. Put many comparisons in one script (one build) and give the shell call a long timeout.
- **PoB's version matters, and updates can double count workarounds.** A line added by hand because PoB ignored an item mod gets counted twice once a new release reads the mod itself. Real case (Dec 2026, release 0.28): the "taken as Fire" lines added for Xoph's Blood turned a 10.4k physical max hit into 18.1k, with every other headline number unchanged. When you load an older build in a newer PoB, check each custom line: does the item's own line now parse? Remove the duplicate and compare with the numbers you gave before.
- If the person's numbers differ from yours, ask which PoB version they use and pass that tag or commit to `setup.sh`.

- **Saving can inflate imported items.** PoB rewrites item text on every save, and on some imported items each rewrite adds a rune and a socket. A top build re-saved twice read about 30% more effective health and 20% more damage. `P.save` keeps loaded items' original text; do not call `build:SaveDB` yourself. After any save, reload in a new process and check the numbers match.
- Stages go into one code with `python3 -I scripts/merge.py OUT.xml [--main "Skill"] "Title=stage.xml" ...`. Then load it, `build:SyncLoadouts()`, `build:SetActiveLoadout(build:GetLoadoutByName("Title"))` and check each loadout gives the same numbers as its own file.

## Settings that change numbers (check before comparing)
- Weapon set: PoB counts one set. A build with weapons in set II but saved as set 1 showed spirit reservations as unused. See `weaponSet()`.
- War Banner and similar need their config box (`bannerPlanted`). Momentum needs `momentumDamage`. Consecrated Ground regen needs its box.
- Rage: a saved `multiplierRage` of 200 means "always full". Ask whether the skill loop really keeps it full. Supports that spend rage look far better in PoB than in play.
- Compare like with like: same config on both sides, one change at a time.

## What PoB may not model (say so, and label hand estimates)
- Buffs that boost "your next slam/strike" (Ancestral Boost did not change PoB's slam numbers).
- Some item lines. Check that each unique's lines move a number; if not, add them with `addMods` and note it in the build.
- Triggered skills are not in the main skill's DPS. Report them separately.
- Hotfix changes can be missing from PoB's data for a while. Compare with patch notes.
- Practicality: whether a slow skill can be landed, how fast a Glory or charge requirement fills, whether a combo can be executed, whether an interaction is bugged. Think about fall time, hit area and uptime, search for bug reports, and listen to what the person says it feels like in game. A skill that wins on paper and misses in play loses.

## Shadow Assassin, ambush builds (PoB of December 2026, 1.0.1; recheck after updates)
- PoB ignored both "Damage with Ambushing Skills" and the Darkness an ambush spends (2% more per point). Add them as custom lines from the allocated tree and the maximum Darkness, and add the same lines to any reference build before comparing.
- Blade of Night and Final Strike hit with both weapons while PoB shows one. Blade of Night's ambushing numbers are stat set 2.
- Shadow Assault's Shade dash is part 2 of the skill (`P.select("Shadow Assault",2,1)`); existing Shades repeat it. Shade copies of other ambushes are not counted.
- For scale: a published Eclipse dagger Assassin at level 93 measured about 392k opener without Shades, 24k effective health and 60% evade. One example from one patch, not a standard: measure a current top build.

## Gear, gems and requirements
- `P.mk` adds the base's own implicit when you give none. Gems added by the helper have no quality.
- A tree or support search with no defence floors trades defence for damage without saying so.
- Measure on the gear they actually wear as well as on the planned gear. A placeholder rare with Dex or Int that they do not own made a levelling build unusable.
- Placeholder items are labelled TARGET, with realistic rolls for their budget.
- Removing an item removes the skill it grants, along with that group's numbers.
- Check attribute needs for gems **and** supports (support requirements add up per colour), spirit, and passive points.
- A support or gem may not be obtainable yet at their level (higher tiers drop later). Check the tier before putting it in a levelling build.
- Extra support sockets cost currency. Say when a plan needs more than they have.

## Reading the game data
- Skill and support definitions: `pob/src/Data/Skills/*.lua`, gems in `Data/Gems.lua`, bases in `Data/Bases/`, mods in `Data/Mod*.lua`, tree in `TreeData/`. Grep these first to learn what a skill really does (tags, which parts exist, which stats have a duration or cooldown).
- Item triggers: read the exact item text. "Trigger on hit" and "trigger on aftershock" lead to different builds.
- Web: poe2db.tw for skill text; official patch notes and forum for bugs. If a site refuses access, use another source rather than working around the refusal.
