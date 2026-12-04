extends RefCounted
## QA bot: decides what the hero does, with weighted randomness. It plays the
## game the way a player does: through the input actions (keys and touch
## buttons map to the same actions), the window buttons, and the game's own
## walking guide. It never changes game files; it only plays and reports.

const PlayerStats = preload("res://scripts/player/player_stats.gd")
const QuestLog = preload("res://scripts/player/quest_log.gd")
const SkillTree = preload("res://scripts/player/skill_tree.gd")
const MapGuide = preload("res://scripts/maps/map_guide.gd")
const ItemDb = preload("res://scripts/items/item_db.gd")
const GameData = preload("res://scripts/data/game_data.gd")
const EdgeCases = preload("res://qa_bot/edge_cases.gd")
const BagAndSkills = preload("res://qa_bot/bag_and_skills.gd")

const MOVES := ["move_left", "move_right", "move_up", "move_down"]
const SKILL_ACTIONS := ["skill", "skill_2", "skill_3", "skill_4", "skill_5"]
## Base weight of each behavior; the context changes them (see _weights).
const BASE := {
	"hunt": 30.0,
	"auto_hunt": 9.0,
	"explore": 13.0,
	"wander": 6.0,
	"quest": 16.0,
	"npc": 8.0,
	"inventory": 7.0,
	"skill_tree": 5.0,
	"stats": 3.0,
	"menu": 2.0,
	"dungeon": 3.0,
	"edge": 7.0,
	"recover": 0.0,
}

var tree: SceneTree
var player = null
var hud = null
var game = null
var rec = null
var mon = null
var rng := RandomNumberGenerator.new()
var current: String = ""
var deadline: float = 0.0
var _recent: Array = []
var _failures: Dictionary = {}  # behavior -> failures in a row


func setup(
	the_tree: SceneTree, the_player, the_hud, the_game, recorder, monitor, seed_value: int
) -> void:
	tree = the_tree
	player = the_player
	hud = the_hud
	game = the_game
	rec = recorder
	mon = monitor
	rng.seed = seed_value


## Plays until the time is up (seconds since the segment started).
func run(until: float) -> void:
	deadline = until
	while rec.elapsed() < deadline:
		if player.is_dead:
			await _handle_death()
			continue
		if mon.stuck:
			await _escape()
			continue
		var choice: String = _pick()
		current = choice
		var started: float = rec.elapsed()
		rec.action("behavior_start", choice, mon.state())
		var result: String = await call("_do_" + choice)
		_release_all()
		rec.count("behavior:" + choice)
		rec.count("behavior:%s:%s" % [choice, result])
		rec.action("behavior_end", {"behavior": choice, "result": result,
			"seconds": snappedf(rec.elapsed() - started, 0.1)}, mon.state())
		_recent.append(choice)
		if _recent.size() > 8:
			_recent.pop_front()
		if result in ["nothing_to_do", "failed", "no_monsters", "no_target"]:
			_failures[choice] = int(_failures.get(choice, 0)) + 1
		else:
			_failures[choice] = 0
		current = ""
		await _frames(2)


# --- choosing ----------------------------------------------------------------

func _weights() -> Dictionary:
	var stats = player.stats
	var weights: Dictionary = BASE.duplicate()
	var safe: bool = _map_safe()
	if safe:
		weights["hunt"] = 0.0
		weights["auto_hunt"] = 0.0
		weights["npc"] *= 2.5
		weights["explore"] *= 2.0
	if player.hp < player.max_hp * 0.35:
		weights["recover"] = 60.0
	if SkillTree.has_tree(stats.class_id) and stats.skill_points() > 0:
		weights["skill_tree"] *= 4.0
	if stats.free_points() > 0:
		weights["stats"] *= 4.0
	if stats.bag.size() >= PlayerStats.bag_size - 1:
		weights["npc"] *= 3.0
		weights["inventory"] *= 2.0
	if stats.quests.focus(stats, QuestLog.today()) != "" or _story_quest() != "":
		weights["quest"] *= 1.8
	if _unvisited_maps().is_empty():
		weights["explore"] *= 0.3
	if stats.level < 5:
		weights["dungeon"] = 0.0
	for choice in weights:
		var used: int = _recent.count(choice)
		weights[choice] *= pow(0.55, used)  # no long loops of one thing
		if int(_failures.get(choice, 0)) >= 3:
			weights[choice] *= 0.1
	return weights


func _pick() -> String:
	var weights: Dictionary = _weights()
	var total: float = 0.0
	for choice in weights:
		total += float(weights[choice])
	var roll: float = rng.randf() * total
	for choice in weights:
		roll -= float(weights[choice])
		if roll <= 0.0:
			return choice
	return "hunt"


# --- low-level input ------------------------------------------------------------

func _frames(count: int) -> void:
	for i in count:
		await tree.physics_frame


func _seconds(time: float) -> void:
	var until: float = rec.elapsed() + time
	while rec.elapsed() < until and not player.is_dead:
		await tree.physics_frame


## A quick press, like a tap on a key or a touch button.
func _tap(action: String) -> void:
	await tree.physics_frame
	Input.action_press(action)
	await tree.physics_frame
	await tree.physics_frame
	Input.action_release(action)


func _hold(action: String, time: float) -> void:
	await tree.physics_frame
	Input.action_press(action)
	await _seconds(time)
	Input.action_release(action)


func _steer(direction: Vector2) -> void:
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_up")
	Input.action_release("move_down")
	mon.wants_to_move = direction.length() > 0.1
	if direction.x < -0.1:
		Input.action_press("move_left", minf(1.0, -direction.x))
	elif direction.x > 0.1:
		Input.action_press("move_right", minf(1.0, direction.x))
	if direction.y < -0.1:
		Input.action_press("move_up", minf(1.0, -direction.y))
	elif direction.y > 0.1:
		Input.action_press("move_down", minf(1.0, direction.y))


func _release_all() -> void:
	for action in MOVES + SKILL_ACTIONS + ["attack", "dash", "use_potion", "talk", "auto_hunt"]:
		Input.action_release(action)
	mon.wants_to_move = false


func _nav_map() -> RID:
	var region = game.map.get_node_or_null("Navigation") if game.map != null else null
	if region != null:
		return region.get_navigation_map()
	return player.get_world_2d().navigation_map


## Walks there by the keys, along the navigation path. True when it arrived.
func _walk_to(point: Vector2, max_time: float, near: float = 40.0) -> bool:
	var until: float = rec.elapsed() + max_time
	var map_id: String = player.stats.map_id
	var path := PackedVector2Array()
	var path_age: float = 99.0
	var index: int = 0
	while rec.elapsed() < until and not player.is_dead and player.stats.map_id == map_id:
		if player.global_position.distance_to(point) <= near:
			_steer(Vector2.ZERO)
			return true
		if path_age > 1.5:
			path = NavigationServer2D.map_get_path(_nav_map(), player.global_position, point, true)
			path_age = 0.0
			index = 0
		if mon.stuck:
			_steer(Vector2.ZERO)
			await _escape()
			path_age = 99.0
			continue
		while index < path.size() and player.global_position.distance_to(path[index]) < 14.0:
			index += 1
		var aim: Vector2 = path[index] if index < path.size() else point
		_steer((aim - player.global_position).normalized())
		await tree.physics_frame
		path_age += 1.0 / 60.0
	_steer(Vector2.ZERO)
	return player.global_position.distance_to(point) <= near


## The monitor says the hero is not moving though keys are held: try to get
## free (other ways, a dash); if that fails, report it and go back to town.
func _escape() -> void:
	var where: Vector2 = player.global_position
	rec.action("escape_try", null, mon.state())
	rec.count("stuck_episodes")
	for attempt in 4:
		var angle: float = rng.randf() * TAU
		_steer(Vector2.from_angle(angle))
		await _frames(2)
		await _tap("dash")
		await _seconds(0.8)
	_steer(Vector2.ZERO)
	if player.global_position.distance_to(where) < 24.0 and not player.is_dead:
		mon.report("stuck", "medium", false, "Hero stuck in %s" % player.stats.map_id,
			"Holding a direction moves the hero", "No movement for 8 s, and 4 tries to get free failed",
			{"position": [where.x, where.y]})
		rec.action("unstick_to_town", null, mon.state())  # QA recovery, not gameplay
		game.change_map(GameData.table("maps")["town"])
		await _seconds(2.0)
	mon.stuck = false


# --- reading the game ----------------------------------------------------------

func _map_safe() -> bool:
	return bool(MapGuide.maps().get(player.stats.map_id, {}).get("safe", false))


func _enemies() -> Array:
	return tree.get_nodes_in_group("enemies").filter(
		func(enemy) -> bool: return is_instance_valid(enemy) and not enemy.get("is_dead")
	)


func _nearest_enemy(radius: float) -> Node2D:
	var best: Node2D = null
	var best_distance: float = radius
	for enemy in _enemies():
		var distance: float = enemy.global_position.distance_to(player.global_position)
		if distance < best_distance:
			best = enemy
			best_distance = distance
	return best


static func _min_level(map_id: String) -> int:
	var text: String = String(MapGuide.maps().get(map_id, {}).get("levels", ""))
	var regex := RegEx.new()
	regex.compile("[0-9]+")
	var found: RegExMatch = regex.search(text)
	return int(found.get_string()) if found != null else 1


func _unvisited_maps() -> Array:
	var counters: Dictionary = player.stats.record.counters
	var here: String = player.stats.map_id
	var found: Array = []
	for map_id in MapGuide.maps():
		var data: Dictionary = MapGuide.maps()[map_id]
		if map_id == here or data.has("dungeon") or counters.has("visits:" + map_id):
			continue
		if MapGuide.next_map(here, map_id) != "":
			found.append(map_id)
	return found


func _story_quest() -> String:
	return player.stats.quests.next_story(player.stats, QuestLog.today())


func _window_open() -> bool:
	return bool(hud.call("_any_window_open"))


func _dialog() -> Control:
	return hud.get("_dialog")


func _dialog_buttons() -> Array:
	var dialog: Control = _dialog()
	if dialog == null or not dialog.visible:
		return []
	return dialog.get("_options").get_children().filter(
		func(child) -> bool: return child is Button and child.visible and not child.disabled
	)


func _press(button: Button) -> void:
	rec.action("press_button", button.text, mon.state())
	button.pressed.emit()
	await _frames(3)


func _close_windows() -> void:
	if _window_open():
		hud.call("_close_windows")
		await _frames(2)


func _skills() -> Array:
	return player.class_skills()


func _usable_skills() -> Array:
	return _skills().filter(func(skill_id) -> bool: return player.can_use(skill_id))


# --- behaviors -------------------------------------------------------------------

## Fights by hand: closes in, keeps an archer's distance, mixes attacks,
## skills, combos, dashes and potions.
func _do_hunt() -> String:
	if _map_safe():
		return "nothing_to_do"
	var until: float = rec.elapsed() + rng.randf_range(15.0, 45.0)
	var fought: bool = false
	while rec.elapsed() < until and not player.is_dead and rec.elapsed() < deadline:
		if player.hp < player.max_hp * 0.3 and rng.randf() < 0.85:
			if player.stats.potions > 0:
				await _drink()
			else:
				return await _do_recover()
		var target: Node2D = _nearest_enemy(900.0)
		if target == null:
			var all: Array = _enemies()
			if all.is_empty():
				return "no_monsters" if not fought else "done"
			target = all[rng.randi() % all.size()]
		var distance: float = target.global_position.distance_to(player.global_position)
		var wanted: float = rng.randf_range(140.0, 300.0)
		if distance > wanted + 60.0:
			await _walk_to(target.global_position, 1.5, wanted)
			continue
		fought = true
		await _combat_beat(target)
	return "done" if fought else "no_target"


func _combat_beat(target: Node2D) -> void:
	var low: bool = player.hp < player.max_hp * 0.45
	var choice: String = _weighted({
		"attack": 35.0, "skill": 35.0, "combo": 12.0, "dash": 8.0, "kite": 10.0,
		"potion": 30.0 if low else 2.0,
	})
	rec.count("combat:" + choice)
	match choice:
		"attack":
			await _hold("attack", rng.randf_range(0.4, 1.2))
		"skill":
			var pool: Array = _usable_skills()
			if pool.is_empty() or rng.randf() < 0.1:
				pool = _skills()  # sometimes one that is not ready: it must not fire
			if not pool.is_empty():
				await _use_skill(_least_tried(pool))
		"combo":
			for i in rng.randi_range(2, 3):
				var pool: Array = _usable_skills()
				if not pool.is_empty():
					await _use_skill(pool[rng.randi() % pool.size()])
			await _tap("dash")
			await _hold("attack", 0.5)
		"dash":
			var side: Vector2 = (player.global_position - target.global_position).orthogonal().normalized()
			_steer(side * (1.0 if rng.randf() < 0.5 else -1.0))
			await _tap("dash")
			await _seconds(0.3)
			_steer(Vector2.ZERO)
		"kite":
			_steer((player.global_position - target.global_position).normalized())
			Input.action_press("attack")
			await _seconds(0.6)
			Input.action_release("attack")
			_steer(Vector2.ZERO)
		"potion":
			await _drink()


func _weighted(weights: Dictionary) -> String:
	var total: float = 0.0
	for key in weights:
		total += float(weights[key])
	var roll: float = rng.randf() * total
	for key in weights:
		roll -= float(weights[key])
		if roll <= 0.0:
			return key
	return weights.keys()[0]


func _least_tried(pool: Array) -> String:
	var best: String = pool[rng.randi() % pool.size()]
	if rng.randf() < 0.5:
		var fewest: int = 1 << 30
		for skill_id in pool:
			var tries: int = int(rec.counters.get("skill_try:" + skill_id, 0))
			if tries < fewest:
				fewest = tries
				best = skill_id
	return best


## Presses the skill's key and checks the game kept its own rule: a ready
## skill fires, one that is not ready does not.
func _use_skill(skill_id: String) -> void:
	var action: String = String(player.skills_data()[skill_id]["action"])
	var counters: Dictionary = player.stats.record.counters
	var ready: bool = (
		player.can_use(skill_id)
		and not player.is_dead
		and not player.statuses.is_active("stun")
	)
	var lock: String = player.skill_lock(skill_id)
	var cost: float = float(player.skill_entry(skill_id).get("stamina", 0.0))
	var borderline: bool = (
		not ready and lock == "" and float(player.cooldown_left(action)) < 0.2
		and player.stamina + 3.0 >= cost
	)  # it can become ready in the 2 frames before the press counts
	var before: int = int(counters.get("skills_used", 0))
	var stamina_before: float = player.stamina
	rec.action("skill", {"skill": skill_id, "ready": ready, "lock": lock,
		"stamina": roundi(stamina_before)}, mon.state())
	await _tap(action)
	await _frames(1)
	var fired: bool = int(player.stats.record.counters.get("skills_used", 0)) > before
	rec.count("skill_try:" + skill_id)
	if fired:
		rec.count("skill_ok:" + skill_id)
	if ready and not fired and not player.is_dead and not player.statuses.is_active("stun"):
		mon.report("skill", "medium", false, "%s did not fire though it was ready" % skill_id,
			"Pressing a ready skill uses it", "Nothing happened (stamina %d)" % roundi(stamina_before),
			{"skill": skill_id})
	elif not ready and fired and not borderline:
		mon.report("skill", "high", true, "%s fired though it was not ready" % skill_id,
			"A skill on cooldown, locked or without stamina does not fire",
			"It fired (lock '%s', stamina %d)" % [lock, roundi(stamina_before)], {"skill": skill_id})


func _drink() -> void:
	var potions: int = player.stats.potions
	var hp_before: int = player.hp
	await _tap("use_potion")
	await _frames(2)
	rec.count("potions_tried")
	if potions > 0 and hp_before < player.max_hp and not player.is_dead:
		if player.stats.potions != potions - 1 or player.hp <= hp_before:
			mon.report("item", "medium", false, "Potion did not heal",
				"One potion fewer and more HP",
				"Potions %d -> %d, HP %d -> %d" % [potions, player.stats.potions, hp_before, player.hp])


## The game's own AUTO hunt (key H / AUTO button) for a while.
func _do_auto_hunt() -> String:
	if _map_safe() or MapGuide.monsters_in(player.stats.map_id).is_empty():
		return "nothing_to_do"
	await _tap("auto_hunt")
	await _frames(2)
	if not player.auto.hunting:
		mon.report("auto", "medium", true, "AUTO did not start on a hunting map",
			"AUTO hunts on %s" % player.stats.map_id, "auto.hunting is false")
		return "failed"
	await _seconds(rng.randf_range(20.0, 60.0))
	if player.is_dead:
		return "died"
	await _tap("auto_hunt")
	await _frames(2)
	if player.auto.hunting:
		mon.report("auto", "medium", true, "AUTO did not stop when tapped again",
			"Tapping AUTO again stops it", "auto.hunting still true")
	return "done"


## Goes somewhere new with the game's own walking guide (the quest walk), so
## each map change is a real walk to a road at the edge or a gate.
func _do_explore() -> String:
	var options: Array = _unvisited_maps()
	var risky: bool = rng.randf() < 0.1
	if not risky:
		options = options.filter(
			func(map_id) -> bool: return _min_level(map_id) <= player.stats.level + 2
		)
	if options.is_empty():
		options = MapGuide.maps().keys().filter(
			func(map_id) -> bool:
				return (
					map_id != player.stats.map_id
					and not MapGuide.maps()[map_id].has("dungeon")
					and _min_level(map_id) <= player.stats.level + 2
					and MapGuide.next_map(player.stats.map_id, map_id) != ""
				)
		)
	if options.is_empty():
		return "nothing_to_do"
	var target: String = options[rng.randi() % options.size()]
	return await _travel_on_foot(target, 300.0)


func _travel_on_foot(target: String, max_time: float) -> String:
	rec.action("walk_to_map", target, mon.state())
	player.auto.walk_goal = {"map": target}
	var until: float = rec.elapsed() + max_time
	var last_map: String = player.stats.map_id
	var map_since: float = rec.elapsed()
	var hp_start: int = player.hp
	while rec.elapsed() < until and not player.is_dead:
		mon.wants_to_move = true
		if await _walk_guard(hp_start):
			player.auto.walk_goal = {"map": target}
			hp_start = player.hp
		if player.stats.map_id == target:
			player.auto.stop()
			mon.wants_to_move = false
			return "arrived"
		if player.stats.map_id != last_map:
			last_map = player.stats.map_id
			map_since = rec.elapsed()
		if player.auto.walk_goal.is_empty():
			mon.wants_to_move = false
			mon.report("map_transition", "medium", false, "Walk to %s stopped in %s" % [target, last_map],
				"The guide walks map by map to %s" % target,
				"It stopped after %d s in %s" % [roundi(rec.elapsed() - map_since), last_map])
			return "failed"
		if rec.elapsed() - map_since > 150.0:
			mon.report("map_transition", "medium", false, "Walk to %s took over 150 s in %s"
				% [target, last_map], "The next map within 150 s", "Still in %s" % last_map)
			break
		await tree.physics_frame
	player.auto.stop()
	mon.wants_to_move = false
	return "died" if player.is_dead else "timeout"


## During the game's walk: when monsters bring HP low, a player stops to
## drink or step away. Says once if the walk let them take a third of the HP.
## True when it stepped in (the caller starts the walk again).
func _walk_guard(hp_start: int) -> bool:
	if player.hp > player.max_hp * 0.35 or player.is_dead:
		return false
	if hp_start - player.hp > player.max_hp * 0.33:
		mon.report_once("walk_hits", "gameplay", "medium", false,
			"The walking guide keeps walking while monsters hit the hero",
			"A walk started from the quest tracker stops or fights back when attacked",
			"HP fell from %d to %d during the walk" % [hp_start, player.hp])
	rec.count("walk_guard")
	player.auto.stop()
	await _do_recover()
	return true


## Walks by hand to a random open spot of this map.
func _do_wander() -> String:
	var point: Vector2 = NavigationServer2D.map_get_random_point(_nav_map(), 1, false)
	if point == Vector2.ZERO:
		return "nothing_to_do"
	var reached: bool = await _walk_to(point, 25.0, 50.0)
	if rng.randf() < 0.3:
		await _tap("dash")
	return "arrived" if reached else "timeout"


## The adventure: takes, follows and hands back quests like a player, with
## the tracker's walk and the townspeople's dialog.
func _do_quest() -> String:
	var stats = player.stats
	var today: String = QuestLog.today()
	var quest_id: String = stats.quests.focus(stats, today)
	if quest_id == "":
		quest_id = _story_quest()
	if quest_id == "":
		return "nothing_to_do"
	var state: String = stats.quests.state(quest_id, stats, today)
	rec.action("quest_follow", {"quest": quest_id, "state": state}, mon.state())
	rec.count("quest_follow:" + quest_id)
	if state == "locked":
		return "nothing_to_do"
	player.walk_to_quest(quest_id)
	await _frames(2)
	if not player.auto.active():
		return "manual_goal" if state == "active" else "nothing_to_do"
	var walking_to_npc: bool = player.auto.walk_goal.has("npc")
	var until: float = rec.elapsed() + 240.0
	var hp_start: int = player.hp
	while player.auto.active() and rec.elapsed() < until and not player.is_dead:
		mon.wants_to_move = not player.auto.walk_goal.is_empty()
		if not player.auto.walk_goal.is_empty() and await _walk_guard(hp_start):
			player.walk_to_quest(quest_id)
			hp_start = player.hp
		if player.auto.hunting and rec.elapsed() > until - 180.0:
			await _seconds(rng.randf_range(20.0, 50.0))  # its monsters: hunt a while
			player.auto.stop()
			break
		await tree.physics_frame
	mon.wants_to_move = false
	player.auto.stop()
	if player.is_dead:
		return "died"
	if walking_to_npc:
		return await _talk_about(quest_id)
	return "progress"


## Talks to whoever stands here and takes or hands back the quest.
func _talk_about(quest_id: String) -> String:
	var stats = player.stats
	var today: String = QuestLog.today()
	if not await _talk():
		return "failed"
	var state: String = stats.quests.state(quest_id, stats, today)
	var quest: Dictionary = QuestLog.list[quest_id]
	var gold_before: int = stats.gold
	var result: String = "talked"
	for button in _dialog_buttons():
		var text: String = button.text
		if state == "ready" and text.begins_with("Complete: %s" % quest["name"]):
			await _press(button)
			if stats.quests.state(quest_id, stats, today) == "ready":
				mon.report("quest", "high", true, "Handing back %s did nothing" % quest_id,
					"The quest is done and the reward given", "Still ready to hand back")
				result = "failed"
			else:
				var reward_gold: int = int(quest.get("reward", {}).get("gold", 0))
				rec.count("quests_turned_in")
				if stats.gold < gold_before + reward_gold:
					mon.report("quest", "high", true, "%s reward gold missing" % quest_id,
						"+%d gold" % reward_gold, "Gold %d -> %d" % [gold_before, stats.gold])
				result = "turned_in"
			break
		if state == "available" and text.ends_with(": %s" % quest["name"]):
			await _press(button)
			var accept: Button = _dialog().call("option", "Accept")
			if accept == null:
				mon.report("quest", "high", true, "No Accept button for %s" % quest_id,
					"The quest offer has Accept", "No such button")
				result = "failed"
			else:
				await _press(accept)
				if not stats.quests.active.has(quest_id):
					mon.report("quest", "high", true, "Accepting %s did nothing" % quest_id,
						"The quest is active", "Not active")
					result = "failed"
				else:
					rec.count("quests_accepted")
					result = "accepted"
			break
	if result == "talked" and state in ["ready", "available"]:
		var npc_id: String = _dialog().get("npc_id")
		var wanted: String = QuestLog.handed_to(quest_id) if state == "ready" else quest["giver"]
		if npc_id == wanted:
			mon.report("quest", "high", true, "Dialog of %s has no row for %s" % [npc_id, quest_id],
				"A '%s' row" % ("Complete" if state == "ready" else "Quest"),
				"Rows: %s" % ", ".join(_dialog_buttons().map(func(b) -> String: return b.text)))
	await _close_windows()
	return result


## Presses TALK next to a townsperson. True when the dialog opened.
func _talk() -> bool:
	var near = hud.get("_nearby_npc")
	if near == null or not is_instance_valid(near):
		return false
	await _tap("talk")
	await _frames(3)
	var dialog: Control = _dialog()
	if dialog == null or not dialog.visible:
		mon.report("npc", "medium", false, "TALK next to %s opened no dialog" % near.get("npc_id"),
			"The dialog opens", "No dialog")
		return false
	rec.count("talks")
	return true


## Visits a townsperson and uses what they offer (shop, heal, storage,
## teleport, wishes), checking each one does what it says.
func _do_npc() -> String:
	var npcs: Array = tree.get_nodes_in_group("npcs")
	if npcs.is_empty():
		if rng.randf() < 0.5:
			return await _travel_on_foot(GameData.table("maps")["town"], 240.0)
		return "nothing_to_do"
	var npc: Node2D = npcs[rng.randi() % npcs.size()]
	if not await _walk_to(npc.global_position + Vector2(0, 70), 40.0, 30.0):
		return "timeout"
	await _frames(5)
	if not await _talk():
		return "failed"
	var buttons: Array = _dialog_buttons()
	if buttons.is_empty():
		mon.report("npc", "medium", true, "Dialog with no buttons", "At least Goodbye", "Empty")
		return "failed"
	var button: Button = buttons[rng.randi() % buttons.size()]
	var text: String = button.text
	var stats = player.stats
	var gold_before: int = stats.gold
	var map_before: String = stats.map_id
	await _press(button)
	if text.begins_with("Heal"):
		await _frames(2)
		if player.hp != player.max_hp:
			mon.report("npc", "medium", true, "Healing did not fill HP", "Full HP",
				"%d / %d" % [player.hp, player.max_hp])
	elif text.begins_with("Go to"):
		await _seconds(1.5)
		var regex := RegEx.new()
		regex.compile("\\(([0-9]+) G\\)")
		var fare_match: RegExMatch = regex.search(text)
		var fare: int = int(fare_match.get_string(1)) if fare_match != null else 0
		rec.count("teleports_tried")
		if gold_before >= fare and stats.map_id == map_before:
			mon.report("npc", "high", false, "Teleport did not move the hero (%s)" % text,
				"A new map after paying %d of %d gold" % [fare, gold_before], "Still in %s" % map_before)
	elif text.begins_with("Buy and sell"):
		await _shop()
	elif text.begins_with("Open my storage"):
		await _storage()
	elif text.begins_with("Toss in"):
		rec.count("wishes_tried")
		if stats.gold > gold_before:
			pass  # a gold prize can win more than it costs
	await _close_windows()
	return "used:" + text.get_slice(" ", 0).to_lower()


func _shop() -> void:
	var shop: Control = hud.get("_shop")
	if shop == null or not shop.visible:
		mon.report("npc", "medium", true, "Buy and sell opened no shop", "The shop window", "None")
		return
	var stats = player.stats
	for i in rng.randi_range(1, 3):
		var buys: Array = _buttons_in(shop).filter(func(b) -> bool: return b.text == "BUY")
		if buys.is_empty() or rng.randf() < 0.3:
			if not stats.bag.is_empty():
				var index: int = rng.randi() % stats.bag.size()
				var gold_before: int = stats.gold
				rec.action("sell", stats.bag[index].get("id", ""), mon.state())
				player.sell_from_bag(index)
				rec.count("sells")
				if stats.gold < gold_before:
					mon.report("npc", "high", true, "Selling lost gold", "Gold goes up",
						"%d -> %d" % [gold_before, stats.gold])
			continue
		var gold: int = stats.gold
		var bag_before: String = JSON.stringify(stats.bag)
		await _press(buys[rng.randi() % buys.size()])
		rec.count("buys")
		if stats.gold > gold:
			mon.report("npc", "high", true, "Buying gave gold", "Gold goes down or stays",
				"%d -> %d" % [gold, stats.gold])
		elif stats.gold < gold and JSON.stringify(stats.bag) == bag_before:
			mon.report("npc", "high", true, "Paid but got nothing", "The item in the bag",
				"Gold %d -> %d, bag unchanged" % [gold, stats.gold])


func _storage() -> void:
	var stats = player.stats
	var total_before: int = _item_total(stats)
	if not stats.bag.is_empty() and rng.randf() < 0.6:
		player.store_item(rng.randi() % stats.bag.size())
	elif not stats.storage.is_empty():
		player.take_stored(rng.randi() % stats.storage.size())
	await _frames(2)
	rec.count("storage_moves")
	if _item_total(stats) != total_before:
		mon.report("inventory", "high", true, "Items lost or made in storage",
			"Bag + storage hold the same items", "%d -> %d" % [total_before, _item_total(stats)])


static func _item_total(stats) -> int:
	var total: int = 0
	for stack in stats.bag + stats.storage:
		total += int(stack.get("count", 1))
	return total


func _buttons_in(root: Node) -> Array:
	var found: Array = []
	for child in root.find_children("*", "Button", true, false):
		if child.is_visible_in_tree() and not child.disabled:
			found.append(child)
	return found


func _do_inventory() -> String:
	return await BagAndSkills._do_inventory(self)


func _do_skill_tree() -> String:
	return await BagAndSkills._do_skill_tree(self)


func _do_stats() -> String:
	return await BagAndSkills._do_stats(self)


func _do_menu() -> String:
	hud.toggle_menu()
	await _frames(2)
	if not tree.paused:
		mon.report("ui", "medium", true, "Menu did not pause the game", "Paused", "Running")
	await _seconds_real(rng.randf_range(0.5, 2.5))
	hud.toggle_menu()
	await _frames(2)
	if tree.paused:
		mon.report("ui", "high", true, "Game stayed paused after closing the menu", "Running", "Paused")
		tree.paused = false  # QA recovery so the run goes on
	return "done"


## Waits real time (the game time stops while paused).
func _seconds_real(time: float) -> void:
	var until: int = Time.get_ticks_msec() + int(time * 1000.0)
	while Time.get_ticks_msec() < until:
		await tree.process_frame


func _do_dungeon() -> String:
	var dungeons: Array = MapGuide.maps().keys().filter(
		func(map_id) -> bool:
			return (
				MapGuide.maps()[map_id].has("dungeon")
				and _min_level(map_id) <= player.stats.level
				and MapGuide.next_map(player.stats.map_id, map_id) != ""
			)
	)
	if dungeons.is_empty():
		return "nothing_to_do"
	var target: String = dungeons[rng.randi() % dungeons.size()]
	var walked: String = await _travel_on_foot(target, 300.0)
	if player.stats.map_id != target:
		return "refused_or_" + walked
	rec.count("dungeon_runs")
	await _tap("auto_hunt")
	await _seconds(rng.randf_range(60.0, 150.0))
	if player.auto.hunting:
		await _tap("auto_hunt")
	return "fought"


func _do_recover() -> String:
	if player.stats.potions > 0:
		await _drink()
		return "potion"
	var threat: Node2D = _nearest_enemy(500.0)
	if threat != null:
		_steer((player.global_position - threat.global_position).normalized())
		await _seconds(3.0)
		_steer(Vector2.ZERO)
	await _seconds(4.0)  # health comes back slowly when not hit
	return "rested"


func _handle_death() -> void:
	rec.action("died", null, mon.state())
	rec.count("deaths")
	_release_all()
	player.auto.stop()
	if rng.randf() < 0.4:
		await _seconds_real(1.0)
		var screen: Control = hud.get("_death_screen")
		if screen != null and screen.visible:
			var buttons: Array = _buttons_in(screen)
			if not buttons.is_empty():
				await _press(buttons[0])
	var until: int = Time.get_ticks_msec() + 30000
	while player.is_dead and Time.get_ticks_msec() < until:
		await tree.physics_frame
	await _frames(5)


# --- edge cases (edge_cases.gd) -------------------------------------------------------

func _do_edge() -> String:
	return await EdgeCases.run(self)
