extends Node
## Field bosses (Mor, 2026-12-07): rare, and an event to find. Three bosses,
## each only in its own land (the slimes' meadow and woods, the ridge, the
## hollow), at that map's "boss_spots" (maps.json). A monster whose "boss" in
## monsters.json has a "roam" part waits a long random time ("wait":
## [shortest, longest] seconds, 45 to 120 minutes by boss), then appears in
## one of its "maps" and stays there until it is beaten; only then does the
## next wait start. One of each at most. The clock runs in real time, also
## while the game is closed, and the bosses (where, when, their HP) are kept
## in a file of the device (save_path), so they are there on the next start.
##
## Other bosses are not this: a quest brings its own (game.gd
## spawn_quest_targets, no waiting), a dungeon has one at its end, and the
## admin panel summons one with no loot. slime.gd "source" tells them apart.
## game.gd makes this node and calls map_arrived() each time a map comes in.

const Scope = preload("res://scripts/scope.gd")
const GameData := preload("res://scripts/data/game_data.gd")
const Burst := preload("res://scripts/combat/burst.gd")
const SLIME_SCENE_PATH := "res://scenes/enemies/slime.tscn"

## Off in the smoke test and the screenshots: there a boss comes only when
## appear() is called, and nothing is read or written.
static var enabled: bool = true

## Where the bosses are kept between starts ("" = not kept). game.gd gives a
## ghost player's game a file of its own.
var save_path: String = "user://world_bosses.cfg"
## boss id -> {"wait": seconds before it appears (while away), "map": the map
## it is in ("" while away), "spot": where it stands, "hp": its HP (-1 = full)}
var bosses: Dictionary = {}
var _game = null
var _here: Dictionary = {}  # boss id -> its node in the map shown now


func setup(game) -> void:
	_game = game
	var monsters: Dictionary = GameData.table("monsters")
	for id in monsters:
		var roam: Dictionary = monsters[id].get("boss", {}).get("roam", {})
		if not roam.is_empty():
			bosses[id] = {"wait": _roll(roam["wait"]), "map": "", "spot": Vector2.ZERO, "hp": -1}
	if enabled:
		load_from(save_path)


func _process(delta: float) -> void:
	for id in bosses:
		var state: Dictionary = bosses[id]
		var node = _here.get(id)
		if node != null and (not is_instance_valid(node) or node.get("is_dead")):
			_here.erase(id)
			if is_instance_valid(node):  # beaten: now the long wait starts
				_rest(id)
				continue
			node = null
		if node != null:
			state["hp"] = node.hp
		if state["map"] == "" and enabled:
			state["wait"] -= delta
			if state["wait"] <= 0.0:
				appear(id)


## Brings a boss out now in map_id (else in one of its maps, at random), at a
## random one of that map's boss spots. The clock calls this; so can a test.
func appear(id: String, map_id: String = "") -> void:
	var maps: Array = maps_of(id)
	if map_id == "":
		map_id = maps.pick_random()
	if not map_id in maps or spots(map_id).is_empty() or is_out(id):
		if not is_out(id):
			push_error("%s does not come to %s" % [id, map_id])
		return
	var state: Dictionary = bosses[id]
	state["map"] = map_id
	state["spot"] = spots(map_id).pick_random()
	state["hp"] = -1
	var map_name: String = _maps()[map_id]["name"]
	if _game.map.map_id == map_id:
		_make(id)
		_tell("%s appears!" % _name(id), "Right here, in %s" % map_name)
	elif _game.map.map_id in maps:
		_tell("%s appears!" % _name(id), "Somewhere in %s" % map_name)
	save()


## Takes a boss away (tests, and an admin reset): it waits again.
func leave(id: String) -> void:
	var node = node_of(id)
	_here.erase(id)
	if node != null and not node.get("is_dead"):
		Burst.spawn(node.get_parent(), node.position, Color(0.86, 0.88, 0.96), 40, 240.0)
		node.queue_free()
	_rest(id)


## A map came in: a boss that is out in it stands at its spot, with the HP it
## had. Returns the boss's name ("" if none), for the map's banner.
func map_arrived(map_id: String) -> String:
	_here.clear()
	var names: Array = []
	for id in bosses:
		if bosses[id]["map"] == map_id:
			_make(id)
			names.append(_name(id))
	save()
	return ", ".join(names)


## The maps that are a boss's own land: the only ones it comes to.
func maps_of(id: String) -> Array:
	return _roam(id)["maps"]


## True while the boss is out, in some map.
func is_out(id: String) -> bool:
	return bosses.has(id) and bosses[id]["map"] != ""


## The boss in the map shown now, or null.
func node_of(id: String):
	var node = _here.get(id)
	return node if node != null and is_instance_valid(node) else null


## Where a boss can appear in a map (maps.json "boss_spots").
static func spots(map_id: String) -> Array:
	var points: Array = []
	for spot in _maps()[map_id].get("boss_spots", []):
		points.append(Vector2(spot[0], spot[1]))
	return points


# --- kept between starts -----------------------------------------------------

## Writes the bosses: where each is, its HP, and when (in real time) the next
## one comes, so the wait goes on while the game is closed.
func save() -> void:
	if enabled and save_path != "":
		save_to(save_path)


func save_to(path: String) -> void:
	var file := ConfigFile.new()
	var now: float = Time.get_unix_time_from_system()
	for id in bosses:
		var state: Dictionary = bosses[id]
		file.set_value(id, "map", state["map"])
		file.set_value(id, "spot", [state["spot"].x, state["spot"].y])
		file.set_value(id, "hp", int(state["hp"]))
		# Whole seconds: a float here is written with too few digits for a date.
		file.set_value(id, "comes_at", int(now + maxf(0.0, float(state["wait"]))))
	file.save(path)


## Reads the bosses back. One whose time came while the game was closed
## appears as soon as the clock runs.
func load_from(path: String) -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	var now: float = Time.get_unix_time_from_system()
	for id in bosses:
		if not file.has_section(id):
			continue
		var state: Dictionary = bosses[id]
		var map_id: String = str(file.get_value(id, "map", ""))
		var spot: Array = file.get_value(id, "spot", [0, 0])
		if map_id in maps_of(id):
			state["map"] = map_id
			state["spot"] = Vector2(float(spot[0]), float(spot[1]))
			state["hp"] = int(file.get_value(id, "hp", -1))
		# Never longer than its longest wait: a clock set back cannot hold it.
		var longest: float = float(_roam(id)["wait"][1])
		state["wait"] = clampf(float(file.get_value(id, "comes_at", now)) - now, 0.0, longest)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED]:
		save()


func _make(id: String) -> void:
	var boss: Node2D = load(SLIME_SCENE_PATH).instantiate()
	boss.set("monster_id", id)
	boss.set("respawns", false)
	boss.set("source", "field")
	boss.position = bosses[id]["spot"]
	_game.map.add_child(boss)
	if int(bosses[id]["hp"]) > 0:
		boss.hp = mini(int(bosses[id]["hp"]), boss.max_hp)  # as the hero left it
		boss.get_node("HpBar").set_values(boss.hp, boss.max_hp)
	_here[id] = boss
	Burst.spawn(_game.map, boss.position, Color(1.0, 0.86, 0.4), 50, 260.0)


func _rest(id: String) -> void:
	bosses[id]["map"] = ""
	bosses[id]["hp"] = -1
	bosses[id]["wait"] = _roll(_roam(id)["wait"])
	save()


func _tell(title: String, subtitle: String) -> void:
	Scope.call_group(self, "hud", "show_banner", [title, subtitle])


func _roam(id: String) -> Dictionary:
	return GameData.table("monsters")[id]["boss"]["roam"]


func _name(id: String) -> String:
	return GameData.table("monsters")[id]["name"]


static func _maps() -> Dictionary:
	return GameData.table("maps")["maps"]


static func _roll(span: Array) -> float:
	return randf_range(float(span[0]), float(span[1]))
