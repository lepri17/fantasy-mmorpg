extends RefCounted
## Field bosses (roaming_bosses.gd): three bosses, each in its own land, rare
## (45 to 120 minutes). A boss appears in one of its maps and stays until it
## is beaten; it is there when the hero walks in; one of each at most; kept
## between starts. A quest boss and an admin summon are not field bosses.
## Beaten past half its HP, a boss gets a second, warned attack.
## smoke_test.gd runs it; t is the test.

const RoamingBosses = preload("res://scripts/world/roaming_bosses.gd")
const GameData = preload("res://scripts/data/game_data.gd")

var t = null


func run(test, main, player, _hud) -> void:
	t = test
	_check_few(main.bosses)
	await _check_clock(main, main.bosses)
	await _check_walk_in(main, main.bosses)
	await _check_fight(main, player, main.bosses)
	await _check_admin(main, player)
	main.change_map("town")
	await t._frames(3)


func _check_few(roaming) -> void:
	var ids: Array = roaming.bosses.keys()
	ids.sort()
	t._check(
		ids == ["frost_wyrm", "slime_king", "stormcrest_roc"],
		"three roaming bosses, one for every few maps (%s)" % str(ids)
	)
	var placed: Array = []
	var maps: Dictionary = GameData.table("maps")["maps"]
	var monsters: Dictionary = GameData.table("monsters")
	for map_id in maps:
		for thing in maps[map_id].get("objects", []):
			if thing.get("type") == "monster" and monsters[thing["id"]].has("boss"):
				placed.append(thing["id"])
	t._check(placed.is_empty(), "no map keeps a boss there all the time (%s)" % str(placed))
	t._check(
		roaming.bosses.values().all(func(state): return float(state["wait"]) >= 45 * 60.0),
		"each field boss is rare: 45 minutes or more before it comes"
	)
	var lands: Array = [
		roaming.maps_of("slime_king"), roaming.maps_of("stormcrest_roc"), roaming.maps_of("frost_wyrm")
	]
	t._check(
		lands == [["field_3", "forest"], ["ridge"], ["frostfang"]],
		"each boss comes only to its own land: slimes' meadow and woods, the ridge, the hollow"
	)


func _check_clock(main, roaming) -> void:
	main.change_map("forest", "west")
	await t._frames(3)
	RoamingBosses.enabled = true
	roaming.bosses["slime_king"]["wait"] = 0.05
	await t._frames(5)
	RoamingBosses.enabled = false
	var state: Dictionary = roaming.bosses["slime_king"]
	t._check(
		roaming.is_out("slime_king") and state["map"] in ["field_3", "forest"],
		"when its wait is over, the Slime King appears in one of its maps (%s)" % state["map"]
	)
	RoamingBosses.enabled = true
	for i in 30:  # half a second: it does not leave, and no second one comes
		roaming.appear("slime_king")
		await t._frames(1)
	RoamingBosses.enabled = false
	var kings: Array = t.get_nodes_in_group("bosses").filter(
		func(b) -> bool: return b.get("monster_id") == "slime_king"
	)
	t._check(
		roaming.is_out("slime_king") and kings.size() <= 1,
		"it stays until it is beaten, and there is never a second Slime King (%d)" % kings.size()
	)
	roaming.leave("slime_king")
	t._check(
		not roaming.is_out("slime_king") and float(state["wait"]) >= 45 * 60.0,
		"beaten (or gone), the next one is 45 minutes or more away (%d s)" % state["wait"]
	)
	await _check_saved(roaming)


## The bosses are kept between starts: where one stands, its HP, and the wait
## of the others, in real time.
func _check_saved(roaming) -> void:
	var path := "user://smoke_bosses.cfg"
	roaming.appear("stormcrest_roc", "ridge")
	roaming.bosses["stormcrest_roc"]["hp"] = 1234
	roaming.bosses["slime_king"]["wait"] = 3000.0
	roaming.save_to(path)
	var again = RoamingBosses.new()
	again.bosses = {}
	for id in roaming.bosses:
		again.bosses[id] = {"wait": 99999.0, "map": "", "spot": Vector2.ZERO, "hp": -1}
	again.load_from(path)
	var roc: Dictionary = again.bosses["stormcrest_roc"]
	t._check(
		(
			roc["map"] == "ridge" and int(roc["hp"]) == 1234
			and roc["spot"].distance_to(roaming.bosses["stormcrest_roc"]["spot"]) < 1.0
			and absf(float(again.bosses["slime_king"]["wait"]) - 3000.0) < 5.0
		),
		"saved and read back: the Roc still on the ridge with its HP, the King's wait goes on"
	)
	again.free()
	roaming.leave("stormcrest_roc")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _check_walk_in(main, roaming) -> void:
	main.change_map("town")
	await t._frames(3)
	roaming.appear("stormcrest_roc", "ridge")
	t._check(
		roaming.is_out("stormcrest_roc") and roaming.node_of("stormcrest_roc") == null,
		"a boss can come out in another map, away from the hero"
	)
	main.change_map("ridge", "west")
	await t._frames(3)
	var roc = roaming.node_of("stormcrest_roc")
	t._check(
		(
			roc != null
			and roc.is_in_group("bosses")
			and RoamingBosses.spots("ridge").any(
				func(spot): return spot.distance_to(roc.global_position) < 40.0
			)
		),
		"walking into its map, the hero finds it at one of the boss spots"
	)
	roaming.leave("stormcrest_roc")
	await t._frames(2)
	t._check(
		t.get_nodes_in_group("bosses").is_empty() and not roaming.is_out("stormcrest_roc"),
		"then it leaves the map"
	)


func _check_fight(main, player, roaming) -> void:
	main.change_map("frostfang", "south")
	await t._frames(3)
	roaming.appear("frost_wyrm", "frostfang")
	var wyrm = roaming.node_of("frost_wyrm")
	t._check(wyrm != null and wyrm.level == 23, "the Frost Wyrm appears in Frostfang Hollow")
	if wyrm == null:
		return
	wyrm.set_physics_process(false)
	t._check(
		wyrm.source == "field" and wyrm.moves.swoop.is_empty(),
		"the field Wyrm starts with its breath only"
	)
	wyrm.take_damage(wyrm.hp - wyrm.max_hp / 3, Vector2.ZERO, false, player)
	await t._frames(2)
	t._check(
		not wyrm.moves.swoop.is_empty() and wyrm.moves.swoop.has("warning_seconds"),
		"past half its HP it takes wing too: a second phase, with a warning circle"
	)
	await t._frames(3)
	t._check(
		roaming.is_out("frost_wyrm") and roaming.node_of("frost_wyrm") == wyrm
		and int(roaming.bosses["frost_wyrm"]["hp"]) == wyrm.hp,
		"a boss stays in its fight, and its HP is kept"
	)
	roaming.leave("frost_wyrm")
	await t._frames(2)


## A boss summoned in the admin panel is for testing: beaten, it drops nothing.
func _check_admin(main, player) -> void:
	main.change_map("field", "default")
	await t._frames(3)
	main.admin_summon("slime_king")
	await t._frames(2)
	var king = null
	for boss in t.get_nodes_in_group("bosses"):
		if boss.get("monster_id") == "slime_king":
			king = boss
	t._check(king != null and king.source == "admin", "the admin panel summons a test Slime King")
	if king == null:
		return
	king.set_physics_process(false)
	var before: int = t.get_nodes_in_group("pickups").size()
	king.take_damage(king.hp + 99999, Vector2.ZERO, false, player)
	await t._frames(3)
	t._check(
		king.is_dead and t.get_nodes_in_group("pickups").size() == before,
		"beaten, the admin's boss drops no gold, items or gear: no farming it"
	)

