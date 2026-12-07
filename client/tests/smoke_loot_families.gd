extends RefCounted
## Loot by monster family (data/loot.json, 2026-12-07): each family drops its
## own gear list and its own unique piece; gear is rare; a treasure (Rare or
## better, or a unique) is announced when it lands and when it is picked up,
## with a note that opens the bag on it. smoke_test.gd runs it.

const PlayerStats = preload("res://scripts/player/player_stats.gd")
const ItemDb = preload("res://scripts/items/item_db.gd")
const GameData = preload("res://scripts/data/game_data.gd")

var t = null


func run(test, main, player, hud) -> void:
	t = test
	var saved: Dictionary = player.stats.to_dict()
	var monsters: Dictionary = GameData.table("monsters")
	var loot: Dictionary = GameData.table("loot")
	var green: Dictionary = monsters["green_slime"]
	t._check(
		(
			green.get("family") == "slimes"
			and "short_bow" in green["gear_drops"]["items"]
			and green["gear_drops"]["signature"]["item"] == "jellystring_bow"
			and float(green["gear_drops"]["chance"]) < 0.01
			and monsters.keys().all(func(id) -> bool: return monsters[id].has("family"))
		),
		"every monster has a family; slimes drop their own list and the Jellystring Bow, rarely"
	)
	t._check(
		(
			not "jellystring_bow" in ItemDb.drop_pool(3)
			and ItemDb.is_unique("jellystring_bow")
			and loot["families"].size() >= 8
		),
		"a unique piece only drops as its family's signature, never from a level's pool"
	)

	main.change_map("field", "default")
	await t._frames(4)
	_archer(player, hud)
	var slime = _a_slime(t, "green_slime")
	slime.set("_player", player)
	player.global_position = slime.global_position + Vector2(0, 600)  # loot out of reach

	# The family's gear: only from its list, only for the hero's class.
	var table: Dictionary = slime.gear_drops.duplicate(true)
	slime.gear_drops["chance"] = 1.0
	slime.gear_drops["signature"] = {}
	var pieces: Array = []
	for i in 20:
		var before: Array = t.get_nodes_in_group("pickups")
		slime.call("_maybe_drop_gear")
		await t._frames(1)
		for pickup in t.get_nodes_in_group("pickups"):
			if not pickup in before:
				pieces.append(pickup.get("stack"))
				pickup.queue_free()
	t._check(
		(
			pieces.size() == 20
			and pieces.all(func(p) -> bool: return p["id"] in table["items"])
			and pieces.all(func(p) -> bool: return ItemDb.usable_by(p["id"], "archer"))
		),
		"a slime's gear comes from the slimes' list, for the Archer only"
	)

	# The signature piece: a unique, announced as it lands.
	var said: Array = []
	var listen := func(text: String, _color: Color) -> void: said.append(text)
	player.message.connect(listen)
	slime.gear_drops["chance"] = 0.0
	slime.gear_drops["signature"] = {
		"item": "jellystring_bow", "chance": 1.0, "elite_chance": 1.0, "min_rarity": "uncommon"
	}
	var before_sig: Array = t.get_nodes_in_group("pickups")
	slime.call("_maybe_drop_gear")
	await t._frames(2)
	var bow = null
	for pickup in t.get_nodes_in_group("pickups"):
		if not pickup in before_sig:
			bow = pickup
	t._check(
		(
			bow != null and bow.get("stack")["id"] == "jellystring_bow"
			and ItemDb.rarity_rank(bow.get("stack")["rarity"]) >= ItemDb.rarity_rank("uncommon")
			and bow.has_beam()
			and said.any(func(s) -> bool: return "Unique Jellystring Bow dropped" in s)
		),
		"the Jellystring Bow drops as a unique: a beam, its name and a line in the log"
	)
	slime.gear_drops = table

	# Picked up: the note at the top, and a tap opens the bag on it.
	if bow != null:
		player.global_position = bow.global_position
		await t._frames(8)
	var note = hud.get_node_or_null("TreasureNote")
	t._check(
		note != null and note.visible and "Jellystring Bow" in note.get("_button").text,
		"picking it up shows a note: UNIQUE Jellystring Bow, tap to see"
	)
	if note != null:
		note.open()
		await t._frames(2)
	var inventory = hud.get_node("Inventory")
	var shown: String = inventory.get("_name_label").text if inventory.visible else ""
	t._check(
		inventory.visible and "Jellystring Bow" in shown,
		"the tap opens the bag with the bow picked, its numbers showing (%s)" % shown
	)
	if inventory.visible:
		hud.toggle_inventory()
	player.message.disconnect(listen)

	# A Warrior never gets the Archer's unique.
	player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": "warrior", "name": "W"})
	slime.gear_drops["chance"] = 0.0
	slime.gear_drops["signature"] = {
		"item": "jellystring_bow", "chance": 1.0, "elite_chance": 1.0, "min_rarity": "uncommon"
	}
	var before_w: Array = t.get_nodes_in_group("pickups")
	slime.call("_maybe_drop_gear")
	await t._frames(1)
	t._check(
		t.get_nodes_in_group("pickups").filter(func(p) -> bool: return not p in before_w).is_empty(),
		"a Warrior's kill never drops the Archer's unique"
	)
	slime.gear_drops = table

	player.stats.from_dict(saved)
	player.call("_load_tuning")
	player.call("_apply_look")
	player.call("_limits_changed")
	hud.call("_refresh_progress")


func _archer(player, hud) -> void:
	player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": "archer", "name": "Loot"})
	player.stats.level = 5
	player.call("_load_tuning")
	player.call("_limits_changed")
	hud.call("_refresh_progress")


static func _a_slime(tree, monster_id: String):
	for enemy in tree.get_nodes_in_group("enemies"):
		if enemy.get("monster_id") == monster_id and not enemy.is_dead:
			return enemy
	return null
