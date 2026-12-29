# poe2-mode

A skill for Claude that turns a conversation into a Path of Exile 2 build workshop. Paste your Path of Building code, then talk: what dies too slowly, what kills you, a new item, a half-formed idea. Claude tests changes in a headless copy of [Path of Building (PoE2)](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) and hands back a PoB code and an in-game build planner (`.build`) file.

## Install

**Claude Code:** copy the `poe2-mode` folder into your personal skills folder:

```bash
git clone https://github.com/le0n1d45/claude-skill-poe2-mode.git
mkdir -p ~/.claude/skills
cp -r claude-skill-poe2-mode/poe2-mode ~/.claude/skills/
```

**Claude app:** zip the `poe2-mode` folder (the folder itself, not only its contents) and upload it as a skill. See [Use skills in Claude](https://support.claude.com/en/articles/12512180-use-skills-in-claude).

## Use

Run `/poe2-mode` (or say "PoE2 mode"), paste your current PoB code and say what you want to change. Claude does not carry your character over between conversations, so paste a fresh code each time.

It can also plan a new character from scratch: research what the end goal demands, build the endgame target, then work back through levelling stages. `scripts/merge.py` puts all stages into one PoB code as loadouts.

## Requirements

- A place where Claude can run shell commands, with `git`, `make`, `gcc`, `python3` and access to github.com
- Tested on Linux only

On first use, `scripts/setup.sh` downloads Path of Building (latest by default), LuaJIT and lua-utf8 (both pinned) into `~/pobtools`, then builds the last two. Read the script before running it if you want to know exactly what it does.

## Limits

- Path of Building does not model everything (some buffs, triggered skills, bugs, whether a slow skill can actually be landed). Treat numbers as tested advice and tell Claude what you see in game.
- A new PoB release can change numbers, and can double count custom modifiers added to cover something it used to miss.
- So far it has been used on a Warrior and a Shadow Assassin. Reports from other classes are welcome.

## Credits

- [Path of Building Community](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2), [LuaJIT](https://luajit.org/) and [luautf8](https://github.com/starwing/luautf8) do the heavy lifting. All are MIT licensed and are downloaded at setup, not included here.
- Fan project. Not affiliated with or endorsed by Grinding Gear Games, Path of Building Community or Anthropic.

## License

MIT, see [LICENSE](LICENSE).
