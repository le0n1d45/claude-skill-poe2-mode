# Traps and blind spots

Each of these produced a wrong or useless answer, or nearly did. Read before the first measurement.

## Running PoB
- **One build load per process.** A second load silently keeps the first build. The helper refuses it; start a new process for each build. (This once led to a 0-byte save file.)
- **Back up before overwriting** (`old/` folder), and write each new version from the backup so a rerun does not stack changes.
- **Custom modifiers**: replacing them wipes lines the build relies on. Use `addMods`, which appends.
- **Triggered parts and exports**: the planner export names the gem that owns the selected part. Left on a triggered part (shockwaves from a support), it listed the support as the skill and dropped the real one. `save` and `planner` restore the selection; `diff` against the previous file catches this kind of thing.
- Loading takes a while. Put many comparisons in one script (one build) and give the shell call a long timeout.
- **PoB's version matters, and updates can double count workarounds.** A line added by hand because PoB ignored an item mod gets counted twice once a new release reads the mod itself. Real case (Dec 2026, release 0.28): the "taken as Fire" lines added for Xoph's Blood turned a 10.4k physical max hit into 18.1k, with every other headline number unchanged. When you load an older build in a newer PoB, check each custom line: does the item's own line now parse? Remove the duplicate and compare with the numbers you gave before.
- If the person's numbers differ from yours, ask which PoB version they use and pass that tag or commit to `setup.sh`.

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

## Gear, gems and requirements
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
