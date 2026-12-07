"""Loot simulation (2026-12-07): rolls real kills the way the game does
(slime.gd _die and _maybe_drop_gear: elites, item drops, the family's gear
roll, rarity by weight with the elite's extra rolls, the signature piece) and
shows what an hour of hunting gives, for the Archer at each level, next to the
expected numbers of docs/BALANCE.md. Same seed, same numbers.

Run: python tools/loot_sim.py [kills per level, default 500000]
"""

from __future__ import annotations

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import balance  # noqa: E402
from balance import combat, item_db, table  # noqa: E402


def roll_rarity(rng: random.Random, rolls: int, floor: str) -> str:
    rarities = item_db.rarities()
    names = list(rarities)
    weights = [float(info["weight"]) for info in rarities.values()]
    best = max((rng.choices(names, weights)[0] for _ in range(rolls)), key=item_db.rarity_rank)
    return floor if item_db.rarity_rank(floor) > item_db.rarity_rank(best) else best


def kill(rng: random.Random, monster: dict, class_id: str, tally: dict) -> None:
    elite = combat.settings()["elite"]
    boss = monster.get("boss", {})
    is_elite = not boss and rng.random() < float(elite["chance"])
    gold = rng.randint(*monster["gold"])
    tally["gold"] += gold * (float(elite["gold"]) if is_elite else 1.0)
    for drop in monster.get("drops", []) + (elite.get("extra_drops", []) if is_elite else []):
        if rng.random() < float(drop["chance"]):
            tally[drop["item"]] = tally.get(drop["item"], 0) + 1
    gear = monster.get("gear_drops", {})
    pool = [i for i in gear.get("items", []) if class_id in item_db.items()[i].get("classes", [class_id])]
    chance = float(gear.get("chance", 0.0)) + (float(elite["gear_chance"]) if is_elite else 0.0)
    rolls = max(int(boss.get("rarity_rolls", 1)), int(elite["rarity_rolls"]) if is_elite else 1)
    pieces = []
    if pool:
        for _ in range(int(boss.get("gear_count", 1))):
            if rng.random() < chance:
                pieces.append(roll_rarity(rng, rolls, boss.get("min_rarity", "")))
    signature = gear.get("signature", {})
    if signature and class_id in item_db.items()[signature["item"]].get("classes", [class_id]):
        if rng.random() < float(signature["elite_chance" if is_elite else "chance"]):
            pieces.append(roll_rarity(rng, rolls, signature.get("min_rarity", "")))
            tally["signature"] += 1
    for rarity in pieces:
        tally[rarity] = tally.get(rarity, 0) + 1


def main() -> int:
    kills = int(sys.argv[1]) if len(sys.argv) > 1 else 500000
    rng = random.Random(7)
    monsters = table("monsters")
    print(f"Archer, {kills} kills per level, per hour of hunting (kills/hour as in BALANCE.md)")
    header = ("lv", "monster", "kills/h", "gold/h", "red pot/h", "blue pot/h",
              "common+unc/h", "h per rare", "h per epic", "h per unique")
    print(" | ".join(header))
    for level in balance.LOOT_LEVELS:
        monster_id, per_hour, _ = balance.hunt_hour(level)
        tally = {"gold": 0.0, "signature": 0}
        for _ in range(kills):
            kill(rng, monsters[monster_id], "archer", tally)
        hours = kills / per_hour
        rare = tally.get("rare", 0) + tally.get("epic", 0)

        def every(count: int, hours: float = hours) -> str:
            return f"{hours / count:.1f}" if count else f">{hours:.0f}"

        print(" | ".join([
            str(level), monsters[monster_id]["name"], f"{per_hour:.0f}", f"{tally['gold'] / hours:.0f}",
            f"{tally.get('red_potion', 0) / hours:.0f}", f"{tally.get('blue_potion', 0) / hours:.0f}",
            f"{(tally.get('common', 0) + tally.get('uncommon', 0)) / hours:.1f}",
            every(rare), every(tally.get("epic", 0)), every(tally["signature"]),
        ]))
    print()
    boss_kills = 100000
    print(f"Field bosses, {boss_kills} wins each (the Archer): what one win gives, and how long it takes")
    print("boss | gear pieces/win | rare+ /win | epic /win | unique /win | avg wait h | hours to its unique")
    for boss in monsters.values():
        roam = boss.get("boss", {}).get("roam")
        if not roam:
            continue
        tally = {"gold": 0.0, "signature": 0}
        for _ in range(boss_kills):
            kill(rng, boss, "archer", tally)
        pieces = sum(tally.get(r, 0) for r in item_db.rarities())
        rare = tally.get("rare", 0) + tally.get("epic", 0)
        wait = sum(roam["wait"]) / 2 / 3600
        unique = tally["signature"] / boss_kills
        print(" | ".join([
            boss["name"], f"{pieces / boss_kills:.2f}", f"{rare / boss_kills:.1%}",
            f"{tally.get('epic', 0) / boss_kills:.1%}", f"{unique:.1%}", f"{wait:.1f}",
            f"{wait / unique:.0f}" if unique else "-",
        ]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
