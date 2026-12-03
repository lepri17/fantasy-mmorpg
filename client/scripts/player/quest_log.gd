extends RefCounted
## The adventure's quests, from res://data/quests.json, and how far the hero is
## in them. Quests open one after another from level 1: each waits for its
## "level" and for the quest named in "after". "chapter" says which part of the
## adventure a quest belongs to (none: a side or daily quest). The "giver" hands
## a quest out and takes it back, unless "turn_in" names someone else (a chain
## that sends the hero on to the next town).
##
## What a quest asks ("goal", by "type"):
##   "talk"    to a townsperson ("npc").
##   "kill"    "count" of a monster ("monster", or "any"); "elite": elites only.
##   "collect" "count" of an item, counted in the bag. Its "drops" make monsters
##             drop it only while the quest is on and still short.
##   "visit"   a map ("map").
##   "clear"   a dungeon or arena ("map"), "count" times.
##   "level"   reach a level ("count").
##   "do"      anything else the hero counts ("counter": "chests", "shrines",
##             "upgrades", "wishes", "equips", "books_read", "potions_used"...).
## Every goal but collect and level counts what the hero does after taking the
## quest: the hero's counters (player_base.gd _count) come in through on_event().
## "spawn" puts the quest's monster in a map while the goal is not reached (a
## marked elite, a called boss). Nothing here depends on the class: the reward's
## "gear" is rolled for the hero's class (player_base.gd).
## Pure data, like player_stats.gd; "today" is passed in ("YYYY-MM-DD") so tests
## can pick the day.

const GameData := preload("res://scripts/data/game_data.gd")

## Quest id -> its fields, in the order of the adventure.
static var list: Dictionary = GameData.table("quests")

## Quest id -> what its goal counted so far (collect and level goals look at
## the hero instead). Taken order: the last one is the newest.
var active: Dictionary = {}
## Quest id -> the day it was last finished.
var done: Dictionary = {}


## Today's date on this device, for daily quests.
static func today() -> String:
	return Time.get_date_string_from_system()


## The counter a goal counts (player_base.gd _count), or "" for a goal that
## looks at the hero instead (collect: the bag, level: the level).
static func counter_of(goal: Dictionary) -> String:
	match String(goal.get("type", "")):
		"talk":
			return "talks:" + String(goal["npc"])
		"kill":
			var kind: String = "elite_kills" if goal.get("elite", false) else "kills"
			var monster: String = String(goal.get("monster", "any"))
			return kind if monster == "any" else "%s:%s" % [kind, monster]
		"visit":
			return "visits:" + String(goal["map"])
		"clear":
			return "clears:" + String(goal["map"])
		"do":
			return String(goal["counter"])
	return ""


## Who takes the quest back: "turn_in", or the giver.
static func handed_to(quest_id: String) -> String:
	var quest: Dictionary = list[quest_id]
	return String(quest.get("turn_in", quest["giver"]))


## Quests this townsperson gives, in the data's order.
static func given_by(npc_id: String) -> Array:
	return list.keys().filter(func(quest_id: String) -> bool: return list[quest_id]["giver"] == npc_id)


## Quests handed back to this townsperson, in the data's order.
static func taken_by(npc_id: String) -> Array:
	return list.keys().filter(func(quest_id: String) -> bool: return handed_to(quest_id) == npc_id)


## What the goal asks, in a few words: "Green Slime", "talk to Sister Lune",
## "go to Mossy Woods I", "clear Old Cellar", "reach Lv.5".
static func goal_text(quest_id: String) -> String:
	var goal: Dictionary = list[quest_id]["goal"]
	match String(goal["type"]):
		"talk":
			return "talk to " + _name_of("npcs", goal["npc"])
		"kill":
			var monster: String = String(goal.get("monster", "any"))
			var what: String = "monsters" if monster == "any" else _name_of("monsters", monster)
			return ("elite " + what) if goal.get("elite", false) else what
		"collect":
			return _name_of("items", goal["item"])
		"visit":
			return "go to " + _map_name(goal["map"])
		"clear":
			return "clear " + _map_name(goal["map"])
		"level":
			return "reach Lv.%d" % int(goal["count"])
	return String(goal.get("text", goal.get("counter", "")))


## "locked" (level or earlier quest missing), "available", "active", "ready"
## (goal reached, go back) or "done".
func state(quest_id: String, stats, today: String) -> String:
	if active.has(quest_id):
		return "ready" if progress(quest_id, stats) >= goal_count(quest_id) else "active"
	var quest: Dictionary = list[quest_id]
	if done.has(quest_id) and (not quest.get("daily", false) or done[quest_id] == today):
		return "done"
	if stats.level < int(quest.get("level", 1)):
		return "locked"
	if quest.has("after") and not done.has(quest["after"]):
		return "locked"
	return "available"


func start(quest_id: String, stats, today: String) -> bool:
	if state(quest_id, stats, today) != "available":
		return false
	active[quest_id] = 0
	return true


## How far a quest is: what its goal counted, the items of a collect goal in
## the bag, or the hero's level for a level goal.
func progress(quest_id: String, stats) -> int:
	var goal: Dictionary = list[quest_id]["goal"]
	match String(goal["type"]):
		"collect":
			return stats.count_of(goal["item"])
		"level":
			return stats.level
	return int(active.get(quest_id, 0))


func goal_count(quest_id: String) -> int:
	return int(list[quest_id]["goal"].get("count", 1))


## The hero counted something (player_base.gd _count): counts it for the active
## quests whose goal it is, up to their goal. Returns the quests it moved on.
func on_event(counter: String, amount: int = 1) -> Array:
	var moved: Array = []
	for quest_id in active:
		var left: int = goal_count(quest_id) - int(active[quest_id])
		if amount > 0 and left > 0 and counter_of(list[quest_id]["goal"]) == counter:
			active[quest_id] = int(active[quest_id]) + mini(amount, left)
			moved.append(quest_id)
	return moved


## A monster died: the counters the hero sends for it, at once (data tests).
func on_kill(monster_id: String, elite: bool = false) -> Array:
	var counters: Array = ["kills", "kills:" + monster_id]
	if elite:
		counters += ["elite_kills", "elite_kills:" + monster_id]
	var moved: Array = []
	for counter in counters:
		for quest_id in on_event(counter):
			if not moved.has(quest_id):
				moved.append(quest_id)
	return moved


## The hero talked to a townsperson: finishes the talk goals about them.
func on_talk(npc_id: String) -> Array:
	return on_event("talks:" + npc_id)


## The quest was handed back: no longer active, finished today.
func finish(quest_id: String, today: String) -> void:
	active.erase(quest_id)
	done[quest_id] = today


## The mark over a townsperson: "?" when a quest is ready to hand back to them,
## "!" when they have one to give now, else "".
func mark_for(npc_id: String, stats, today: String) -> String:
	for quest_id in taken_by(npc_id):
		if active.has(quest_id) and state(quest_id, stats, today) == "ready":
			return "?"
	for quest_id in given_by(npc_id):
		if state(quest_id, stats, today) == "available":
			return "!"
	return ""


## The quest the tracker shows: the newest one ready to hand back, else the
## newest one taken; "" when none is on.
func focus(stats, today: String) -> String:
	var newest: String = ""
	var newest_ready: String = ""
	for quest_id in active:
		newest = quest_id
		if state(quest_id, stats, today) == "ready":
			newest_ready = quest_id
	return newest_ready if newest_ready != "" else newest


## The next quest of the adventure: the first chapter quest that can be taken
## now, else the first one that only waits for a level. "" when there is none.
func next_story(stats, today: String) -> String:
	var waiting: String = ""
	for quest_id in list:
		var quest: Dictionary = list[quest_id]
		if not quest.has("chapter") or quest.get("daily", false):
			continue
		var now: String = state(quest_id, stats, today)
		if now == "available":
			return quest_id
		var after_done: bool = not quest.has("after") or done.has(quest["after"])
		if waiting == "" and now == "locked" and after_done:
			waiting = quest_id
	return waiting


## What this monster drops for the active quests that still need it
## ("drops" of a collect quest): [{"item", "chance"}].
func drops_from(monster_id: String, stats) -> Array:
	var result: Array = []
	for quest_id in active:
		if progress(quest_id, stats) >= goal_count(quest_id):
			continue
		var quest: Dictionary = list[quest_id]
		for drop in quest.get("drops", []):
			if drop.get("monster") == monster_id:
				result.append({"item": quest["goal"]["item"], "chance": float(drop.get("chance", 1.0))})
	return result


## The monsters active quests put in this map ("spawn") while their goal is not
## reached: [{"quest", "monster", "elite", "at"}] ("at": [x, y], or [] for the
## map's own boss spot).
func spawns_in(map_id: String, stats) -> Array:
	var result: Array = []
	for quest_id in active:
		var spawn: Dictionary = list[quest_id].get("spawn", {})
		if spawn.get("map", "") != map_id or progress(quest_id, stats) >= goal_count(quest_id):
			continue
		result.append(
			{
				"quest": quest_id,
				"monster": String(spawn["monster"]),
				"elite": spawn.get("elite", false) == true,
				"at": spawn.get("at", []),
			}
		)
	return result


func to_dict() -> Dictionary:
	return {"quests": {"active": active.duplicate(), "done": done.duplicate()}}


## Anything unknown is left out.
func from_dict(data: Dictionary) -> void:
	active = {}
	done = {}
	var saved = data.get("quests", {})
	if not saved is Dictionary:
		return
	var saved_active = saved.get("active", {})
	if saved_active is Dictionary:
		for quest_id in saved_active:
			if list.has(quest_id):
				active[quest_id] = maxi(0, int(saved_active[quest_id]))
	var saved_done = saved.get("done", {})
	if saved_done is Dictionary:
		for quest_id in saved_done:
			if list.has(quest_id):
				done[quest_id] = str(saved_done[quest_id])


static func _name_of(table: String, id: String) -> String:
	var rows: Dictionary = GameData.table(table)
	if table == "items":
		rows = rows["items"]
	return String(rows.get(id, {}).get("name", id))


static func _map_name(map_id: String) -> String:
	return String(GameData.table("maps")["maps"].get(map_id, {}).get("name", map_id))
