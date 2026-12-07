"""Checks the game data in client/data/*.json without Godot.

What it checks:
  - every file parses and has the fields the game reads, with the right types
  - every item, icon, slot and drop the data refers to exists
  - the starting gear fits its slots and the starting bag fits the bag
  - the warrior art (tools/generate_assets.py) only asks for items that exist

Run:  python tools/check_data.py        (exit code 1 when something is wrong)
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from server.data import apply_loot  # noqa: E402  (the same merge as the game's loot_tables.gd)

CLIENT = ROOT / "client"
DATA = CLIENT / "data"

errors: list[str] = []
check_items_cache: dict = {}


def error(message: str) -> None:
    errors.append(message)


def load(name: str) -> dict:
    path = DATA / f"{name}.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        error(f"{name}.json: cannot read ({exc})")
        return {}
    if not isinstance(data, dict):
        error(f"{name}.json: the top level must be an object")
        return {}
    if name == "monsters":
        apply_loot(data, load("loot"))  # each monster's loot from its family
    return data


def is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def need_number(where: str, data: dict, key: str, low: float = 0.0, high: float | None = None):
    value = data.get(key)
    if not is_number(value):
        error(f"{where}: '{key}' must be a number (got {value!r})")
        return None
    if value < low or (high is not None and value > high):
        error(f"{where}: '{key}' = {value} is outside {low}..{high if high is not None else 'any'}")
    return value


def res_exists(path: str) -> bool:
    return path.startswith("res://") and (CLIENT / path[len("res://"):]).exists()


def check_items(items_data: dict) -> dict:
    gear_slots = items_data.get("gear_slots", [])
    if not isinstance(gear_slots, list) or not all(isinstance(s, str) for s in gear_slots):
        error("items.json: 'gear_slots' must be a list of names")
        gear_slots = []
    slot_names = items_data.get("slot_names", {})
    if set(slot_names) != set(gear_slots):
        error("items.json: 'slot_names' must name exactly the gear slots")
    items = items_data.get("items", {})
    if not isinstance(items, dict) or not items:
        error("items.json: 'items' must be a non-empty object")
        return {}
    for item_id, item in items.items():
        where = f"items.json: item '{item_id}'"
        if not isinstance(item.get("name"), str) or not item["name"]:
            error(f"{where}: needs a 'name'")
        if not isinstance(item.get("text"), str):
            error(f"{where}: needs a 'text'")
        slot = item.get("slot")
        if slot != "" and slot not in gear_slots:
            error(f"{where}: slot '{slot}' is not a gear slot")
        for key in ("icon", "world_icon"):
            if key in item and not res_exists(item[key]):
                error(f"{where}: {key} '{item[key]}' does not exist")
        if "icon" not in item:
            error(f"{where}: needs an 'icon'")
        for key in ("attack", "max_hp", "defense", "max_stamina"):
            if key in item:
                value = need_number(where, item, key)
                if value is not None and value != int(value):
                    error(f"{where}: '{key}' must be a whole number")
        for key in ("crit_chance", "crit_damage", "evasion", "accuracy", "attack_speed", "skill_damage"):
            if key in item:
                need_number(where, item, key, 0.0, 1.0)
        if "level" in item:
            if slot == "":
                error(f"{where}: only gear has a 'level'")
            value = need_number(where, item, "level", 1, 99)
            if value is not None and value != int(value):
                error(f"{where}: 'level' must be a whole number")
        if item.get("usable"):
            if slot != "":
                error(f"{where}: gear cannot be 'usable'")
            if "heal_fraction" in item:
                need_number(where, item, "heal_fraction", 0.01, 1.0)
    return items


def check_classes(classes: dict, character: dict, items: dict, skills: dict) -> None:
    """classes.json: each class's art, attack, numbers over character.json, stats,
    starting gear (its own) and skills (one per button)."""
    where = "classes.json"
    table = classes.get("classes", {})
    if not isinstance(table, dict) or not table:
        error(f"{where}: 'classes' must be a non-empty object")
        return
    if classes.get("order") != list(table):
        error(f"{where}: 'order' must list every class once, in the same order")
    playable = classes.get("playable", [])
    if not playable or any(class_id not in table for class_id in playable):
        error(f"{where}: 'playable' must name classes from 'classes'")
    for class_id, info in table.items():
        place = f"{where}: '{class_id}'"
        for key in ("name", "text", "resource", "resource_short"):
            if not isinstance(info.get(key), str) or not info[key]:
                error(f"{place}: needs a '{key}'")
        for ext in (".png", ".gd"):
            if not res_exists(str(info.get("parts", "")) + ext):
                error(f"{place}: parts '{info.get('parts')}{ext}' does not exist")
        color = info.get("resource_color")
        if not (isinstance(color, list) and len(color) == 3 and all(is_number(c) for c in color)):
            error(f"{place}: 'resource_color' must be three numbers")
        attack = info.get("attack", {})
        if attack.get("type") == "shot":
            if attack.get("kind") not in ("bolt", "arrow"):
                error(f"{place}: a shot attack's kind must be 'bolt' or 'arrow'")
            for key in ("speed", "radius"):
                need_number(place + " attack", attack, key, 1)
        elif attack.get("type") != "melee":
            error(f"{place}: attack type must be 'melee' or 'shot'")
        rules = info.get("rules", {})
        for key in rules:
            if key not in character:
                error(f"{place}: rule '{key}' is not in character.json")
        for slot, item_id in rules.get("starting_gear", {}).items():
            item = items.get(item_id)
            if item is None or item.get("slot") != slot:
                error(f"{place}: starting gear '{item_id}' is not worn in '{slot}'")
            elif class_id not in item.get("classes", [class_id]):
                error(f"{place}: starting gear '{item_id}' is not for this class")
        for stat_id, rule in info.get("stats", {}).items():
            if stat_id not in character.get("stats", {}):
                error(f"{place}: stat '{stat_id}' is not in character.json")
            check_bonus(f"{place}: stat '{stat_id}'",
                        {k: v for k, v in rule.items() if k not in ("short", "text")})
        actions = sorted(s.get("action") for s in skills.values() if s.get("class") == class_id)
        if actions != sorted(BASIC_ACTIONS + [JOB_ACTION]):
            error(f"{place}: needs exactly one skill for each of "
                  f"{BASIC_ACTIONS + [JOB_ACTION]}, has {actions}")
        advanced = info.get("advanced", {})
        if not isinstance(advanced.get("name"), str) or len(advanced.get("color", [])) != 3:
            error(f"{place}: 'advanced' needs a 'name' and a 'color'")
        look_item = items.get(advanced.get("item"), {})
        if not look_item or class_id not in look_item.get("classes", [class_id]):
            error(f"{place}: the advancement item '{advanced.get('item')}' is not gear for it")
        check_bonus(f"{place} advanced", advanced.get("bonus", {}))
        if "skill_tree" in info:
            check_skill_tree(place + " skill_tree", class_id, info["skill_tree"], skills)
    for skill_id, skill in skills.items():
        if skill.get("class") not in table:
            error(f"skills.json: '{skill_id}' class '{skill.get('class')}' is not a class")
    for item_id, item in items.items():
        for class_id in item.get("classes", []):
            if class_id not in table:
                error(f"items.json: '{item_id}' names unknown class '{class_id}'")
        if "classes" in item and item.get("slot", "") == "":
            error(f"items.json: '{item_id}' is not gear, so it cannot be for some classes only")


TREE_GIVEN = {"start", "job", "book"}
## What a passive of a skill tree may add to (player_stats.gd extra_bonus).
TREE_BONUS_KEYS = {"attack_percent", "accuracy", "crit_chance", "crit_damage", "evasion",
                   "run_speed", "attack_speed", "skill_damage", "max_stamina", "defense"}


def check_skill_tree(where: str, class_id: str, tree: dict, skills: dict) -> None:
    """A class's skill tree (skill_tree.gd): every skill of the class in it once,
    passives with a name, text, level and bonus, needs that go to lower or equal
    levels and never round in a circle, paths of two at a level the skill has,
    and every skill learnable with the points earned by the level it opens."""
    need_number(where, tree, "points_per_level", 1, 5)
    nodes = tree.get("skills", {})
    placed = [s for branch in tree.get("branches", []) for s in branch.get("skills", [])]
    for branch in tree.get("branches", []):
        if not isinstance(branch.get("name"), str) or not branch.get("skills"):
            error(f"{where}: every branch needs a 'name' and 'skills'")
    if sorted(placed) != sorted(nodes) or len(set(placed)) != len(placed):
        error(f"{where}: every skill must be in exactly one branch")
    own = [s for s, skill in skills.items() if skill.get("class") == class_id]
    for skill_id in own:
        if skill_id not in nodes:
            error(f"{where}: the class's skill '{skill_id}' is not in its tree")

    def unlock(skill_id: str) -> int:
        node = nodes.get(skill_id, {})
        return int(node.get("unlock_level", skills.get(skill_id, {}).get("unlock_level", 1)))

    for skill_id, node in nodes.items():
        place = f"{where}: '{skill_id}'"
        need_number(place, node, "max", 1, 10)
        most = int(node.get("max", 1))
        if node.get("passive", False):
            if skill_id in skills:
                error(f"{place}: a passive is not a skills.json skill")
            for key in ("name", "text"):
                if not isinstance(node.get(key), str) or not node[key]:
                    error(f"{place}: a passive needs a '{key}'")
            need_number(place, node, "unlock_level", 1, 99)
            bonus = node.get("bonus", {})
            if not bonus or any(k not in TREE_BONUS_KEYS or not is_number(v) or v <= 0
                                for k, v in bonus.items()):
                error(f"{place}: 'bonus' must give some of {sorted(TREE_BONUS_KEYS)}")
        else:
            skill = skills.get(skill_id)
            if skill is None or skill.get("class") != class_id:
                error(f"{place}: not one of the class's skills in skills.json")
                continue
            for key, step in node.get("per_level", {}).items():
                if not is_number(skill.get(key)) or not is_number(step):
                    error(f"{place}: per_level '{key}' must add a number to a number")
            given = node.get("given")
            if given is not None and (given not in TREE_GIVEN
                                      or (given == "start" and unlock(skill_id) != 1)
                                      or (given == "job" and not skill.get("job"))
                                      or (given == "book" and "book" not in skill)):
                error(f"{place}: 'given' must be start (level 1), job (a job skill) or book (it has one)")
            paths = dict(node.get("paths", {}))
            if paths:
                at = paths.pop("at", 0)
                if not (isinstance(at, int) and 2 <= at <= most):
                    error(f"{place}: paths 'at' must be a level the skill has")
                if len(paths) != 2:
                    error(f"{place}: a skill has two paths")
                for path_id, path in paths.items():
                    if not isinstance(path.get("name"), str) or not isinstance(path.get("text"), str):
                        error(f"{place}: path '{path_id}' needs a 'name' and a 'text'")
                    for op in ("add", "scale"):
                        if any(not is_number(v) for v in path.get(op, {}).values()):
                            error(f"{place}: path '{path_id}' '{op}' takes numbers")
        for needed, level in node.get("requires", {}).items():
            if needed not in nodes:
                error(f"{place}: needs '{needed}', which is not in the tree")
            elif not (isinstance(level, int) and 1 <= level <= int(nodes[needed].get("max", 1))):
                error(f"{place}: needs '{needed}' at a level it has")
            elif unlock(needed) > unlock(skill_id):
                error(f"{place}: needs '{needed}', which opens later")

    def cost(skill_id: str, level: int, seen: tuple) -> int:
        """Points to get the skill to that level, with everything it needs first."""
        if skill_id in seen:
            error(f"{where}: '{skill_id}' needs go round in a circle")
            return 999
        node = nodes.get(skill_id, {})
        free = 1 if node.get("given") == "start" else 0
        total = max(0, level - free)
        for needed, needed_level in node.get("requires", {}).items():
            total += cost(needed, int(needed_level), seen + (skill_id,))
        return total

    per_level = int(tree.get("points_per_level", 1))
    for skill_id, node in nodes.items():
        given = node.get("given")
        first = 2 if given in ("start", "job") else 1  # the first level that costs a point
        if first > int(node.get("max", 1)):
            continue
        at = unlock(skill_id) + (1 if given == "start" else 0)  # a start skill: from level 2
        points = (at - 1) * per_level
        if cost(skill_id, first, ()) > points:
            error(f"{where}: '{skill_id}' needs {cost(skill_id, first, ())} points, more than"
                  f" the {points} earned by level {at}")


def check_character(character: dict, items: dict, gear_slots: list) -> None:
    where = "character.json"
    for key in ("base_max_hp", "base_damage", "move_speed", "attack_range",
                "attack_cooldown", "max_stamina", "bag_size", "respawn_seconds"):
        need_number(where, character, key, 0.01)
    curve = character.get("xp_curve", {})
    need_number(f"{where} xp_curve", curve, "base", 1.0)
    need_number(f"{where} xp_curve", curve, "exponent", 1.0, 4.0)
    gap = character.get("xp_level_gap", {})
    for key in ("free_levels", "loss_per_level", "gain_per_level"):
        need_number(f"{where} xp_level_gap", gap, key)
    need_number(f"{where} xp_level_gap", gap, "lowest", 0.0, 1.0)
    need_number(f"{where} xp_level_gap", gap, "highest", 1.0, 3.0)
    for key in ("hp_per_level", "damage_per_level", "stamina_regen_per_second",
                "regen_delay_seconds", "regen_hp_per_second", "hit_invincible_seconds",
                "defense"):
        need_number(where, character, key)
    for key in ("crit_chance", "evasion"):
        need_number(where, character, key, 0.0, 1.0)
    gear = character.get("starting_gear", {})
    for slot, item_id in gear.items():
        if slot not in gear_slots:
            error(f"{where}: starting gear slot '{slot}' is not a gear slot")
        elif item_id not in items:
            error(f"{where}: starting gear '{item_id}' is not an item")
        elif items[item_id].get("slot") != slot:
            error(f"{where}: '{item_id}' is not worn in '{slot}'")
    bag = character.get("starting_bag", [])
    if len(bag) > character.get("bag_size", 0):
        error(f"{where}: the starting bag has more stacks than the bag holds")
    for stack in bag:
        if stack.get("id") not in items:
            error(f"{where}: starting bag item '{stack.get('id')}' is not an item")
        if not is_number(stack.get("count")) or stack["count"] < 1:
            error(f"{where}: starting bag count must be at least 1")


def check_monsters(monsters: dict, items: dict) -> None:
    if not monsters:
        error("monsters.json: no monsters")
    for monster_id, monster in monsters.items():
        where = f"monsters.json: '{monster_id}'"
        if not isinstance(monster.get("name"), str):
            error(f"{where}: needs a 'name'")
        for key in ("level", "max_hp", "move_speed", "detect_radius", "attack_range",
                    "attack_damage", "attack_cooldown", "respawn_seconds", "xp"):
            need_number(where, monster, key, 0.01 if key != "xp" else 0)
        need_number(where, monster, "defense")
        need_number(where, monster, "evasion", 0.0, 1.0)
        if "frames" in monster and not res_exists(monster["frames"]):
            error(f"{where}: frames {monster['frames']} do not exist")
        if "scale" in monster:
            need_number(where, monster, "scale", 0.5, 4.0)
        boss = monster.get("boss")
        if boss is not None:
            need_number(where + " boss", boss, "enrage_at", 0.05, 0.95)
            need_number(where + " boss", boss, "enrage_speed", 1.0, 3.0)
            need_number(where + " boss", boss, "rarity_rolls", 1, 5)
            roam = boss.get("roam")  # roaming_bosses.gd
            if roam is not None:
                if not (isinstance(roam.get("maps"), list) and roam["maps"]):
                    error(f"{where}: a roaming boss needs a list of 'maps'")
                span = roam.get("wait")  # a field boss: rare, 45 to 120 minutes (2026-12-07)
                if not (isinstance(span, list) and len(span) == 2 and all(is_number(v) for v in span)
                        and 1800 <= span[0] <= span[1] <= 3 * 3600):
                    error(f"{where}: roam 'wait' must be [shortest, longest] seconds, 30 min to 3 h")
            for move, data in boss.get("phase_two", {}).items():  # the boss's second phase
                if move not in ("leap", "lob", "swoop", "beam") or not isinstance(data, dict):
                    error(f"{where}: phase_two '{move}' is not a move a boss can take")
                elif "warning_seconds" not in data and move != "lob":
                    error(f"{where}: phase_two '{move}' needs warning_seconds (a sign before it hits)")
            summon = boss.get("summon", {})
            if summon:
                if summon.get("monster") not in monsters or summon.get("monster") == monster_id:
                    error(f"{where}: boss summons must be another monster")
                need_number(where + " summon", summon, "count", 1, 10)
                need_number(where + " summon", summon, "every", 1.0)
                need_number(where + " summon", summon, "most", summon.get("count", 1), 20)
        if monster.get("temper", "aggressive") not in ("aggressive", "cautious", "skittish"):
            error(f"{where}: temper must be aggressive, cautious or skittish (monster_temper.gd)")
        ranged = monster.get("ranged")
        if ranged is not None:
            keep = need_number(where + " ranged", ranged, "keep_distance", 0)
            need_number(where + " ranged", ranged, "projectile_speed", 50)
            if keep is not None and keep >= monster.get("attack_range", 0):
                error(f"{where}: ranged keep_distance must be less than attack_range")
            hit = ranged.get("on_hit")
            if hit is not None and hit.get("status") not in ("poison", "slow", "stun"):
                error(f"{where}: ranged on_hit status must be poison, slow or stun")
        gold = monster.get("gold")
        if not (isinstance(gold, list) and len(gold) == 2 and all(map(is_number, gold))
                and 0 <= gold[0] <= gold[1]):
            error(f"{where}: 'gold' must be [min, max] with 0 <= min <= max")
        for drop in monster.get("drops", []):
            if drop.get("item") not in items:
                error(f"{where}: drop '{drop.get('item')}' is not an item")
            need_number(f"{where} drop", drop, "chance", 0.0, 1.0)
        tint = monster.get("tint", [1, 1, 1, 1])
        if not (isinstance(tint, list) and len(tint) == 4 and all(map(is_number, tint))):
            error(f"{where}: 'tint' must be four numbers")
        for move, keys in MONSTER_MOVES.items():
            if move in monster:
                for key in keys:
                    need_number(f"{where} {move}", monster[move], key, 0.01)
        if "shell" in monster:
            need_number(f"{where} shell", monster["shell"], "damage_taken", 0.01, 1.0)
        split = monster.get("split")
        if split is not None:
            into = split.get("into")
            if into not in monsters or into == monster_id or "split" in monsters.get(into, {}):
                error(f"{where}: split 'into' must be another monster that does not split")
            need_number(where + " split", split, "count", 1, 6)
        if "hover" in monster:
            need_number(where, monster, "hover", 0, 30)
        if "knockback_resist" in monster:
            need_number(where, monster, "knockback_resist", 0.0, 1.0)


SKILL_TYPES = {
    "spin": ("radius", "damage_multiplier"),
    "strike": ("range", "damage_multiplier"),
    "buff": ("seconds",),
    "slam": ("radius", "damage_multiplier", "stun_seconds"),
    "bolt": ("range", "speed", "damage_multiplier", "blast_radius"),
    "nova": ("radius", "damage_multiplier", "slow_seconds", "slow"),
    "shield": ("seconds", "damage_cut"),
    "meteor": ("range", "radius", "delay", "damage_multiplier", "stun_seconds"),
    "fan": ("arrows", "spread_degrees", "range", "speed", "damage_multiplier"),
    "pierce": ("range", "speed", "damage_multiplier"),
    "rain": ("range", "radius", "waves", "every", "damage_multiplier"),
    "cleave": ("radius", "arc_degrees", "damage_multiplier"),
    "chain": ("range", "jump_range", "jumps", "damage_multiplier"),
}
SKILL_ACTIONS = {"skill", "skill_2", "skill_3", "skill_4", "skill_5"}
# A class's five skill buttons: four basic ones, and one after the job advancement.
BASIC_ACTIONS = ["skill", "skill_2", "skill_3", "skill_4"]
JOB_ACTION = "skill_5"


def check_skills(skills: dict) -> None:
    used_actions = set()
    for skill_id, skill in skills.items():
        where = f"skills.json: '{skill_id}'"
        for key in ("name", "button", "text"):
            if not isinstance(skill.get(key), str):
                error(f"{where}: needs a '{key}'")
        action = skill.get("action")
        if action not in SKILL_ACTIONS:
            error(f"{where}: action '{action}' is not one of {sorted(SKILL_ACTIONS)}")
        elif (skill.get("class"), action) in used_actions:
            error(f"{where}: action '{action}' is used by two {skill.get('class')} skills")
        used_actions.add((skill.get("class"), action))
        if (action == JOB_ACTION) != bool(skill.get("job", False)):
            error(f"{where}: only job skills (\"job\": true) go on '{JOB_ACTION}'")
        if skill.get("type") == "buff" and not any(
            k in skill for k in ("damage_bonus", "crit_bonus")
        ):
            error(f"{where}: a buff needs 'damage_bonus' or 'crit_bonus'")
        for key in ("stamina", "cooldown"):
            need_number(where, skill, key)
        need_number(where, skill, "unlock_level", 1)
        kind = skill.get("type")
        if kind not in SKILL_TYPES:
            error(f"{where}: type '{kind}' is not one of {sorted(SKILL_TYPES)}")
            continue
        for key in SKILL_TYPES[kind]:
            need_number(where, skill, key)


# What stat points and titles may add (player_stats.gd extra_bonus()).
BONUS_KEYS = {"attack", "max_hp", "defense", "crit_chance", "evasion", "max_stamina",
              "skill_damage", "crit_damage",
              "accuracy", "attack_speed"}
# Counters the game adds to (player.gd), plus "kills:<monster id>".
COUNTERS = {"level", "kills", "elite_kills", "gold_earned", "potions_used", "deaths",
            "books_read"}


def check_bonus(where: str, bonus: dict) -> None:
    if not isinstance(bonus, dict):
        error(f"{where}: bonus must be an object")
        return
    for key in bonus:
        if key not in BONUS_KEYS:
            error(f"{where}: '{key}' is not one of {sorted(BONUS_KEYS)}")
        else:
            need_number(where, bonus, key)


def check_progress(character: dict, items: dict, skills: dict, monsters: dict,
                   achievements: dict) -> None:
    """Stat points, skill books, the Rebirth Scroll and the achievements."""
    where = "character.json"
    choices = character.get("auto_potion_choices", [])
    if not (isinstance(choices, list) and 0 in choices
            and all(is_number(c) and 0 <= c < 100 for c in choices)):
        error(f"{where}: 'auto_potion_choices' must be percents below 100, with 0 for off")
    need_number(where, character, "auto_potion_seconds", 0.1)
    for key in ("stat_points_per_level", "stat_reset_gold_per_level", "stat_reset_free_below_level"):
        value = need_number(where, character, key)
        if value is not None and value != int(value):
            error(f"{where}: '{key}' must be a whole number")
    stats = character.get("stats", {})
    if not isinstance(stats, dict) or not stats:
        error(f"{where}: 'stats' must be a non-empty object")
        stats = {}
    for stat_id, rule in stats.items():
        for key in ("short", "text"):
            if not isinstance(rule.get(key), str):
                error(f"{where}: stat '{stat_id}' needs a '{key}'")
        check_bonus(f"{where}: stat '{stat_id}'",
                    {k: v for k, v in rule.items() if k not in ("short", "text")})
    for item_id, item in items.items():
        if item.get("usable") and not any(k in item for k in
                                          ("heal_fraction", "stamina_fraction", "teaches",
                                           "resets_stats")):
            error(f"items.json: '{item_id}' is usable but does nothing")
        if "teaches" in item:
            skill = skills.get(item["teaches"])
            if skill is None:
                error(f"items.json: '{item_id}' teaches unknown skill '{item['teaches']}'")
            elif skill.get("book") != item_id:
                error(f"items.json: '{item_id}' teaches '{item['teaches']}', "
                      "but that skill does not name it as its book")
    for skill_id, skill in skills.items():
        book = skill.get("book")
        if book is not None and items.get(book, {}).get("teaches") != skill_id:
            error(f"skills.json: '{skill_id}' book '{book}' is not an item that teaches it")
    if not isinstance(achievements, dict) or not achievements:
        error("achievements.json: must be a non-empty object")
        return
    for achievement_id, achievement in achievements.items():
        place = f"achievements.json: '{achievement_id}'"
        for key in ("name", "text", "title"):
            if not isinstance(achievement.get(key), str) or not achievement[key]:
                error(f"{place}: needs a '{key}'")
        counter = achievement.get("counter", "")
        if counter.startswith("kills:"):
            if counter[len("kills:"):] not in monsters:
                error(f"{place}: '{counter}' names an unknown monster")
        elif counter not in COUNTERS:
            error(f"{place}: counter '{counter}' is not one of {sorted(COUNTERS)}")
        goal = need_number(place, achievement, "goal", 1)
        if goal is not None and goal != int(goal):
            error(f"{place}: 'goal' must be a whole number")
        check_bonus(place, achievement.get("bonus", {}))


def check_gear(items_data: dict, monsters: dict, elite: dict, classes_data: dict) -> None:
    """Rarities, the random options on dropped gear, and the gear drop tables."""
    rarities = items_data.get("rarities", {})
    if not isinstance(rarities, dict) or not rarities:
        error("items.json: 'rarities' must be a non-empty object")
        rarities = {}
    for rarity_id, rarity in rarities.items():
        where = f"items.json: rarity '{rarity_id}'"
        if not isinstance(rarity.get("name"), str):
            error(f"{where}: needs a 'name'")
        color = rarity.get("color")
        if not (isinstance(color, list) and len(color) == 4 and all(is_number(c) for c in color)):
            error(f"{where}: 'color' must be [r, g, b, a]")
        need_number(where, rarity, "options", 0, len(items_data.get("random_options", {})))
        need_number(where, rarity, "weight", 0.0001)
        need_number(where, rarity, "roll_floor", 0.0, 0.95)
        need_number(where, rarity, "ground_seconds", 10, 600)
    growth = items_data.get("option_growth", {})
    for key in ("whole", "percent"):
        need_number("items.json option_growth", growth, key, 0.0, 1.0)
    window = items_data.get("drop_levels")
    if not (isinstance(window, list) and len(window) == 2 and all(isinstance(v, int) for v in window)
            and window[0] <= 0 <= window[1]):
        error("items.json: 'drop_levels' must be [below, above] whole numbers round 0, such as [-6, 2]")
        window = [-6, 2]
    for stat, span in items_data.get("random_options", {}).items():
        if stat not in BONUS_KEYS:
            error(f"items.json: random option '{stat}' is not one of {sorted(BONUS_KEYS)}")
        if not (isinstance(span, list) and len(span) == 2 and all(is_number(v) for v in span)
                and 0 < span[0] <= span[1]):
            error(f"items.json: random option '{stat}' must be [low, high] with 0 < low <= high")
    gear = {i: item for i, item in items_data.get("items", {}).items() if item.get("slot")}
    for item_id, item in gear.items():
        if not isinstance(item.get("no_drop", False), bool):
            error(f"items.json: '{item_id}' 'no_drop' must be true or false")
    playable = classes_data.get("playable", [])
    for monster_id, monster in monsters.items():
        table = monster.get("gear_drops")
        if table is None:
            continue
        where = f"monsters.json: '{monster_id}' gear_drops"
        need_number(where, table, "chance", 0.0, 1.0)
        for item_id in table.get("items", []):  # an optional hand-picked pool instead of the level's
            if item_id not in gear:
                error(f"{where}: '{item_id}' is not gear")
        level = int(monster.get("level", 1))
        pool = [i for i, item in gear.items() if not item.get("no_drop", False)
                and level + window[0] <= int(item.get("level", 1)) <= level + window[1]]
        for class_id in [] if "items" in table else playable:  # else from its level (item_db.gd drop_pool)
            if not any(class_id in gear[i].get("classes", [class_id]) for i in pool):
                error(f"{where}: no gear of levels {level + window[0]}..{level + window[1]} for {class_id}")
        boss = monster.get("boss", {})
        if "gear_count" in boss:
            need_number(where + " boss", boss, "gear_count", 1, 6)
        if "min_rarity" in boss and boss["min_rarity"] not in rarities:
            error(f"{where}: boss min_rarity '{boss['min_rarity']}' is not a rarity")
    need_number("combat.json elite", elite, "gear_chance", 0.0, 1.0)
    need_number("combat.json elite", elite, "rarity_rolls", 1, 5)
    for item_id, item in items_data.get("items", {}).items():
        if "stamina_fraction" in item:
            need_number(f"items.json: '{item_id}'", item, "stamina_fraction", 0.01, 1.0)
    check_upgrades(items_data)
    check_sets(items_data)


def check_loot(loot: dict, monsters: dict, items_data: dict, classes_data: dict) -> None:
    """loot.json: every monster in exactly one family; drops, gear and the
    signature pieces exist; a unique piece drops from somewhere and nowhere
    else; every family has gear for every playable class."""
    items = items_data.get("items", {})
    rarities = items_data.get("rarities", {})
    seen: dict = {}
    signatures: dict = {}
    for family_id, family in loot.get("families", {}).items():
        where = f"loot.json: family '{family_id}'"
        for monster_id in family.get("monsters", []):
            if monster_id not in monsters:
                error(f"{where}: monster '{monster_id}' is not in monsters.json")
            if monster_id in seen:
                error(f"{where}: '{monster_id}' is also in '{seen[monster_id]}'")
            seen[monster_id] = family_id
        gear = family.get("gear", {})
        need_number(where + " gear", gear, "chance", 0.0, 1.0)
        for item_id in gear.get("items", []):
            if not items.get(item_id, {}).get("slot"):
                error(f"{where}: '{item_id}' is not gear")
            elif items[item_id].get("unique"):
                error(f"{where}: unique '{item_id}' only drops as a signature")
        for class_id in classes_data.get("playable", []):
            if not any(class_id in items.get(i, {}).get("classes", [class_id]) for i in gear.get("items", [])):
                error(f"{where}: no gear for {class_id}")
    for monster_id in monsters:
        if monster_id not in seen:
            error(f"loot.json: monster '{monster_id}' is in no family")
    for monster_id in loot.get("monsters", {}):
        if monster_id not in seen:
            error(f"loot.json: monsters '{monster_id}' is in no family")
    for monster_id, monster in monsters.items():
        where = f"loot.json: '{monster_id}'"
        for drop in monster.get("drops", []):
            if drop.get("item") not in items:
                error(f"{where}: drop '{drop.get('item')}' is not an item")
            need_number(where + " drop", drop, "chance", 0.0, 1.0)
        signature = monster.get("gear_drops", {}).get("signature", {})
        if signature:
            item_id = signature.get("item")
            if not items.get(item_id, {}).get("slot"):
                error(f"{where}: signature '{item_id}' is not gear")
            need_number(where + " signature", signature, "chance", 0.0, 1.0)
            need_number(where + " signature", signature, "elite_chance", 0.0, 1.0)
            if signature.get("min_rarity", "common") not in rarities:
                error(f"{where}: signature min_rarity '{signature.get('min_rarity')}' is not a rarity")
            signatures.setdefault(item_id, []).append(monster_id)
    for item_id, item in items.items():
        if item.get("unique") and item_id not in signatures:
            error(f"items.json: unique '{item_id}' drops from no monster (loot.json signature)")


def check_sets(items_data: dict) -> None:
    """Look-alike gear ("look") and sets ("set", with bonuses by pieces worn)."""
    items = items_data.get("items", {})
    sets = items_data.get("sets", {})
    for item_id, item in items.items():
        where = f"items.json: '{item_id}'"
        if "look" in item:
            base = items.get(item["look"], {})
            if not base.get("slot") or base.get("slot") != item.get("slot") or "look" in base:
                error(f"{where}: look '{item['look']}' must be plain gear of the same slot")
        if "set" in item and item["set"] not in sets:
            error(f"{where}: set '{item['set']}' is not in 'sets'")
    for set_id, set_data in sets.items():
        where = f"items.json: set '{set_id}'"
        size = sum(1 for item in items.values() if item.get("set") == set_id)
        if not isinstance(set_data.get("name"), str):
            error(f"{where}: needs a 'name'")
        for needed, bonus in set_data.get("bonuses", {}).items():
            if not needed.isdigit() or not 2 <= int(needed) <= size:
                error(f"{where}: bonus key '{needed}' must be a piece count from 2 to {size}")
            check_bonus(f"{where} bonus {needed}", bonus)


def check_upgrades(items_data: dict) -> None:
    """M5 upgrades for gold: the cost, the chance of each +, the bonus a miss
    adds, the stones that add more, and what each + adds."""
    upgrades = items_data.get("upgrades", {})
    where = "items.json upgrades"
    max_plus = need_number(where, upgrades, "max_plus", 1, 99)
    items = items_data.get("items", {})
    gold = upgrades.get("gold", {})
    need_number(where + " gold", gold, "base", 1, 100000)
    need_number(where + " gold", gold, "growth", 1.0, 3.0)
    need_number(where + " gold", gold, "per_item_level", 0.0, 5.0)
    chances = upgrades.get("chances")
    if not (isinstance(chances, list) and len(chances) == max_plus
            and all(is_number(c) and 0.01 <= c <= 1.0 for c in chances)):
        error(f"{where}: 'chances' must list {max_plus} chances from 0.01 to 1, one for each +")
    elif any(later > earlier for earlier, later in zip(chances, chances[1:], strict=False)):
        error(f"{where}: 'chances' must not grow with the +")
    need_number(where, upgrades, "miss_bonus", 0.0, 1.0)
    need_number(where, upgrades, "stone_bonus", 0.0, 1.0)
    need_number(where, upgrades, "per_plus_growth", 0.0, 1.0)
    last = 0
    for rule in upgrades.get("stones", []):
        up_to = need_number(where + " stones", rule, "up_to", last + 1, max_plus)
        last = up_to if up_to is not None else last
        if not items.get(rule.get("stone"), {}).get("upgrade_stone"):
            error(f"{where}: stone '{rule.get('stone')}' is not an item with \"upgrade_stone\"")
    if max_plus is not None and last != max_plus:
        error(f"{where}: the last stone rule must reach max_plus ({max_plus})")
    for slot, bonus in upgrades.get("per_plus", {}).items():
        if slot not in items_data.get("gear_slots", []):
            error(f"{where}: per_plus slot '{slot}' is not a gear slot")
        check_bonus(f"{where} per_plus '{slot}'", bonus)


OBJECT_TYPES = {"tree", "rock", "monster", "portal", "npc", "torch", "glowcap", "decor", "chest", "house",
                "shrine", "prop"}
GLOW_COLORS = {"cyan", "teal", "violet"}
DECOR_KINDS = {"reeds", "cattails", "lily", "flowers", "pebbles", "log", "mushrooms", "bones",
               "crystals", "rubble", "pillar"}  # decor.gd
CLIFF_STYLES = {"rock", "wall", "ice"}  # cliff.gd
WATER_STYLES = {"water", "chasm", "frozen"}  # water.gd ("frozen" is walked on)
CLIFF_HEIGHT = 56  # cliff.gd HEIGHT: the rock face below a cliff's top
SHRINE_GIFTS = {"heal", "power"}  # shrine.gd
# A monster's extra moves (slime.gd) and the numbers each needs.
MONSTER_MOVES = {
    "charge": ("range", "min_range", "warning_seconds", "speed", "distance", "damage_multiplier", "cooldown"),
    "blink": ("when_closer", "distance", "cooldown"),
    "burrow": ("cooldown", "seconds", "speed", "radius", "warning_seconds", "damage_multiplier"),
    "special": ("every", "radius", "warning_seconds", "damage_multiplier"),
    # monster_moves.gd: the open world's moves.
    "shell": ("range", "seconds", "damage_taken", "cooldown", "radius", "warning_seconds",
              "damage_multiplier"),
    "leap": ("range", "min_range", "warning_seconds", "air_seconds", "height", "radius",
             "damage_multiplier", "cooldown"),
    "roll": ("range", "seconds", "speed", "damage_multiplier", "damage_taken", "cooldown"),
    "lob": ("range", "min_range", "flight_seconds", "radius", "damage_multiplier", "cooldown"),
    "swoop": ("range", "height", "rise_seconds", "glide_speed", "glide_seconds", "warning_seconds",
              "radius", "damage_multiplier", "cooldown"),
    "ambush": ("wake_range", "radius", "warning_seconds", "damage_multiplier"),
    "beam": ("range", "length", "width", "warning_seconds", "damage_multiplier", "cooldown"),
}
SERVICES = {"shop", "heal", "storage", "teleport", "quests", "wish"}
RARITIES = {"common", "uncommon", "rare", "epic"}


QUEST_GOALS = {"talk", "kill", "collect", "visit", "clear", "level", "do"}
## What a "do" goal may count: the hero's own counters (player_base.gd _count).
DO_COUNTERS = {"chests", "shrines", "upgrades", "wishes", "equips", "books_read", "potions_used",
               "skills_used", "gold_earned", "kills", "elite_kills"}
## A quest's monster may be at most this many levels above the quest's level.
QUEST_MONSTER_LEVELS_ABOVE = 5


def check_quests(quests: dict, npcs: dict, items_data: dict, monsters: dict, maps_data: dict,
                 classes_data: dict) -> None:
    """quests.json: givers, goals and rewards, and that the whole adventure can
    be played from level 1, by every class, without the admin panel: each quest
    opens after one that exists, the people are in maps the hero can walk to,
    the monsters live somewhere (or the quest brings them) and are not far above
    its level, what it collects can be found, and its rewards suit every class."""
    items = items_data.get("items", {})
    maps = maps_data.get("maps", {})
    reachable = maps_reachable(maps, maps_data.get("start", "field"))
    npc_maps: dict = {}
    lives_in: dict = {}
    for map_id, place in maps.items():
        for monster_id in place.get("monsters", []):
            lives_in.setdefault(monster_id, set()).add(map_id)
        for entry in place.get("objects", []):
            if entry.get("type") == "npc":
                npc_maps.setdefault(entry.get("id"), map_id)
            elif entry.get("type") == "monster":
                lives_in.setdefault(entry.get("id"), set()).add(map_id)
    for monster_id, monster in monsters.items():  # roaming bosses live in their own land
        for map_id in monster.get("boss", {}).get("roam", {}).get("maps", []):
            lives_in.setdefault(monster_id, set()).add(map_id)
    dropped = {drop.get("item") for monster_id, monster in monsters.items()
               if lives_in.get(monster_id) for drop in monster.get("drops", [])}
    sold = {item_id for npc in npcs.values() for item_id in npc.get("shop", [])}

    def placed(where: str, role: str, npc_id) -> None:
        if npc_id not in npcs:
            error(f"{where}: {role} '{npc_id}' is not in npcs.json")
        elif npc_maps.get(npc_id) not in reachable:
            error(f"{where}: {role} '{npc_id}' stands in no map the hero can walk to")

    def near_level(where: str, monster_id: str, level: int) -> None:
        if monster_id not in monsters:
            error(f"{where}: unknown monster '{monster_id}'")
        elif int(monsters[monster_id].get("level", 1)) > level + QUEST_MONSTER_LEVELS_ABOVE:
            error(f"{where}: '{monster_id}' is far above the quest's level {level}")

    chapter_seen = 0
    for quest_id, quest in quests.items():
        where = f"quests.json: '{quest_id}'"
        for key in ("name", "text", "done_text"):
            if not isinstance(quest.get(key), str) or not quest[key]:
                error(f"{where}: needs a '{key}'")
        placed(where, "giver", quest.get("giver"))
        if "turn_in" in quest:
            placed(where, "turn_in", quest["turn_in"])
        need_number(where, quest, "level", 1, 999)
        level = int(quest.get("level", 1)) if is_number(quest.get("level")) else 1
        if "chapter" in quest:
            need_number(where, quest, "chapter", 1, 99)
            if is_number(quest["chapter"]):
                if quest["chapter"] < chapter_seen:
                    error(f"{where}: chapter {quest['chapter']} comes after chapter {chapter_seen}"
                          " (keep the adventure in order)")
                chapter_seen = max(chapter_seen, int(quest["chapter"]))
            if quest.get("daily", False):
                error(f"{where}: a daily quest is a side quest, without a chapter")
        if "after" in quest:
            earlier = quest["after"]
            if not isinstance(earlier, str) or earlier not in quests:
                error(f"{where}: comes after unknown quest '{earlier}'")
            else:
                if int(quests[earlier].get("level", 1)) > level:
                    error(f"{where}: opens at level {level}, before '{earlier}' (level"
                          f" {quests[earlier].get('level')}) that it waits for")
                seen = {quest_id}
                while earlier in quests and earlier not in seen:
                    seen.add(earlier)
                    earlier = quests[earlier].get("after")
                if earlier in seen:
                    error(f"{where}: its 'after' quests go round in a circle")
        goal = quest.get("goal", {})
        kind = goal.get("type")
        if kind not in QUEST_GOALS:
            error(f"{where}: goal type must be one of {sorted(QUEST_GOALS)}")
        if kind in ("kill", "collect", "clear", "do"):
            need_number(where + " goal", goal, "count", 1)
        if kind == "kill":
            if not isinstance(goal.get("elite", False), bool):
                error(f"{where}: goal 'elite' must be true or false")
            if goal.get("monster") != "any":
                near_level(where, goal.get("monster"), level)
                if goal.get("monster") in monsters and not (
                        lives_in.get(goal["monster"], set()) & reachable or "spawn" in quest):
                    error(f"{where}: '{goal['monster']}' lives in no map the hero can reach")
        elif kind == "collect":
            item_id = goal.get("item")
            if item_id not in items:
                error(f"{where}: collects unknown item '{item_id}'")
            elif not (item_id in dropped or item_id in sold or quest.get("drops")):
                error(f"{where}: '{item_id}' cannot be found (no monster drops it, no shop sells it)")
        elif kind == "talk":
            placed(where, "goal npc", goal.get("npc"))
        elif kind in ("visit", "clear"):
            if goal.get("map") not in maps:
                error(f"{where}: goes to unknown map '{goal.get('map')}'")
            elif goal["map"] not in reachable:
                error(f"{where}: map '{goal['map']}' cannot be reached")
            elif kind == "clear" and "dungeon" not in maps[goal["map"]]:
                error(f"{where}: '{goal['map']}' is not a dungeon or arena to clear")
        elif kind == "level":
            need_number(where + " goal", goal, "count", 2, 999)
        elif kind == "do" and goal.get("counter") not in DO_COUNTERS:
            error(f"{where}: 'do' counts one of {sorted(DO_COUNTERS)}")
        for drop in quest.get("drops", []):
            if kind != "collect":
                error(f"{where}: 'drops' are only for a collect goal")
            near_level(where + " drops", drop.get("monster"), level)
            need_number(where + " drops", drop, "chance", 0.01, 1.0)
        if "spawn" in quest:
            spawn = quest["spawn"]
            if spawn.get("map") not in maps or maps[spawn["map"]].get("safe", False):
                error(f"{where}: spawn map '{spawn.get('map')}' must be a hunting map")
            elif spawn["map"] not in reachable:
                error(f"{where}: spawn map '{spawn['map']}' cannot be reached")
            near_level(where + " spawn", spawn.get("monster"), level)
            if kind == "kill" and spawn.get("monster") != goal.get("monster"):
                error(f"{where}: it spawns '{spawn.get('monster')}' but asks for '{goal.get('monster')}'")
            if "at" in spawn and not (isinstance(spawn["at"], list) and len(spawn["at"]) == 2
                                      and all(is_number(v) for v in spawn["at"])):
                error(f"{where}: spawn 'at' must be [x, y]")
        check_quest_reward(where, quest.get("reward", {}), items_data, classes_data)


def maps_reachable(maps: dict, start: str) -> set:
    """The maps the hero can walk to from the first map (exits and portals)."""
    seen, queue = {start}, [start]
    while queue:
        for entry in maps.get(queue.pop(), {}).get("objects", []):
            target = entry.get("to")
            if entry.get("type") in ("exit", "portal") and target in maps and target not in seen:
                seen.add(target)
                queue.append(target)
    return seen


def check_quest_reward(where: str, reward: dict, items_data: dict, classes_data: dict) -> None:
    """A reward is the same for every class: items any class can use, and
    "gear" rolled for the hero's class, which must exist for every class."""
    items = items_data.get("items", {})
    where += " reward"
    if not isinstance(reward.get("advance", False), bool):
        error(f"{where}: 'advance' must be true or false")
    for key in ("xp", "gold"):
        if key in reward:
            need_number(where, reward, key, 0)
    for entry in reward.get("items", []):
        if entry.get("id") not in items:
            error(f"{where}: unknown item '{entry.get('id')}'")
        elif items[entry["id"]].get("classes"):
            error(f"{where}: '{entry['id']}' is not for every class (give 'gear' instead)")
        need_number(where, entry, "count", 1)
    spec = reward.get("gear")
    if spec is None:
        return
    need_number(where + " gear", spec, "level", 1, 99)
    if spec.get("rarity", "common") not in items_data.get("rarities", {}):
        error(f"{where}: gear rarity '{spec.get('rarity')}' is not a rarity")
    slot = spec.get("slot")
    if slot is not None and slot not in items_data.get("gear_slots", []):
        error(f"{where}: gear slot '{slot}' is not a gear slot")
    window = items_data.get("drop_levels", [-6, 2])
    level = int(spec.get("level", 1)) if is_number(spec.get("level")) else 1
    pool = [item for item in items.values() if item.get("slot") and not item.get("no_drop", False)
            and level + window[0] <= int(item.get("level", 1)) <= level + window[1]
            and (slot is None or item["slot"] == slot)]
    for class_id in classes_data.get("classes", {}):
        if not any(class_id in item.get("classes", [class_id]) for item in pool):
            error(f"{where}: no gear of level {level} for {class_id}")


def check_npcs(npcs: dict, items: dict) -> None:
    """npcs.json: names, looks with art, services, and what shops sell."""
    for npc_id, npc in npcs.items():
        where = f"npcs.json: '{npc_id}'"
        for key in ("name", "title", "greeting"):
            if not isinstance(npc.get(key), str) or not npc[key]:
                error(f"{where}: needs a '{key}'")
        if "wish" in npc.get("services", []):  # a wishing fountain: the prop is its picture
            check_wish(where, npc.get("wish"), items)
        elif not res_exists(f"res://assets/characters/npcs/{npc.get('look')}.png"):
            error(f"{where}: look '{npc.get('look')}' has no picture")
        chatter = npc.get("chatter", [])
        if not (isinstance(chatter, list) and all(isinstance(line, str) and 0 < len(line) <= 48 for line in chatter)):
            error(f"{where}: 'chatter' must be a list of short lines (48 letters at most)")
        for service in npc.get("services", []):
            if service not in SERVICES:
                error(f"{where}: service '{service}' is not one of {sorted(SERVICES)}")
        if "shop" in npc.get("services", []) and not npc.get("shop"):
            error(f"{where}: a shop needs a 'shop' list")
        for item_id in npc.get("shop", []):
            if item_id not in items or items[item_id].get("price", 0) <= 0:
                error(f"{where}: sells '{item_id}', which is not an item with a price")


def check_events(events: dict) -> None:
    """events.json (O19): when random events come, and each event's numbers."""
    for key in ("first", "wait"):
        span = events.get(key)
        if not (isinstance(span, list) and len(span) == 2 and all(is_number(v) and v > 0 for v in span)
                and span[0] <= span[1]):
            error(f"events.json: '{key}' must be [shortest, longest] seconds")
    needs = {"treasure": ("weight", "seconds", "gear_chance"),
             "swarm": ("weight", "seconds", "count", "xp_bonus", "gold_per_level"),
             "lucky": ("weight", "seconds", "gold")}
    found = events.get("events", {})
    if set(found) != set(needs):
        error(f"events.json: 'events' must be {sorted(needs)}")
    for event, keys in needs.items():
        for key in keys:
            need_number(f"events.json {event}", found.get(event, {}), key, 0.0)
    if found.get("lucky", {}).get("min_rarity") not in RARITIES:
        error("events.json lucky: 'min_rarity' must be a rarity")


def check_wish(where: str, wish, items: dict) -> None:
    """A wishing fountain (O18): what a wish costs and the prizes, by weight."""
    if not isinstance(wish, dict):
        error(f"{where}: a wishing fountain needs a 'wish'")
        return
    for key in ("cost", "level"):
        if not (isinstance(wish.get(key), int) and wish[key] > 0):
            error(f"{where}: wish '{key}' must be a whole number above 0")
    prizes = wish.get("prizes")
    if not (isinstance(prizes, list) and prizes):
        error(f"{where}: wish needs 'prizes'")
        return
    for i, prize in enumerate(prizes):
        at = f"{where} prize {i + 1}"
        if not (is_number(prize.get("weight")) and prize["weight"] > 0):
            error(f"{at}: needs a 'weight' above 0")
        kinds = [k for k in ("item", "gear", "gold") if k in prize]
        if len(kinds) != 1:
            error(f"{at}: needs exactly one of 'item', 'gear' or 'gold'")
        elif kinds[0] == "item" and (prize["item"] not in items or items[prize["item"]].get("slot", "")):
            error(f"{at}: '{prize['item']}' is not an item that stacks")
        elif kinds[0] == "gear" and prize["gear"] not in RARITIES:
            error(f"{at}: gear rarity '{prize['gear']}' is not one of {sorted(RARITIES)}")
        elif kinds[0] == "gold" and not (isinstance(prize["gold"], int) and prize["gold"] > 0):
            error(f"{at}: 'gold' must be how many times the cost")
    if not isinstance(prizes[0].get("item"), str):
        error(f"{where}: the first prize must be an item (given when no gear fits)")


def check_maps(maps_data: dict, monsters: dict, npcs: dict) -> None:
    """maps.json: ground rows, spawns, and objects; portals lead to a real spawn."""
    maps = maps_data.get("maps", {})
    for map_id, data in maps.items():
        for monster_id in data.get("monsters", []):
            if monster_id not in monsters:
                error(f"maps.json: '{map_id}' lists unknown monster '{monster_id}'")
    for key in ("start", "town"):
        if maps_data.get(key) not in maps:
            error(f"maps.json: '{key}' must name a map")
    tile = need_number("maps.json", maps_data, "tile_size", 16) or 128
    kinds = maps_data.get("tile_kinds", [])
    legend = maps_data.get("legend", {})
    for letter, kind in legend.items():
        if len(letter) != 1 or kind not in kinds:
            error(f"maps.json: legend '{letter}' -> '{kind}' is not one letter and a tile kind")
    for map_id, data in maps.items():
        where = f"maps.json: map '{map_id}'"
        if not isinstance(data.get("name"), str):
            error(f"{where}: needs a 'name'")
        need_number(where, data, "teleport_price", 0)
        stage = data.get("stage")
        if stage is not None:  # the role of a region's stage I, II or III (U10)
            if not isinstance(stage, dict) or set(stage) - {"note", "elite", "gear"}:
                error(f"{where}: 'stage' takes note, elite and gear")
            else:
                note = stage.get("note", "")
                if not isinstance(note, str) or not 0 < len(note) <= 32:
                    error(f"{where}: stage note must be 1-32 letters (it goes on the map banner)")
                for key in ("elite", "gear"):
                    value = stage.get(key, 1.0)
                    if not (isinstance(value, (int, float)) and 0.0 <= value <= 3.0):
                        error(f"{where}: stage '{key}' must be a multiplier from 0 to 3")
        life = data.get("life")
        if life is not None:  # birds, butterflies, flocks and cloud shadows (ambient_life.gd)
            if not isinstance(life, dict) or set(life) - {"birds", "bird", "butterflies", "flocks", "clouds"}:
                error(f"{where}: 'life' takes birds, bird, butterflies, flocks and clouds")
            else:
                for key in ("birds", "butterflies", "clouds"):
                    if not (isinstance(life.get(key, 0), int) and 0 <= life.get(key, 0) <= 20):
                        error(f"{where}: life '{key}' must be a whole number from 0 to 20")
                if "bird" in life and not res_exists(f"res://assets/environment/critters/bird_{life['bird']}.png"):
                    error(f"{where}: life bird '{life['bird']}' has no drawing")
                if life.get("birds", 0) and "bird" not in life:
                    error(f"{where}: life with birds needs a 'bird' kind")
        if "ambience" in data and not res_exists(f"res://assets/audio/{data['ambience']}.wav"):
            error(f"{where}: ambience '{data['ambience']}' has no sound file")
        if "music" in data and not res_exists(f"res://assets/audio/{data['music']}.wav"):
            error(f"{where}: music '{data['music']}' has no file in assets/audio")
        if not isinstance(data.get("indoor", False), bool):
            error(f"{where}: 'indoor' must be true or false")
        shade = data.get("shade", [1, 1, 1])
        if not (isinstance(shade, list) and len(shade) == 3 and all(is_number(v) and 0.2 <= v <= 1.0
                                                                     for v in shade)):
            error(f"{where}: 'shade' must be three numbers from 0.2 to 1")
        for drift in ("fireflies", "leaves", "pollen", "dust"):  # game_map.gd
            if drift in data:
                need_number(where, data, drift, 0, 200)
        if "ground" in data:
            rows = data["ground"]
            if not rows or any(len(row) != len(rows[0]) for row in rows):
                error(f"{where}: ground rows must all be the same length")
                continue
            for row in rows:
                for letter in row:
                    if letter not in legend:
                        error(f"{where}: ground letter '{letter}' is not in the legend")
            size = (len(rows[0]) * tile, len(rows) * tile)
        elif "scene" in data:
            if not res_exists(data["scene"]):
                error(f"{where}: scene {data['scene']} does not exist")
            size = tuple(data.get("size", (0, 0)))
        else:
            error(f"{where}: needs 'ground' rows or a 'scene'")
            continue

        def inside(point, what):
            if not (isinstance(point, list) and len(point) == 2 and all(is_number(v) for v in point)
                    and 0 <= point[0] <= size[0] and 0 <= point[1] <= size[1]):
                error(f"{where}: {what} {point} is not a point on the map")
                return False
            return True

        invasion = data.get("invasion")
        if invasion is not None:
            if invasion.get("monster") not in monsters:
                error(f"{where}: invasion monster '{invasion.get('monster')}' is unknown")
            need_number(where + " invasion", invasion, "count", 1, 30)
            every = need_number(where + " invasion", invasion, "every_minutes", 2, 60)
            need_number(where + " invasion", invasion, "lasts_minutes", 1, (every or 60) - 1)
            area = invasion.get("area", [])
            if not (len(area) == 4 and inside(area[:2], "invasion area corner")
                    and inside(area[2:], "invasion area corner") and area[0] < area[2]
                    and area[1] < area[3]):
                error(f"{where}: invasion area must be [left, top, right, bottom] on the map")
        dungeon = data.get("dungeon")
        if dungeon is not None:
            need_number(where + " dungeon", dungeon, "entries_per_day", 1, 50)
            area = dungeon.get("area", [])
            if not (len(area) == 4 and inside(area[:2], "dungeon area corner")
                    and inside(area[2:], "dungeon area corner")):
                error(f"{where}: dungeon area must be [left, top, right, bottom] on the map")
            if not dungeon.get("waves"):
                error(f"{where}: a dungeon needs waves")
            for wave in dungeon.get("waves", []):
                for group in wave:
                    if group.get("monster") not in monsters:
                        error(f"{where}: dungeon wave monster '{group.get('monster')}' is unknown")
                    need_number(where + " wave", group, "count", 1, 30)
            if dungeon.get("boss") not in monsters:
                error(f"{where}: dungeon boss '{dungeon.get('boss')}' is unknown")
            exit_portal = dungeon.get("exit", {})
            if exit_portal.get("to") not in maps:
                error(f"{where}: dungeon exit leads to unknown map '{exit_portal.get('to')}'")
            inside(exit_portal.get("pos"), "dungeon exit")
        spawns = data.get("spawns", {})
        if "default" not in spawns:
            error(f"{where}: needs a 'default' spawn")
        for key, folder in (("tree_style", "trees"), ("rock_style", "rocks")):  # game_map.gd
            for style in data.get(key, []):
                if not res_exists(f"res://assets/environment/{folder}/{style}_0.png"):
                    error(f"{where}: {key} '{style}' has no drawing")
        street_top = data.get("street_top")  # a town's street: nothing may stand above it
        if street_top is not None:
            if not (is_number(street_top) and 80 <= street_top <= 600):
                error(f"{where}: 'street_top' must be a number from 80 to 600")
                street_top = None
        if not isinstance(data.get("no_teleport", False), bool):
            error(f"{where}: 'no_teleport' must be true or false")
        for thing in data.get("objects", []):
            if thing.get("type") == "house":
                look = thing.get("look")
                if not (isinstance(look, str) and res_exists(f"res://assets/environment/houses/{look}.png")):
                    error(f"{where}: house look '{look}' has no drawing")
            elif thing.get("type") == "prop":
                look = thing.get("look")
                if not (isinstance(look, str) and res_exists(f"res://assets/environment/props/{look}.png")):
                    error(f"{where}: prop look '{look}' has no drawing")
                if "npc" in thing and "wish" not in npcs.get(thing["npc"], {}).get("services", []):
                    error(f"{where}: prop npc '{thing['npc']}' is not a wishing fountain in npcs.json")
                block = thing.get("block", [0, 0])
                if not (isinstance(block, list) and len(block) == 2 and all(is_number(v) and v >= 0 for v in block)):
                    error(f"{where}: prop 'block' must be [width, height]")
                    continue
                px, py = thing["pos"]
                box = (px - block[0] / 2, py - block[1], px + block[0] / 2, py)
                for other in data.get("objects", []):  # nothing to meet or use stands in a stall
                    if other.get("type") in ("npc", "portal", "chest", "shrine", "monster"):
                        ox, oy = other["pos"]
                        if box[0] - 30 < ox < box[2] + 30 and box[1] - 10 < oy < box[3] + 30:
                            error(f"{where}: {other.get('type')} at {other['pos']} is in the {look}")
                for spawn_name, point in data.get("spawns", {}).items():
                    if box[0] - 30 < point[0] < box[2] + 30 and box[1] - 10 < point[1] < box[3] + 30:
                        error(f"{where}: spawn '{spawn_name}' is in the {look}")
            elif (street_top is not None and thing.get("type") in ("npc", "portal", "monster", "chest", "shrine")
                  and isinstance(thing.get("pos"), list) and thing["pos"][1] <= street_top + 20):
                error(f"{where}: {thing.get('type')} at {thing.get('pos')} is above the street")
        if street_top is not None:
            for spawn_name, point in data.get("spawns", {}).items():
                if isinstance(point, list) and len(point) == 2 and point[1] <= street_top + 40:
                    error(f"{where}: spawn '{spawn_name}' is above the street")
        boss_spots = data.get("boss_spots", [])
        if not isinstance(boss_spots, list):
            error(f"{where}: 'boss_spots' must be a list of [x, y]")
            boss_spots = []
        # A roaming boss appears at one of these: the same rules as for a spawn.
        spawns = {**spawns, **{f"boss spot {i + 1}": point for i, point in enumerate(boss_spots)}}
        for spawn_name, point in spawns.items():
            inside(point, f"spawn '{spawn_name}'")
        waters = [w for w in data.get("objects", []) if w.get("type") == "water"
                  and w.get("style") != "frozen"]
        cliffs = [cliff_block(c["points"]) for c in data.get("objects", [])
                  if c.get("type") == "cliff" and len(c.get("points", [])) >= 3]
        for spawn_name, point in spawns.items():
            if isinstance(point, list) and len(point) == 2 and any(in_polygon(point, c) for c in cliffs):
                error(f"{where}: spawn '{spawn_name}' is in a cliff")
        for thing in data.get("objects", []):
            kind = thing.get("type")
            if kind == "exit":
                check_exit(where, map_id, thing, size, maps, spawns)
                continue
            if kind == "water":
                check_water(where, thing, inside, spawns)
                continue
            if kind == "icefall":
                area = thing.get("area", [])
                if not (isinstance(area, list) and len(area) == 4 and inside(area[:2], "icefall corner")
                        and inside([area[0] + area[2], area[1] + area[3]], "icefall corner")):
                    error(f"{where}: an icefall 'area' must be [x, y, width, height] on the map")
                need_number(f"{where} icefall", thing, "every", 0.5, 30)
                need_number(f"{where} icefall", thing, "damage", 1, 9999)
                continue
            if kind == "cliff":
                top = thing.get("points", [])
                if not (isinstance(top, list) and len(top) >= 3
                        and all(inside(point, "cliff point") for point in top)):
                    error(f"{where}: a cliff needs at least three 'points' on the map")
                if thing.get("style", "rock") not in CLIFF_STYLES:
                    error(f"{where}: cliff style must be one of {sorted(CLIFF_STYLES)}")
                continue
            if kind not in OBJECT_TYPES:
                error(f"{where}: object type '{kind}' is not one of {sorted(OBJECT_TYPES)}")
                continue
            if not inside(thing.get("pos"), kind):
                continue
            if "tint" in thing and not (isinstance(thing["tint"], list) and len(thing["tint"]) == 4
                                        and all(map(is_number, thing["tint"]))):
                error(f"{where}: {kind} 'tint' must be four numbers")
            if "scale" in thing:
                need_number(f"{where} {kind}", thing, "scale", 0.5, 2.5)
            if kind != "decor" and any(is_wet(thing["pos"], w) for w in waters):
                error(f"{where}: {kind} at {thing['pos']} is in the water")
            if any(in_polygon(thing["pos"], c) for c in cliffs):
                error(f"{where}: {kind} at {thing['pos']} is in a cliff")
            if kind == "glowcap" and thing.get("color") not in GLOW_COLORS:
                error(f"{where}: glowcap color must be one of {sorted(GLOW_COLORS)}")
            if kind == "decor" and thing.get("kind") not in DECOR_KINDS:
                error(f"{where}: decor kind must be one of {sorted(DECOR_KINDS)}")
            if kind == "chest":
                need_number(f"{where} chest", thing, "level", 1, 999)
            if kind == "shrine" and thing.get("gift", "heal") not in SHRINE_GIFTS:
                error(f"{where}: shrine gift must be one of {sorted(SHRINE_GIFTS)}")
            if kind == "npc" and thing.get("id") not in npcs:
                error(f"{where}: npc '{thing.get('id')}' is not in npcs.json")
            if kind == "monster" and thing.get("id") not in monsters:
                error(f"{where}: monster '{thing.get('id')}' is not in monsters.json")
            if kind == "portal":
                target = maps.get(thing.get("to"), {})
                if not target:
                    error(f"{where}: portal to unknown map '{thing.get('to')}'")
                elif thing.get("spawn", "default") not in target.get("spawns", {}):
                    error(f"{where}: portal to '{thing['to']}' names no spawn there")
                for spawn_name, point in spawns.items():
                    if isinstance(point, list) and len(point) == 2 and all(
                            is_number(v) for v in point) and math.dist(point, thing["pos"]) < 80:
                        error(f"{where}: spawn '{spawn_name}' is too close to a portal")


    for monster_id, monster in monsters.items():
        roam = monster.get("boss", {}).get("roam")
        if not roam:
            continue
        for map_id in roam.get("maps", []):
            if map_id not in maps:
                error(f"monsters.json: '{monster_id}' roams to unknown map '{map_id}'")
            elif not maps[map_id].get("boss_spots"):
                error(f"maps.json: '{map_id}' needs 'boss_spots' for the roaming '{monster_id}'")
        for map_id, data in maps.items():
            if any(o.get("type") == "monster" and o.get("id") == monster_id for o in data.get("objects", [])):
                error(f"maps.json: '{map_id}' places the roaming boss '{monster_id}' (it comes by itself)")


def check_water(where: str, water: dict, inside, spawns: dict) -> None:
    """A lake or river (water.gd): a shore of points on the map, islands in it,
    bridges as [x, y, width, height] boxes with both ends on dry land (or an
    island), and no spawn in the water."""
    points = water.get("points", [])
    if water.get("style", "water") not in WATER_STYLES:
        error(f"{where}: water style must be one of {sorted(WATER_STYLES)}")
    if not (isinstance(points, list) and len(points) >= 3):
        error(f"{where}: water needs at least three shore 'points'")
        return
    if not all(inside(point, "water point") for point in points):
        return
    islands = []
    for island in water.get("islands", []):
        if not (isinstance(island, list) and len(island) >= 3
                and all(inside(point, "island point") for point in island)):
            error(f"{where}: an island needs at least three points on the map")
            continue
        if not all(in_polygon(point, points) for point in island):
            error(f"{where}: an island must be in its water")
        islands.append(island)

    def wet(point, bridges=()):
        if any(b[0] <= point[0] <= b[0] + b[2] and b[1] <= point[1] <= b[1] + b[3] for b in bridges):
            return False
        return in_polygon(point, points) and not any(in_polygon(point, i) for i in islands)

    bridges, reached = [], []
    for box in water.get("bridges", []):
        if not (isinstance(box, list) and len(box) == 4 and all(is_number(v) for v in box)
                and box[2] >= 64 and box[3] >= 64 and inside(box[:2], "bridge corner")
                and inside([box[0] + box[2], box[1] + box[3]], "bridge corner")):
            error(f"{where}: a bridge must be [x, y, width, height] on the map, 64 or more wide")
            continue
        x, y, w, h = box
        ends = ([(x + 4, y + h / 2), (x + w - 4, y + h / 2)] if w >= h
                else [(x + w / 2, y + 4), (x + w / 2, y + h - 4)])
        if any(wet(end) for end in ends):
            error(f"{where}: bridge {box} must reach dry land at both ends")
        bridges.append(box)
        for island in islands:
            if any(in_polygon(end, island) for end in ends):
                reached.append(island)
    if any(island not in reached for island in islands):
        error(f"{where}: each island needs a bridge to it (else it is a hole in the water)")
    for spawn_name, point in spawns.items():
        if (isinstance(point, list) and len(point) == 2 and all(is_number(v) for v in point)
                and wet(point, bridges) and water.get("style") != "frozen"):
            error(f"{where}: spawn '{spawn_name}' is in the water")


def cliff_block(top: list) -> list:
    """Roughly the ground a cliff stands on (cliff.gd block): its top, stretched
    down by the rock face (the top's outline, with its lowest points moved down)."""
    middle = sum(p[1] for p in top) / len(top)
    return [[x, y + CLIFF_HEIGHT if y >= middle else y] for x, y in top]


def is_wet(point, water: dict) -> bool:
    """Is a point in this water: not on one of its bridges or islands?"""
    for box in water.get("bridges", []):
        if box[0] <= point[0] <= box[0] + box[2] and box[1] <= point[1] <= box[1] + box[3]:
            return False
    if any(in_polygon(point, island) for island in water.get("islands", [])):
        return False
    return in_polygon(point, water.get("points", []))


def in_polygon(point, polygon) -> bool:
    """Is a point inside a shape (even-odd rule)?"""
    x, y = point
    inside_ = False
    for (x1, y1), (x2, y2) in zip(polygon, polygon[1:] + polygon[:1]):
        if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
            inside_ = not inside_
    return inside_


EXIT_SIDES = {"north", "south", "east", "west"}
EXIT_DEPTH = 64  # client/scripts/maps/edge_exit.gd DEPTH
EXIT_WALLS = (24, 80, 24, 20)  # edge_exit.gd WALLS: left, top, right, bottom


def check_exit(where: str, map_id: str, exit_: dict, size: tuple, maps: dict, spawns: dict) -> None:
    """A road at a map's edge into the next map (edge_exit.gd): a side, a span
    along that edge, a map and spawn to arrive at, and no spawn inside it (the
    hero would be sent straight back)."""
    side, span = exit_.get("side"), exit_.get("span")
    if side not in EXIT_SIDES:
        error(f"{where}: exit side must be one of {sorted(EXIT_SIDES)}")
        return
    along = size[1] if side in ("east", "west") else size[0]
    if not (isinstance(span, list) and len(span) == 2 and all(is_number(v) for v in span)
            and 0 <= span[0] < span[1] <= along and span[1] - span[0] >= 96):
        error(f"{where}: {side} exit 'span' must be [from, to] on that edge, at least 96 wide")
        return
    target = maps.get(exit_.get("to"), {})
    if not target:
        error(f"{where}: exit to unknown map '{exit_.get('to')}'")
    elif exit_.get("spawn", "default") not in target.get("spawns", {}):
        error(f"{where}: exit to '{exit_['to']}' names no spawn there")
    else:
        # The way back is a road too, or a gate (a town's gate into its market).
        if not any(e.get("type") in ("exit", "portal") and e.get("to") == map_id
                   for e in target.get("objects", [])):
            error(f"{where}: the road to '{exit_['to']}' has no road back from there")
    reach = EXIT_DEPTH + 40  # the trigger, and a hero's body beside it
    if side == "west":
        box = (0, span[0], EXIT_WALLS[0] + reach, span[1])
    elif side == "east":
        box = (size[0] - EXIT_WALLS[2] - reach, span[0], size[0], span[1])
    elif side == "north":
        box = (span[0], 0, span[1], EXIT_WALLS[1] + reach)
    else:
        box = (span[0], size[1] - EXIT_WALLS[3] - reach, span[1], size[1])
    for spawn_name, point in spawns.items():
        if (isinstance(point, list) and len(point) == 2 and box[0] <= point[0] <= box[2]
                and box[1] <= point[1] <= box[3]):
            error(f"{where}: spawn '{spawn_name}' is inside the {side} road out")


def check_art(items: dict) -> None:
    """The warrior's gear parts must name real items."""
    sys.path.insert(0, str(ROOT / "tools"))
    try:
        import generate_assets  # noqa: PLC0415 - needs Pillow, optional here
    except ImportError as exc:
        print(f"note: art not checked ({exc})")
        return
    requires = {}  # part -> items it needs, in any class
    for hero, info in generate_assets.HEROES.items():
        for item_id in info["gear"]:
            if item_id not in items:
                error(f"generate_assets.py: {hero} gear '{item_id}' is not an item")
        for part, needed in generate_assets.requires_for(hero).items():
            requires.setdefault(part, set()).update(needed)
    for part, needed in requires.items():
        for item_id in needed:
            if item_id not in items:
                error(f"generate_assets.py: part '{part}' needs unknown item '{item_id}'")
    variants = generate_assets.LOOK_VARIANTS
    for item_id, (base, _, parts, _) in variants.items():
        if items.get(item_id, {}).get("look") != base:
            error(f"generate_assets.py: '{item_id}' is drawn like '{base}', "
                  "but items.json does not give it that look")
        for part in parts:
            if base not in requires.get(part, set()):
                error(f"generate_assets.py: '{item_id}' recolours '{part}', not a part of '{base}'")
    for item_id, item in items.items():
        if "look" in item and item_id not in variants:
            error(f"items.json: '{item_id}' has a look but no recoloured art in LOOK_VARIANTS")


def main() -> int:
    items_data = load("items")
    items = check_items(items_data)
    check_items_cache.update(items)
    check_character(load("character"), items, items_data.get("gear_slots", []))
    check_monsters(load("monsters"), items)
    check_skills(load("skills"))
    check_classes(load("classes"), load("character"), items, load("skills"))
    dash = load("character").get("dash", {})
    for key in ("stamina", "cooldown", "seconds", "speed_multiplier"):
        need_number("character.json dash", dash, key, 0.01)
    combat = load("combat")
    need_number("combat.json", combat, "damage_spread", 0.0, 1.0)
    need_number("combat.json", combat, "crit_multiplier", 1.0)
    for key in ("combo_window_seconds", "combo_finisher_multiplier", "combo_finisher_knockback",
                "hit_stop_seconds", "crit_hit_stop_seconds"):
        need_number("combat.json", combat, key)
    elite = combat.get("elite", {})
    need_number("combat.json elite", elite, "chance", 0.0, 1.0)
    for key in ("hp", "damage", "xp", "gold", "scale"):
        need_number("combat.json elite", elite, key, 1.0)
    for trait_id, trait in elite.get("traits", {}).items():  # monster_elite.gd
        where = f"combat.json elite trait '{trait_id}'"
        for key in ("move_speed", "attack_cooldown", "damage_taken", "pack_radius"):
            if key in trait:
                need_number(where, trait, key, 0.2, 3.0)
        if "special" in trait:
            for key in ("every", "radius", "warning_seconds", "damage_multiplier"):
                need_number(where + " special", trait["special"], key, 0.1)
    for drop in elite.get("extra_drops", []):
        if drop.get("item") not in check_items_cache:
            error(f"combat.json elite: drop '{drop.get('item')}' is not an item")
    check_progress(load("character"), items, load("skills"), load("monsters"),
                   load("achievements"))
    check_gear(items_data, load("monsters"), elite, load("classes"))
    check_npcs(load("npcs"), items_data.get("items", {}))
    check_quests(load("quests"), load("npcs"), items_data, load("monsters"), load("maps"),
                 load("classes"))
    check_maps(load("maps"), load("monsters"), load("npcs"))
    check_loot(load("loot"), load("monsters"), items_data, load("classes"))
    check_events(load("events"))
    need_number("character.json", load("character"), "storage_size", 1, 200)
    need_number("items.json", items_data, "sell_fraction", 0.01, 1.0)
    for item_id, item in items_data.get("items", {}).items():
        need_number(f"items.json: '{item_id}'", item, "price", 0)
    check_art(items)
    if errors:
        print("DATA PROBLEMS:")
        for message in errors:
            print(" -", message)
        return 1
    print(f"OK: {len(items)} items, data files valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
