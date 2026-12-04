extends RefCounted
## Smoke checks of the ghost players (scripts/bots/): three QA Archer bots in
## the player's world, with their own saves, controls, kills and loot, that
## never touch the player's hero or save, follow the player to a new map, and
## fill the bug page. The rest of the smoke test runs without them.

const GhostPlayers = preload("res://scripts/bots/ghost_players.gd")
const GhostWatch = preload("res://scripts/bots/ghost_watch.gd")
const SaveFile = preload("res://scripts/player/save_file.gd")
const Settings = preload("res://scripts/settings.gd")

const DIR := "user://smoke_ghosts"

var t


func run(test, main, player, _hud) -> void:
	t = test
	_clear()
	GhostPlayers.save_dir = DIR + "/heroes"
	GhostWatch.dir = DIR + "/bugs"
	Settings.set_value("qa_bots", true)
	main.change_map("field", "default")
	await t._frames(6)
	player.global_position = Vector2(1100, 760)
	var player_save: String = JSON.stringify(SaveFile.load_data())
	var manager = GhostPlayers.new()
	manager.name = "GhostPlayers"
	main.add_child(manager)
	main.ghosts = manager
	manager.setup(main)
	await t.create_timer(2.5).timeout
	var ghosts: Array = t.get_nodes_in_group("bot_heroes")
	t._check(ghosts.size() == 3, "three ghost players join the world (%d)" % ghosts.size())
	t._check(
		ghosts.all(func(g) -> bool:
			return (
				g.is_bot and g.controls.virtual and not g.is_in_group("player")
				and g.stats.class_id == "archer" and g.visible
			)),
		"each ghost is an Archer bot with its own buttons, not the player"
	)
	t._check(
		t.get_first_node_in_group("player") == player and player.controls.virtual == false,
		"the player's hero is still the player, on the real keys"
	)
	var start: Array = ghosts.map(func(g) -> Vector2: return g.global_position)
	await t.create_timer(25.0).timeout
	var moved: int = 0
	for i in ghosts.size():
		if ghosts[i].global_position.distance_to(start[i]) > 40.0:
			moved += 1
	t._check(moved >= 2, "the ghosts walk around (%d of 3 moved)" % moved)
	var kills: int = 0
	for ghost in ghosts:
		kills += int(ghost.stats.record.counters.get("kills", 0))
	t._check(kills > 0, "the ghosts fight and defeat monsters (%d kills)" % kills)
	for ghost in ghosts:
		ghost.call("_progress_changed")
	var saved_ok: bool = true
	for number in range(1, 4):
		var data: Dictionary = SaveFile.load_from("%s/ghost_%d.cfg" % [GhostPlayers.save_dir, number])
		saved_ok = saved_ok and data.get("class", "") == "archer"
	t._check(saved_ok, "each ghost keeps its own save")
	t._check(
		JSON.stringify(SaveFile.load_data()) == player_save,
		"no ghost wrote to the player's save"
	)
	main.change_map("field_2", "default")
	await t.create_timer(1.5).timeout
	var near: int = 0
	for ghost in ghosts:
		if (
			ghost.stats.map_id == "field_2" and ghost.visible
			and ghost.global_position.distance_to(player.global_position) < 700.0
		):
			near += 1
	t._check(near == 3, "the ghosts come along to the new map, near the player (%d)" % near)
	manager.watch.report(ghosts[0], "smoke", "low", false, "Smoke check finding 7",
		"a test finding", "a test finding")
	manager.watch.report(ghosts[1], "smoke", "low", true, "Smoke check finding 12",
		"a test finding", "a test finding")
	manager.watch.flush()
	var page: String = FileAccess.get_file_as_string(GhostWatch._page_path())
	t._check(
		(
			manager.watch.db["bugs"].values().filter(
				func(bug) -> bool: return bug["category"] == "smoke"
			).size() == 1
			and "Smoke check finding" in page and "confirmed" in page
		),
		"the same kind of problem is one bug on the page, kept as a file"
	)
	Settings.set_value("qa_bots", false)
	await t.create_timer(1.5).timeout
	t._check(t.get_nodes_in_group("bot_heroes").is_empty(), "turning QA bots off removes the ghosts")
	manager.queue_free()
	main.ghosts = null
	Settings.set_value("qa_bots", true)
	GhostPlayers.save_dir = "user://ghosts"
	GhostWatch.dir = "user://qa_bugs"
	await t._frames(3)
	_clear()
	main.change_map("field", "default")
	await t._frames(6)


func _clear() -> void:
	for folder in [DIR + "/heroes", DIR + "/bugs/evidence", DIR + "/bugs"]:
		var path: String = ProjectSettings.globalize_path(folder)
		if not DirAccess.dir_exists_absolute(path):
			continue
		for name in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(name))
