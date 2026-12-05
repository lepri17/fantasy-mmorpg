extends RefCounted
## The map memory part of the smoke test (Mor, 2026-12-05): a map stays as
## it was left. Killed monsters stay dead until their own respawn time, hurt
## ones keep their HP and place, loot stays on the ground, an opened chest
## stays open, and time runs while no one is there. Also: the MENU no longer
## stops the game. smoke_test.gd runs it near the end. t is the test itself.

const Pickup = preload("res://scripts/items/pickup.gd")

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
	main.map_states["field"]["left_msec"] -= roundi((respawn + 5.0) * 1000.0)
	main.change_map("field", "default")
	await t._frames(4)
	t._check(_alive().size() == total, "after a long time away, every monster is back")
	main.map_states.clear()

	hud.toggle_menu()
	var before: int = Engine.get_physics_frames()
	await t._frames(3)
	t._check(
		not t.paused and Engine.get_physics_frames() > before,
		"the MENU does not stop the game"
	)
	hud.toggle_menu()


func _index(enemy) -> int:
	return int(enemy.get_meta(&"memory_index", -1))


func _alive() -> Array:
	return t.get_nodes_in_group("enemies").filter(func(e) -> bool: return not e.is_dead)


func _loot(main) -> Array:
	return main.map.get_children().filter(
		func(c) -> bool: return c.get_script() == Pickup and not c.is_queued_for_deletion()
	)
