extends RefCounted
## The map memory part of the smoke test (Mor, 2026-12-05): a map stays as
## it was left. Killed monsters stay dead until their own respawn time, hurt
## ones keep their HP and place, loot stays on the ground, an opened chest
## stays open, and time runs while no one is there. Also: the MENU no longer
## stops the game. Kept between starts (U11, 2026-12-07): the world file
## brings the maps back after a restart, with the time that passed, the same
## elites, and without a bot's loot; a map changed by an update starts fresh.
## smoke_test.gd runs it near the end. t is the test itself.

const Pickup = preload("res://scripts/items/pickup.gd")
const MapMemory = preload("res://scripts/maps/map_memory.gd")
const GameScript = preload("res://scripts/game.gd")
const PICKUP_SCENE = preload("res://scenes/items/pickup.tscn")
const WORLD_PATH := "user://smoke_world_maps.cfg"

var t = null


func run(test, main, player, hud) -> void:
	t = test
	main.map_states.clear()
	main.change_map("field", "default")
	await t._frames(6)
	player.global_position = Vector2(1100, 760)
	var enemies: Array = _alive()
	enemies.sort_custom(func(a, b) -> bool:  # far from the hero, so it picks up no loot
		return a.global_position.distance_to(player.global_position) > \
			b.global_position.distance_to(player.global_position)
	)
	var total: int = t.get_nodes_in_group("enemies").size()
	var killed: Array = [_index(enemies[0]), _index(enemies[1])]
	enemies[0].take_damage(999999, Vector2.ZERO, false, player)
	enemies[1].take_damage(999999, Vector2.ZERO, false, player)
	enemies[2].take_damage(5)  # no attacker: it does not come after the hero
	var hurt_index: int = _index(enemies[2])
	var hurt_hp: int = enemies[2].hp
	var hurt_spot: Vector2 = enemies[2].global_position
	var respawn: float = enemies[0].respawn_seconds
	await t._frames(4)
	var loot: int = _loot(main).size()

	main.change_map("town", "default")
	await t._frames(10)
	main.change_map("field", "default")
	await t._frames(4)
	var by_index: Dictionary = {}
	for enemy in t.get_nodes_in_group("enemies"):
		by_index[_index(enemy)] = enemy
	t._check(
		killed.all(func(i) -> bool: return by_index[i].is_dead),
		"back on the meadow, the two killed slimes are still dead"
	)
	var hurt = by_index[hurt_index]
	t._check(
		not hurt.is_dead and hurt.hp == hurt_hp
		and hurt.global_position.distance_to(hurt_spot) < 40.0,
		"the hurt slime kept its HP (%d of %d) and its place" % [hurt.hp, hurt_hp]
	)
	t._check(
		loot > 0 and _loot(main).size() == loot,
		"the loot is still on the ground (%d pieces)" % loot
	)
	await t.create_timer(respawn + 1.0).timeout
	t._check(
		t.get_nodes_in_group("enemies").filter(func(e) -> bool: return not e.is_dead).size()
		== total,
		"the dead come back on their own clock"
	)

	# Time runs while no one is there: a long time away and all are back.
	for enemy in _alive().slice(0, 3):
		enemy.take_damage(999999, Vector2.ZERO, false, player)
	await t._frames(2)
	main.change_map("town", "default")
	await t._frames(4)
	main.map_states["field"]["left_ms"] -= roundi((respawn + 5.0) * 1000.0)
	main.change_map("field", "default")
	await t._frames(4)
	t._check(_alive().size() == total, "after a long time away, every monster is back")
	main.map_states.clear()
	await _check_kept(main, player, total, respawn)

	hud.toggle_menu()
	var before: int = Engine.get_physics_frames()
	await t._frames(3)
	t._check(
		not t.paused and Engine.get_physics_frames() > before,
		"the MENU does not stop the game"
	)
	hud.toggle_menu()


## A restart is a new game reading the world file: here the states in memory
## are dropped and read back from the file before the meadow is built again.
func _check_kept(main, player, total: int, respawn: float) -> void:
	GameScript.world_kept = true
	main.world_path = WORLD_PATH
	main.change_map("field", "default")
	await t._frames(6)
	player.global_position = Vector2(1100, 760)
	var enemies: Array = _alive()
	enemies.sort_custom(func(a, b) -> bool:
		return a.global_position.distance_to(player.global_position) > \
			b.global_position.distance_to(player.global_position)
	)
	var killed: int = _index(enemies[0])
	enemies[0].take_damage(999999, Vector2.ZERO, false, null)
	enemies[1].take_damage(5)
	var hurt: int = _index(enemies[1])
	var hurt_hp: int = enemies[1].hp
	enemies[2].make_elite("swift")
	var elite: int = _index(enemies[2])
	_drop(main, Vector2(2500, 1600), null)  # anyone's
	_drop(main, Vector2(2620, 1640), player)  # a bot's (only its owner may take it)
	await t._frames(2)
	main.change_map("town", "default")  # writes the file
	await t._frames(6)
	t._check(FileAccess.file_exists(WORLD_PATH), "leaving a map writes the world file")

	main.map_states = MapMemory.load_world(WORLD_PATH)  # as at the next start
	main.change_map("field", "default")
	await t._frames(4)
	var by_index: Dictionary = {}
	for enemy in t.get_nodes_in_group("enemies"):
		by_index[_index(enemy)] = enemy
	t._check(
		by_index[killed].is_dead and by_index[hurt].hp == hurt_hp
		and by_index[elite].is_elite and by_index[elite].elite_trait == "swift",
		"after a restart: the killed slime is dead, the hurt one has %d HP, the Swift elite"
		% by_index[hurt].hp + " is still a Swift elite"
	)
	t._check(
		_loot_near(main, Vector2(2500, 1600)) and not _loot_near(main, Vector2(2620, 1640)),
		"the loot on the ground is back, but not a bot's loot"
	)

	main.change_map("town", "default")
	await t._frames(6)
	var file := ConfigFile.new()
	file.load(WORLD_PATH)
	var left: int = int(file.get_value("field", "left_ms"))
	file.set_value("field", "left_ms", left - roundi((respawn + 600.0) * 1000.0))
	file.save(WORLD_PATH)
	main.map_states = MapMemory.load_world(WORLD_PATH)  # ten minutes closed
	main.change_map("field", "default")
	await t._frames(4)
	t._check(_alive().size() == total, "time runs while the game is closed: all are back")

	file.set_value("field", "signature", 1)  # as if an update changed the meadow
	file.save(WORLD_PATH)
	t._check(
		not MapMemory.load_world(WORLD_PATH).has("field")
		and MapMemory.load_world(WORLD_PATH).has("town"),
		"a map whose data changed starts fresh, the others are kept"
	)
	GameScript.world_kept = false
	main.map_states.clear()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(WORLD_PATH))


func _drop(main, spot: Vector2, owner) -> void:
	var pickup = PICKUP_SCENE.instantiate()
	pickup.set("amount", 7)
	pickup.set("lifetime", 600.0)
	pickup.set("owner_hero", owner)
	pickup.position = spot
	main.map.add_child(pickup)


func _loot_near(main, spot: Vector2) -> bool:
	return _loot(main).any(func(p) -> bool: return p.position.distance_to(spot) < 30.0)


func _index(enemy) -> int:
	return int(enemy.get_meta(&"memory_index", -1))


func _alive() -> Array:
	return t.get_nodes_in_group("enemies").filter(func(e) -> bool: return not e.is_dead)


func _loot(main) -> Array:
	return main.map.get_children().filter(
		func(c) -> bool: return c.get_script() == Pickup and not c.is_queued_for_deletion()
	)
