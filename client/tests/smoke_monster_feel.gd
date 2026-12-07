extends RefCounted
## Monsters, gear and gold (2026-12-07, ROADMAP U5-U8):
## - every elite has a trait (monster_elite.gd): Swift, Armored, Brutal, Caller;
## - monsters that shoot sidestep between shots; the Golden Slime runs away;
##   the Gargoyle slams and the Mimic lunges once awake;
## - the Archer can buy gear of levels 10-12 in Lanternhold;
## - an upgrade costs more the higher it goes.
## smoke_test.gd runs it. t is the test itself.

const CombatRules = preload("res://scripts/combat/combat_rules.gd")
const GameData = preload("res://scripts/data/game_data.gd")
const ItemDb = preload("res://scripts/items/item_db.gd")
const SLIME_SCENE = preload("res://scenes/enemies/slime.tscn")

var t = null


func run(test, main, player, _hud) -> void:
	t = test
	main.change_map("field", "default")
	await t._frames(4)
	t._freeze(t.get_nodes_in_group("enemies"), true)
	await _check_traits(main)
	await _check_moves(main, player)
	_check_shop_and_upgrades()


func _check_traits(main) -> void:
	var elite: Dictionary = CombatRules.settings["elite"]
	var all_traits: Dictionary = elite["traits"]
	var slime = _spawn(main, "green_slime", Vector2(600, 600))
	await t._frames(2)
	var seen: Dictionary = {}
	for id in all_traits:
		elite["traits"] = {id: all_traits[id]}  # one at a time, to see each
		slime.call("_load_monster_data")
		slime.call("_clear_elite")
		slime.make_elite()
		seen[id] = {
			"name": slime.display_name, "speed": slime.move_speed, "taken": slime.damage_taken,
			"slam": not slime.special.is_empty(), "pack": slime.pack_radius,
		}
	elite["traits"] = all_traits
	var base_speed: float = float(GameData.table("monsters")["green_slime"]["move_speed"])
	t._check(
		(
			seen["swift"]["name"] == "Elite Swift Slime" and seen["swift"]["speed"] > base_speed
			and seen["armored"]["taken"] < 1.0 and seen["armored"]["speed"] < base_speed
			and seen["brutal"]["slam"] and seen["caller"]["pack"] > 500.0
		),
		"each elite trait does its part: Swift is faster, Armored takes less, Brutal slams, "
		+ "Caller wakes monsters far round it"
	)
	elite["traits"] = {"armored": all_traits["armored"]}
	slime.call("_load_monster_data")
	slime.call("_clear_elite")
	slime.make_elite()
	elite["traits"] = all_traits
	var before: int = slime.hp
	slime.take_damage(100)
	t._check(before - slime.hp == 60, "an Armored elite takes 60 of 100 (%d)" % (before - slime.hp))
	slime.queue_free()


func _check_moves(main, player) -> void:
	var monsters: Dictionary = GameData.table("monsters")
	t._check(
		monsters["stone_gargoyle"].has("special") and monsters["mimic"].has("charge"),
		"awake, a Gargoyle slams the ground and a Mimic lunges, with warnings"
	)
	player.global_position = Vector2(700, 900)
	var golden = _spawn(main, "golden_slime", player.global_position + Vector2(150, 0))
	await t._frames(3)
	golden.take_damage(1, player.global_position, false, player)
	var start: float = golden.global_position.distance_to(player.global_position)
	await t._frames(40)
	t._check(
		golden.global_position.distance_to(player.global_position) > start + 20.0,
		"the Golden Slime runs from the hero"
	)
	golden.queue_free()
	var shroom = _spawn(main, "spore_shroom", player.global_position + Vector2(200, 0))
	await t._frames(3)
	shroom.take_damage(1, player.global_position, false, player)
	var spot: Vector2 = shroom.global_position
	player.set_physics_process(false)
	await t._frames(50)
	player.set_physics_process(true)
	t._check(
		absf(shroom.global_position.y - spot.y) > 12.0,
		"a Spore Shroom in range sidesteps between shots (%d px)"
		% absf(shroom.global_position.y - spot.y)
	)
	shroom.queue_free()
	await t._frames(1)


func _check_shop_and_upgrades() -> void:
	var tamsin: Dictionary = GameData.table("npcs")["lh_outfitter"]
	var archer_gear: Array = tamsin["shop"].filter(
		func(id): return ItemDb.usable_by(id, "archer") and ItemDb.required_level(id) >= 10
	)
	t._check(
		archer_gear.size() >= 4,
		"Tamsin in Lanternhold sells the Archer gear of levels 10-12 (%s)" % str(archer_gear)
	)
	var piece: Dictionary = ItemDb.gear("ironwood_bow")
	piece["plus"] = 9
	var to_ten: int = ItemDb.upgrade_cost(piece)
	piece["plus"] = 2
	var to_three: int = ItemDb.upgrade_cost(piece)
	t._check(
		to_ten > to_three * 10,
		"an upgrade costs much more high up: +10 %d gold, +3 %d gold" % [to_ten, to_three]
	)


func _spawn(main, monster_id: String, at: Vector2):
	var monster = SLIME_SCENE.instantiate()
	monster.set("monster_id", monster_id)
	monster.set("respawns", false)
	monster.position = at
	main.map.add_child(monster)
	return monster
