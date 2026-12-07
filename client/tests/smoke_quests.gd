extends RefCounted
## The quest part of the smoke test (L1a, 2026-12-03): the engine of the
## adventure's quests (every kind of goal, chains, the "!" and "?" marks, the
## tracker, quest drops and quest monsters, gear rewards for each class,
## saving), the admin tools for quests and bosses, the test hero, and the whole
## adventure of quests.json played from level 1 by a new hero of every class.
## smoke_test.gd runs it last. t is the test itself (a SceneTree); its _check,
## _frames and helpers are used.

const QuestLog = preload("res://scripts/player/quest_log.gd")
const PlayerStats = preload("res://scripts/player/player_stats.gd")
const ItemDb = preload("res://scripts/items/item_db.gd")
const ClassDb = preload("res://scripts/player/class_db.gd")
const SaveFile = preload("res://scripts/player/save_file.gd")
const Settings = preload("res://scripts/settings.gd")
const AdminPanel = preload("res://scripts/ui/admin_panel.gd")
const SELECT_SCENE = preload("res://scenes/ui/character_select.tscn")
const DAY := "2026-12-03"
const SPAWN_AT := Vector2(1500, 700)
## Quests made up for this test only (taken out again at the end): one for
## each kind of goal. None has a chapter, so the adventure's order is the real one.
const TEST_QUESTS := {
	"zz_elite":
	{
		"goal": {"type": "kill", "monster": "blue_slime", "elite": true, "count": 2},
		"turn_in": "healer",
		"reward": {"xp": 10, "gear": {"level": 4, "rarity": "uncommon"}},
	},
	"zz_visit": {"goal": {"type": "visit", "map": "forest_1"}},
	"zz_clear": {"goal": {"type": "clear", "map": "cellar", "count": 1}},
	"zz_do": {"goal": {"type": "do", "counter": "chests", "count": 2}},
	"zz_level": {"goal": {"type": "level", "count": 3}},
	"zz_drops":
	{
		"goal": {"type": "collect", "item": "rebirth_scroll", "count": 1},
		"drops": [{"monster": "green_slime", "chance": 1.0}],
	},
	"zz_spawn":
	{
		"goal": {"type": "kill", "monster": "blue_slime", "count": 1},
		"spawn": {"map": "field", "monster": "blue_slime", "elite": true, "at": [1500, 700]},
	},
}

var t = null


func run(test, main, player, hud) -> void:
	t = test
	var saved: Dictionary = player.stats.to_dict()  # the hero as the other parts left it
	_add_test_quests()
	_check_engine()
	await _check_in_game(main, player, hud)
	_check_gear_for_classes(player)
	await _check_admin(main, player)
	await _check_test_hero()
	_remove_test_quests()
	main.change_map("town", "default")
	await t._frames(3)
	_check_adventure(player)
	player.stats.from_dict(saved)
	player.call("_quests_changed")
	hud.call("_refresh_progress")


func _add_test_quests() -> void:
	for quest_id in TEST_QUESTS:
		var quest: Dictionary = TEST_QUESTS[quest_id].duplicate(true)
		quest.merge({"name": quest_id, "giver": "captain", "level": 1, "text": "-", "done_text": "-"})
		QuestLog.list[quest_id] = quest


func _remove_test_quests() -> void:
	for quest_id in TEST_QUESTS:
		QuestLog.list.erase(quest_id)


## The engine alone (quest_log.gd), on a hero with no scene.
func _check_engine() -> void:
	var hero = PlayerStats.new()
	hero.level = 2
	var quests = hero.quests
	for quest_id in TEST_QUESTS:
		quests.start(quest_id, hero, DAY)
	t._check(quests.active.size() == TEST_QUESTS.size(), "a quest of every kind of goal can be taken")
	var marked: Array = quests.spawns_in("field", hero)
	t._check(
		marked.size() == 1 and marked[0]["elite"] and marked[0]["monster"] == "blue_slime",
		"a quest puts its marked elite in its map (until a Blue Slime dies)"
	)
	quests.on_kill("blue_slime")
	t._check(
		quests.progress("zz_elite", hero) == 0,
		"an elite goal does not count a common Blue Slime"
	)
	for _i in 3:
		quests.on_kill("blue_slime", true)
	t._check(
		quests.progress("zz_elite", hero) == 2 and quests.state("zz_elite", hero, DAY) == "ready",
		"two elite Blue Slimes reach it, and a third is not counted"
	)
	t._check(
		quests.on_event("visits:forest_1") == ["zz_visit"],
		"walking into Mossy Woods I reaches a visit goal"
	)
	quests.on_event("clears:cellar")
	t._check(
		quests.state("zz_clear", hero, DAY) == "ready",
		"clearing the Old Cellar reaches a clear goal"
	)
	quests.on_event("chests")
	var one_chest: bool = quests.state("zz_do", hero, DAY) == "active"
	quests.on_event("chests", 5)
	t._check(
		one_chest and quests.progress("zz_do", hero) == 2,
		"a 'do' goal counts chests: one is not enough, two are, more are not counted"
	)
	var waits: bool = quests.state("zz_level", hero, DAY) == "active"
	hero.level = 3
	t._check(
		waits and quests.state("zz_level", hero, DAY) == "ready",
		"a level goal is reached at its level"
	)
	t._check(
		quests.drops_from("green_slime", hero) == [{"item": "rebirth_scroll", "chance": 1.0}],
		"while a quest collects something, the monster of its 'drops' drops it"
	)
	hero.add_item("rebirth_scroll", 1)
	t._check(quests.drops_from("green_slime", hero).is_empty(), "no more once the bag has enough")
	quests.on_kill("blue_slime")
	t._check(quests.spawns_in("field", hero).is_empty(), "but not once it is beaten")
	t._check(
		quests.mark_for("healer", hero, DAY) == "?",
		"? over Sister Lune: a quest is handed back to her"
	)
	t._check(quests.focus(hero, DAY) == "zz_spawn", "the tracker shows the newest quest that is done")
	var copy = PlayerStats.new()
	copy.from_dict(hero.to_dict())
	t._check(
		copy.quests.active == quests.active and copy.quests.done == quests.done,
		"the save keeps the quests and how far each one is"
	)
	var old = PlayerStats.new()
	old.from_dict(
		{"version": 7, "quests": {"active": {"slime_cleanup": 3}, "done": {"a_friendly_face": DAY}}}
	)
	t._check(
		old.quests.progress("slime_cleanup", old) == 3 and old.quests.done.has("a_friendly_face"),
		"an old save (version 7) loads with its quests"
	)
	var fresh = PlayerStats.new()
	t._check(
		(
			fresh.quests.next_story(fresh, DAY) == "a_friendly_face"
			and fresh.quests.mark_for("captain", fresh, DAY) == "!"
			and fresh.quests.state("slime_cleanup", fresh, DAY) == "locked"
		),
		"a new hero starts with the adventure's first quest (! over Rowan); the next waits for it"
	)


## The quests in the running game: the tracker, the marks over the people,
## counting the hero's kills, visits, chests and shrines, quest drops from a
## monster that dies, a quest's own monster, and handing in to another person.
func _check_in_game(main, player, hud) -> void:
	player.stats.quests.active = {}
	player.stats.quests.done = {}
	while player.stats.bag.size() >= 11:
		player.stats.bag.pop_back()
	hud.call("_refresh_progress")
	var tracker: Label = hud.get_node("QuestTracker")
	t._check(
		tracker.visible and "See Captain Rowan in Willow Town" in tracker.text,
		"the tracker tells a new hero where the first quest is (%s)" % tracker.text.replace("\n", " / ")
	)
	main.change_map("town", "default")
	await t._frames(4)
	var lune = _npc("healer")
	t._check(_npc("captain").quest_mark() == "!", "! over Captain Rowan: he has a quest")
	player.accept_quest("zz_elite")
	var none_yet: bool = lune.quest_mark() == ""
	player.record_kill("blue_slime", true)
	player.record_kill("blue_slime", true)
	t._check(
		none_yet and lune.quest_mark() == "?",
		"after two elites, ? over Sister Lune, who takes the quest back"
	)
	t._check(
		"Done! Go back to Sister Lune" in tracker.text,
		"the tracker says so (%s)" % tracker.text.replace("\n", " / ")
	)
	player.global_position = lune.global_position + Vector2(70, 30)
	await t._frames(4)
	hud.talk()
	var dialog = hud.get_node("NpcDialog")
	var gear_before: int = _gear_count(player)
	if dialog.option("Complete: zz_elite") != null:
		dialog.option("Complete: zz_elite").pressed.emit()
	t._check(
		player.stats.quests.done.has("zz_elite") and _gear_count(player) == gear_before + 1,
		"Sister Lune takes it back; the reward has gear"
	)
	hud.call("_close_windows")
	player.accept_quest("zz_visit")
	main.change_map("forest_1", "default")
	await t._frames(4)
	t._check(
		player.stats.quests.state("zz_visit", player.stats, DAY) == "ready",
		"going to Mossy Woods I does the visit quest"
	)
	await _check_world_counts(main, player)
	await _check_quest_monster(main, player)


## Chests, shrines and upgrades count; a dying monster drops a quest's item.
func _check_world_counts(main, player) -> void:
	main.change_map("field", "default")
	await t._frames(4)
	player.accept_quest("zz_do")
	for chest in t.get_nodes_in_group("chests"):
		chest.open_for(player)
	var shrines_before: int = int(player.stats.record.counters.get("shrines", 0))
	for shrine in t.get_nodes_in_group("shrines"):
		shrine.bless(player)
	t._check(
		(
			player.stats.quests.progress("zz_do", player.stats) >= 1
			and int(player.stats.record.counters.get("shrines", 0)) > shrines_before
		),
		"opening a chest counts for a quest, and a shrine is counted too"
	)
	player.stats.gold += 5000
	var upgrades_before: int = int(player.stats.record.counters.get("upgrades", 0))
	player.upgrade_equipped("weapon")
	t._check(
		int(player.stats.record.counters.get("upgrades", 0)) == upgrades_before + 1,
		"an upgrade is counted"
	)
	player.accept_quest("zz_drops")
	var slimes: Array = t.get_nodes_in_group("enemies").filter(
		func(enemy): return enemy.get("monster_id") == "green_slime" and not enemy.is_dead
	)
	if not slimes.is_empty():
		slimes[0].take_damage(slimes[0].hp * 3 + 10)  # also an Armored elite
	await t._frames(3)
	var scrolls: Array = t.get_nodes_in_group("pickups").filter(
		func(pickup): return pickup.get("item_id") == "rebirth_scroll"
	)
	t._check(scrolls.size() == 1, "a Green Slime drops the quest's item while the quest wants it")
	for scroll in scrolls:
		scroll.queue_free()
	player.record_clear("cellar")
	player.accept_quest("zz_clear")
	player.record_clear("cellar")
	t._check(
		player.stats.quests.state("zz_clear", player.stats, DAY) == "ready",
		"a cleared dungeon counts once the quest is taken"
	)


## A quest's own monster: there when the hero comes, once, and gone once beaten.
func _check_quest_monster(main, player) -> void:
	player.accept_quest("zz_spawn")
	main.change_map("field", "default")
	await t._frames(4)
	var marked: Array = _quest_monsters("zz_spawn")
	t._check(
		marked.size() == 1 and marked[0].is_elite and marked[0].position.distance_to(SPAWN_AT) < 40.0,
		"the quest's marked elite Blue Slime waits in Green Meadow I"
	)
	main.change_map("field", "default")
	await t._frames(4)
	marked = _quest_monsters("zz_spawn")
	t._check(marked.size() == 1, "coming back does not make a second one")
	if not marked.is_empty():
		marked[0].take_damage(marked[0].hp * 3 + 10)  # also an Armored elite
	await t._frames(3)
	t._check(
		player.stats.quests.state("zz_spawn", player.stats, DAY) == "ready",
		"beating it does the quest"
	)
	main.change_map("field", "default")
	await t._frames(4)
	t._check(_quest_monsters("zz_spawn").is_empty(), "and it does not come back")


## A gear reward is rolled for the hero's class: every class gets gear it can wear.
func _check_gear_for_classes(player) -> void:
	var class_before: String = player.stats.class_id
	var fits: Array = []
	for class_id in ClassDb.ids():
		player.stats.class_id = class_id
		var piece: Dictionary = player.call("_reward_gear", {"level": 4, "rarity": "uncommon"})
		if (
			not piece.is_empty()
			and ItemDb.usable_by(piece["id"], class_id)
			and ItemDb.rarity_rank(piece["rarity"]) >= ItemDb.rarity_rank("uncommon")
		):
			fits.append("%s: %s" % [class_id, piece["id"]])
	player.stats.class_id = class_before
	t._check(
		fits.size() == ClassDb.ids().size(),
		"a quest's gear reward fits each class (%s)" % ", ".join(fits)
	)


## The admin panel's quest and boss tools.
func _check_admin(main, player) -> void:
	main.change_map("town", "default")
	await t._frames(3)
	while player.stats.bag.size() >= 11:
		player.stats.bag.pop_back()
	var panel: PanelContainer = AdminPanel.new()
	t.root.add_child(panel)
	await t._frames(1)
	var quests = player.stats.quests
	panel.call("_jump_to", "blue_trouble")
	t._check(
		(
			quests.done.has("a_friendly_face")
			and quests.done.has("sticky_business")
			and quests.active.has("blue_trouble")
			and player.stats.level >= 3
		),
		"JUMP: the quests before it are done, the level is enough, and it is taken"
	)
	panel.call("_finish_goal")
	var finished: bool = quests.state("blue_trouble", player.stats, DAY) == "ready"
	var gold_before: int = player.stats.gold
	panel.call("_hand_in")
	t._check(
		finished and quests.done.has("blue_trouble") and player.stats.gold > gold_before,
		"FINISH GOAL, then HAND IN: the reward comes"
	)
	panel.call("_take_next")
	t._check(
		quests.active.has("trial_of_the_king") and player.stats.level >= 10,
		"TAKE NEXT takes the next quest of the adventure, at its level"
	)
	panel.call("_reset_quests")
	t._check(quests.active.is_empty() and quests.done.is_empty(), "RESET clears the quests")
	var kings_before: int = _monsters("slime_king").size()
	panel.call("_summon", "slime_king")
	await t._frames(2)
	var kings: Array = _monsters("slime_king")
	t._check(kings.size() == kings_before + 1, "SUMMON BOSS puts the Slime King next to the hero")
	for king in kings:
		king.queue_free()
	panel.queue_free()
	await t._frames(1)


## The test hero: only after the admin panel, in a file of its own, and a new
## one never touches the saved heroes.
func _check_test_hero() -> void:
	var game_save: String = SaveFile.path
	SaveFile.slot_pattern = "user://test_slot_%d.cfg"
	for slot in range(0, SaveFile.SLOT_COUNT + 1):
		SaveFile.delete_slot(slot)
	SaveFile.create_slot(1, "warrior", "Keeper")
	var keeper: Dictionary = SaveFile.peek(1)
	Settings.set_value("developer", false)
	var screen: Control = SELECT_SCENE.instantiate()
	screen.starts_game = false
	t.root.add_child(screen)
	await t._frames(3)
	var row: HBoxContainer = screen.get("_test_row")
	t._check(not row.visible, "a player who never opened the admin panel sees no test hero")
	Settings.set_value("developer", true)
	screen.show_slots()
	t._check(
		row.visible and _button(row, "NEW TEST HERO") != null,
		"after it: NEW TEST HERO under the slots"
	)
	screen.show_classes(SaveFile.TEST_SLOT)
	t._check(screen.get("_name_edit").text == "Tester", "the test hero is called Tester")
	screen.create("archer")
	t._check(
		(
			SaveFile.peek(SaveFile.TEST_SLOT).get("class") == "archer"
			and SaveFile.path == SaveFile.slot_path(SaveFile.TEST_SLOT)
		),
		"a new test hero is saved in its own file and played"
	)
	screen.show_classes(SaveFile.TEST_SLOT)
	screen.create("warrior")
	t._check(
		(
			SaveFile.peek(SaveFile.TEST_SLOT).get("class") == "warrior"
			and SaveFile.peek(1) == keeper
			and SaveFile.peek(2).is_empty()
			and SaveFile.peek(3).is_empty()
		),
		"another new test hero replaces only the test hero: the saved heroes stay as they were"
	)
	screen.show_slots()
	t._check(_button(row, "PLAY TEST") != null, "PLAY TEST plays the test hero again")
	screen.queue_free()
	for slot in range(0, SaveFile.SLOT_COUNT + 1):
		SaveFile.delete_slot(slot)
	SaveFile.slot_pattern = SaveFile.SLOT_PATH
	SaveFile.path = game_save
	Settings.set_value("developer", false)
	await t._frames(2)


## The whole adventure (the chapter quests of quests.json), played from level 1
## by a new hero of every class: each quest opens in turn, after the one before
## it and at its level (levels only from XP, as from hunting, never the admin
## panel); its goal is done the way the game counts it; its reward arrives and
## is still there after saving and loading.
func _check_adventure(player) -> void:
	var story: Array = QuestLog.list.keys().filter(
		func(quest_id: String) -> bool:
			var quest: Dictionary = QuestLog.list[quest_id]
			return quest.has("chapter") and not quest.get("daily", false)
	)
	for class_id in ClassDb.ids():
		player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": class_id, "name": "T"})
		var played: Array = []
		var problem: String = ""
		var hunted: int = 0
		while problem == "" and played.size() < story.size():
			var quest_id: String = player.stats.quests.next_story(player.stats, QuestLog.today())
			if quest_id == "":
				problem = "no next quest after %d" % played.size()
				break
			while player.stats.level < int(QuestLog.list[quest_id].get("level", 1)):
				var needed: int = player.stats.xp_to_next() - player.stats.xp
				hunted += needed
				player.gain_xp(needed)
			player.accept_quest(quest_id)
			if not player.stats.quests.active.has(quest_id):
				problem = "%s could not be taken" % quest_id
				break
			_do_goal(player, quest_id)
			problem = _hand_in(player, quest_id)
			played.append(quest_id)
		t._check(
			problem == "" and played.size() == story.size(),
			(
				"a new %s plays the whole adventure from level 1: %d quests, rewards kept%s%s"
				% [
					class_id,
					played.size(),
					" (XP from hunting: %d)" % hunted,
					"" if problem == "" else " - " + problem,
				]
			)
		)


## Does a quest's goal the way the game counts it: talking, a monster's death,
## picking items up, XP, or the counter of a visit, clear or "do" goal.
func _do_goal(player, quest_id: String) -> void:
	var goal: Dictionary = QuestLog.list[quest_id]["goal"]
	var count: int = int(goal.get("count", 1))
	match String(goal["type"]):
		"talk":
			player.talked_to(goal["npc"])
		"kill":
			var monster: String = "green_slime" if goal["monster"] == "any" else String(goal["monster"])
			for _i in count:
				player.record_kill(monster, goal.get("elite", false))
		"collect":
			player.add_item(goal["item"], count)
		"level":
			while player.stats.level < count:
				player.gain_xp(player.stats.xp_to_next() - player.stats.xp)
		_:
			for _i in count:
				player.count_event(QuestLog.counter_of(goal))


## Hands a quest in and checks its reward, also after saving and loading.
## Returns what went wrong, or "".
func _hand_in(player, quest_id: String) -> String:
	var reward: Dictionary = QuestLog.list[quest_id].get("reward", {})
	var gold_before: int = player.stats.gold
	var gear_before: int = _gear_count(player)
	var items_before: Dictionary = {}
	for entry in reward.get("items", []):
		items_before[entry["id"]] = player.stats.count_of(entry["id"])
	player.turn_in_quest(quest_id)
	if not player.stats.quests.done.has(quest_id):
		return "%s could not be handed in" % quest_id
	if player.stats.gold != gold_before + int(reward.get("gold", 0)):
		return "%s: the gold did not come" % quest_id
	for entry in reward.get("items", []):
		if player.stats.count_of(entry["id"]) < int(items_before[entry["id"]]) + int(entry["count"]):
			return "%s: %s did not come" % [quest_id, entry["id"]]
	if reward.has("gear") and _gear_count(player) != gear_before + 1:
		return "%s: no gear for the %s" % [quest_id, player.stats.class_id]
	var loaded = PlayerStats.new()
	loaded.from_dict(player.stats.to_dict())
	if not loaded.quests.done.has(quest_id) or loaded.gold != player.stats.gold:
		return "%s: not kept after saving" % quest_id
	return ""


## Gear in the bag that this hero's class can wear.
func _gear_count(player) -> int:
	return player.stats.bag.filter(
		func(stack: Dictionary) -> bool:
			return ItemDb.is_gear(stack["id"]) and ItemDb.usable_by(stack["id"], player.stats.class_id)
	).size()


func _npc(npc_id: String) -> Node:
	for npc in t.get_nodes_in_group("npcs"):
		if npc.get("npc_id") == npc_id:
			return npc
	return null


func _monsters(monster_id: String) -> Array:
	return t.get_nodes_in_group("enemies").filter(
		func(enemy): return enemy.get("monster_id") == monster_id and not enemy.is_queued_for_deletion()
	)


func _quest_monsters(quest_id: String) -> Array:
	return t.get_nodes_in_group("enemies").filter(
		func(enemy): return enemy.get_meta("quest", "") == quest_id and not enemy.get("is_dead")
	)


func _button(row: Control, text: String) -> Button:
	for child in row.get_children():
		if child is Button and child.text == text:
			return child
	return null
