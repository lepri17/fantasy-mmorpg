extends RefCounted
## A class's skill tree (classes.json "skill_tree"; only the Archer has one so
## far, Mor's wish 2026-12-03). Every level up gives skill points
## ("points_per_level"), and each skill of the tree has levels, 1 to "max". A
## skill opens at its level ("unlock_level": skills.json's, or the tree's for a
## passive), may need other skills first ("requires": {skill id: level}), and
## costs one point a level. Some first levels are free ("given"): "start" (the
## class has it from level 1), "job" (with the job advancement) and "book"
## (once its book was read: reading it after paying gives the point back).
## Each level after the first adds "per_level" to an active skill's numbers in
## skills.json. At the level "paths"."at", a skill can take one of two paths,
## which "set", "add" to or "scale" its numbers. A passive ("passive": true)
## adds "bonus" times its level to the hero's numbers (player_stats.gd
## extra_bonus): "attack_percent", "crit_chance", "run_speed", ...
## Pure rules on a player_stats.gd object, like leveling.gd.

const GameData := preload("res://scripts/data/game_data.gd")
const ClassDb := preload("res://scripts/player/class_db.gd")


## The class's tree from classes.json, or {} for a class without one.
static func of(class_id: String) -> Dictionary:
	return ClassDb.info(class_id).get("skill_tree", {})


static func has_tree(class_id: String) -> bool:
	return not of(class_id).is_empty()


## The tree's entry for a skill, or {} when it is not in the class's tree.
static func node(class_id: String, skill_id: String) -> Dictionary:
	return of(class_id).get("skills", {}).get(skill_id, {})


## The skills of the tree, branch by branch, top to bottom.
static func skill_ids(class_id: String) -> Array:
	var ids: Array = []
	for branch in of(class_id).get("branches", []):
		ids.append_array(branch["skills"])
	return ids


static func is_passive(class_id: String, skill_id: String) -> bool:
	return node(class_id, skill_id).get("passive", false) == true


## The skill's "name" and "text": the tree's for a passive, skills.json's for
## the others.
static func info(class_id: String, skill_id: String) -> Dictionary:
	if is_passive(class_id, skill_id):
		return node(class_id, skill_id)
	return GameData.table("skills").get(skill_id, {})


static func max_level(class_id: String, skill_id: String) -> int:
	return int(node(class_id, skill_id).get("max", 1))


static func unlock_level(class_id: String, skill_id: String) -> int:
	var entry: Dictionary = node(class_id, skill_id)
	if entry.has("unlock_level"):
		return int(entry["unlock_level"])
	return int(GameData.table("skills").get(skill_id, {}).get("unlock_level", 1))


static func needs_job(skill_id: String) -> bool:
	return GameData.table("skills").get(skill_id, {}).get("job", false) == true


## Levels the hero has without paying: the first level of a "start" skill, of a
## "job" skill after the advancement, and of a "book" skill once its book was read.
static func free_levels(stats, skill_id: String) -> int:
	match String(node(stats.class_id, skill_id).get("given", "")):
		"start":
			return 1
		"job":
			return 1 if stats.advanced else 0
		"book":
			return 1 if stats.knows_skill(skill_id) else 0
	return 0


## The skill's level now (0: not learned).
static func level(stats, skill_id: String) -> int:
	var entry: Dictionary = node(stats.class_id, skill_id)
	if entry.is_empty():
		return 0
	var bought: int = int(stats.skill_levels.get(skill_id, 0))
	return clampi(maxi(free_levels(stats, skill_id), bought), 0, int(entry.get("max", 1)))


static func points_earned(stats) -> int:
	return (stats.level - 1) * int(of(stats.class_id).get("points_per_level", 0))


static func points_spent(stats) -> int:
	var total: int = 0
	for skill_id in skill_ids(stats.class_id):
		total += maxi(0, level(stats, skill_id) - free_levels(stats, skill_id))
	return total


## Skill points not spent yet.
static func free_points(stats) -> int:
	return points_earned(stats) - points_spent(stats)


## Why the skill cannot go up one level now, or "" when it can.
static func raise_problem(stats, skill_id: String) -> String:
	var entry: Dictionary = node(stats.class_id, skill_id)
	if entry.is_empty():
		return "That is not one of your skills."
	var skill_name: String = info(stats.class_id, skill_id).get("name", skill_id)
	if level(stats, skill_id) >= int(entry.get("max", 1)):
		return "%s is at its highest level." % skill_name
	if needs_job(skill_id) and not stats.advanced:
		return "%s opens with the job advancement." % skill_name
	if stats.level < unlock_level(stats.class_id, skill_id):
		return "%s opens at level %d." % [skill_name, unlock_level(stats.class_id, skill_id)]
	var requires: Dictionary = entry.get("requires", {})
	for needed in requires:
		if level(stats, needed) < int(requires[needed]):
			var other: String = info(stats.class_id, needed).get("name", needed)
			return "%s needs %s Lv%d first." % [skill_name, other, int(requires[needed])]
	if free_points(stats) < 1:
		return "No skill points left. Every level up gives one."
	return ""


## One level up for one point. Returns "" or why it could not.
static func raise(stats, skill_id: String) -> String:
	var problem: String = raise_problem(stats, skill_id)
	if problem == "":
		stats.skill_levels[skill_id] = level(stats, skill_id) + 1
	return problem


## The skill's two paths: path id -> {"name", "text", "set", "add", "scale"}.
static func paths(class_id: String, skill_id: String) -> Dictionary:
	var options: Dictionary = node(class_id, skill_id).get("paths", {}).duplicate()
	options.erase("at")
	return options


## The skill level at which a path can be chosen (0: the skill has no paths).
static func path_level(class_id: String, skill_id: String) -> int:
	return int(node(class_id, skill_id).get("paths", {}).get("at", 0))


## Why the skill cannot take this path now, or "".
static func choose_problem(stats, skill_id: String, path_id: String) -> String:
	var skill_name: String = info(stats.class_id, skill_id).get("name", skill_id)
	if not paths(stats.class_id, skill_id).has(path_id):
		return "%s has no such path." % skill_name
	if stats.skill_paths.has(skill_id):
		return "%s has its path. RESET the skills to choose again." % skill_name
	if level(stats, skill_id) < path_level(stats.class_id, skill_id):
		return "%s can take a path at Lv%d." % [skill_name, path_level(stats.class_id, skill_id)]
	return ""


static func choose(stats, skill_id: String, path_id: String) -> String:
	var problem: String = choose_problem(stats, skill_id, path_id)
	if problem == "":
		stats.skill_paths[skill_id] = path_id
	return problem


## The skill's numbers at a level and path: skills.json's, plus "per_level" for
## every level after the first, then the path's. "level" and "path" are in it.
static func entry_at(stats, skill_id: String, at_level: int, path_id: String) -> Dictionary:
	var skill: Dictionary = GameData.table("skills").get(skill_id, {}).duplicate(true)
	var steps: int = maxi(at_level, 1) - 1
	var per_level: Dictionary = node(stats.class_id, skill_id).get("per_level", {})
	for key in per_level:
		skill[key] = float(skill.get(key, 0.0)) + float(per_level[key]) * steps
	var path: Dictionary = paths(stats.class_id, skill_id).get(path_id, {})
	for key in path.get("set", {}):
		skill[key] = path["set"][key]
	for key in path.get("add", {}):
		skill[key] = float(skill.get(key, 0.0)) + float(path["add"][key])
	for key in path.get("scale", {}):
		skill[key] = float(skill.get(key, 0.0)) * float(path["scale"][key])
	skill["level"] = at_level
	skill["path"] = path_id
	return skill


## The skill as the hero has it now.
static func entry(stats, skill_id: String) -> Dictionary:
	var path_id: String = String(stats.skill_paths.get(skill_id, ""))
	return entry_at(stats, skill_id, level(stats, skill_id), path_id)


## What the passives add to one of the hero's numbers.
static func bonus(stats, stat: String) -> float:
	var tree_skills: Dictionary = of(stats.class_id).get("skills", {})
	var total: float = 0.0
	for skill_id in tree_skills:
		var entry: Dictionary = tree_skills[skill_id]
		if entry.get("passive", false) and entry.get("bonus", {}).has(stat):
			total += float(entry["bonus"][stat]) * level(stats, skill_id)
	return total


## Every point back and every path cleared (the free levels stay).
static func reset(stats) -> void:
	stats.skill_levels = {}
	stats.skill_paths = {}
