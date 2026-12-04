extends RefCounted
## Smoke checks of the ghost players (scripts/bots/): three QA Archer bots,
## each playing its own whole game in a hidden world, with no link to the
## player or to each other. They have their own saves, maps and monsters,
## never touch the player's hero, save or map, are not heard, and fill the
## bug page. The rest of the smoke test runs without them.

const GhostWorlds = preload("res://scripts/bots/ghost_worlds.gd")
const GhostWatch = preload("res://scripts/bots/ghost_watch.gd")
const SaveFile = preload("res://scripts/player/save_file.gd")
const Settings = preload("res://scripts/settings.gd")
const Scope = preload("res://scripts/scope.gd")

const DIR := "user://smoke_ghosts"

var t


func run(test, main, player, _hud) -> void:
	t = test
	_clear()
	GhostWorlds.save_dir = DIR + "/heroes"
	GhostWatch.dir = DIR + "/bugs"
	Settings.set_value("qa_bots", true)
	main.change_map("field", "default")
	await t._frames(6)
	player.global_position = Vector2(1100, 760)
	var player_save: String = JSON.stringify(SaveFile.load_data())
	var player_enemies: int = Scope.nodes(player, "enemies").size()
	var manager = GhostWorlds.new()
	manager.name = "GhostWorlds"
	main.add_child(manager)
	main.ghosts = manager
	manager.setup(main)
	await t.create_timer(2.5).timeout
	var ghosts: Array = manager.ghosts
	var heroes: Array = ghosts.map(func(ghost) -> Node: return ghost["hero"])
	t._check(
		ghosts.size() == 3, "three ghost players start, each in its own game (%d)" % ghosts.size()
	)
	var worlds: Dictionary = {}
	for hero in heroes:
		worlds[hero.get_world_2d()] = true
	t._check(
		(
			worlds.size() == 3 and not worlds.has(player.get_world_2d())
			and heroes.all(func(hero) -> bool:
				return hero.is_bot and hero.controls.virtual and hero.stats.class_id == "archer")
		),
		"each ghost is an Archer bot in a world of its own, not the player's"
	)
	t._check(
		(
			Scope.first(player, "player") == player
			and Scope.nodes(player, "heroes") == [player]
			and Scope.nodes(player, "enemies").size() == player_enemies
			and Scope.first(heroes[0], "player") == heroes[0]
		),
		"the player's game sees only the player and its monsters; a ghost's game only its own"
	)
	var start: Array = heroes.map(func(hero) -> Vector2: return hero.global_position)
	await t.create_timer(25.0).timeout
	var moved: int = 0
	var kills: int = 0
	for i in heroes.size():
		var hero = heroes[i]
		if hero.global_position.distance_to(start[i]) > 40.0 or hero.stats.map_id != "field":
			moved += 1
		kills += int(hero.stats.record.counters.get("kills", 0))
	t._check(moved >= 2, "the ghosts play: they move about (%d of 3)" % moved)
	t._check(kills > 0, "the ghosts defeat monsters in their own games (%d kills)" % kills)
	var muted: bool = true
	for ghost in ghosts:
		for sound in ghost["viewport"].find_children("*", "AudioStreamPlayer", true, false):
			muted = muted and sound.bus == GhostWorlds.MUTE_BUS
	t._check(muted, "nothing of the ghosts' games is heard")
	var player_map: String = player.stats.map_id
	ghosts[0]["main"].change_map("field_2", "default")
	await t._frames(6)
	t._check(
		heroes[0].stats.map_id == "field_2" and player.stats.map_id == player_map
		and main.map.map_id == player_map,
		"a ghost going to another map takes only its own game there"
	)
	var ghost_maps: Array = heroes.map(func(hero) -> String: return hero.stats.map_id)
	main.change_map("forest_1", "default")
	await t._frames(6)
	t._check(
		heroes.map(func(hero) -> String: return hero.stats.map_id) == ghost_maps,
		"the player going to another map does not move the ghosts"
	)
	for hero in heroes:
		hero.call("_progress_changed")
	var saved_ok: bool = true
	for number in range(1, 4):
		var data: Dictionary = SaveFile.load_from("%s/ghost_%d.cfg" % [GhostWorlds.save_dir, number])
		saved_ok = saved_ok and data.get("class", "") == "archer"
	t._check(saved_ok, "each ghost keeps its own save")
	var on_file: Dictionary = SaveFile.load_data()
	t._check(
		(
			on_file.get("name", "") == JSON.parse_string(player_save).get("name", "")
			and on_file.get("class", "") == player.stats.class_id
			and on_file.get("map", player.stats.map_id) == player.stats.map_id
		),
		"the player's save holds the player's hero, not a ghost"
	)
	manager.watch.report(heroes[0], "smoke", "low", false, "Smoke check finding 7",
		"a test finding", "a test finding")
	manager.watch.report(heroes[1], "smoke", "low", true, "Smoke check finding 12",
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
	t._check(manager.ghosts.is_empty(), "turning QA bots off ends the ghosts' games")
	manager.queue_free()
	main.ghosts = null
	Settings.set_value("qa_bots", true)
	GhostWorlds.save_dir = "user://ghosts"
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
