"""Playtest runner (2026-12-07): three Archer bots, each in its own process,
play from level 1 at the same time, in three styles (pt_brain.gd).

The game is copied to a work folder, the bot scripts are added to the copy,
and the copy is made read-only; the bots run as the user `nobody` with their
own user folders, so they cannot change the game or any real save. A hash of
client/ before and after shows nothing changed.

    python qa/playtest/run.py --hours 8 [--styles hunter,quester,optimizer]

Writes <work>/<style>.json; report.py turns them into the summary.
"""

import argparse
import hashlib
import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CLIENT = ROOT / "client"


def tree_hash(folder: Path) -> str:
    digest = hashlib.sha256()
    for path in sorted(folder.rglob("*")):
        if path.is_file() and ".godot" not in path.parts:
            digest.update(str(path.relative_to(folder)).encode())
            digest.update(path.read_bytes())
    return digest.hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default="/home/claude/godot/Godot_v4.3-stable_linux.x86_64")
    parser.add_argument("--work", default="/tmp/pt")
    parser.add_argument("--hours", default="8")
    parser.add_argument("--styles", default="hunter,quester,optimizer")
    args = parser.parse_args()
    work = Path(args.work)
    before = tree_hash(CLIENT)
    if work.exists():
        subprocess.run(["chmod", "-R", "u+w", str(work)], check=False)
        shutil.rmtree(work)
    game = work / "game"
    shutil.copytree(CLIENT, game)
    shutil.copytree(Path(__file__).parent, game / "playtest", ignore=shutil.ignore_patterns("*.py", "__pycache__"))
    godot = work / "godot"
    shutil.copy2(args.godot, godot)
    subprocess.run([str(godot), "--headless", "--path", str(game), "--import"], capture_output=True, check=False)
    subprocess.run(["chmod", "-R", "a-w,a+rX", str(game)], check=True)
    os.chmod(work, 0o755)
    procs = []
    for number, style in enumerate(args.styles.split(","), start=1):
        home = work / style
        home.mkdir()
        shutil.chown(home, "nobody", "nogroup")
        env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / "data"))
        command = ["setpriv", "--reuid=nobody", "--regid=nogroup", "--clear-groups",
                   str(godot), "--headless", "--fixed-fps", "60", "--path", str(game),
                   "-s", "res://playtest/pt_main.gd", "--", "--style", style, "--seed", str(number),
                   "--hours", args.hours, "--out", str(home / f"{style}.json")]
        log = open(work / f"{style}.log", "w")
        procs.append((style, subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT)))
    for style, proc in procs:
        print(style, "exit", proc.wait())
    probe = subprocess.run(["setpriv", "--reuid=nobody", "--regid=nogroup", "--clear-groups",
                            "touch", str(game / "written.txt")], capture_output=True, check=False)
    print("game copy writable by the bots:", probe.returncode == 0)
    print("client/ unchanged:", tree_hash(CLIENT) == before)


if __name__ == "__main__":
    main()
