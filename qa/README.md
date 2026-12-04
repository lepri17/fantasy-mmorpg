# Random Gameplay QA (autonomous Archer bots)

Three bots play the real game at the same time, each as a new level 1 Archer
with its own seed, save and settings, and look for bugs. They only play and
report: they never change game code, assets, configuration or real saves, and
the operating system enforces that (see "Sandbox"). Nothing is fixed
automatically; the reports are for a person (or Claude) to review.

## They start with the game (default)

When the game is opened on a computer from the project folder
(`play_game.bat`, or F5 in the Godot editor), it starts the bots in the
background (`client/scripts/qa_autostart.gd` runs `qa/orchestrator.py
--auto`). In this mode they:

- play without windows and at low priority, so the game in front of you stays
  smooth (no screenshots in this mode; each bug keeps a save copy and log);
- keep their heroes in `qa/bot_saves/bot_N/` and continue them next time
  (`--fresh` starts them again at level 1);
- run until the game closes, then write the reports; every 10 minutes the
  reports and the bug page are updated anyway (a crash of the computer loses
  at most 10 minutes);
- never start twice (a lock), and never on the phone, in an exported game, or
  in the tests. Turn them off with MENU > SETTINGS > "QA bots (PC)".

## The bug page

`qa/bugs/BUGS.md` grows with every run: each bug once, with a stable id, how
many runs and times it was seen, steps, expected and actual, and evidence in
`qa/bugs/evidence/<id>/`. It stays on this computer (not in git); send it (or
the whole `qa/bugs` folder) to Claude to have the bugs fixed. After a fix,
Claude marks it in `qa/bug_states.json` (in git); after a pull the page shows
it as fixed, or as **reopened** if a later run sees it again.

## Run it by hand

Windows (needs Python 3.9+ and Godot 4.3, both free):

1. Put `Godot_v4.3-stable_win64.exe` in `qa\tools\` (or set `GODOT_BIN`).
2. Double-click `run_nightly_tests.bat` in the project folder (8 hours), or
   from a terminal: `run_nightly_tests.bat --hours 2`, `--minutes 20`,
   `--bots 3`, `--render off`, `--seed 1234`.

Linux: `python3 qa/orchestrator.py --hours 8` (as root it uses `setpriv`; as a
normal user it needs `bwrap`; screenshots need `xvfb-run`).

Defaults are in `qa/config.json` (hours, bots, freeze timeout, restarts,
window size, memory estimates).

Results go to `qa/output/<date_time>/`:

| File | What |
|---|---|
| `QA_REPORT.md` | All bots together: unique bugs (duplicates merged), severity, how often, steps to reproduce, expected/actual, screenshots, logs, progression, coverage, untested areas, performance, execution evidence |
| `bugs.json` | The same unique bugs, structured |
| `bot_N/BOT_REPORT.md` | One bot's results and bugs |
| `bot_N/actions.jsonl` | Every action with the game state (for reproduction) |
| `bot_N/findings.jsonl` | Every finding as it happened |
| `bot_N/screenshots/`, `bot_N/saves/` | Picture and save copy at each finding |
| `bot_N/logs/` | The game's own log for each run segment |
| `run.json`, `resources.json` | Settings, seeds, processes, sandbox probes, integrity check, resource samples |

## How it works

- `orchestrator.py` copies `client/` to `qa/runtime/<run>/game`, adds the bot
  scripts (`godot_bot/` becomes `res://qa_bot/`), imports once, makes the copy
  read-only, and starts one Godot per bot at the same time.
- `godot_bot/bot_main.gd` makes the hero (or loads it after a restart) and
  runs the brain. `brain.gd` picks behaviors with weighted randomness: hunt
  by hand (attacks, skills, combos, dashes, kiting, potions), AUTO hunt,
  explore new maps with the game's walking guide, wander, follow and hand in
  quests through the townspeople's dialog, shops, healing, storage,
  teleports, wishes, the bag (`bag_and_skills.gd`: wear, take off, sort,
  upgrade, drop and pick up), the skill tree (raise, paths, reset), stat
  points, the menu, dungeons, and unusual combinations (`edge_cases.gd`).
  Weights follow the situation (low HP, points to spend, full bag, a quest,
  unseen maps) and drop for anything done recently, so it does not loop.
- `monitor.gd` checks the game's rules all the time: HP, stamina, gold, EXP,
  level, stat and skill points, bag and equipment, quests, windows (one at a
  time, inside the screen, action buttons hidden), pause, map changes (right
  map, inside bounds, not in a wall, exits that work), each hit's damage
  against the computed maximum, save-and-load giving back the same hero,
  stuck hero, deaths that do not end, frame spikes and node growth.
- The orchestrator's watchdog: no heartbeat for `freeze_timeout` seconds is a
  freeze; a bad exit code is a crash. Both are recorded with the log tail and
  last actions, and the bot restarts from its last save (up to
  `max_restarts`). It scans the game logs live for script and engine errors,
  samples memory and CPU every 30 s, and reports when resources are short.
- `report.py` merges everything into the reports (`python qa/report.py
  qa/output/<run>` rebuilds them).

Confirmed vs suspected: *confirmed* means a rule was broken for sure (crash,
freeze, script error, impossible value, an action that did not do what the
game says). *Suspected* means it looks wrong and needs a person (stuck, slow
frame, a skill that did not fire, a long walk).

## Sandbox

- Windows: each Godot runs at **Low integrity level** (the browser-tab
  sandbox). It cannot write to normal user files: not the project, not the
  real saves in `%APPDATA%\Godot`. Only the bot's own folders are labelled
  Low (`icacls /setintegritylevel`). Its `APPDATA` points to its own folder.
- Linux: as root, bots run as user `nobody`; otherwise inside `bwrap` with a
  read-only filesystem. Their `XDG_*` folders point to their own folder.
- Each bot proves it at start (`sandbox_probe.json`): it tries to write into
  the game copy and into the real `client/` folder, and refuses to play
  (exit 4) if either works.
- The orchestrator hashes the project and the real saves before and after
  the run; the report shows whether anything changed.

## Limits

- The game runs in real time, so a replay with the same seed is close but not
  frame-exact. Each finding keeps a copy of the hero's save to start from.
- Without a screen (`--render off`, or Linux without xvfb) there are no
  screenshots.
- Frame times are of this computer with all bots running, not of a phone.
- `--selftest` makes bot 2 crash and bot 3 hang on purpose once, to prove the
  watchdog; those are reported as self-tests, not bugs.
