extends Node
## QA bot: watches the running game every frame and checks its rules
## (invariants). It never changes the game: it only reads, and reports what is
## wrong through the recorder. The brain reads `stuck` to try to get free.

const PlayerStats = preload("res://scripts/player/player_stats.gd")
const ItemDb = preload("res://scripts/items/item_db.gd")
const QuestLog = preload("res://scripts/player/quest_log.gd")
const CombatRules = preload("res://scripts/combat/combat_rules.gd")
const GameData = preload("res://scripts/data/game_data.gd")
const QaCombatLog = preload("res://qa_bot/qa_combat_log.gd")

const CHECK_EVERY := 0.5
const SAVE_CHECK_EVERY := 30.0
const HEARTBEAT_EVERY := 5.0
const SUMMARY_EVERY := 60.0
const STUCK_WINDOW := 8.0
const STUCK_DISTANCE := 24.0
const SPIKE_MS := 500.0
const MAP_LOAD_GRACE := 5.0
const PERIODIC_SCREENSHOT := 600.0

var player = null
var hud = null
var game = null
var rec = null
var brain = null
## Set by the brain while it wants the hero to move (keys held or a walk on).
var wants_to_move: bool = false
var stuck: bool = false
var level_max: int = 1
var level_start: int = 1
var deaths_seen: int = 0

var _check_left: float = CHECK_EVERY
var _save_left: float = SAVE_CHECK_EVERY
var _beat_left: float = 0.0
var _summary_left: float = SUMMARY_EVERY
var _shot_left: float = 60.0
var _last_usec: int = 0
var _map_id: String = ""
var _map_since: float = 0.0
var _move_samples: Array = []  # [time, position, wanted]
var _hp_zero_for: float = 0.0
var _dead_for: float = 0.0
var _paused_alone: float = 0.0
var _on_exit_for: float = 0.0
var _perf: Dictionary = {}  # map id -> {frames, total_ms, max_ms, over_33, over_100, over_250}
var _node_base: Dictionary = {}  # map id -> nodes when first seen
var _reported_once: Dictionary = {}
var _transitions: Array = []


func setup(the_player, the_hud, the_game, recorder) -> void:
	player = the_player
	hud = the_hud
	game = the_game
	rec = recorder
	level_start = int(player.stats.level)
	level_max = level_start
	_map_id = String(player.stats.map_id)
	# the game's own combat log, which also keeps the hits for the damage check
	var log = QaCombatLog.new()
	player.combat_log = log
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps beating while the menu pauses
	_last_usec = Time.get_ticks_usec()


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var now_usec: int = Time.get_ticks_usec()
	var frame_ms: float = (now_usec - _last_usec) / 1000.0
	_last_usec = now_usec
	_track_frame(frame_ms)
	_track_map()
	_beat_left -= delta
	if _beat_left <= 0.0:
		_beat_left = HEARTBEAT_EVERY
		_heartbeat()
	if get_tree().paused:
		_check_pause(delta)
		return
	_paused_alone = 0.0
	_track_movement()
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_EVERY
		_check_hero(CHECK_EVERY)
		_check_items()
		_check_quests()
		_check_ui()
		_check_hits()
		_check_exit(CHECK_EVERY)
	_save_left -= delta
	if _save_left <= 0.0:
		_save_left = SAVE_CHECK_EVERY
		_check_save_round_trip()
	_summary_left -= delta
	if _summary_left <= 0.0:
		_summary_left = SUMMARY_EVERY
		write_summary(false)
	_shot_left -= delta
	if _shot_left <= 0.0:
		_shot_left = PERIODIC_SCREENSHOT
		rec.screenshot(get_tree(), "periodic_b%d_%d" % [rec.bot_id, int(rec.elapsed())])


func state() -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	var stats = player.stats
	return {
		"map": stats.map_id,
		"x": roundi(player.global_position.x),
		"y": roundi(player.global_position.y),
		"level": stats.level,
		"xp": stats.xp,
		"hp": player.hp,
		"max_hp": player.max_hp,
		"stamina": roundi(player.stamina),
		"gold": stats.gold,
		"dead": player.is_dead,
		"bag": stats.bag.size(),
		"behavior": brain.current if brain != null else "",
	}


## A problem found: the hero's save is written first, so its copy is current.
func report(
	category: String,
	severity: String,
	confirmed: bool,
	title: String,
	expected: String,
	actual: String,
	extra: Dictionary = {}
) -> void:
	var fresh: bool = rec.detail_wanted(category, title)
	if fresh and player != null and is_instance_valid(player) and not player.is_dead:
		player.call("_progress_changed")  # the game's own save, to the bot's own file
	rec.finding(category, severity, confirmed, title, expected, actual, state(), extra, get_tree())


## Some problems only need saying once per run (they would repeat every check).
func report_once(key: String, category: String, severity: String, confirmed: bool,
		title: String, expected: String, actual: String, extra: Dictionary = {}) -> void:
	if _reported_once.has(key):
		return
	_reported_once[key] = true
	report(category, severity, confirmed, title, expected, actual, extra)


# --- performance -----------------------------------------------------------

func _track_frame(frame_ms: float) -> void:
	var map_id: String = String(player.stats.map_id)
	var entry: Dictionary = _perf.get(
		map_id,
		{"frames": 0, "total_ms": 0.0, "max_ms": 0.0, "over_33": 0, "over_100": 0, "over_250": 0}
	)
	entry["frames"] += 1
	entry["total_ms"] += frame_ms
	entry["max_ms"] = maxf(float(entry["max_ms"]), frame_ms)
	if frame_ms > 33.0:
		entry["over_33"] += 1
	if frame_ms > 100.0:
		entry["over_100"] += 1
	if frame_ms > 250.0:
		entry["over_250"] += 1
	_perf[map_id] = entry
	var since_map: float = rec.elapsed() - _map_since
	if frame_ms > SPIKE_MS and since_map > MAP_LOAD_GRACE and rec.elapsed() > 30.0:
		report(
			"performance", "low", false,
			"Frame spikes over %d ms" % roundi(SPIKE_MS),
			"Frames under %d ms outside map loading" % roundi(SPIKE_MS),
			"One frame took %d ms in %s" % [roundi(frame_ms), map_id],
			{
				"frame_ms": frame_ms,
				"map": map_id,
				"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			}
		)


func _track_map() -> void:
	var map_id: String = String(player.stats.map_id)
	if map_id == _map_id:
		return
	var from: String = _map_id
	_map_id = map_id
	var took: float = rec.elapsed() - _map_since
	_map_since = rec.elapsed()
	_move_samples.clear()
	_transitions.append({"from": from, "to": map_id, "t": rec.elapsed(), "stay": took})
	rec.count("transitions")
	rec.action("map_entered", {"from": from, "to": map_id}, state())
	call_deferred("_check_arrival", map_id)


## After a map change: the game's map is the one the hero thinks it is in,
## and the hero stands inside it, not inside a wall or tree.
func _check_arrival(map_id: String) -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_instance_valid(player) or String(player.stats.map_id) != map_id:
		return
	var shown: String = String(game.map.map_id) if game.map != null else ""
	if shown != map_id:
		report("map_transition", "high", true, "Map shown is not the hero's map after a change",
			"game.map is %s" % map_id, "game.map is %s" % shown)
	var bounds: Rect2 = game.map.bounds() if game.map != null else Rect2()
	if bounds.size != Vector2.ZERO and not bounds.grow(64.0).has_point(player.global_position):
		report("map_transition", "high", true, "Hero arrived outside the map bounds",
			"Hero inside %s" % str(bounds), "Hero at %s" % str(player.global_position))
	if _inside_obstacle():
		report("map_transition", "medium", false, "Hero arrived inside an obstacle in %s" % map_id,
			"Hero arrives on open ground", "Hero overlaps a blocking body at arrival")
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	if not _node_base.has(map_id):
		_node_base[map_id] = nodes
	elif nodes > int(_node_base[map_id]) * 2 + 800:
		report_once("nodes_" + map_id, "performance", "medium", false,
			"Node count keeps growing in %s (possible leak)" % map_id,
			"About %d nodes, as on the first visit" % int(_node_base[map_id]),
			"%d nodes now" % nodes)


func _inside_obstacle() -> bool:
	var space: PhysicsDirectSpaceState2D = player.get_world_2d().direct_space_state
	var query := PhysicsPointQueryParameters2D.new()
	query.position = player.global_position
	query.collide_with_areas = false
	query.exclude = [player.get_rid()]
	for hit in space.intersect_point(query, 8):
		var body: Object = hit.get("collider")
		if body is StaticBody2D and (body as Node).is_in_group("obstacles"):
			return true
	return false


# --- the hero ----------------------------------------------------------------

func _track_movement() -> void:
	var now: float = rec.elapsed()
	var free_to_move: bool = (
		wants_to_move
		and not player.is_dead
		and not player.statuses.is_active("stun")
		and not _window_open()
	)
	_move_samples.append([now, player.global_position, free_to_move])
	while not _move_samples.is_empty() and now - float(_move_samples[0][0]) > STUCK_WINDOW:
		_move_samples.pop_front()
	if _move_samples.size() < 10 or now - float(_move_samples[0][0]) < STUCK_WINDOW * 0.9:
		stuck = false
		return
	var always_wanted: bool = _move_samples.all(func(sample) -> bool: return sample[2])
	var moved: float = 0.0
	var first: Vector2 = _move_samples[0][1]
	for sample in _move_samples:
		moved = maxf(moved, first.distance_to(sample[1]))
	stuck = always_wanted and moved < STUCK_DISTANCE


func _check_hero(step: float) -> void:
	var stats = player.stats
	var hp: int = int(player.hp)
	var max_hp: int = int(player.max_hp)
	if max_hp <= 0 or hp < 0 or hp > max_hp:
		report("invariant", "high", true, "Hero HP out of range",
			"0 <= HP <= max HP, and max HP > 0", "HP %d / %d" % [hp, max_hp])
	if player.stamina < -0.01 or player.stamina > player.max_stamina + 0.01:
		report("invariant", "medium", true, "Stamina out of range",
			"0 <= stamina <= max", "%.1f / %.1f" % [player.stamina, player.max_stamina])
	if not is_finite(player.global_position.x) or not is_finite(player.global_position.y):
		report("invariant", "critical", true, "Hero position is not a number",
			"Finite position", str(player.global_position))
	elif game.map != null and rec.elapsed() - _map_since > MAP_LOAD_GRACE:
		var bounds: Rect2 = game.map.bounds()
		if bounds.size != Vector2.ZERO and not bounds.grow(96.0).has_point(player.global_position):
			report("invariant", "high", true, "Hero walked out of the map",
				"Hero inside %s" % str(bounds), "Hero at %s" % str(player.global_position))
	_hp_zero_for = _hp_zero_for + step if hp == 0 and not player.is_dead else 0.0
	if _hp_zero_for >= 1.5:
		_hp_zero_for = -1000.0
		report("invariant", "high", true, "Hero has 0 HP but is not dead",
			"0 HP means the hero dies", "Alive with 0 HP for 1.5 s")
	if player.is_dead:
		_dead_for += step
		var limit: float = float(PlayerStats.rules.get("respawn_seconds", 5.0)) + 15.0
		if _dead_for > limit and _dead_for - step <= limit:
			report("death", "high", true, "Hero did not get up after dying",
				"Back on its feet after %d s" % int(PlayerStats.rules.get("respawn_seconds", 5)),
				"Still dead after %d s" % int(limit))
	else:
		_dead_for = 0.0
	if stats.gold < 0 or stats.xp < 0 or stats.level < 1:
		report("invariant", "high", true, "Negative gold or EXP, or level below 1",
			"gold >= 0, EXP >= 0, level >= 1",
			"gold %d, EXP %d, level %d" % [stats.gold, stats.xp, stats.level])
	if stats.level < level_max:
		report("progression", "high", true, "Level went down",
			"Level never goes down", "Level %d after %d" % [stats.level, level_max])
	level_max = maxi(level_max, int(stats.level))
	if stats.xp >= stats.xp_to_next() and stats.xp_to_next() > 0:
		report_once("xp_over", "progression", "medium", true, "EXP is above what the next level needs",
			"EXP below %d (it levels up)" % stats.xp_to_next(), "EXP %d" % stats.xp)
	if stats.skill_points() < 0:
		report_once("sp_negative", "skills", "high", true, "Negative skill points",
			"Skill points >= 0", "%d" % stats.skill_points())
	if stats.free_points() < 0:
		report_once("stat_negative", "progression", "high", true, "Negative stat points",
			"Stat points >= 0", "%d" % stats.free_points())


func _check_items() -> void:
	var stats = player.stats
	var items: Dictionary = GameData.table("items")["items"]
	if stats.bag.size() > PlayerStats.bag_size:
		report("inventory", "high", true, "Bag holds more stacks than it has room for",
			"At most %d stacks" % PlayerStats.bag_size, "%d stacks" % stats.bag.size())
	for stack in stats.bag:
		var item_id: String = String(stack.get("id", ""))
		if not items.has(item_id) or int(stack.get("count", 0)) < 1:
			report("inventory", "high", true, "Bad stack in the bag",
				"Known item with count >= 1", JSON.stringify(stack))
	for slot in stats.equipment:
		var worn: Dictionary = stats.equipment[slot]
		if worn.is_empty():
			continue
		var item_id: String = String(worn.get("id", ""))
		if not items.has(item_id):
			report("inventory", "high", true, "Unknown item worn",
				"Worn items exist in items.json", "%s in %s" % [item_id, slot])
		elif String(items[item_id].get("slot", slot)) != String(slot):
			report("inventory", "high", true, "Item worn in the wrong slot",
				"%s goes in %s" % [item_id, items[item_id].get("slot", "?")], "Worn in %s" % slot)
		if int(worn.get("plus", 0)) > 15 or int(worn.get("plus", 0)) < 0:
			report("inventory", "medium", true, "Upgrade level out of range",
				"+0 to +15", "+%d on %s" % [int(worn.get("plus", 0)), item_id])


func _check_quests() -> void:
	var stats = player.stats
	var today: String = QuestLog.today()
	for quest_id in stats.quests.active:
		if not QuestLog.list.has(quest_id):
			report("quest", "high", true, "Unknown quest is active",
				"Active quests exist in quests.json", quest_id)
			continue
		var progress: int = stats.quests.progress(quest_id, stats)
		var goal: int = stats.quests.goal_count(quest_id)
		# "collect" counts the bag and "level" the level: those may pass the goal
		# (the screens cap them). Counted goals must stop at the goal.
		var kind: String = String(QuestLog.list[quest_id]["goal"]["type"])
		var counted: bool = not kind in ["collect", "level"]
		if progress < 0 or (counted and progress > goal):
			report("quest", "medium", true, "Quest progress out of range",
				"0..%d for %s" % [goal, quest_id], "%d" % progress)
		var now: String = stats.quests.state(quest_id, stats, today)
		if not now in ["active", "ready"]:
			report_once("qstate_" + quest_id, "quest", "medium", true,
				"Active quest in an odd state", "active or ready", "%s: %s" % [quest_id, now])


func _window_open() -> bool:
	return bool(hud.call("_any_window_open")) if hud != null else false


## Windows: one at a time, inside the screen, and while one is open the round
## action buttons stay hidden (it covers them).
func _check_ui() -> void:
	if hud == null:
		return
	var open: Array = hud.call("_windows").filter(
		func(each) -> bool: return each != null and each.visible
	)
	if open.size() > 1:
		report_once("windows_%d" % open.size(), "ui", "medium", true,
			"More than one window open", "One window at a time",
			", ".join(open.map(func(each) -> String: return String(each.name))))
	if open.is_empty():
		return
	var shown: Array = get_tree().get_nodes_in_group("action_buttons").filter(
		func(button) -> bool: return button.visible
	)
	if not shown.is_empty():
		report("ui", "low", true, "Round action buttons show over an open window",
			"Action buttons hidden while %s is open" % open[0].name,
			"%d buttons visible" % shown.size())
	var screen := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).grow(4.0)
	for window in open:
		var rect: Rect2 = window.get_global_rect()
		if not screen.encloses(rect):
			report_once("offscreen_" + String(window.name), "ui", "low", true,
				"Window %s goes past the screen edge" % window.name,
				"Inside %s" % str(screen), str(rect))


func _check_pause(delta: float) -> void:
	var menu_open: bool = false
	var menu = hud.get("_menu") if hud != null else null
	if menu != null and menu.visible:
		menu_open = true
	if menu_open:
		_paused_alone = 0.0
		return
	_paused_alone += delta
	if _paused_alone > 3.0:
		_paused_alone = -1000.0
		report("ui", "high", true, "Game paused with no menu open",
			"The game is paused only while the menu shows", "Paused 3 s with the menu closed")


## Damage of each hero hit, against what the rules allow.
func _check_hits() -> void:
	var log = player.combat_log
	if not "qa_hits" in log:
		return
	var hits: Array = log.qa_hits
	if hits.is_empty():
		return
	log.qa_hits = []
	var ceiling: float = _damage_ceiling()
	for hit in hits:
		if hit.get("miss", false):
			continue
		var damage: int = int(hit.get("damage", 0))
		if damage < 1:
			report("damage", "high", true, "A hit did %d damage" % damage,
				"Every hit that lands does at least 1", JSON.stringify(hit))
		elif damage > ceiling * 3.0:
			report("damage", "high", true, "A hit did far more than the rules allow",
				"At most about %d" % roundi(ceiling), "%d" % damage, {"hit": hit})
		elif damage > ceiling * 1.25:
			report("damage", "medium", false, "A hit did more than the computed maximum",
				"At most about %d" % roundi(ceiling), "%d" % damage, {"hit": hit})


## The biggest hit the hero could do now: best multiplier, spread, crit,
## skill bonus, a blessing and Heartseeker's bonus on elites.
func _damage_ceiling() -> float:
	var stats = player.stats
	var best: float = float(CombatRules.settings.get("combo_finisher_multiplier", 1.6))
	for skill_id in player.class_skills():
		best = maxf(best, float(player.skill_entry(skill_id).get("damage_multiplier", 1.0)))
	var spread: float = 1.0 + float(CombatRules.settings.get("damage_spread", 0.2))
	var crit: float = (
		float(CombatRules.settings.get("crit_multiplier", 1.5)) + stats.total("crit_damage")
	)
	var bonus: float = 1.0 + maxf(float(player.get("_damage_bonus")), 0.5)
	return (
		stats.attack_damage() * best * (1.0 + stats.skill_damage_bonus())
		* spread * crit * bonus * 1.5 + 5.0
	)


## Standing in a road at the map's edge should take the hero to the next map.
func _check_exit(step: float) -> void:
	var on_exit: bool = false
	for portal in get_tree().get_nodes_in_group("portals"):
		if portal is Area2D and portal.overlaps_body(player):
			on_exit = true
	if on_exit and not player.is_dead and rec.elapsed() - _map_since > 2.0:
		_on_exit_for += step
	else:
		_on_exit_for = 0.0
	if _on_exit_for >= 6.0:
		_on_exit_for = -1000.0
		report("map_transition", "medium", false, "Hero stood on a map exit and stayed in %s"
			% player.stats.map_id, "The map changes (or a message says why not)",
			"6 s on the exit, same map")


## The save holds everything: saving and loading gives back the same hero.
func _check_save_round_trip() -> void:
	var before: Dictionary = player.stats.to_dict()
	var config := ConfigFile.new()
	for key in before:
		config.set_value("character", key, before[key])
	var temp_path: String = "user://qa_round_trip.cfg"
	if config.save(temp_path) != OK:
		report_once("save_write", "save", "high", true, "Could not write a save",
			"Save written", "ConfigFile.save failed")
		return
	var loaded := ConfigFile.new()
	loaded.load(temp_path)
	var data: Dictionary = {}
	for key in loaded.get_section_keys("character"):
		data[key] = loaded.get_value("character", key)
	var copy = PlayerStats.new()
	copy.from_dict(data)
	var after: Dictionary = copy.to_dict()
	rec.count("save_round_trips")
	var different: Array = []
	for key in before:
		if JSON.stringify(before[key]) != JSON.stringify(after.get(key)):
			different.append(key)
	if not different.is_empty():
		report("save", "high", true, "Save and load changes the hero",
			"The same hero after saving and loading", "Different: %s" % ", ".join(different),
			{"keys": different})


func _heartbeat() -> void:
	var data: Dictionary = state()
	data["bot"] = rec.bot_id
	data["segment"] = rec.segment
	data["elapsed"] = rec.elapsed()
	data["unix"] = Time.get_unix_time_from_system()
	data["fps"] = Engine.get_frames_per_second()
	data["memory_mb"] = snappedf(OS.get_static_memory_usage() / 1048576.0, 0.1)
	data["nodes"] = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	rec.write_json("status.json", data)


## Progression, coverage and performance, for the reports.
func write_summary(final: bool) -> void:
	var stats = player.stats
	var counters: Dictionary = stats.record.counters
	var visited: Array = []
	var kills: Dictionary = {}
	var talks: Array = []
	for key in counters:
		var name: String = String(key)
		if name.begins_with("visits:"):
			visited.append(name.trim_prefix("visits:"))
		elif name.begins_with("kills:"):
			kills[name.trim_prefix("kills:")] = int(counters[key])
		elif name.begins_with("talks:"):
			talks.append(name.trim_prefix("talks:"))
	if not String(stats.map_id) in visited:
		visited.append(String(stats.map_id))
	var perf: Dictionary = {}
	for map_id in _perf:
		var entry: Dictionary = _perf[map_id]
		perf[map_id] = entry.duplicate()
		perf[map_id]["avg_ms"] = snappedf(entry["total_ms"] / maxf(1.0, entry["frames"]), 0.01)
	rec.write_json("summary.json", {
		"bot": rec.bot_id,
		"final": final,
		"seed": rec.seed_value,
		"segment": rec.segment,
		"segment_seconds": rec.elapsed(),
		"class": stats.class_id,
		"level_start": level_start,
		"level_max": level_max,
		"level_now": stats.level,
		"advanced": stats.advanced,
		"xp": stats.xp,
		"gold": stats.gold,
		"maps_visited": visited,
		"kills": kills,
		"npcs_talked": talks,
		"quests_done": stats.quests.done.keys(),
		"quests_active": stats.quests.active.keys(),
		"skill_levels": stats.skill_levels,
		"skill_paths": stats.skill_paths,
		"learned_skills": stats.learned_skills,
		"game_counters": counters,
		"bot_counters": rec.counters,
		"performance": perf,
		"transitions": _transitions.slice(-50),
		"equipment": stats.equipment.keys().filter(
			func(slot) -> bool: return not stats.equipment[slot].is_empty()
		).map(func(slot) -> String: return "%s:%s" % [slot, stats.equipment[slot].get("id", "")]),
		"memory_mb": snappedf(OS.get_static_memory_usage() / 1048576.0, 0.1),
		"display": DisplayServer.get_name(),
	})
