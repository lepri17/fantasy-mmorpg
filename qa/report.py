"""Builds the QA reports from one run folder (qa/output/<run>):

* QA_REPORT.md          everything, all bots together, bugs without duplicates
* bugs.json             the same unique bugs, structured
* bot_<n>/BOT_REPORT.md one report per bot

    python qa/report.py qa/output/<run>     (rebuild the reports of a run)
"""

from __future__ import annotations

import json
import re
import sys
from collections import defaultdict
from pathlib import Path

QA_DIR = Path(__file__).resolve().parent
DATA = QA_DIR.parent / "client" / "data"
SEVERITY_RANK = {"critical": 4, "high": 3, "medium": 2, "low": 1}
_NUMBER = re.compile(r"[-+]?[0-9]+(\.[0-9]+)?")


def normalize(text: str) -> str:
    return _NUMBER.sub("#", text or "")


def _json(path: Path, default=None):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return default


def _jsonl(path: Path) -> list:
    rows = []
    if not path.exists():
        return rows
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            rows.append(json.loads(line))
        except json.JSONDecodeError:
            continue
    return rows


# --- gathering ----------------------------------------------------------------------------


def gather(run_dir: Path) -> dict:
    meta = _json(run_dir / "run.json", {}) or {}
    bots = {}
    for bot_dir in sorted(run_dir.glob("bot_*")):
        number = int(bot_dir.name.split("_")[1])
        actions = _jsonl(bot_dir / "actions.jsonl")
        bots[number] = {
            "dir": bot_dir,
            "summary": _json(bot_dir / "summary.json", {}) or {},
            "findings": _jsonl(bot_dir / "findings.jsonl") + _jsonl(bot_dir / "orchestrator_findings.jsonl"),
            "probe": _json(bot_dir / "sandbox_probe.json", {}) or {},
            "actions": actions,
            "meta": (meta.get("bots") or {}).get(str(number)) or (meta.get("bots") or {}).get(number) or {},
        }
    return {"meta": meta, "bots": bots, "resources": _json(run_dir / "resources.json", {}) or {}}


def played_seconds(bot: dict) -> float:
    total = 0.0
    for segment in bot["meta"].get("segments", []):
        if "ended" in segment:
            total += float(segment["ended"]) - float(segment["started"])
    if total == 0.0 and bot["actions"]:
        total = float(bot["actions"][-1].get("unix", 0)) - float(bot["actions"][0].get("unix", 0))
    return max(total, 0.0)


def unique_bugs(data: dict) -> list:
    groups: dict[str, dict] = {}
    for number, bot in data["bots"].items():
        repeats = {
            key[len("repeat:"):]: int(value)
            for key, value in (bot["summary"].get("bot_counters") or {}).items()
            if key.startswith("repeat:")
        }
        for finding in bot["findings"]:
            if not finding:
                continue
            key = finding.get("signature") or f"{finding.get('category')}|{normalize(finding.get('title', ''))}"
            group = groups.setdefault(key, {
                "signature": key,
                "category": finding.get("category", "?"),
                "title": finding.get("title", ""),
                "severity": finding.get("severity", "low"),
                "status": finding.get("status", "suspected"),
                "occurrences": 0,
                "bots": set(),
                "first": finding,
                "examples": [],
                "screenshots": [],
                "saves": [],
                "logs": [],
                "first_unix": finding.get("unix", 0),
                "last_unix": finding.get("unix", 0),
            })
            group["occurrences"] += 1
            group["bots"].add(number)
            if SEVERITY_RANK.get(finding.get("severity"), 0) > SEVERITY_RANK.get(group["severity"], 0):
                group["severity"] = finding["severity"]
            if finding.get("status") == "confirmed":
                group["status"] = "confirmed"
            group["first_unix"] = min(group["first_unix"], finding.get("unix", 0))
            group["last_unix"] = max(group["last_unix"], finding.get("unix", 0))
            if len(group["examples"]) < 3 and ("recent_actions" in finding or "context" in finding):
                group["examples"].append(finding)
            for field, target in (("screenshot", "screenshots"), ("save_copy", "saves"), ("log_file", "logs")):
                value = finding.get(field)
                if value and len(group[target]) < 4:
                    group[target].append(f"bot_{number}/{value}")
        for key, extra in repeats.items():
            if key in groups:
                groups[key]["occurrences"] += extra
    hours = sum(played_seconds(bot) for bot in data["bots"].values()) / 3600.0 or 1e-9
    bugs = sorted(
        groups.values(),
        key=lambda g: (-(not g["category"].startswith("qa_")), -SEVERITY_RANK.get(g["severity"], 0),
                       g["status"] != "confirmed", -g["occurrences"]),
    )
    for index, bug in enumerate(bugs, 1):
        bug["id"] = f"BUG-{index:03d}" if not bug["category"].startswith("qa_") else f"QA-{index:03d}"
        bug["bots"] = sorted(bug["bots"])
        bug["per_hour"] = round(bug["occurrences"] / hours, 2)
    return bugs


def steps_to_reproduce(bug: dict, meta: dict) -> list[str]:
    example = bug["examples"][0] if bug["examples"] else bug["first"]
    state = example.get("state") or {}
    base_seed = (meta.get("config") or {}).get("seed", "?")
    steps = [
        f"Start a QA run with the same seed: `python qa/orchestrator.py --bots {max(bug['bots'])} "
        f"--seed {base_seed} --minutes 30` (bot {example.get('bot')}, game seed "
        f"{example.get('seed')}, segment {example.get('segment')}). Timing is real time, so a replay "
        "is close but not frame-exact.",
    ]
    if bug["saves"]:
        steps.append(
            f"Or load the hero as it was: copy `{bug['saves'][0]}` over a save slot "
            "(user://slot_1.cfg) and play that slot."
        )
    if state:
        steps.append(
            f"Hero: level {state.get('level')} in `{state.get('map')}` at ({state.get('x')}, {state.get('y')}), "
            f"HP {state.get('hp')}/{state.get('max_hp')}, gold {state.get('gold')}, doing "
            f"`{state.get('behavior') or '?'}`."
        )
    actions = example.get("recent_actions") or []
    if actions:
        steps.append("The bot's last actions before it happened:")
        for entry in actions[-10:]:
            where = entry.get("state") or {}
            detail = json.dumps(entry.get("detail"))[:120]
            steps.append(f"  - t={entry.get('t')}s `{entry.get('action')}` {detail} "
                         f"(map {where.get('map', '?')}, Lv {where.get('level', '?')})")
    elif example.get("context"):
        steps.append("What the bot was doing (from the game log):")
        for line in example["context"][-8:]:
            steps.append(f"  - {line}")
    steps.append(f"Check: {bug['first'].get('expected', '')}")
    return steps


# --- coverage --------------------------------------------------------------------------------


def coverage(data: dict) -> dict:
    maps = _json(DATA / "maps.json", {}).get("maps", {})
    monsters = _json(DATA / "monsters.json", {})
    monsters = monsters.get("monsters", monsters)
    quests = _json(DATA / "quests.json", {})
    quests = quests.get("quests", quests)
    npcs = _json(DATA / "npcs.json", {})
    classes = _json(DATA / "classes.json", {})
    archer = classes.get("archer", classes.get("classes", {}).get("archer", {}))
    skills = list(archer.get("skills", []))
    tree = archer.get("skill_tree", {}).get("skills", {})
    union = defaultdict(set)
    counts = defaultdict(int)
    for bot in data["bots"].values():
        summary = bot["summary"]
        union["maps"].update(summary.get("maps_visited", []))
        union["monsters"].update((summary.get("kills") or {}).keys())
        union["quests"].update(summary.get("quests_done", []))
        union["npcs"].update(summary.get("npcs_talked", []))
        for key, value in (summary.get("bot_counters") or {}).items():
            counts[key] += int(value)
            if key.startswith("skill_ok:"):
                union["skills"].add(key.split(":", 1)[1])
            if key.startswith("edge:"):
                union["edge"].add(key.split(":", 1)[1])
            if key.startswith("behavior:") and key.count(":") == 1:
                union["behaviors"].add(key.split(":", 1)[1])
        union["skills_raised"].update(k for k, v in (summary.get("skill_levels") or {}).items() if int(v) > 0)
        union["paths"].update(f"{k}:{v}" for k, v in (summary.get("skill_paths") or {}).items())
    all_sets = {
        "maps": sorted(maps.keys()),
        "monsters": sorted(k for k in monsters if isinstance(monsters[k], dict)),
        "quests": sorted(k for k in quests if isinstance(quests[k], dict)),
        "npcs": sorted(k for k in npcs if isinstance(npcs[k], dict)),
        "skills": sorted(set(skills) | {k for k in tree if not tree[k].get("passive")}),
        "edge": ["skill_spam", "potion_full_hp", "window_juggle", "dash_wall", "exit_bounce", "auto_toggle_spam",
                 "attack_in_window", "no_weapon_fight", "zero_stamina", "keys_during_map_change", "talk_spam",
                 "pause_while_moving"],
        "behaviors": ["hunt", "auto_hunt", "explore", "wander", "quest", "npc", "inventory", "skill_tree", "stats",
                      "menu", "dungeon", "edge", "recover"],
    }
    result = {}
    for key, everything in all_sets.items():
        covered = sorted(set(everything) & union[key])
        result[key] = {"covered": covered, "missing": sorted(set(everything) - union[key]),
                       "percent": round(100.0 * len(covered) / max(1, len(everything)))}
    result["skills_raised"] = sorted(union["skills_raised"])
    result["paths"] = sorted(union["paths"])
    result["counts"] = dict(counts)
    return result


def concurrency(data: dict) -> dict:
    minutes = defaultdict(set)
    for number, bot in data["bots"].items():
        for entry in bot["actions"]:
            if entry.get("unix"):
                minutes[int(float(entry["unix"]) // 60)].add(number)
    total = len(minutes)
    every = sum(1 for bots in minutes.values() if len(bots) == len(data["bots"]))
    return {"minutes_with_actions": total, "minutes_all_bots_active": every,
            "bots": len(data["bots"])}


def performance(data: dict) -> dict:
    maps = defaultdict(lambda: {"frames": 0, "total_ms": 0.0, "max_ms": 0.0, "over_100": 0, "over_250": 0})
    for bot in data["bots"].values():
        for map_id, entry in (bot["summary"].get("performance") or {}).items():
            merged = maps[map_id]
            merged["frames"] += int(entry.get("frames", 0))
            merged["total_ms"] += float(entry.get("total_ms", 0.0))
            merged["max_ms"] = max(merged["max_ms"], float(entry.get("max_ms", 0.0)))
            merged["over_100"] += int(entry.get("over_100", 0))
            merged["over_250"] += int(entry.get("over_250", 0))
    for entry in maps.values():
        entry["avg_ms"] = round(entry["total_ms"] / max(1, entry["frames"]), 2)
    return dict(maps)


# --- writing --------------------------------------------------------------------------------


def _bug_block(bug: dict, meta: dict, prefix: str = "") -> list[str]:
    lines = [
        f"### {bug['id']} [{bug['severity'].upper()}, {bug['status']}] {bug['title']}",
        "",
        f"- Category: `{bug['category']}`; seen {bug['occurrences']} times by bot(s) "
        f"{', '.join(map(str, bug['bots']))} ({bug['per_hour']} per bot-hour)",
        f"- Expected: {bug['first'].get('expected', '')}",
        f"- Actual: {bug['first'].get('actual', '')}",
    ]
    if bug["first"].get("location"):
        lines.append(f"- Where: `{bug['first']['location']}`")
    lines += ["", "Steps to reproduce:", ""]
    lines += [f"{i}. {step}" if not step.startswith("  ") else step
              for i, step in enumerate(steps_to_reproduce(bug, meta), 1)]
    if bug["screenshots"]:
        lines += ["", "Screenshots: " + ", ".join(f"[{s}]({prefix}{s})" for s in bug["screenshots"])]
        lines.append(f"![{bug['id']}]({prefix}{bug['screenshots'][0]})")
    if bug["logs"]:
        lines.append("Logs: " + ", ".join(f"[{s}]({prefix}{s})" for s in dict.fromkeys(bug["logs"])))
    tail = bug["first"].get("log_tail")
    if tail:
        lines += ["", "```", tail[-1500:], "```"]
    lines.append("")
    return lines


def _bot_rows(data: dict) -> list[str]:
    rows = ["| Bot | Seed | Played | Restarts | Level start → max | Deaths | Maps | Kills | Quests done "
            "| Skills used | Findings |",
            "|---|---|---|---|---|---|---|---|---|---|---|"]
    for number, bot in data["bots"].items():
        summary = bot["summary"]
        counters = summary.get("bot_counters") or {}
        kills = sum((summary.get("kills") or {}).values())
        used = sorted(k.split(":", 1)[1] for k in counters if k.startswith("skill_ok:"))
        rows.append(
            f"| {number} | {bot['meta'].get('seed', summary.get('seed', '?'))} | {played_seconds(bot) / 60:.1f} min "
            f"| {bot['meta'].get('restarts', 0)} | {summary.get('level_start', '?')} → {summary.get('level_max', '?')} "
            f"| {(summary.get('game_counters') or {}).get('deaths', 0)} | {len(summary.get('maps_visited', []))} "
            f"| {kills} | {len(summary.get('quests_done', []))} | {', '.join(used) or '-'} "
            f"| {len(bot['findings'])} |"
        )
    return rows


def build(run_dir: Path) -> None:
    run_dir = Path(run_dir)
    data = gather(run_dir)
    meta = data["meta"]
    bugs = unique_bugs(data)
    cover = coverage(data)
    together = concurrency(data)
    perf = performance(data)
    game_bugs = [b for b in bugs if not b["category"].startswith("qa_")]
    harness = [b for b in bugs if b["category"].startswith("qa_")]
    (run_dir / "bugs.json").write_text(json.dumps([
        {
            "id": b["id"], "title": b["title"], "category": b["category"], "severity": b["severity"],
            "status": b["status"], "occurrences": b["occurrences"], "per_bot_hour": b["per_hour"],
            "bots": b["bots"], "expected": b["first"].get("expected", ""), "actual": b["first"].get("actual", ""),
            "location": b["first"].get("location", ""), "steps_to_reproduce": steps_to_reproduce(b, meta),
            "screenshots": b["screenshots"], "save_copies": b["saves"], "logs": list(dict.fromkeys(b["logs"])),
            "first_seen_unix": b["first_unix"], "last_seen_unix": b["last_unix"], "signature": b["signature"],
            "example": b["examples"][0] if b["examples"] else b["first"],
        }
        for b in bugs
    ], indent=1, default=str))

    hours_total = sum(played_seconds(b) for b in data["bots"].values()) / 3600.0
    confirmed = [b for b in game_bugs if b["status"] == "confirmed"]
    lines = [
        "# QA_REPORT – autonomous random gameplay",
        "",
        f"Run `{meta.get('run_id', run_dir.name)}`, {len(data['bots'])} Archer bots, "
        f"{(meta.get('config') or {}).get('hours', 0) * 60:.0f} min planned, {hours_total:.2f} bot-hours played. "
        f"Platform `{meta.get('platform')}`, sandbox `{meta.get('sandbox')}`, "
        f"{'with a screen' if meta.get('render') else 'headless (no screenshots)'}.",
        "",
    ]
    if meta.get("aborted"):
        lines += [f"**The run was stopped before playing: {meta['aborted']}.**", ""]
    lines += [
        "## Summary",
        "",
        f"- Unique game bugs: **{len(game_bugs)}** ({len(confirmed)} confirmed, {len(game_bugs) - len(confirmed)} suspected)",
        f"- Critical: {sum(1 for b in game_bugs if b['severity'] == 'critical')}, high: "
        f"{sum(1 for b in game_bugs if b['severity'] == 'high')}, medium: "
        f"{sum(1 for b in game_bugs if b['severity'] == 'medium')}, low: "
        f"{sum(1 for b in game_bugs if b['severity'] == 'low')}",
        f"- QA harness problems and self-tests (not game bugs): {len(harness)}",
        "- *Confirmed* = a rule of the game was broken for sure (crash, script error, impossible value). "
        "*Suspected* = looks wrong and needs a person (stuck, slow frame, a skill that did not fire).",
        "",
        "| ID | Severity | Status | Seen | Bots | Title |",
        "|---|---|---|---|---|---|",
    ]
    for bug in game_bugs:
        lines.append(f"| {bug['id']} | {bug['severity']} | {bug['status']} | {bug['occurrences']} "
                     f"| {','.join(map(str, bug['bots']))} | {bug['title'][:90]} |")
    lines += ["", "## Execution evidence", ""]
    lines.append(
        f"- Bots active together: all {together['bots']} bots logged actions in "
        f"{together['minutes_all_bots_active']} of {together['minutes_with_actions']} minutes."
    )
    for number, bot in data["bots"].items():
        segs = bot["meta"].get("segments", [])
        exits = ", ".join(f"seg {s['segment']}: pid {s.get('pid')}, exit {s.get('exit_code', 'running')}" for s in segs)
        probe = bot["probe"]
        writes = "; ".join(
            f"`{w['path']}` blocked={w['write_blocked']}" for w in probe.get("game_writes", [])
        )
        lines.append(f"- Bot {number}: {len(bot['actions'])} actions; {exits or 'no segments'}; "
                     f"sandbox probe: sandboxed={probe.get('sandboxed')} ({writes})")
    integrity = meta.get("integrity") or {}
    for group, result in integrity.items():
        lines.append(f"- Integrity `{group}`: {result.get('files')} files, unchanged = **{result.get('unchanged')}**"
                     + ("" if result.get("unchanged") else f" changed {result.get('changed')} removed "
                        f"{result.get('removed')} added {result.get('added')}"))
    lines += ["", "## Results per bot", ""] + _bot_rows(data)
    lines += ["", "## Unique bugs", ""]
    if not game_bugs:
        lines += ["No game bugs found in this run.", ""]
    for bug in game_bugs:
        lines += _bug_block(bug, meta)
    lines += ["## Coverage", ""]
    for key, label in (("maps", "Maps visited"), ("monsters", "Monsters defeated"), ("quests", "Quests completed"),
                       ("npcs", "Townspeople talked to"), ("skills", "Skills used successfully"),
                       ("behaviors", "Behaviors run"), ("edge", "Edge cases run")):
        entry = cover[key]
        lines.append(f"- **{label}: {entry['percent']}%** – {', '.join(entry['covered']) or '-'}")
    lines.append(f"- Skill tree: raised {', '.join(cover['skills_raised']) or '-'}; paths {', '.join(cover['paths']) or '-'}")
    counts = cover["counts"]
    lines.append(
        "- Actions: "
        + ", ".join(f"{k} {counts.get(k, 0)}" for k in (
            "talks", "buys", "sells", "upgrades_tried", "teleports_tried", "wishes_tried", "storage_moves",
            "quests_accepted", "quests_turned_in", "save_round_trips", "transitions", "dungeon_runs",
            "stuck_episodes", "deaths", "skill_resets"))
    )
    lines += ["", "### Untested areas", ""]
    for key, label in (("maps", "Maps never reached"), ("monsters", "Monsters never defeated"),
                       ("quests", "Quests never completed"), ("npcs", "Townspeople never talked to"),
                       ("skills", "Skills never used"), ("edge", "Edge cases not run")):
        missing = cover[key]["missing"]
        if missing:
            lines.append(f"- {label}: {', '.join(missing)}")
    lines += ["", "## Performance", ""]
    resources = meta.get("resources") or {}
    lines.append(f"- Machine: {resources.get('cores')} cores, {resources.get('memory_total_mb')} MB memory "
                 f"({resources.get('memory_free_mb')} MB free at start), {resources.get('disk_free_mb')} MB disk free.")
    for problem in resources.get("problems", []):
        lines.append(f"- **Resource warning:** {problem}")
    for number, bot in data["bots"].items():
        samples = bot["meta"].get("resource_samples") or []
        rss = [s["rss_mb"] for s in samples if s.get("rss_mb")]
        cpu = [s["cpu_percent"] for s in samples if s.get("cpu_percent") is not None]
        if rss:
            lines.append(f"- Bot {number}: memory peak {max(rss):.0f} MB, average CPU "
                         f"{(sum(cpu) / len(cpu)) if cpu else 0:.0f}% of one core")
    lines += ["", "| Map | Frames | Avg ms | Max ms | Frames >100 ms | >250 ms |", "|---|---|---|---|---|---|"]
    for map_id, entry in sorted(perf.items(), key=lambda kv: -kv[1]["avg_ms"]):
        lines.append(f"| {map_id} | {entry['frames']} | {entry['avg_ms']} | {entry['max_ms']:.0f} "
                     f"| {entry['over_100']} | {entry['over_250']} |")
    lines += ["", "Frame times are of this computer with all bots running at once, not of a phone.", ""]
    if harness:
        lines += ["## QA harness problems and self-tests (not game bugs)", ""]
        for bug in harness:
            lines += _bug_block(bug, meta)
    lines += [
        "## How to read this report",
        "",
        "- The bots play through the game's own input actions, buttons and walking guide; they never edit "
        "game files (see the sandbox probe and integrity lines above).",
        "- Each bug has a copy of the hero's save from the moment it happened, the bot's last actions, and a "
        "screenshot when the run had a screen.",
        "- Replays are close but not frame-exact: the game runs in real time.",
        "",
    ]
    (run_dir / "QA_REPORT.md").write_text("\n".join(lines), encoding="utf-8")

    for number, bot in data["bots"].items():
        mine = [b for b in bugs if number in b["bots"]]
        summary = bot["summary"]
        bot_lines = [
            f"# Bot {number} report",
            "",
            f"Seed {bot['meta'].get('seed', summary.get('seed'))}, played {played_seconds(bot) / 60:.1f} min in "
            f"{len(bot['meta'].get('segments', []))} segment(s), {bot['meta'].get('restarts', 0)} restart(s).",
            "",
            f"- Level {summary.get('level_start')} → {summary.get('level_max')} (now {summary.get('level_now')}), "
            f"EXP {summary.get('xp')}, gold {summary.get('gold')}",
            f"- Maps visited: {', '.join(summary.get('maps_visited', [])) or '-'}",
            f"- Monsters defeated: {json.dumps(summary.get('kills', {}))}",
            f"- Quests done: {', '.join(summary.get('quests_done', [])) or '-'}; active: "
            f"{', '.join(summary.get('quests_active', [])) or '-'}",
            f"- Skill levels: {json.dumps(summary.get('skill_levels', {}))}; paths: "
            f"{json.dumps(summary.get('skill_paths', {}))}",
            f"- Worn: {', '.join(summary.get('equipment', [])) or '-'}",
            f"- Sandbox probe: {json.dumps(bot['probe'])}",
            "",
            "## Bot counters",
            "",
            "```",
            json.dumps(summary.get("bot_counters", {}), indent=1, sort_keys=True)[:6000],
            "```",
            "",
            "## Bugs this bot found",
            "",
        ]
        if not mine:
            bot_lines.append("None.")
        for bug in mine:
            bot_lines += _bug_block(bug, meta, prefix="../")
        (bot["dir"] / "BOT_REPORT.md").write_text("\n".join(bot_lines), encoding="utf-8")


if __name__ == "__main__":
    build(Path(sys.argv[1]))
    print(f"Reports written to {sys.argv[1]}")
