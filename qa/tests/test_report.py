"""Tests for qa/report.py: duplicates merge, severity, frequency, files written.

    python -m pytest -q qa/tests
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import report  # noqa: E402


def _finding(bot, title, severity="medium", status="suspected", unix=1000.0, **extra):
    data = {
        "bot": bot, "seed": bot * 7, "segment": 0, "unix": unix, "category": "skill",
        "signature": "skill|" + report.normalize(title), "severity": severity, "status": status,
        "title": title, "expected": "fires", "actual": "nothing",
        "state": {"map": "field", "level": 2, "x": 1, "y": 2, "hp": 50, "max_hp": 90, "gold": 3},
        "recent_actions": [{"t": 1.0, "action": "skill", "detail": {"skill": "multi_shot"}, "state": {"map": "field"}}],
    }
    data.update(extra)
    return data


def _write_run(tmp_path, findings_by_bot):
    run = tmp_path / "run"
    meta = {"run_id": "test", "config": {"seed": 5, "hours": 1}, "platform": "linux", "sandbox": "x",
            "render": False, "bots": {}}
    for bot, findings in findings_by_bot.items():
        folder = run / f"bot_{bot}"
        folder.mkdir(parents=True)
        (folder / "findings.jsonl").write_text("\n".join(json.dumps(f) for f in findings))
        (folder / "summary.json").write_text(json.dumps({
            "level_start": 1, "level_max": 4, "maps_visited": ["field"], "kills": {"green_slime": 3},
            "bot_counters": {"skill_ok:multi_shot": 2, "repeat:skill|Spin # broke": 10},
        }))
        (folder / "actions.jsonl").write_text(json.dumps({"unix": 60.0, "action": "start"}))
        meta["bots"][str(bot)] = {"seed": bot, "segments": [{"segment": 0, "started": 0, "ended": 1800}]}
    (run / "run.json").write_text(json.dumps(meta))
    return run


def test_numbers_do_not_split_one_bug(tmp_path):
    run = _write_run(tmp_path, {
        1: [_finding(1, "Spin 3 broke"), _finding(1, "Spin 7 broke", severity="high", status="confirmed")],
        2: [_finding(2, "Spin 12 broke")],
    })
    bugs = report.unique_bugs(report.gather(run))
    assert len(bugs) == 1
    bug = bugs[0]
    assert bug["bots"] == [1, 2]
    assert bug["severity"] == "high" and bug["status"] == "confirmed"
    # 3 written + 10 only counted (flood limit) for each of the two bots
    assert bug["occurrences"] == 3 + 20
    assert bug["per_hour"] == round(23 / 1.0, 2)


def test_build_writes_all_reports(tmp_path):
    run = _write_run(tmp_path, {1: [_finding(1, "Bow did not fire")], 2: [], 3: []})
    report.build(run)
    text = (run / "QA_REPORT.md").read_text()
    assert "BUG-001" in text and "Steps to reproduce" in text
    bugs = json.loads((run / "bugs.json").read_text())
    assert bugs[0]["steps_to_reproduce"] and bugs[0]["expected"] == "fires"
    for bot in (1, 2, 3):
        assert (run / f"bot_{bot}" / "BOT_REPORT.md").exists()


def test_harness_problems_are_not_game_bugs(tmp_path):
    harness = _finding(1, "bot code broke", category="qa_harness", signature="qa_harness|x")
    run = _write_run(tmp_path, {1: [harness, _finding(1, "real one")]})
    bugs = report.unique_bugs(report.gather(run))
    ids = {b["title"]: b["id"] for b in bugs}
    assert ids["real one"].startswith("BUG-")
    assert ids["bot code broke"].startswith("QA-")


def test_bug_book_merges_runs_and_reopens_after_fix(tmp_path, monkeypatch):
    import bug_book

    monkeypatch.setattr(bug_book, "BOOK", tmp_path / "bugs")
    monkeypatch.setattr(bug_book, "DB", tmp_path / "bugs" / "bugs_db.json")
    monkeypatch.setattr(bug_book, "PAGE", tmp_path / "bugs" / "BUGS.md")
    monkeypatch.setattr(bug_book, "EVIDENCE", tmp_path / "bugs" / "evidence")
    monkeypatch.setattr(bug_book, "STATES", tmp_path / "bug_states.json")

    def run(name, started, findings):
        folder = _write_run(tmp_path / name, findings)
        meta = json.loads((folder / "run.json").read_text())
        meta.update({"run_id": name, "started": started})
        (folder / "run.json").write_text(json.dumps(meta))
        return folder

    first = run("r1", 100.0, {1: [_finding(1, "Spin 3 broke")]})
    db = bug_book.merge(first)
    bug_book.merge(first)  # merged again while running: no double count
    entry = next(iter(db["bugs"].values()))
    assert entry["id"] == "BUG-0001" and list(entry["runs"]) == ["r1"]
    db = bug_book.merge(run("r2", 200.0, {2: [_finding(2, "Spin 9 broke")]}))
    entry = next(iter(db["bugs"].values()))
    assert entry["id"] == "BUG-0001" and len(entry["runs"]) == 2  # same bug, same id

    bug_book.mark("BUG-0001", "fixed", "commit abc")
    db = bug_book.merge(run("r3", 300.0, {1: []}))  # first run after the fix: not seen
    assert next(iter(db["bugs"].values()))["state"] == "fixed"
    db = bug_book.merge(run("r4", 400.0, {3: [_finding(3, "Spin 1 broke")]}))
    assert next(iter(db["bugs"].values()))["state"] == "reopened"
    assert "BUG-0001 [reopened]" in (tmp_path / "bugs" / "BUGS.md").read_text()
