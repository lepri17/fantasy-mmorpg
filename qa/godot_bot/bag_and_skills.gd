extends RefCounted
## QA bot: the bag (wear, take off, use, sort, upgrade, drop), the skill tree
## (raise, paths, reset) and stat points. Each step checks the game kept its
## rule (a piece worn, a point spent, a level raised) and reports if not.

const PlayerStats = preload("res://scripts/player/player_stats.gd")
const SkillTree = preload("res://scripts/player/skill_tree.gd")
const ItemDb = preload("res://scripts/items/item_db.gd")
const GameData = preload("res://scripts/data/game_data.gd")


## The bag: wear, take off, drink, sort, upgrade, drop and pick up again.
static func _do_inventory(b) -> String:
	await b._tap("inventory")
	await b._frames(2)
	var panel: Control = b.hud.get("_inventory")
	if panel == null or not panel.visible:
		b.mon.report("ui", "medium", true, "I did not open the bag", "The bag window", "Not shown")
		return "failed"
	var stats = b.player.stats
	var result: String = "looked"
	for i in b.rng.randi_range(1, 4):
		var choice: String = b._weighted({"equip": 30.0, "unequip": 10.0, "use": 12.0, "sort": 8.0,
			"upgrade": 15.0, "drop": 8.0})
		b.rec.count("inventory:" + choice)
		result = choice
		match choice:
			"equip":
				var gear: Array = []
				for index in stats.bag.size():
					if ItemDb.is_gear(String(stats.bag[index]["id"])):
						gear.append(index)
				if gear.is_empty():
					continue
				var index: int = gear[b.rng.randi() % gear.size()]
				var item_id: String = String(stats.bag[index]["id"])
				var can_wear: bool = _can_wear(b, item_id)
				var slot: String = String(
					GameData.table("items")["items"].get(item_id, {}).get("slot", "")
				)
				var had: String = String(stats.equipment.get(slot, {}).get("id", ""))
				b.rec.action("equip", {"item": item_id, "can_wear": can_wear}, b.mon.state())
				b.player.equip_from_bag(index)
				await b._frames(2)
				var worn: String = String(stats.equipment.get(slot, {}).get("id", ""))
				var changed: bool = worn == item_id and had != item_id
				if can_wear and worn != item_id:
					b.mon.report("inventory", "medium", false, "Could not wear %s" % item_id,
						"Gear of the class at the hero's level is worn",
						"%s still wears %s" % [slot, worn if worn != "" else "nothing"])
				elif not can_wear and changed:
					b.mon.report("inventory", "high", true, "Wore %s it should not wear" % item_id,
						"Other class or higher level gear is refused", "It was worn")
			"unequip":
				var slots: Array = stats.equipment.keys().filter(
					func(slot) -> bool: return not stats.equipment[slot].is_empty()
				)
				if slots.is_empty():
					continue
				var slot: String = slots[b.rng.randi() % slots.size()]
				var had_room: bool = stats.bag.size() < PlayerStats.bag_size
				b.player.unequip(slot)
				await b._frames(2)
				if had_room and not stats.equipment.get(slot, {}).is_empty():
					b.mon.report("inventory", "medium", true, "Could not take off %s" % slot,
						"The piece goes to the bag", "Still worn")
			"use":
				for index in stats.bag.size():
					if not ItemDb.is_gear(String(stats.bag[index]["id"])):
						b.rec.action("use_item", stats.bag[index]["id"], b.mon.state())
						b.player.use_from_bag(index)
						break
			"sort":
				var before: int = b._item_total(stats)
				b.player.sort_bag()
				if b._item_total(stats) != before:
					b.mon.report("inventory", "high", true, "Sorting changed the items",
						"Same items in another order", "%d -> %d" % [before, b._item_total(stats)])
			"upgrade":
				await _upgrade_something(b)
			"drop":
				await _drop_and_pick_up(b)
		await b._frames(3)
	await b._tap("inventory")
	await b._frames(2)
	if panel.visible:
		b.mon.report("ui", "medium", true, "I did not close the bag", "Closed", "Still open")
		await b._close_windows()
	return result


static func _can_wear(b, item_id: String) -> bool:
	var item: Dictionary = GameData.table("items")["items"].get(item_id, {})
	var classes: Array = item.get("classes", [])
	var class_ok: bool = classes.is_empty() or b.player.stats.class_id in classes
	return class_ok and ItemDb.required_level(item_id) <= int(b.player.stats.level)


static func _upgrade_something(b) -> void:
	var stats = b.player.stats
	var slots: Array = stats.equipment.keys().filter(
		func(slot) -> bool: return not stats.equipment[slot].is_empty()
	)
	if slots.is_empty():
		return
	var slot: String = slots[b.rng.randi() % slots.size()]
	var piece: Dictionary = stats.equipment[slot]
	var plus: int = int(piece.get("plus", 0))
	var gold: int = stats.gold
	b.rec.action("upgrade", {"slot": slot, "plus": plus, "gold": gold}, b.mon.state())
	b.player.upgrade_equipped(slot, b.rng.randf() < 0.3)
	await b._frames(2)
	b.rec.count("upgrades_tried")
	var after: int = int(stats.equipment[slot].get("plus", 0))
	if after < plus or after > plus + 1:
		b.mon.report("upgrade", "high", true, "Upgrade changed + by more than one or lowered it",
			"+%d or +%d" % [plus, plus + 1], "+%d" % after)
	if after == plus + 1 and stats.gold >= gold:
		b.mon.report("upgrade", "high", true, "Upgrade was free", "Gold goes down",
			"%d -> %d" % [gold, stats.gold])


static func _drop_and_pick_up(b) -> void:
	var stats = b.player.stats
	if stats.bag.is_empty():
		return
	var index: int = b.rng.randi() % stats.bag.size()
	var item_id: String = String(stats.bag[index]["id"])
	var total: int = b._item_total(stats)
	b.rec.action("drop", item_id, b.mon.state())
	b.player.drop_from_bag(index)
	await b._close_windows()
	await b._seconds(1.3)  # what you drop cannot be picked up for a moment
	for pickup in b.tree.get_nodes_in_group("pickups"):
		if pickup.global_position.distance_to(b.player.global_position) < 200.0:
			await b._walk_to(pickup.global_position, 4.0, 8.0)
			break
	await b._seconds(0.6)
	if b._item_total(stats) < total:
		b.mon.report("inventory", "medium", false, "Dropped %s could not be picked up again" % item_id,
			"Walking onto it picks it up", "Bag total %d -> %d" % [total, b._item_total(stats)])
	await b._tap("inventory")


## SKILLS: spends points, takes a path, now and then resets.
static func _do_skill_tree(b) -> String:
	var stats = b.player.stats
	if not SkillTree.has_tree(stats.class_id):
		return "nothing_to_do"
	await b._tap("skills")
	await b._frames(2)
	var panel: Control = b.hud.get_node_or_null("SkillTree")
	if panel == null or not panel.visible:
		b.mon.report(
			"ui", "medium", true, "K / SKILLS did not open the tree", "The tree", "Not shown"
		)
		return "failed"
	var result: String = "looked"
	if b.rng.randf() < 0.05:
		var gold: int = stats.gold
		var cost: int = stats.reset_cost()
		panel.emit_signal("request", "reset_skills", null)
		await b._frames(2)
		b.rec.count("skill_resets")
		if gold >= cost and SkillTree.free_points(stats) != SkillTree.points_earned(stats):
			b.mon.report("skills", "high", true, "Reset did not give all points back",
				"%d free points" % SkillTree.points_earned(stats), "%d" % SkillTree.free_points(stats))
		result = "reset"
	for skill_id in SkillTree.skill_ids(stats.class_id):
		await _try_path(b, panel, skill_id)
	for i in b.rng.randi_range(1, 4):
		var ids: Array = SkillTree.skill_ids(stats.class_id)
		var skill_id: String = ids[b.rng.randi() % ids.size()]
		var problem: String = SkillTree.raise_problem(stats, skill_id)
		var level: int = SkillTree.level(stats, skill_id)
		var points: int = SkillTree.free_points(stats)
		panel.select(skill_id)
		b.rec.action("raise_skill", {"skill": skill_id, "problem": problem}, b.mon.state())
		panel.emit_signal("request", "raise_skill", skill_id)
		await b._frames(2)
		var after: int = SkillTree.level(stats, skill_id)
		if problem == "" and after != level + 1:
			b.mon.report("skills", "high", true, "Raising %s did nothing" % skill_id,
				"Lv %d" % (level + 1), "Lv %d" % after)
		elif problem != "" and after != level:
			b.mon.report("skills", "high", true, "Raised %s though: %s" % [skill_id, problem],
				"Lv %d stays" % level, "Lv %d" % after)
		elif problem == "" and SkillTree.free_points(stats) > points:
			b.mon.report("skills", "high", true, "Raising a skill gave points", "%d or less" % points,
				"%d" % SkillTree.free_points(stats))
		if problem == "":
			b.rec.count("skill_raised:" + skill_id)
			result = "raised"
		await _try_path(b, panel, skill_id)
	await b._tap("skills")
	await b._frames(2)
	if panel.visible:
		await b._close_windows()
	return result


static func _try_path(b, panel: Control, skill_id: String) -> void:
	var stats = b.player.stats
	var paths: Dictionary = SkillTree.paths(stats.class_id, skill_id)
	if paths.is_empty() or stats.skill_paths.has(skill_id):
		return
	var path_id: String = paths.keys()[b.rng.randi() % paths.size()]
	if SkillTree.choose_problem(stats, skill_id, path_id) != "":
		return
	panel.emit_signal("request", "choose_skill_path", [skill_id, path_id])
	await b._frames(2)
	b.rec.count("path:%s:%s" % [skill_id, path_id])
	if stats.skill_paths.get(skill_id, "") != path_id:
		b.mon.report("skills", "high", true, "Choosing path %s for %s did nothing" % [path_id, skill_id],
			"The path is taken", "No path")


## STATS (C): spends stat points one by one.
static func _do_stats(b) -> String:
	var stats = b.player.stats
	await b._tap("character")
	await b._frames(2)
	var ids: Array = PlayerStats.stat_rules.keys()
	var spent: int = 0
	while stats.free_points() > 0 and spent < 10:
		var stat_id: String = ids[b.rng.randi() % ids.size()]
		var before: int = stats.points_in(stat_id)
		b.player.add_stat_point(stat_id)
		await b._frames(1)
		spent += 1
		b.rec.count("stat_point:" + stat_id)
		if stats.points_in(stat_id) != before + 1:
			b.mon.report("progression", "high", true, "Stat point not added to %s" % stat_id,
				"%d" % (before + 1), "%d" % stats.points_in(stat_id))
	await b._close_windows()
	return "spent" if spent > 0 else "looked"
