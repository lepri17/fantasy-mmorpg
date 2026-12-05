extends RefCounted
## A ghost player's mind: chooses what to do with weighted randomness and
## plays only by pressing its hero's virtual buttons (hero_controls.gd), like
## a player on the keys: walk, attack, skills, dash, potion, AUTO. Between
## fights it spends stat and skill points, takes skill paths, wears and
## upgrades gear, like a player in the menus. Every step is told to the watch
## (ghost_watch.gd), which keeps the last ones with each bug it finds.

const SkillTree := preload("res://scripts/player/skill_tree.gd")
const PlayerStats := preload("res://scripts/player/player_stats.gd")
const ItemDb := preload("res://scripts/items/item_db.gd")
const GameData := preload("res://scripts/data/game_data.gd")
const MapGuide := preload("res://scripts/maps/map_guide.gd")
const Scope := preload("res://scripts/scope.gd")

const MOVES := ["move_left", "move_right", "move_up", "move_down"]
const BASE := {
	"hunt": 45.0, "auto": 20.0, "wander": 14.0, "explore": 12.0, "pause": 3.0, "rest": 0.0,
}
const HUNT_REACH := 700.0
const HOUSEKEEPING := Vector2(15.0, 35.0)

var hero = null
var watch = null
var number: int = 0
var rng := RandomNumberGenerator.new()
var mode: String = ""
## True while the brain holds a direction: the watch's stuck check uses it.
var wants_to_move: bool = false
## How many times it found itself walking into something (for tests).
var blocked_count: int = 0

var _mode_left: float = 0.0
var _safe_map: bool = false
var _holds: Dictionary = {}  # action -> seconds left
var _beat_left: float = 0.0
var _housekeeping_left: float = 10.0
var _path := PackedVector2Array()
var _path_index: int = 0
var _path_goal: Vector2 = Vector2.INF
var _path_age: float = 0.0
var _recent: Array = []
var _block_left: float = 0.8
var _block_from: Vector2 = Vector2.ZERO
var _blocked_in_row: int = 0
var _map_id: String = ""
var _exit: Node2D = null


func setup(the_hero, the_watch, seed_value: int, bot_number: int) -> void:
	hero = the_hero
	watch = the_watch
	number = bot_number
	rng.seed = seed_value


## Its own game changed map (it walked out of the last one).
func on_map_changed(map_id: String) -> void:
	_map_id = map_id
	_safe_map = bool(MapGuide.maps().get(map_id, {}).get("safe", false))
	_exit = null
	_mode_left = 0.0
	_path = PackedVector2Array()
	_path_goal = Vector2.INF


func tick(delta: float) -> void:
	if not hero.is_physics_processing():
		return  # between maps: the hero waits to be placed, so the brain waits too
	if NavigationServer2D.map_get_iteration_id(_nav()) == 0:
		return  # the world's navigation is not ready yet (its first frame)
	if hero.is_dead:
		_release_all()
		return
	if String(hero.stats.map_id) != _map_id:
		on_map_changed(String(hero.stats.map_id))
		watch.action(hero, "map", _map_id)
	_tick_holds(delta)
	_housekeeping_left -= delta
	if _housekeeping_left <= 0.0:
		_housekeeping_left = rng.randf_range(HOUSEKEEPING.x, HOUSEKEEPING.y)
		_housekeeping()
	if hero.hp < hero.max_hp * 0.3 and mode != "rest":
		_start("rest")
	_check_blocked(delta)
	_mode_left -= delta
	if _mode_left <= 0.0:
		_start(_pick())
	match mode:
		"hunt":
			_hunt(delta)
		"wander":
			_walk_on(delta)
		"explore":
			_explore(delta)
		"rest":
			_rest(delta)
		_:
			pass  # "auto": the game's own AUTO plays; "pause": stands


# --- choosing ---------------------------------------------------------------------

func _pick() -> String:
	var weights: Dictionary = BASE.duplicate()
	if _safe_map or Scope.nodes(hero, "enemies").is_empty():
		weights["hunt"] = 0.0
		weights["auto"] = 0.0
		weights["explore"] *= 4.0  # nothing to hunt here: go somewhere
	if hero.hp < hero.max_hp * 0.6:
		weights["explore"] *= 0.3
	for choice in weights:
		weights[choice] *= pow(0.5, _recent.count(choice))  # no long loops of one thing
	var total: float = 0.0
	for choice in weights:
		total += float(weights[choice])
	var roll: float = rng.randf() * total
	for choice in weights:
		roll -= float(weights[choice])
		if roll <= 0.0:
			return choice
	return "wander"


func _start(next: String) -> void:
	if mode == "auto" and hero.auto.hunting:
		_tap("auto_hunt")  # AUTO off again, by its button
	_release_moves()
	mode = next
	_recent.append(next)
	if _recent.size() > 5:
		_recent.pop_front()
	_path_goal = Vector2.INF
	match next:
		"hunt":
			_mode_left = rng.randf_range(20.0, 60.0)
		"auto":
			_mode_left = rng.randf_range(25.0, 70.0)
			if not hero.auto.hunting:
				_tap("auto_hunt")
		"wander":
			_mode_left = rng.randf_range(8.0, 20.0)
			_path_goal = _random_spot(hero.global_position, 700.0)
		"explore":
			_mode_left = rng.randf_range(60.0, 120.0)
			_exit = _choose_exit()
			if _exit == null:
				_mode_left = 0.0
		"rest":
			_mode_left = rng.randf_range(6.0, 12.0)
		_:
			_mode_left = rng.randf_range(2.0, 6.0)
	watch.action(hero, "mode", next)


# --- buttons ----------------------------------------------------------------------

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


func _steer(direction: Vector2) -> void:
	_release_moves()
	wants_to_move = direction.length() > 0.1
	if not wants_to_move:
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


## Walking but not moving (a wall, a tree, a corner): drop the route, step
## aside and pick another; after three in a row, do something else.
func _check_blocked(delta: float) -> void:
	_block_left -= delta
	if _block_left > 0.0:
		return
	_block_left = 0.8
	var moved: float = hero.global_position.distance_to(_block_from)
	_block_from = hero.global_position
	if not wants_to_move or hero.statuses.is_active("stun") or moved > 8.0:
		_blocked_in_row = 0
		return
	_blocked_in_row += 1
	blocked_count += 1
	watch.action(hero, "blocked", _blocked_in_row)
	_path = PackedVector2Array()
	_path_goal = Vector2.INF
	var side: Vector2 = _open_toward(Vector2.from_angle(rng.randf() * TAU), 120.0)
	if side != Vector2.INF:
		_steer(side - hero.global_position)
	if _blocked_in_row >= 3:
		_blocked_in_row = 0
		_mode_left = 0.0


## A walkable point about `reach` away in that direction, or INF when a wall
## or the map's edge is in the way (so the bot does not walk into it).
func _open_toward(direction: Vector2, reach: float) -> Vector2:
	if direction.length() < 0.01:
		return Vector2.INF
	var wanted: Vector2 = hero.global_position + direction.normalized() * reach
	var point: Vector2 = NavigationServer2D.map_get_closest_point(_nav(), wanted)
	if point.distance_to(wanted) > reach * 0.35:
		return Vector2.INF
	return point


## Moves away from a threat on open ground: straight back, or to a side, or
## stands its ground when cornered.
func _back_off(threat: Vector2, delta: float) -> void:
	var away: Vector2 = hero.global_position - threat
	for direction in [away, away.rotated(PI / 3.0), away.rotated(-PI / 3.0), away.orthogonal()]:
		var spot: Vector2 = _open_toward(direction, 160.0)
		if spot != Vector2.INF:
			_go_to(spot, delta, 20.0)
			return
	_steer(Vector2.ZERO)


func _release_moves() -> void:
	for action in MOVES:
		hero.controls.release(action)
	wants_to_move = false


func _release_all() -> void:
	hero.controls.release_all()
	_holds.clear()
	wants_to_move = false


# --- moving -----------------------------------------------------------------------

func _nav() -> RID:
	return hero.get_world_2d().navigation_map


func _random_spot(around: Vector2, reach: float) -> Vector2:
	var spot: Vector2 = around + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(80.0, reach)
	return NavigationServer2D.map_get_closest_point(_nav(), spot)


## One step along the navigation path to the goal. True when there.
func _go_to(goal: Vector2, delta: float, near: float = 30.0) -> bool:
	if hero.global_position.distance_to(goal) <= near:
		_steer(Vector2.ZERO)
		return true
	_path_age += delta
	if goal.distance_to(_path_goal) > 40.0 or _path_age > 1.5 or _path.is_empty():
		_path = NavigationServer2D.map_get_path(_nav(), hero.global_position, goal, true)
		_path_goal = goal
		_path_age = 0.0
		_path_index = 0
		if _path.is_empty():
			_steer(Vector2.ZERO)  # no way there: never a straight line into a wall
			return true
	while _path_index < _path.size() and hero.global_position.distance_to(_path[_path_index]) < 24.0:
		_path_index += 1
	var aim: Vector2 = _path[_path_index] if _path_index < _path.size() else goal
	_steer(aim - hero.global_position)
	return false


## A road out of this map (or a gate) to somewhere it can handle: maps it
## has not seen yet first, sometimes one a little above its level.
func _choose_exit() -> Node2D:
	var counters: Dictionary = hero.stats.record.counters
	var options: Array = []
	var weights: Array = []
	for portal in Scope.nodes(hero, "portals"):
		var to: String = String(portal.get("to_map"))
		if to == "" or not MapGuide.maps().has(to):
			continue
		var low: int = _min_level(to)
		if low > int(hero.stats.level) + (3 if rng.randf() < 0.15 else 1):
			continue
		var weight: float = 3.0 if not counters.has("visits:" + to) else 1.0
		if MapGuide.maps()[to].has("dungeon"):
			weight *= 0.4
		var to_safe: bool = bool(MapGuide.maps()[to].get("safe", false))
		if _safe_map:
			weight *= 0.25 if to_safe else 4.0  # from town, mostly back out to hunt
		options.append(portal)
		weights.append(weight)
	if options.is_empty():
		return null
	var total: float = 0.0
	for weight in weights:
		total += weight
	var roll: float = rng.randf() * total
	for i in options.size():
		roll -= weights[i]
		if roll <= 0.0:
			watch.action(hero, "explore", options[i].get("to_map"))
			return options[i]
	return options[0]


static func _min_level(map_id: String) -> int:
	var regex := RegEx.new()
	regex.compile("[0-9]+")
	var found: RegExMatch = regex.search(String(MapGuide.maps().get(map_id, {}).get("levels", "")))
	return int(found.get_string()) if found != null else 1


## Walks to the chosen road; stepping on it, its game takes it to the next map.
func _explore(delta: float) -> void:
	if _exit == null or not is_instance_valid(_exit):
		_mode_left = 0.0
		return
	if _go_to(_exit.global_position, delta, 4.0):
		_steer(_exit.global_position - hero.global_position)  # into the road


func _walk_on(delta: float) -> void:
	if _path_goal == Vector2.INF or _go_to(_path_goal, delta, 40.0):
		_path_goal = _random_spot(hero.global_position, 700.0)
		if rng.randf() < 0.25 and _open_toward(hero.velocity, 150.0) != Vector2.INF:
			_tap("dash")


# --- fighting ---------------------------------------------------------------------

func _target() -> Node2D:
	var best: Node2D = null
	var best_distance: float = HUNT_REACH
	for enemy in Scope.nodes(hero, "enemies"):
		if enemy.get("is_dead"):
			continue
		var distance: float = enemy.global_position.distance_to(hero.global_position)
		if distance < best_distance:
			best = enemy
			best_distance = distance
	return best


## An archer's fight: keeps a distance, shoots, mixes in skills, dashes and
## potions.
func _hunt(delta: float) -> void:
	var target: Node2D = _target()
	if target == null:
		if _path_goal == Vector2.INF or _go_to(_path_goal, delta, 40.0):
			_path_goal = _random_spot(hero.global_position, 900.0)
		return
	var distance: float = target.global_position.distance_to(hero.global_position)
	if distance > 300.0:
		_go_to(target.global_position, delta, 240.0)
		return
	if distance < 110.0:
		_back_off(target.global_position, delta)  # step back, on open ground
	else:
		_steer(Vector2.ZERO)
	_hold("attack", 0.3)
	_beat_left -= delta
	if _beat_left > 0.0:
		return
	_beat_left = rng.randf_range(0.6, 1.8)
	var roll: float = rng.randf()
	if hero.hp < hero.max_hp * 0.45 and hero.stats.potions > 0 and roll < 0.5:
		_tap("use_potion")
		watch.action(hero, "potion", hero.hp)
	elif roll < 0.7:
		var skills: Array = hero.class_skills()
		var ready: Array = skills.filter(func(skill_id) -> bool: return hero.can_use(skill_id))
		var pool: Array = ready if not ready.is_empty() and rng.randf() > 0.1 else skills
		if not pool.is_empty():
			var skill_id: String = pool[rng.randi() % pool.size()]
			watch.before_skill(hero, skill_id)
			_tap(String(hero.skills_data()[skill_id]["action"]))
			watch.action(hero, "skill", skill_id)
	elif roll < 0.82:
		var side: Vector2 = (hero.global_position - target.global_position).orthogonal()
		side *= 1.0 if rng.randf() < 0.5 else -1.0
		var spot: Vector2 = _open_toward(side, 150.0)
		if spot != Vector2.INF:  # only a dash with room for it
			_steer(spot - hero.global_position)
			_tap("dash")
			watch.action(hero, "dash", null)


func _rest(delta: float) -> void:
	if hero.stats.potions > 0 and hero.hp < hero.max_hp * 0.5:
		_tap("use_potion")
		watch.action(hero, "potion", hero.hp)
		_mode_left = 0.0
		return
	var threat: Node2D = _target()
	if threat != null and threat.global_position.distance_to(hero.global_position) < 320.0:
		_back_off(threat.global_position, delta)
	else:
		_steer(Vector2.ZERO)
	if hero.hp >= hero.max_hp * 0.8:
		_mode_left = 0.0
	_mode_left = minf(_mode_left, 12.0 - delta)


# --- the menus, between fights --------------------------------------------------

func _housekeeping() -> void:
	var stats = hero.stats
	var stat_ids: Array = PlayerStats.stat_rules.keys()
	var spent: int = 0
	while stats.free_points() > 0 and spent < 10 and not stat_ids.is_empty():
		hero.add_stat_point(stat_ids[rng.randi() % stat_ids.size()])
		spent += 1
	if spent > 0:
		watch.action(hero, "stat_points", spent)
	if SkillTree.has_tree(stats.class_id):
		var ids: Array = SkillTree.skill_ids(stats.class_id)
		for i in 3:
			var open: Array = ids.filter(
				func(skill_id) -> bool: return SkillTree.raise_problem(stats, skill_id) == ""
			)
			if open.is_empty():
				break
			var skill_id: String = open[rng.randi() % open.size()]
			watch.check_raise(hero, skill_id)
			watch.action(hero, "raise_skill", skill_id)
		for skill_id in ids:
			var paths: Dictionary = SkillTree.paths(stats.class_id, skill_id)
			if paths.is_empty() or stats.skill_paths.has(skill_id):
				continue
			var path_id: String = paths.keys()[rng.randi() % paths.size()]
			if SkillTree.choose_problem(stats, skill_id, path_id) == "":
				hero.choose_skill_path([skill_id, path_id])
				watch.action(hero, "skill_path", "%s:%s" % [skill_id, path_id])
	_gear()
	if rng.randf() < 0.25:
		var worn: Array = stats.equipment.keys().filter(
			func(slot) -> bool: return not stats.equipment[slot].is_empty()
		)
		if not worn.is_empty():
			var slot: String = worn[rng.randi() % worn.size()]
			watch.check_upgrade(hero, slot)
			watch.action(hero, "upgrade", slot)
	if stats.bag.size() >= PlayerStats.bag_size - 1:
		hero.drop_from_bag(rng.randi() % stats.bag.size())  # makes room, like a player
		watch.action(hero, "drop", null)


## Wears a piece from the bag now and then (the watch checks the game's rule).
func _gear() -> void:
	var stats = hero.stats
	var gear: Array = []
	for index in stats.bag.size():
		if ItemDb.is_gear(String(stats.bag[index]["id"])):
			gear.append(index)
	if gear.is_empty() or rng.randf() < 0.4:
		return
	var index: int = gear[rng.randi() % gear.size()]
	watch.check_equip(hero, index)
	watch.action(hero, "equip", stats.bag[index]["id"] if index < stats.bag.size() else "")
