extends RefCounted
## Map memory (Mor, 2026-12-05): a map stays as it was left. The game will be
## online, where a map lives on whether or not this player is on it, so
## monsters that were hit keep their wounds, dead ones come back on their own
## clock, loot stays on the ground until it would have faded, and opened
## chests and used shrines stay so. Time runs while no one is there.
##
## game.gd keeps one state per map (not in the hero's save: the world is not
## the hero's, and online it will live on the server). Dungeons are not
## remembered: each entry is a new run.
##
## Kept between starts too (U11, 2026-12-07): game.gd writes the states to a
## world file (save_world) when the game is closed, sent to the background,
## left for the hero list, or the map changes, and reads it back at start
## (load_world). The clock is real time, so the world goes on while the game
## is closed. A map whose data changed in an update starts fresh, and a bot's
## loot is not written (the bot is gone after a restart).
##
## Only the things the map itself makes are remembered (numbered by game_map.gd
## with INDEX_META). Event monsters, invaders and roaming bosses come and go.

const Pickup := preload("res://scripts/items/pickup.gd")
const Slime := preload("res://scripts/enemies/slime.gd")
const PICKUP_SCENE := preload("res://scenes/items/pickup.tscn")

const INDEX_META := &"memory_index"
const GameData := preload("res://scripts/data/game_data.gd")


## Whether this map is remembered at all.
static func remembers(map: Node) -> bool:
	if map == null:
		return false
	var data = map.get("data")
	return data is Dictionary and not data.has("dungeon")


## The map as it is now.
static func snapshot(map: Node) -> Dictionary:
	var things: Dictionary = {}
	var loot: Array = []
	for child in map.get_children():
		if child.has_meta(INDEX_META) and not child.is_queued_for_deletion():
			var index: int = int(child.get_meta(INDEX_META))
			if child.get_script() == Slime:
				things[index] = _save_monster(child)
			elif child.has_method("save_state"):
				things[index] = child.save_state()
		elif child.get_script() == Pickup and not child.is_queued_for_deletion():
			var left: float = float(child.get("lifetime")) - float(child.get("_age"))
			if left > 0.0:
				loot.append({
					"kind": child.get("kind"), "item_id": child.get("item_id"),
					"amount": child.get("amount"), "stack": child.get("stack"),
					"pos": child.position, "left": left, "owner": child.get("owner_hero"),
				})
	return {"left_ms": now_ms(), "things": things, "loot": loot}


## Puts a newly built map back as the snapshot had it, with the time that
## passed since then.
static func restore(map: Node, state: Dictionary) -> void:
	# Never back in time: a clock set back counts as no time at all.
	var elapsed: float = maxf(0.0, (now_ms() - int(state["left_ms"])) / 1000.0)
	var things: Dictionary = state["things"]
	for child in map.get_children():
		if not child.has_meta(INDEX_META):
			continue
		var index: int = int(child.get_meta(INDEX_META))
		if not things.has(index):
			continue
		if child.get_script() == Slime:
			_restore_monster(child, things[index], elapsed)
		elif child.has_method("restore_state"):
			child.restore_state(things[index], elapsed)
	for each in state["loot"]:
		var left: float = float(each["left"]) - elapsed
		if left <= 0.0:
			continue  # it faded while no one was there
		var owner = each["owner"]
		if owner != null and not is_instance_valid(owner):
			continue  # a bot's loot, and the bot is gone
		var pickup: Node2D = PICKUP_SCENE.instantiate()
		pickup.set("kind", each["kind"])
		pickup.set("item_id", each["item_id"])
		pickup.set("amount", each["amount"])
		pickup.set("stack", each["stack"])
		pickup.set("lifetime", left)
		pickup.set("owner_hero", owner)
		pickup.position = each["pos"]
		map.add_child(pickup)


## What the map remembers of a monster.
static func _save_monster(monster) -> Dictionary:
	var state: Dictionary = {
		"dead": monster.is_dead, "hp": monster.hp, "elite": monster.is_elite,
		"trait": monster.elite_trait,
		"pos": [monster.global_position.x, monster.global_position.y],
	}
	if monster.is_dead:
		state["respawn_left"] = monster.respawn_left()
	return state


## A monster as it was left. Dead ones whose time came are back at home with
## full HP; the others wait out what is left. Live ones keep their wounds.
static func _restore_monster(monster, state: Dictionary, elapsed: float) -> void:
	var elite: bool = bool(state.get("elite", false))
	var elite_trait: String = str(state.get("trait", ""))
	if elite != monster.is_elite or (elite and elite_trait != monster.elite_trait):
		monster.clear_elite()
		if elite:
			monster.make_elite(elite_trait)  # the same elite as before, trait and all
	if state.get("dead", false):
		var left: float = float(state.get("respawn_left", 0.0)) - elapsed
		if left > 0.0:
			monster.lie_dead(left)
		return
	monster.hp = clampi(int(state.get("hp", monster.max_hp)), 1, monster.max_hp)
	var pos: Array = state["pos"]
	monster.global_position = Vector2(pos[0], pos[1])
	monster.get_node("HpBar").set_values(monster.hp, monster.max_hp)


## Now, in milliseconds of real time (the same clock after a restart).
static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


## What a map's data looks like now, to tell whether an update changed it.
static func signature(map_id: String) -> int:
	return JSON.stringify(GameData.table("maps")["maps"].get(map_id, {})).hash()


## Writes the states (map id -> snapshot) to a world file.
static func save_world(path: String, states: Dictionary) -> void:
	var file := ConfigFile.new()
	for map_id in states:
		var state: Dictionary = states[map_id]
		file.set_value(map_id, "signature", signature(map_id))
		file.set_value(map_id, "left_ms", int(state["left_ms"]))
		file.set_value(map_id, "things", state["things"])
		var loot: Array = []
		for each in state["loot"]:
			if each["owner"] == null:  # a bot's loot ends with the bot
				loot.append(each)
		file.set_value(map_id, "loot", loot)
	file.save(path)


## Reads a world file back: map id -> snapshot. Maps that are gone or whose
## data changed since are left out, so they start fresh.
static func load_world(path: String) -> Dictionary:
	var states: Dictionary = {}
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return states
	var maps: Dictionary = GameData.table("maps")["maps"]
	for map_id in file.get_sections():
		if not maps.has(map_id) or maps[map_id].has("dungeon"):
			continue
		if int(file.get_value(map_id, "signature", 0)) != signature(map_id):
			continue
		var things = file.get_value(map_id, "things", {})
		var loot = file.get_value(map_id, "loot", [])
		if not things is Dictionary or not loot is Array:
			continue
		states[map_id] = {
			"left_ms": int(file.get_value(map_id, "left_ms", now_ms())),
			"things": things, "loot": loot,
		}
	return states
