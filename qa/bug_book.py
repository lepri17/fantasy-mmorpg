"""The shared bug page: every run adds its bugs to qa/bugs/, without duplicates.

* qa/bugs/bugs_db.json   all bugs ever found, by signature, with a stable id
* qa/bugs/BUGS.md        the page to read (open bugs first)
* qa/bugs/evidence/<id>/ one screenshot, save copy and log per bug

A bug keeps its id forever. Each run adds how often it saw it (re-merging the
same run replaces its numbers, so the orchestrator can merge every few
minutes). Claude marks a bug fixed after fixing it:

    python qa/bug_book.py fix BUG-0003 "commit abc123: dialog scrolls"

If a run that started after the fix sees it again, it becomes "reopened".
Other states: "not_a_bug" (the bots were wrong) with `python qa/bug_book.py
notbug BUG-0004 "reason"`.

The bug page lives on the computer that runs the bots (not in git). The
states Claude sets go to qa/bug_states.json (in git, by signature), so after
a pull the page on that computer shows them at its next update.
"""

from __future__ import annotations

import json
import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import report  # noqa: E402

QA_DIR = Path(__file__).resolve().parent
BOOK = QA_DIR / "bugs"
DB = BOOK / "bugs_db.json"
PAGE = BOOK / "BUGS.md"
EVIDENCE = BOOK / "evidence"
STATES = QA_DIR / "bug_states.json"
RANK = report.SEVERITY_RANK


def load() -> dict:
    try:
        return json.loads(DB.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {"next_id": 1, "bugs": {}}


def save(db: dict) -> None:
    BOOK.mkdir(parents=True, exist_ok=True)
    tmp = DB.with_suffix(".tmp")
    tmp.write_text(json.dumps(db, indent=1, ensure_ascii=False, default=str), encoding="utf-8")
    tmp.replace(DB)


def merge(run_dir: Path) -> dict:
    """Adds (or refreshes) one run's bugs. Returns the database."""
    run_dir = Path(run_dir)
    data = report.gather(run_dir)
    meta = data["meta"]
    run_id = meta.get("run_id", run_dir.name)
    run_started = float(meta.get("started", time.time()))
    db = load()
    for bug in report.unique_bugs(data):
        entry = db["bugs"].get(bug["signature"])
        if entry is None:
            prefix = "QA" if bug["category"].startswith("qa_") else "BUG"
            entry = {
                "id": f"{prefix}-{db['next_id']:04d}",
                "signature": bug["signature"],
                "state": "open",
                "first_seen": run_id,
                "runs": {},
                "note": "",
            }
            db["next_id"] += 1
            db["bugs"][bug["signature"]] = entry
        if RANK.get(bug["severity"], 0) >= RANK.get(entry.get("severity"), 0):
            entry["severity"] = bug["severity"]
        if bug["status"] == "confirmed" or entry.get("status") != "confirmed":
            entry["status"] = bug["status"]
        entry.update({
            "title": bug["title"],
            "category": bug["category"],
            "last_seen": run_id,
            "last_seen_unix": bug["last_unix"],
            "expected": bug["first"].get("expected", ""),
            "actual": bug["first"].get("actual", ""),
            "location": bug["first"].get("location", ""),
            "steps": report.steps_to_reproduce(bug, meta),
        })
        entry["runs"][run_id] = {"occurrences": bug["occurrences"], "bots": bug["bots"],
                                 "per_bot_hour": bug["per_hour"]}
        entry.setdefault("seen_unix", []).append(run_started)
        entry["seen_unix"] = sorted(set(entry["seen_unix"]))[-50:]
        _keep_evidence(entry, bug, run_dir)
        kept_save = entry.get("evidence", {}).get("save")
        if kept_save and bug["saves"]:
            entry["steps"] = [s.replace(f"`{bug['saves'][0]}`", f"`qa/bugs/{kept_save}`") for s in entry["steps"]]
    apply_states(db, run_started)
    save(db)
    write_page(db)
    return db


def load_states() -> dict:
    try:
        return json.loads(STATES.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def apply_states(db: dict, since: float | None = None) -> None:
    """Fix marks from qa/bug_states.json. The fix counts from the first run on
    this computer that had it (after the pull); seen again after that = reopened."""
    for signature, mark_ in load_states().items():
        entry = db["bugs"].get(signature)
        if entry is None:
            continue
        entry["state"] = mark_.get("state", "open")
        entry["note"] = mark_.get("note", "")
        if entry["state"] != "fixed":
            entry.pop("fix_from_unix", None)
            continue
        if entry.get("fix_mark") != mark_.get("fixed_unix"):
            if since is None:
                continue  # marked just now: the clock starts with the next run
            entry["fix_mark"] = mark_.get("fixed_unix")
            entry["fix_from_unix"] = since
        fixed_at = float(entry["fix_from_unix"])
        if any(t >= fixed_at for t in entry.get("seen_unix", [])):
            entry["state"] = "reopened"
            entry["note"] = "Seen again after the fix. " + entry["note"]


def _keep_evidence(entry: dict, bug: dict, run_dir: Path) -> None:
    """One screenshot, save copy and log per bug, kept after old runs are deleted."""
    folder = EVIDENCE / entry["id"]
    kept = entry.setdefault("evidence", {})
    for kind, paths, name in (("screenshot", bug["screenshots"], "screenshot.png"),
                              ("save", bug["saves"], "hero_save.cfg"),
                              ("log", bug["logs"], "game.log")):
        if kind in kept or not paths:
            continue
        source = run_dir / paths[0]
        if not source.is_file():
            continue
        folder.mkdir(parents=True, exist_ok=True)
        if kind == "log":
            lines = source.read_text(encoding="utf-8", errors="replace").splitlines()
            (folder / name).write_text("\n".join(lines[-400:]), encoding="utf-8")
        else:
            shutil.copyfile(source, folder / name)
        kept[kind] = f"evidence/{entry['id']}/{name}"


def write_page(db: dict) -> None:
    bugs = list(db["bugs"].values())
    order = {"reopened": 0, "open": 1, "fixed": 2, "not_a_bug": 3}

    def key(entry):
        return (entry["id"].startswith("QA"), order.get(entry["state"], 9),
                -RANK.get(entry.get("severity"), 0), entry.get("status") != "confirmed", entry["id"])

    bugs.sort(key=key)
    game = [b for b in bugs if not b["id"].startswith("QA")]
    harness = [b for b in bugs if b["id"].startswith("QA")]
    active = [b for b in game if b["state"] in ("open", "reopened")]
    lines = [
        "# BUGS – found by the QA bots",
        "",
        f"Updated {time.strftime('%Y-%m-%d %H:%M')}. {len(active)} open, "
        f"{sum(1 for b in game if b['state'] == 'fixed')} fixed, "
        f"{sum(1 for b in game if b['state'] == 'not_a_bug')} not a bug. "
        "Every run adds to this page; the full report of each run is in qa/output/.",
        "",
        "States: **open**, **reopened** (seen again after a fix), **fixed**, **not_a_bug** (the bots were wrong). "
        "*confirmed* = a game rule was broken for sure; *suspected* = needs a person to look.",
        "",
        "| ID | State | Severity | Status | Runs | Seen | Last seen | Title |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for bug in game:
        seen = sum(int(r["occurrences"]) for r in bug["runs"].values())
        lines.append(f"| {bug['id']} | {bug['state']} | {bug.get('severity')} | {bug.get('status')} "
                     f"| {len(bug['runs'])} | {seen} | {bug.get('last_seen')} | {bug.get('title', '')[:90]} |")
    lines.append("")
    for bug in game:
        if bug["state"] in ("fixed", "not_a_bug"):
            continue
        lines += _block(bug)
    done = [b for b in game if b["state"] in ("fixed", "not_a_bug")]
    if done:
        lines += ["## Fixed or not a bug", ""]
        lines += [f"- {b['id']} ({b['state']}): {b.get('title', '')} – {b.get('note', '')}" for b in done]
        lines.append("")
    if harness:
        lines += ["## QA bot problems (not game bugs)", ""]
        lines += [f"- {b['id']} [{b['state']}]: {b.get('title', '')}" for b in harness]
        lines.append("")
    PAGE.write_text("\n".join(lines), encoding="utf-8")


def _block(bug: dict) -> list[str]:
    seen = sum(int(r["occurrences"]) for r in bug["runs"].values())
    bots = sorted({n for r in bug["runs"].values() for n in r["bots"]})
    lines = [
        f"## {bug['id']} [{bug['state']}] {bug.get('title', '')}",
        "",
        f"- Severity **{bug.get('severity')}**, {bug.get('status')}; category `{bug.get('category')}`",
        f"- Seen {seen} times in {len(bug['runs'])} run(s), by bot(s) {', '.join(map(str, bots))}; "
        f"first {bug.get('first_seen')}, last {bug.get('last_seen')}",
        f"- Expected: {bug.get('expected', '')}",
        f"- Actual: {bug.get('actual', '')}",
    ]
    if bug.get("location"):
        lines.append(f"- Where: `{bug['location']}`")
    if bug.get("note"):
        lines.append(f"- Note: {bug['note']}")
    lines += ["", "Steps to reproduce:", ""]
    lines += [step if step.startswith("  ") else f"{i}. {step}" for i, step in enumerate(bug.get("steps", []), 1)]
    evidence = bug.get("evidence", {})
    if evidence:
        lines += ["", "Evidence: " + ", ".join(f"[{kind}]({path})" for kind, path in evidence.items())]
        if "screenshot" in evidence:
            lines.append(f"![{bug['id']}]({evidence['screenshot']})")
    lines.append("")
    return lines


def mark(bug: str, state: str, note: str) -> None:
    """bug: an id from this computer's page, or a signature (as in bugs_db.json)."""
    db = load()
    signature = next((s for s, e in db["bugs"].items() if e["id"] == bug), bug)
    states = load_states()
    states[signature] = {"state": state, "note": note, "fixed_unix": time.time() if state == "fixed" else 0}
    STATES.write_text(json.dumps(states, indent=1, ensure_ascii=False), encoding="utf-8")
    apply_states(db)
    if db["bugs"]:
        save(db)
        write_page(db)
    print(f"{bug}: {state}")


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] in ("fix", "notbug", "reopen"):
        state = {"fix": "fixed", "notbug": "not_a_bug", "reopen": "open"}[sys.argv[1]]
        mark(sys.argv[2], state, " ".join(sys.argv[3:]))
    elif len(sys.argv) == 2:
        merge(Path(sys.argv[1]))
        print(f"Merged into {PAGE}")
    else:
        print(__doc__)
