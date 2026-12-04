extends Node
## Ghost players (Mor, 2026-12-04): three QA Archer bots play in the same
## world as the player, like other players online. Each is a real hero
## (player.tscn) with is_bot on: its own save (user://ghosts/), its own
## controls pressed by its brain (ghost_brain.gd), and its own kills and loot.
## ghost_watch.gd checks the game's rules on them and fills the bug page
## (user://qa_bugs/). They come along to every map the player enters.
## Off with SETTINGS > "QA bots"; never in the tests or in the PC bots, which
## run the game with a script of their own.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const SaveFile := preload("res://scripts/player/save_file.gd")
const PlayerStats := preload("res://scripts/player/player_stats.gd")
const Settings := preload("res://scripts/settings.gd")
const HeroControls := preload("res://scripts/player/hero_controls.gd")
const GhostBrain := preload("res://scripts/bots/ghost_brain.gd")
const GhostWatch := preload("res://scripts/bots/ghost_watch.gd")
const GhostCombatLog := preload("res://scripts/bots/ghost_combat_log.gd")

const COUNT := 3

const CLASS_ID := "archer"
const NEAR_PLAYER := 520.0
const SETTING_CHECK := 1.0

## For a test that wants ghosts although it runs its own script.
static var force_on: bool = false
## Where the ghosts keep their saves (the smoke test uses its own folder).
static var save_dir: String = "user://ghosts"

var ghosts: Array = []  # [hero, brain]
var watch = null
var _game = null
var _setting_left: float = 0.0
var _place_left: float = -1.0


## Whether ghosts may play in this run of the game at all.
static func allowed(tree: SceneTree) -> bool:
	return force_on or tree.get_script() == null  # tests and PC bots run their own script


func setup(game) -> void:
	_game = game
	watch = GhostWatch.new()
	watch.name = "GhostWatch"
	add_child(watch)


func _process(delta: float) -> void:
	_setting_left -= delta
	if _setting_left <= 0.0:
		_setting_left = SETTING_CHECK
		var wanted: bool = bool(Settings.get_value("qa_bots"))
		if wanted and ghosts.is_empty():
			_spawn_all()
		elif not wanted and not ghosts.is_empty():
			_remove_all()
	if _place_left > 0.0:
		_place_left -= delta
		if _place_left <= 0.0:
			_place_all()


func _physics_process(delta: float) -> void:
	for pair in ghosts:
		if is_instance_valid(pair[0]):
			pair[1].tick(delta)


## The player arrived in a map: the ghosts come too (placed when the map's
## navigation is ready).
func map_changed() -> void:
	for pair in ghosts:
		var hero = pair[0]
		if is_instance_valid(hero):
			hero.controls.release_all()
			hero.auto.stop()
			hero.hide()
			hero.set_physics_process(false)
	_place_left = 0.6


func _spawn_all() -> void:
	DirAccess.make_dir_recursive_absolute(save_dir)
	var world: Node = _game.get_node("World")
	for number in range(1, COUNT + 1):
		var path: String = "%s/ghost_%d.cfg" % [save_dir, number]
		if not FileAccess.file_exists(path):
			SaveFile.save_to(path, {
				"version": PlayerStats.SAVE_VERSION,
				"class": CLASS_ID,
				"name": "QA Archer %d" % number,
				"tutorial": 99,
			})
		var hero = PLAYER_SCENE.instantiate()
		hero.name = "Ghost%d" % number
		hero.is_bot = true
		hero.save_path = path
		hero.controls = HeroControls.for_bot()
		hero.combat_log = GhostCombatLog.new()
		world.add_child(hero)
		_add_name_tag(hero, "QA Archer %d" % number)
		var seed_value: int = int(Time.get_unix_time_from_system()) % 100000 * 10 + number
		var brain = GhostBrain.new()
		brain.setup(hero, watch, seed_value, number)
		watch.add_ghost(hero, brain, number, seed_value)
		ghosts.append([hero, brain])
	map_changed()


## Admin: the ghosts start again as new level 1 Archers.
func reset_heroes() -> void:
	_remove_all()
	for number in range(1, COUNT + 1):
		var path: String = "%s/ghost_%d.cfg" % [save_dir, number]
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_setting_left = 0.0


func _remove_all() -> void:
	for pair in ghosts:
		if is_instance_valid(pair[0]):
			pair[0].call("_progress_changed")
			watch.remove_ghost(pair[0])
			pair[0].queue_free()
	ghosts.clear()


func _place_all() -> void:
	var player: Node2D = _game.get("_player")
	var map = _game.map
	if player == null or map == null:
		return
	var nav: RID = player.get_world_2d().navigation_map
	for pair in ghosts:
		var hero = pair[0]
		if not is_instance_valid(hero):
			continue
		var spot: Vector2 = player.global_position + Vector2.from_angle(randf() * TAU) * (
			randf_range(140.0, NEAR_PLAYER)
		)
		spot = NavigationServer2D.map_get_closest_point(nav, spot)
		var respawn: Vector2 = map.spawn_point("default")
		hero.enter_map(map.map_id, spot, respawn, map.bounds())
		hero.show()
		hero.set_physics_process(true)
		pair[1].on_map_changed(String(map.map_id), bool(map.is_safe()))


func _add_name_tag(hero: Node2D, text: String) -> void:
	var tag := Label.new()
	tag.text = text
	tag.add_theme_font_size_override("font_size", 13)
	tag.add_theme_color_override("font_color", Color(0.72, 0.95, 1.0))
	tag.add_theme_color_override("font_outline_color", Color(0.05, 0.08, 0.15))
	tag.add_theme_constant_override("outline_size", 4)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.size = Vector2(140, 20)
	tag.position = Vector2(-70, -118)
	tag.z_index = 5
	hero.add_child(tag)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		for pair in ghosts:
			if is_instance_valid(pair[0]):
				pair[0].call("_progress_changed")
		if watch != null:
			watch.flush()
