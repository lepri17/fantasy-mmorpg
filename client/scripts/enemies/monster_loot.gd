extends RefCounted
## What a monster drops when it dies (slime.gd _die): gold, its items
## (data/loot.json by family), quest items while a quest wants them, and gear.
## Gear is rare: a piece from the family's list now and then (elites: more
## often, better rarity), and the family's unique piece on its own small roll.
## A boss drops "gear_count" pieces, none below "min_rarity"; only a field boss
## (roaming_bosses.gd) can drop its unique piece, and a boss summoned in the
## admin panel drops nothing, so a test summon cannot be farmed.

const ItemDb := preload("res://scripts/items/item_db.gd")
const CombatRules := preload("res://scripts/combat/combat_rules.gd")
const MonsterElite := preload("res://scripts/enemies/monster_elite.gd")
const PICKUP_SCENE := preload("res://scenes/items/pickup.tscn")


static func on_death(monster, killer) -> void:
	if monster.source == "admin":
		return
	monster.call("_drop", "gold", randi_range(monster.gold_min, monster.gold_max))
	for drop in monster.drops:
		if monster.call("_for_player", drop["item"]) and randf() < float(drop["chance"]):
			monster.call("_drop", "item", 1, drop["item"])
	if killer != null and killer.has_method("quest_drops"):
		for drop in killer.call("quest_drops", monster.monster_id):  # only while a quest wants them
			if randf() < float(drop["chance"]):
				monster.call("_drop", "item", 1, drop["item"])
	gear(monster)


static func gear(monster) -> void:
	if monster.source == "admin":
		return
	var boss: Dictionary = monster.boss
	var gear_drops: Dictionary = monster.gear_drops
	var for_player := Callable(monster, "_for_player")
	var pool: Array = gear_drops.get("items", ItemDb.drop_pool(monster.level)).filter(for_player)
	var chance: float = float(gear_drops.get("chance", 0.0))
	var rolls: int = int(boss.get("rarity_rolls", 1))
	if monster.is_elite:
		var elite: Dictionary = CombatRules.settings["elite"]
		chance += float(elite.get("gear_chance", 0.0))
		rolls = maxi(rolls, int(elite.get("rarity_rolls", 1)))
	if boss.is_empty():
		chance *= float(MonsterElite.stage(monster).get("gear", 1.0))  # a stage II: more gear
	var dropped: int = 0
	if not pool.is_empty():
		for i in int(boss.get("gear_count", 1)):
			if randf() < chance:
				var piece: Dictionary = ItemDb.roll_gear(
					pool.pick_random(), rolls, boss.get("min_rarity", monster.lucky_rarity)
				)
				_piece(monster, piece, dropped)
				dropped += 1
	var signature: Dictionary = gear_drops.get("signature", {})
	if signature.is_empty() or not for_player.call(str(signature.get("item", ""))):
		return
	if not boss.is_empty() and monster.source != "field":
		return  # a quest's or a dungeon's boss: its unique piece only out in the world
	var odds: float = float(signature.get("elite_chance" if monster.is_elite else "chance", 0.0))
	if randf() < odds:
		var floor_rarity: String = str(signature.get("min_rarity", ""))
		_piece(monster, ItemDb.roll_gear(str(signature["item"]), rolls, floor_rarity), dropped)


static func _piece(monster, piece: Dictionary, index: int) -> void:
	var pickup: Node2D = PICKUP_SCENE.instantiate()
	pickup.set("kind", "item")
	pickup.set("item_id", piece["id"])
	pickup.set("stack", piece)
	pickup.set("lifetime", float(ItemDb.rarities[piece["rarity"]].get("ground_seconds", 60)))
	pickup.set("announce", true)  # a rare or unique piece says so as it lands
	var spread := Vector2(randf_range(-24.0, 24.0) + index * 28.0, randf_range(-16.0, 16.0))
	pickup.position = monster.position + spread
	var owner = monster.get("_loot_owner")
	if owner != null and is_instance_valid(owner):
		pickup.set("owner_hero", owner)
	monster.get_parent().call_deferred("add_child", pickup)
