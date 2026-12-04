"""Nightly random-gameplay QA: runs N sandboxed Archer bots in parallel.

    python qa/orchestrator.py --hours 8            (the nightly run)
    python qa/orchestrator.py --minutes 15         (a short run)

What it does:
 1. Checks the machine (cores, memory, disk) and says if it is not enough.
 2. Hashes the project and the real game saves (to prove nothing changed).
 3. Copies the game to qa/runtime/<run>/game, adds the bot scripts, imports
    it once, and makes the copy read-only.
 4. Starts every bot at the same time, each sandboxed (see sandbox.py), with
    its own seed, folder, save and settings.
 5. Watchdog: a bot that stops beating (status.json) is a freeze; a bot that
    exits badly is a crash. Both are recorded and the bot restarts from its
    last save. Game logs are scanned live for script and engine errors.
 6. Samples memory and CPU, and reports when resources run short.
 7. Checks the project and saves are unchanged, then writes the reports
    (QA_REPORT.md, bugs.json and one report per bot) with report.py.

Only Python's standard library is used.
"""

from __future__ import annotations

import argparse
import collections
import datetime as dt
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bug_book  # noqa: E402
import report  # noqa: E402
import sandbox  # noqa: E402

QA_DIR = Path(__file__).resolve().parent
REPO = QA_DIR.parent
CLIENT = REPO / "client"
GAME_NAME = "Fantasy MMORPG (Prototype)"
PROTECTED = ["client", "tools", "server", "qa/godot_bot", "qa/orchestrator.py", "qa/report.py", "qa/sandbox.py"]
SKIP_HASH = {".godot", "__pycache__", ".pytest_cache", ".ruff_cache"}
BENIGN_ERRORS = [
    "resources still in use at exit",
    "ObjectDB instances leaked at exit",
    "[QA-FINDING]",
    "Pages in use exist at exit",
    "QA self-test",
]
STARTUP_GRACE = 300.0
BOT_SAVES = QA_DIR / "bot_saves"
LOCK = QA_DIR / "runtime" / "orchestrator.lock"
LOG_FILE: list = []  # the run's orchestrator.log, once the run folder exists


def log(text: str) -> None:
    stamp = dt.datetime.now().strftime("%H:%M:%S")
    line = f"[{stamp}] {text}"
    if sys.stdout is not None:  # pythonw (started by the game) has no console
        print(line, flush=True)
    if LOG_FILE:
        with open(LOG_FILE[0], "a", encoding="utf-8") as handle:
            handle.write(line + "\n")


# --- configuration -----------------------------------------------------------------


def load_config(argv: list[str]) -> dict:
    config = json.loads((QA_DIR / "config.json").read_text())
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--hours", type=float)
    parser.add_argument("--minutes", type=float)
    parser.add_argument("--bots", type=int)
    parser.add_argument("--seed", type=int, help="base seed (default: from the clock)")
    parser.add_argument("--render", choices=["auto", "on", "off"])
    parser.add_argument("--godot", help="path to the Godot 4.3 executable")
    parser.add_argument("--time-scale", type=float, dest="time_scale")
    parser.add_argument("--freeze-timeout", type=float, dest="freeze_timeout")
    parser.add_argument("--keep-snapshot", action="store_true", dest="keep_snapshot")
    parser.add_argument("--auto", action="store_true",
                        help="started by the game: the 'auto' settings of config.json, until the game closes")
    parser.add_argument("--watch-pid", type=int, dest="watch_pid",
                        help="stop the bots and write the reports when this process (the game) ends")
    parser.add_argument("--fresh", action="store_true",
                        help="forget the bots' saved heroes: each bot starts again as a level 1 Archer")
    parser.add_argument(
        "--selftest", action="store_true",
        help="prove the watchdog: bot 2 crashes on purpose after 90 s, bot 3 hangs after 150 s (first segment only)",
    )
    args = parser.parse_args(argv)
    if args.auto:
        config.update(config.get("auto", {}))
    for key, value in vars(args).items():
        if value is not None and value is not False:
            config[key] = value
    if args.minutes is not None:
        config["hours"] = args.minutes / 60.0
    if config.get("seed") in (None, 0):
        config["seed"] = int(time.time()) % 1_000_000
    return config


def find_godot(config: dict) -> Path:
    candidates = [config.get("godot"), os.environ.get("GODOT_BIN"), os.environ.get("GODOT")]
    for pattern in ("Godot_v4.3*win64.exe", "Godot_v4.3*.exe", "Godot_v4.3*linux*", "godot*"):
        candidates += [str(p) for p in sorted((QA_DIR / "tools").glob(pattern))]
    candidates += [shutil.which("godot"), shutil.which("godot4"), "/home/claude/godot/Godot_v4.3-stable_linux.x86_64"]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return Path(candidate).resolve()
    raise SystemExit(
        "Godot 4.3 not found. Download it (free, MIT licence) from https://godotengine.org/download/archive/4.3-stable/ "
        "and put the .exe in qa/tools/, or set GODOT_BIN, or pass --godot PATH."
    )


# --- resources ------------------------------------------------------------------------


def check_resources(config: dict, out_dir: Path, render: bool) -> dict:
    bots = int(config["bots"])
    cores = os.cpu_count() or 1
    total_mb, free_mb = sandbox.system_memory_mb()
    disk_free_mb = shutil.disk_usage(out_dir).free / 1048576.0
    per_bot = float(config["memory_per_bot_mb_render" if render else "memory_per_bot_mb_headless"])
    need_mb = per_bot * bots + 512
    problems = []
    if cores < bots + 1:
        problems.append(
            f"CPU: {cores} cores for {bots} bots (recommended {bots + 1}+). "
            "The bots will slow each other down, so frame times are not real phone numbers."
        )
    if free_mb < need_mb:
        problems.append(f"Memory: {free_mb:.0f} MB free, about {need_mb:.0f} MB needed.")
    if disk_free_mb < float(config["min_disk_mb"]):
        problems.append(f"Disk: {disk_free_mb:.0f} MB free, {config['min_disk_mb']} MB wanted.")
    result = {
        "cores": cores,
        "memory_total_mb": round(total_mb),
        "memory_free_mb": round(free_mb),
        "disk_free_mb": round(disk_free_mb),
        "estimated_need_mb": round(need_mb),
        "problems": problems,
        "fatal": free_mb < per_bot * bots * 0.5 or disk_free_mb < 200,
    }
    for problem in problems:
        log("RESOURCES: " + problem)
    return result


# --- proving nothing changes --------------------------------------------------------------


def hash_tree(paths: list[Path]) -> dict:
    digest = {}
    for root in paths:
        files = [root] if root.is_file() else sorted(root.rglob("*"))
        for path in files:
            if not path.is_file() or SKIP_HASH.intersection(path.parts):
                continue
            digest[str(path.relative_to(REPO) if REPO in path.parents else path)] = hashlib.sha256(
                path.read_bytes()
            ).hexdigest()
    return digest


def real_save_folders() -> list[Path]:
    """Where Godot keeps this game's real saves on this computer."""
    if os.name == "nt":
        base = Path(os.environ.get("APPDATA", "")) / "Godot" / "app_userdata" / GAME_NAME
    else:
        base = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local" / "share")) / "godot" / "app_userdata" / GAME_NAME
    return [base] if base.exists() else []


def protected_hashes() -> dict:
    return {
        "project": hash_tree([REPO / p for p in PROTECTED if (REPO / p).exists()]),
        "real_saves": hash_tree(real_save_folders()),
    }


def compare_hashes(before: dict, after: dict) -> dict:
    result = {}
    for group in before:
        old, new = before[group], after.get(group, {})
        changed = sorted(k for k in old if k in new and old[k] != new[k])
        removed = sorted(k for k in old if k not in new)
        added = sorted(k for k in new if k not in old)
        result[group] = {
            "files": len(old),
            "unchanged": not (changed or removed or added),
            "changed": changed,
            "removed": removed,
            "added": added,
        }
    return result


# --- the game copy ---------------------------------------------------------------------


def make_snapshot(godot: Path, runtime: Path) -> Path:
    snapshot = runtime / "game"
    log(f"Copying the game to {snapshot}")
    shutil.copytree(CLIENT, snapshot, ignore=shutil.ignore_patterns("*.tmp"))
    shutil.copytree(QA_DIR / "godot_bot", snapshot / "qa_bot")
    log("Importing the game copy (first time can take a few minutes)")
    result = subprocess.run(
        [str(godot), "--headless", "--path", str(snapshot), "--import"],
        capture_output=True,
        text=True,
        timeout=1800,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    (runtime / "import.log").write_text(result.stdout + result.stderr)
    if not (snapshot / ".godot").exists():
        raise SystemExit(f"Import failed, see {runtime / 'import.log'}")
    sandbox.lock_snapshot(snapshot)
    return snapshot


# --- one bot -----------------------------------------------------------------------------


class Bot:
    def __init__(self, number: int, config: dict, run_dir: Path, runtime: Path, snapshot: Path, godot: Path):
        self.number = number
        self.config = config
        self.seed = int(config["seed"]) + number * 1_000_003
        self.out = run_dir / f"bot_{number}"
        self.home = BOT_SAVES / f"bot_{number}"  # kept between runs: the bot's hero goes on
        self.logs = self.out / "logs"
        self.snapshot = snapshot
        self.godot = godot
        self.segment = -1
        self.process = None
        self.started = 0.0
        self.restarts = 0
        self.done = False
        self.state = "waiting"
        self.log_offsets: dict[Path, int] = {}
        self.qa_lines = collections.deque(maxlen=15)
        self.findings_path = self.out / "orchestrator_findings.jsonl"
        self.samples: list[dict] = []
        self._last_cpu = None
        self.segments: list[dict] = []
        self.selftest = ""
        if config.get("selftest") and number in (2, 3):
            self.selftest = "crash:90" if number == 2 else "freeze:150"
        for folder in (self.out, self.home, self.logs):
            folder.mkdir(parents=True, exist_ok=True)

    def command(self, minutes: float, render: bool) -> list[str]:
        log_file = self.logs / f"segment_{self.segment}.log"
        command = [str(self.godot), "--audio-driver", "Dummy"]  # silent at night
        if render:
            width, height = self.config["window_size"]
            command += [
                "--rendering-driver", "opengl3", "--resolution", f"{width}x{height}",
                "--position", f"{40 + (self.number - 1) * (width + 20)},{60}",
            ]
        else:
            command = [str(self.godot), "--headless"]
        command += [
            "--path", str(self.snapshot), "--log-file", str(log_file),
            "-s", "res://qa_bot/bot_main.gd", "--",
            "--bot", str(self.number), "--seed", str(self.seed), "--segment", str(self.segment),
            "--minutes", f"{minutes:.2f}", "--out", str(self.out),
            "--probe", "|".join(str(p) for p in probe_targets()),
            "--time-scale", str(self.config["time_scale"]),
        ]
        command.append("--resume")  # load the bot's hero if it has one (else a new level 1 Archer)
        if self.segment == 0 and self.selftest:
            command += ["--selftest", self.selftest]
        if render and os.name != "nt":
            screen = f"-screen 0 {self.config['window_size'][0]}x{self.config['window_size'][1]}x24"
            command = ["xvfb-run", "-a", "-n", str(90 + self.number * 7), "-s", screen, *command]
        return command

    def start(self, minutes: float, render: bool) -> None:
        self.segment += 1
        for folder in (self.out, self.home):
            sandbox.grant_bot_folder(folder)
        env = sandbox.bot_environment(self.home)
        sandbox.grant_bot_folder(self.home)
        command = self.command(minutes, render)
        console = self.logs / f"segment_{self.segment}.console.log"
        self.process = sandbox.launch(command, env, [self.out, self.home], console,
                                      low_priority=bool(self.config.get("low_priority", True)))
        self.started = time.time()
        self.state = "running"
        self.segments.append({"segment": self.segment, "started": self.started, "pid": self.process.pid,
                              "minutes": round(minutes, 2), "command": command})
        log(f"bot {self.number}: segment {self.segment} started (pid {self.process.pid}, seed {self.seed})")

    def heartbeat_age(self) -> float:
        status = self.out / "status.json"
        if not status.exists() or status.stat().st_mtime < self.started:
            return time.time() - self.started - STARTUP_GRACE
        return time.time() - status.stat().st_mtime

    def record(self, finding: dict) -> None:
        if self.selftest and self.segment == 0 and finding.get("category") in ("crash", "freeze"):
            finding["category"] = "qa_selftest"
            finding["severity"] = "low"
            finding["title"] = "[self-test, on purpose] " + finding["title"]
            finding["signature"] = "qa_selftest|" + finding["signature"]
        finding.setdefault("bot", self.number)
        finding.setdefault("seed", self.seed)
        finding.setdefault("segment", self.segment)
        finding.setdefault("unix", time.time())
        finding.setdefault("occurrence", 1)
        with open(self.findings_path, "a", encoding="utf-8") as handle:
            handle.write(json.dumps(finding) + "\n")

    def last_actions(self, count: int = 25) -> list:
        path = self.out / "actions.jsonl"
        if not path.exists():
            return []
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()[-count:]
        out = []
        for line in lines:
            try:
                out.append(json.loads(line))
            except json.JSONDecodeError:
                pass
        return out

    def last_screenshot(self) -> str:
        shots = sorted((self.out / "screenshots").glob("*.png"), key=lambda p: p.stat().st_mtime)
        return str(shots[-1].relative_to(self.out)) if shots else ""

    def scan_logs(self) -> None:
        """Script and engine errors from the game's log, with what the bot was doing."""
        for path in sorted(self.logs.glob("segment_*.log")) + sorted(self.logs.glob("segment_*.console.log")):
            if path.name.endswith(".console.log") and (self.logs / path.name.replace(".console", "")).exists():
                if os.name != "nt":
                    continue  # the same lines are in the --log-file
            offset = self.log_offsets.get(path, 0)
            try:
                size = path.stat().st_size
            except OSError:
                continue
            if size <= offset:
                continue
            with open(path, "r", encoding="utf-8", errors="replace") as handle:
                handle.seek(offset)
                chunk = handle.read()
                self.log_offsets[path] = handle.tell()
            self._parse(chunk.splitlines(), path)

    _ERROR = re.compile(r"^(USER SCRIPT ERROR|SCRIPT ERROR|USER ERROR|ERROR): (.*)$")
    _AT = re.compile(r"^\s+at: (.*)$")

    def _parse(self, lines: list[str], path: Path) -> None:
        pending = None
        for line in lines + [""]:
            if pending is not None:
                where = self._AT.match(line)
                self._error(pending[0], pending[1], where.group(1) if where else "", path)
                pending = None
                if where:
                    continue
            if line.startswith("[QA] "):
                self.qa_lines.append(line[5:])
                continue
            match = self._ERROR.match(line)
            if match:
                pending = (match.group(1), match.group(2))

    def _error(self, kind: str, message: str, where: str, path: Path) -> None:
        if any(text in message for text in BENIGN_ERRORS):
            return
        harness = "res://qa_bot/" in where
        script = "SCRIPT" in kind
        if harness:
            category, severity, status = "qa_harness", "low", "confirmed"
        elif script:
            category, severity, status = "script_error", "high", "confirmed"
        else:
            category, severity, status = "engine_error", "medium", "suspected"
        location = re.sub(r"^.*?\((.*)\)$", r"\1", where) or where
        self.record({
            "signature": f"{category}|{report.normalize(message)}|{location}",
            "category": category,
            "severity": severity,
            "status": status,
            "title": f"{kind}: {message}"[:300],
            "expected": "No errors in the game log",
            "actual": f"{message} at {where}",
            "location": where,
            "log_file": str(path.relative_to(self.out)),
            "context": list(self.qa_lines),
            "screenshot": self.last_screenshot(),
        })

    def sample(self) -> dict:
        if self.process is None or self.state != "running":
            return {}
        try:
            rss, cpu = self.process.usage()
        except Exception:  # noqa: BLE001 - a process that just ended
            return {}
        now = time.time()
        percent = None
        if self._last_cpu is not None and now > self._last_cpu[0]:
            percent = 100.0 * (cpu - self._last_cpu[1]) / (now - self._last_cpu[0])
        self._last_cpu = (now, cpu)
        entry = {"t": round(now), "rss_mb": round(rss, 1), "cpu_percent": None if percent is None else round(percent, 1)}
        self.samples.append(entry)
        return entry


def probe_targets() -> list[Path]:
    """Files each bot must fail to create: in the real project and real saves."""
    targets = [CLIENT / "qa_write_probe.tmp"]
    for folder in real_save_folders():
        targets.append(folder / "qa_write_probe.tmp")
    return targets


def take_lock() -> bool:
    """Only one set of bots at a time (the game may be opened twice)."""
    LOCK.parent.mkdir(parents=True, exist_ok=True)
    try:
        pid = int(LOCK.read_text().strip())
        if pid != os.getpid() and sandbox.process_alive(pid):
            return False
    except (OSError, ValueError):
        pass
    LOCK.write_text(str(os.getpid()))
    return True


def clean_old_runtime(keep: Path) -> None:
    """Game copies left behind when the computer was switched off mid-run."""
    for folder in (QA_DIR / "runtime").glob("2*"):
        if folder.is_dir() and folder != keep:
            sandbox.unlock_snapshot(folder)
            shutil.rmtree(folder, ignore_errors=True)


def prune_outputs(keep_runs: int) -> None:
    runs = sorted((p for p in (QA_DIR / "output").glob("2*") if p.is_dir()), key=lambda p: p.name)
    for folder in runs[:-keep_runs] if keep_runs > 0 else []:
        shutil.rmtree(folder, ignore_errors=True)


def refresh_reports(run_dir: Path) -> None:
    try:
        report.build(run_dir)
        bug_book.merge(run_dir)
    except Exception as error:  # noqa: BLE001 - a report problem must not stop the bots
        log(f"Report update failed: {error}")


# --- the run ----------------------------------------------------------------------------------


def run(config: dict) -> Path:
    run_id = dt.datetime.now().strftime("%Y%m%d_%H%M%S")
    run_dir = QA_DIR / "output" / run_id
    runtime = QA_DIR / "runtime" / run_id
    if not take_lock():
        print("Another set of QA bots is already running; not starting a second one.")
        return None
    run_dir.mkdir(parents=True)
    runtime.mkdir(parents=True)
    LOG_FILE.append(run_dir / "orchestrator.log")
    clean_old_runtime(runtime)
    prune_outputs(int(config.get("keep_runs", 0)))
    if config.get("fresh"):
        sandbox.unlock_snapshot(BOT_SAVES)
        shutil.rmtree(BOT_SAVES, ignore_errors=True)
        log("Fresh start: the bots' saved heroes were removed")
    watch_pid = config.get("watch_pid")
    godot = find_godot(config)
    render_setting = config["render"]
    render = render_setting == "on" or (
        render_setting == "auto" and (os.name == "nt" or shutil.which("xvfb-run") is not None)
    )
    log(f"Run {run_id}: {config['bots']} Archer bots, {config['hours'] * 60:.1f} min, seed {config['seed']}, "
        f"sandbox {sandbox.describe()}, {'with screen' if render else 'headless'}")
    meta = {
        "run_id": run_id,
        "config": config,
        "godot": str(godot),
        "platform": sys.platform,
        "sandbox": sandbox.describe(),
        "render": render,
        "started": time.time(),
        "watch_pid": watch_pid,
        "until_game_closes": bool(watch_pid),
    }
    resources = check_resources(config, run_dir, render)
    meta["resources"] = resources
    _write(run_dir / "run.json", meta)
    if resources["fatal"]:
        log("Not enough memory or disk to run; stopping.")
        meta["aborted"] = "insufficient resources"
        _write(run_dir / "run.json", meta)
        report.build(run_dir)
        return run_dir
    if sandbox.describe() == "unavailable":
        meta["aborted"] = "no sandbox available on this machine"
        _write(run_dir / "run.json", meta)
        report.build(run_dir)
        raise SystemExit(meta["aborted"])
    hashes_before = protected_hashes()
    if watch_pid:
        # The player's own game saves while the bots run: comparing the real
        # saves would only show the player's progress. Each bot's probe still
        # proves it cannot write there.
        hashes_before.pop("real_saves", None)
    snapshot = make_snapshot(godot, runtime)
    bots = [Bot(n, config, run_dir, runtime, snapshot, godot) for n in range(1, int(config["bots"]) + 1)]
    end_time = time.time() + float(config["hours"]) * 3600.0
    for bot in bots:
        bot.start((end_time - time.time()) / 60.0, render)
    resource_samples = []
    next_sample = 0.0
    next_report = time.time() + float(config.get("report_every_seconds", 600))
    low_memory_reported = False
    try:
        while any(not bot.done for bot in bots):
            time.sleep(2.0)
            now = time.time()
            if watch_pid and not sandbox.process_alive(int(watch_pid)):
                log("The game was closed: stopping the bots and writing the reports")
                for bot in bots:
                    if bot.process is not None and bot.process.poll() is None:
                        bot.process.kill()
                        bot.segments[-1].update({"ended": now, "exit_code": "stopped_game_closed"})
                    bot.done = True
                    bot.state = "stopped"
                break
            if now >= next_report:
                next_report = now + float(config.get("report_every_seconds", 600))
                for bot in bots:
                    bot.scan_logs()
                _write(run_dir / "run.json", {**meta, "bots": {
                    b.number: {"seed": b.seed, "segments": b.segments, "restarts": b.restarts,
                               "resource_samples": b.samples} for b in bots}})
                refresh_reports(run_dir)
            for bot in bots:
                if bot.done:
                    continue
                bot.scan_logs()
                code = bot.process.poll()
                if code is None:
                    age = bot.heartbeat_age()
                    if age > float(config["freeze_timeout"]):
                        _freeze(bot, age)
                        _restart_or_stop(bot, end_time, render, config)
                    elif now > end_time + float(config["finish_grace_seconds"]):
                        log(f"bot {bot.number}: did not finish in time, stopping it")
                        bot.process.kill()
                        bot.done = True
                    continue
                bot.state = "ended"
                bot.segments[-1].update({"ended": now, "exit_code": code})
                if code == 0:
                    log(f"bot {bot.number}: finished segment {bot.segment}")
                    if now >= end_time - 60:
                        bot.done = True
                    else:
                        _restart_or_stop(bot, end_time, render, config)
                elif code == 4:
                    bot.record({"signature": "sandbox|refused", "category": "sandbox", "severity": "critical",
                                "status": "confirmed", "title": "Bot could write to game files and refused to run",
                                "expected": "Writes to the game are blocked", "actual": "A write worked"})
                    bot.done = True
                else:
                    _crash(bot, code)
                    _restart_or_stop(bot, end_time, render, config)
            if now >= next_sample:
                next_sample = now + float(config["resource_sample_seconds"])
                total, free = sandbox.system_memory_mb()
                entry = {"t": round(now), "memory_free_mb": round(free),
                         "bots": {b.number: b.sample() for b in bots}}
                resource_samples.append(entry)
                if free < float(config["low_memory_mb"]) and not low_memory_reported:
                    low_memory_reported = True
                    log(f"RESOURCES: only {free:.0f} MB memory left")
                    resources["problems"].append(f"Memory fell to {free:.0f} MB during the run.")
                _write(run_dir / "resources.json", {"samples": resource_samples})
                _progress(bots, end_time, bool(watch_pid))
    finally:
        for bot in bots:
            if bot.process is not None and bot.process.poll() is None:
                bot.process.kill()
            bot.scan_logs()
    meta["ended"] = time.time()
    meta["bots"] = {
        bot.number: {"seed": bot.seed, "segments": bot.segments, "restarts": bot.restarts,
                     "resource_samples": bot.samples}
        for bot in bots
    }
    meta["integrity"] = compare_hashes(hashes_before, protected_hashes())
    meta["resources"] = resources
    for bot in bots:
        sandbox.take_back_folder(bot.out)
    for path in run_dir.rglob("sandbox_probe.json"):
        meta.setdefault("sandbox_probes", {})[path.parent.name] = json.loads(path.read_text())
    _write(run_dir / "run.json", meta)
    if not config.get("keep_snapshot"):
        sandbox.unlock_snapshot(runtime)
        shutil.rmtree(runtime, ignore_errors=True)
    refresh_reports(run_dir)
    log(f"Reports: {run_dir / 'QA_REPORT.md'} and {bug_book.PAGE}")
    try:
        if LOCK.read_text().strip() == str(os.getpid()):
            LOCK.unlink()
    except OSError:
        pass
    return run_dir


def _write(path: Path, data: dict) -> None:
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=1, default=str))
    tmp.replace(path)


def _progress(bots: list, end_time: float, until_closed: bool = False) -> None:
    parts = []
    for bot in bots:
        status = {}
        try:
            status = json.loads((bot.out / "status.json").read_text())
        except (OSError, json.JSONDecodeError):
            pass
        parts.append(f"bot{bot.number}: {bot.state} Lv{status.get('level', '?')} {status.get('map', '?')} "
                     f"{status.get('behavior', '')}")
    left = "until the game closes" if until_closed else f"{max(0, end_time - time.time()) / 60:.0f} min left"
    log(" | ".join(parts) + " | " + left)


def _freeze(bot: Bot, age: float) -> None:
    log(f"bot {bot.number}: no heartbeat for {age:.0f} s - freeze, killing it")
    bot.process.kill()
    bot.segments[-1].update({"ended": time.time(), "exit_code": "killed_frozen"})
    bot.record({
        "signature": "freeze|game stopped responding",
        "category": "freeze", "severity": "critical", "status": "confirmed",
        "title": "Game stopped responding (no heartbeat)",
        "expected": "The game loop keeps running (heartbeat every 5 s)",
        "actual": f"No heartbeat for {age:.0f} s; the watchdog killed the bot",
        "recent_actions": bot.last_actions(), "context": list(bot.qa_lines),
        "screenshot": bot.last_screenshot(), "log_file": f"logs/segment_{bot.segment}.log",
    })


def _crash(bot: Bot, code: int) -> None:
    log(f"bot {bot.number}: crashed (exit code {code})")
    tail = ""
    for name in (f"segment_{bot.segment}.log", f"segment_{bot.segment}.console.log"):
        path = bot.logs / name
        if path.exists():
            tail += "\n".join(path.read_text(errors="replace").splitlines()[-40:])
    signal_name = re.search(r"(Program crashed with signal \d+|signal \d+|Segmentation fault)", tail)
    bot.record({
        "signature": f"crash|{signal_name.group(1) if signal_name else 'exit ' + str(code)}",
        "category": "crash", "severity": "critical", "status": "confirmed",
        "title": f"Game crashed (exit code {code})",
        "expected": "The game keeps running", "actual": f"Exit code {code}",
        "log_tail": tail[-6000:], "recent_actions": bot.last_actions(), "context": list(bot.qa_lines),
        "screenshot": bot.last_screenshot(), "log_file": f"logs/segment_{bot.segment}.log",
    })


def _restart_or_stop(bot: Bot, end_time: float, render: bool, config: dict) -> None:
    left = (end_time - time.time()) / 60.0
    if left < 2.0 or bot.restarts >= int(config["max_restarts"]):
        bot.done = True
        bot.state = "stopped"
        return
    bot.restarts += 1
    bot.start(left, render)


if __name__ == "__main__":
    run(load_config(sys.argv[1:]))
