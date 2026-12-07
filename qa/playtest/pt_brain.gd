extends Node
## Playtest bot (2026-12-07): plays one Archer from level 1 by hand, in one of
## three styles, and records how the game feels in numbers. It is copied into a
## read-only copy of the game by qa/playtest/run.py and never into client/.
##   hunter:    hunts the map that fits its level; simple choices (Volley, Lance)
##   quester:   follows every quest first, hunts between them (Focus Fire, Lance)
##   optimizer: best map by EXP rate, planned stats and skills (Volley,
##              Heartseeker), shop gear, upgrades, the trial at level 10
## It plays through the hero's virtual buttons and the calls the windows make.
## AUTO is not used (Mor, 2026-12-07).

const HeroControls := preload("res://scripts/player/hero_controls.gd")
const SkillTree := preload("res://scripts/player/skill_tree.gd")
const PlayerStats := preload("res://scripts/player/player_stats.gd")
const ItemDb := preload("res://scripts/items/item_db.gd")
const GearPreview := preload("res://scripts/items/gear_preview.gd")
const GameData := preload("res://scripts/data/game_data.gd")
const MapGuide := preload("res://scripts/maps/map_guide.gd")
const QuestLog := preload("res://scripts/player/quest_log.gd")
const Scope := preload("res://scripts/scope.gd")

const MOVES := ["move_left", "move_right", "move_up", "move_down"]
const PATHS := {
	"hunter": {"multi_shot": "volley", "piercing_arrow": "lance"},
	"quester": {"multi_shot": "focus", "piercing_arrow": "lance"},
	"optimizer": {"multi_shot": "volley", "piercing_arrow": "heartseeker"},
}
const SKILL_ORDER := {  # the optimizer's plan; the others raise what is open
	"optimizer": ["multi_shot", "multi_shot", "piercing_arrow", "piercing_arrow",
		"piercing_arrow", "bow_mastery", "eagle_eye", "keen_eyes", "arrow_rain",
		"multi_shot", "keen_eyes", "bow_mastery", "eagle_eye", "spirit_arrow"],
}

var hero = null
var game = null
var style: String = "hunter"
var rng := RandomNumberGenerator.new()
## Everything measured; pt_main.gd writes it out.
var log := {
	"time": 0.0, "levels": [], "events": [], "kills": {}, "deaths": [], "skills": {},
	"potions_used": 0, "potions_bought": 0, "map_time": {}, "idle": 0.0, "travel": 0.0,
	"town": 0.0, "stuck": [], "low_hp": 0, "quests": [], "equips": [], "upgrades": 0,
	"bought_gear": [], "gold_spent": 0, "xp": 0, "elite_kills": 0,
}
var task: String = ""  # what it does now, for the log

var _holds: Dictionary = {}
var _path := PackedVector2Array()
var _path_index: int = 0
var _path_goal: Vector2 = Vector2.INF
var _path_age: float = 0.0
var _think: float = 0.0
var _skill_beat: float = 0.0
var _last_level: int = 1
var _last_xp: int = 0
var _last_to_next: int = 0
var _last_potions: int = 0
var _stuck_check: float = 10.0
var _stuck_from: Vector2 = Vector2.ZERO
var _wants_move: bool = false
var _dead_for: float = 0.0
var _roam_goal: Vector2 = Vector2.INF
var _low: bool = false


func setup(the_hero, the_game, the_style: String, seed_value: int) -> void:
	hero = the_hero
	game = the_game
	style = the_style
	rng.seed = seed_value
	hero.controls = HeroControls.for_bot()
	hero.stats.auto_potion = 50  # every style lets the game drink below half HP
	_last_level = hero.stats.level
	_last_to_next = hero.stats.xp_to_next()
	hero.died.connect(_on_died)


func _physics_process(delta: float) -> void:
	if hero == null or not hero.is_physics_processing():
		return
	if NavigationServer2D.map_get_iteration_id(hero.get_world_2d().navigation_map) == 0:
		return
	log["time"] += delta
	_measure(delta)
	_tick_holds(delta)
	if hero.is_dead:
		_release_all()
		_dead_for += delta
		if _dead_for > 4.0:
			game.return_to_town()  # the death screen's button
			_dead_for = 0.0
		return
	_dead_for = 0.0
	_think -= delta
	if _think <= 0.0:
		_think = 2.0
		_menus()
	_check_stuck(delta)
	if _errand(delta):
		return
	_hunt(delta)


# --- measuring ---------------------------------------------------------------------

func _measure(delta: float) -> void:
	var stats = hero.stats
	var map_id: String = String(stats.map_id)
	log["map_time"][map_id] = float(log["map_time"].get(map_id, 0.0)) + delta
	if MapGuide.maps().get(map_id, {}).get("safe", false):
		log["town"] += delta
	var gained: int = stats.xp + stats.held_xp - _last_xp
	if stats.level > _last_level:
		gained = _last_to_next - _last_xp + stats.xp + stats.held_xp
		for level in range(_last_level + 1, stats.level + 1):
			log["levels"].append({
				"level": level, "time": log["time"], "kills": _total_kills(),
				"deaths": log["deaths"].size(), "gold": stats.gold, "map": map_id,
				"potions": stats.potions, "gear": _gear_line(),
			})
			_event("level %d" % level)
	if gained > 0:
		log["xp"] += gained
	_last_level = stats.level
	_last_xp = stats.xp + stats.held_xp
	_last_to_next = stats.xp_to_next()
	if stats.potions < _last_potions:
		log["potions_used"] += _last_potions - stats.potions
	_last_potions = stats.potions
	var low: bool = hero.hp < hero.max_hp * 0.25
	if low and not _low:
		log["low_hp"] += 1
	_low = low


func _on_died() -> void:
	log["deaths"].append({"time": log["time"], "level": hero.stats.level, "map": String(hero.stats.map_id)})
	_event("death")


## The hero's own counters ("kills", "kills:<monster>", "elite_kills").
func read_kills() -> void:
	var counters: Dictionary = hero.stats.record.counters
	for key in counters:
		if String(key).begins_with("kills:"):
			log["kills"][String(key).substr(6)] = int(counters[key])
	log["elite_kills"] = int(counters.get("elite_kills", 0))


func _total_kills() -> int:
	return int(hero.stats.record.counters.get("kills", 0))


func _event(what: String) -> void:
	log["events"].append([snappedf(log["time"], 0.1), what])


func _gear_line() -> String:
	var parts: Array = []
	for slot in hero.stats.equipment:
		var stack: Dictionary = hero.stats.equipment[slot]
		if not stack.is_empty():
			parts.append("%s+%d" % [stack["id"], int(stack.get("plus", 0))])
	return ", ".join(parts)


# --- choices in the menus ----------------------------------------------------------

func _menus() -> void:
	var stats = hero.stats
	if stats.auto_potion != 50:
		stats.auto_potion = 50  # the save may load after setup(): keep it on
	var spent: int = 0
	while stats.free_points() > 0 and spent < 20:
		var stat: String = "dexterity"
		if style == "hunter" and (stats.level + spent) % 3 == 0:
			stat = "vitality"
		elif style == "optimizer" and (stats.level + spent) % 4 == 0:
			stat = "vitality"
		hero.add_stat_point(stat)
		spent += 1
	_raise_skills()
	for skill_id in PATHS[style]:
		if not stats.skill_paths.has(skill_id):
			var path_id: String = PATHS[style][skill_id]
			if SkillTree.choose_problem(stats, skill_id, path_id) == "":
				hero.choose_skill_path([skill_id, path_id])
				_event("path %s" % path_id)
	for index in range(stats.bag.size() - 1, -1, -1):
		if index < stats.bag.size() and ItemDb.is_gear(String(stats.bag[index]["id"])) \
				and GearPreview.is_better(stats, index):
			var id: String = String(stats.bag[index]["id"])
			hero.equip_from_bag(index)
			log["equips"].append([snappedf(log["time"], 1.0), stats.level, id])
			_event("equip %s" % id)
	if style == "optimizer":
		_upgrade()


func _raise_skills() -> void:
	var stats = hero.stats
	for i in 5:
		var open: Array = SkillTree.skill_ids(stats.class_id).filter(
			func(id) -> bool: return SkillTree.raise_problem(stats, id) == ""
		)
		if open.is_empty():
			return
		var pick: String = open[0]
		for wanted in SKILL_ORDER.get(style, []):
			if wanted in open:
				pick = wanted
				break
		if style == "quester":
			pick = open[rng.randi() % open.size()]
		hero.raise_skill(pick)


## Gold into the bow first (to +6), then the rest to +3, keeping potion money.
func _upgrade() -> void:
	var stats = hero.stats
	for pass_plus in [6, 3]:
		for slot in stats.equipment:
			var stack: Dictionary = stats.equipment[slot]
			if stack.is_empty() or (pass_plus == 6 and slot != "weapon"):
				continue
			if int(stack.get("plus", 0)) >= pass_plus:
				continue
			var cost: int = ItemDb.upgrade_cost(stack)
			if stats.gold - cost < 300:
				return
			var before: int = stats.gold
			hero.upgrade_equipped(slot)
			if stats.gold < before:
				log["upgrades"] += 1
				log["gold_spent"] += before - stats.gold
				_event("upgrade %s" % slot)
			return


# --- errands: quests, shops ---------------------------------------------------------

## Something to do other than hunting; true while doing it.
func _errand(delta: float) -> bool:
	var stats = hero.stats
	if stats.potions < 3 and stats.gold >= ItemDb.price("red_potion") * 6:
		task = "potions"
		if _at_npc("merchant", delta):
			_shop()
		return true
	if style == "optimizer" and _shop_gear_wanted() != "":
		task = "shop gear"
		if _at_npc("lh_outfitter", delta):
			_buy_gear(_shop_gear_wanted())
		return true
	if style == "quester" or (style == "optimizer" and stats.level >= 10 and not stats.advanced):
		return _quest(delta)
	return false


func _shop() -> void:
	var stats = hero.stats
	for index in range(stats.bag.size() - 1, -1, -1):  # sell gear that is no better
		if ItemDb.is_gear(String(stats.bag[index]["id"])) and not GearPreview.is_better(stats, index):
			hero.sell_from_bag(index)
	var price: int = ItemDb.price("red_potion")
	var wanted: int = 12 if style == "optimizer" else 8
	while stats.potions < wanted and stats.gold >= price + (100 if style == "optimizer" else 0):
		var before: int = stats.potions
		hero.buy_item("red_potion")
		if stats.potions == before:
			break
		log["potions_bought"] += 1
		log["gold_spent"] += price
	_last_potions = stats.potions


## The optimizer's next shop piece: archer gear sold in Lanternhold that it can
## wear, can pay for (keeping potion money) and does not wear already.
func _shop_gear_wanted() -> String:
	var stats = hero.stats
	var shop: Array = GameData.table("npcs")["lh_outfitter"].get("shop", [])
	for item_id in shop:
		var item: Dictionary = ItemDb.items.get(item_id, {})
		if not "archer" in item.get("classes", ["archer"]) or item_id in log["bought_gear"]:
			continue
		if ItemDb.required_level(item_id) > stats.level or ItemDb.required_level(item_id) < stats.level - 3:
			continue
		if stats.gold < ItemDb.price(item_id) + 400:
			continue
		var worn: Dictionary = stats.equipment.get(item.get("slot", ""), {})
		if not worn.is_empty() and ItemDb.required_level(String(worn["id"])) >= ItemDb.required_level(item_id):
			continue
		return item_id
	return ""


func _buy_gear(item_id: String) -> void:
	var stats = hero.stats
	log["bought_gear"].append(item_id)
	var before: int = stats.gold
	hero.buy_item(item_id)
	log["gold_spent"] += before - stats.gold
	for index in stats.bag.size():
		if String(stats.bag[index]["id"]) == item_id:
			if GearPreview.is_better(stats, index):
				hero.equip_from_bag(index)
				_event("bought and wore %s" % item_id)
			else:
				hero.sell_from_bag(index)
				_event("bought %s, no better" % item_id)
			return


## The quests: take, do, hand in. False when there is none to do now.
func _quest(delta: float) -> bool:
	var stats = hero.stats
	var today: String = QuestLog.today()
	var quest_id: String = stats.quests.focus(stats, today)
	if quest_id == "":
		for id in QuestLog.list:
			if stats.quests.state(id, stats, today) == "available":
				if style == "optimizer" and id != "trial_of_the_king":
					continue
				quest_id = id
				break
	if quest_id == "":
		return false
	var quest: Dictionary = QuestLog.list[quest_id]
	var state: String = stats.quests.state(quest_id, stats, today)
	task = "quest %s (%s)" % [quest_id, state]
	match state:
		"available":
			if _at_npc(String(quest["giver"]), delta):
				hero.talked_to(String(quest["giver"]))
				hero.accept_quest(quest_id)
				_event("took %s" % quest_id)
			return true
		"ready":
			var npc: String = QuestLog.handed_to(quest_id)
			if _at_npc(npc, delta):
				hero.talked_to(npc)
				hero.turn_in_quest(quest_id)
				log["quests"].append([snappedf(log["time"], 1.0), stats.level, quest_id])
				_event("done %s" % quest_id)
			return true
		"active":
			var goal: Dictionary = quest["goal"]
			if goal["type"] == "talk":
				if _at_npc(String(goal["npc"]), delta):
					hero.talked_to(String(goal["npc"]))
				return true
			var monster: String = ""
			var map_id: String = ""
			if quest.has("spawn"):
				monster = String(quest["spawn"]["monster"])
				map_id = String(quest["spawn"]["map"])
			elif goal["type"] == "kill":
				monster = String(goal["monster"])
			elif goal["type"] == "collect":
				var drops: Array = quest.get("drops", [])
				monster = String(drops[0]["monster"]) if not drops.is_empty() \
					else MapGuide.monster_dropping(String(goal["item"]))
			if monster == "any":
				return false  # any monster: plain hunting does it
			if map_id == "" and monster != "":
				map_id = MapGuide.map_with_monster(monster, String(stats.map_id))
			if map_id == "":
				return false
			if not _travel(map_id, delta):
				return true
			_hunt(delta, monster)
			return true
	return false


func _at_npc(npc_id: String, delta: float) -> bool:
	var map_id: String = MapGuide.map_with_npc(npc_id)
	if map_id == "" or not _travel(map_id, delta):
		return false
	for node in game.map.get_children():
		if node.get("npc_id") == npc_id:
			return _go_to(node.global_position + Vector2(0, 40), delta, 70.0)
	return true


# --- hunting ---------------------------------------------------------------------

## The map it hunts at its level: the deepest one whose range fits (hunter,
## quester), or the best EXP for the time by the monsters' numbers (optimizer).
func hunt_map() -> String:
	var level: int = hero.stats.level
	var best: String = "field"
	var best_score: float = -1.0
	for map_id in MapGuide.maps():
		var data: Dictionary = MapGuide.maps()[map_id]
		var levels: String = String(data.get("levels", ""))
		if not levels.begins_with("Lv ") or data.has("dungeon") or data.get("safe", false):
			continue
		var span: PackedStringArray = levels.substr(3).split("-")
		var low: int = int(span[0])
		var high: int = int(span[1])
		var score: float = -1.0
		if style == "optimizer":
			score = _exp_rate(map_id, level)
		elif low <= level and level <= high:
			score = low
		elif high < level:
			score = high - 100.0  # below its level: only if nothing fits
		if score > best_score:
			best_score = score
			best = map_id
	return best


func _exp_rate(map_id: String, level: int) -> float:
	var monsters: Dictionary = GameData.table("monsters")
	var total: float = 0.0
	var count: int = 0
	for id in MapGuide.monsters_in(map_id):
		var data: Dictionary = monsters.get(id, {})
		if data.is_empty() or data.has("boss"):
			continue
		var gap: int = level - int(data["level"])
		if gap < -2:
			return -1.0  # too dangerous for it
		var factor: float = 1.0 if gap <= 2 else maxf(0.1, 1.0 - 0.15 * (gap - 2))
		if gap < 0:
			factor = minf(1.25, 1.0 - 0.05 * gap)
		total += float(data["xp"]) * factor / maxf(1.0, float(data["max_hp"]))
		count += 1
	return total / count if count > 0 else -1.0


func _hunt(delta: float, only: String = "") -> void:
	var map_id: String = hunt_map() if only == "" else String(hero.stats.map_id)
	if only == "":
		task = "hunt %s" % map_id
		if not _travel(map_id, delta):
			return
	var target: Node2D = _target(only)
	if target == null:
		log["idle"] += delta
		if _roam_goal == Vector2.INF or _go_to(_roam_goal, delta, 40.0):
			_roam_goal = _roam_spot(only)
		return
	var distance: float = target.global_position.distance_to(hero.global_position)
	if distance > 300.0:
		_go_to(target.global_position, delta, 260.0)
		return
	if distance < 120.0:
		var away: Vector2 = hero.global_position + (hero.global_position - target.global_position).normalized() * 160.0
		_go_to(NavigationServer2D.map_get_closest_point(hero.get_world_2d().navigation_map, away), delta, 20.0)
	else:
		_steer(Vector2.ZERO)
	_hold("attack", 0.3)
	_skill_beat -= delta
	if _skill_beat <= 0.0:
		_skill_beat = 0.4
		_use_skill(target)


## Somewhere to look for monsters: a boss spot when it wants a boss, else a
## random open spot that is not on a road out of the map.
func _roam_spot(only: String) -> Vector2:
	var nav: RID = hero.get_world_2d().navigation_map
	var spots: Array = MapGuide.maps().get(String(hero.stats.map_id), {}).get("boss_spots", [])
	if only != "" and not spots.is_empty():
		var spot: Array = spots[rng.randi() % spots.size()]
		return NavigationServer2D.map_get_closest_point(nav, Vector2(spot[0], spot[1]))
	for i in 10:
		var spot: Vector2 = NavigationServer2D.map_get_closest_point(
			nav, hero.global_position + Vector2.from_angle(rng.randf() * TAU) * 700.0
		)
		var near_exit: bool = game.map.get_children().any(
			func(node) -> bool: return node.get("to_map") != null \
				and node.global_position.distance_to(spot) < 300.0
		)
		if not near_exit:
			return spot
	return hero.global_position


func _target(only: String) -> Node2D:
	var best: Node2D = null
	var best_distance: float = 700.0
	for enemy in Scope.nodes(hero, "enemies"):
		if enemy.get("is_dead") or (only != "" and String(enemy.monster_id) != only):
			continue
		if only == "" and not enemy.boss.is_empty() and hero.stats.level < int(enemy.level) - 1:
			continue  # a boss far above it: walks on
		var distance: float = enemy.global_position.distance_to(hero.global_position)
		if distance < best_distance:
			best = enemy
			best_distance = distance
	return best


func _use_skill(target: Node2D) -> void:
	var near: int = hero.enemies_near(hero.global_position, 360.0).size()
	var around_target: int = hero.enemies_near(target.global_position, 220.0).size()
	var tough: bool = target.is_elite or not target.boss.is_empty()
	for skill_id in hero.class_skills():
		if not hero.can_use(skill_id):
			continue
		var use: bool = false
		if style == "hunter" or style == "quester":
			use = rng.randf() < 0.35  # a casual player presses what is ready
		else:
			match String(skill_id):
				"multi_shot":
					use = near >= 2
				"arrow_rain":
					use = around_target >= 3
				"piercing_arrow", "spirit_arrow":
					use = tough or target.hp > hero.skill_damage(hero.skills_data()[skill_id]) * 2
				"eagle_eye":
					use = tough or near >= 3
		if use:
			_tap(String(hero.skills_data()[skill_id]["action"]))
			log["skills"][skill_id] = int(log["skills"].get(skill_id, 0)) + 1
			return


# --- moving ----------------------------------------------------------------------

## Walks toward a map by its roads; true once there.
func _travel(map_id: String, delta: float) -> bool:
	var here: String = String(hero.stats.map_id)
	if here == map_id:
		return true
	log["travel"] += delta
	var next: String = MapGuide.next_map(here, map_id)
	for node in game.map.get_children():
		if next != "" and node.get("to_map") == next:
			_go_to(node.global_position, delta, 4.0)
			return false
	return true  # no road: stays


func _go_to(goal: Vector2, delta: float, near: float) -> bool:
	if hero.global_position.distance_to(goal) <= near:
		_steer(Vector2.ZERO)
		return true
	_path_age += delta
	if goal.distance_to(_path_goal) > 40.0 or _path_age > 1.5 or _path.is_empty():
		_path = NavigationServer2D.map_get_path(hero.get_world_2d().navigation_map, hero.global_position, goal, true)
		_path_goal = goal
		_path_age = 0.0
		_path_index = 0
		if _path.is_empty():
			_steer(goal - hero.global_position)
			return false
	while _path_index < _path.size() and hero.global_position.distance_to(_path[_path_index]) < 24.0:
		_path_index += 1
	_steer((_path[_path_index] if _path_index < _path.size() else goal) - hero.global_position)
	return false


func _check_stuck(delta: float) -> void:
	_stuck_check -= delta
	if _stuck_check > 0.0:
		return
	_stuck_check = 10.0
	if _wants_move and hero.global_position.distance_to(_stuck_from) < 30.0:
		log["stuck"].append({"time": log["time"], "map": String(hero.stats.map_id),
			"pos": [int(hero.global_position.x), int(hero.global_position.y)], "task": task})
		_path = PackedVector2Array()
		_roam_goal = Vector2.INF
	_stuck_from = hero.global_position


func _steer(direction: Vector2) -> void:
	for action in MOVES:
		hero.controls.release(action)
	_wants_move = direction.length() > 0.1
	if not _wants_move:
		return
	direction = direction.normalized()
	if direction.x < -0.1:
		hero.controls.press("move_left", -direction.x)
	elif direction.x > 0.1:
		hero.controls.press("move_right", direction.x)
	if direction.y < -0.1:
		hero.controls.press("move_up", -direction.y)
	elif direction.y > 0.1:
		hero.controls.press("move_down", direction.y)


func _tap(action: String) -> void:
	hero.controls.press(action)
	_holds[action] = 0.05


func _hold(action: String, seconds: float) -> void:
	hero.controls.press(action)
	_holds[action] = seconds


func _tick_holds(delta: float) -> void:
	for action in _holds.keys():
		_holds[action] = float(_holds[action]) - delta
		if float(_holds[action]) <= 0.0:
			hero.controls.release(action)
			_holds.erase(action)


func _release_all() -> void:
	hero.controls.release_all()
	_holds.clear()
	_wants_move = false
