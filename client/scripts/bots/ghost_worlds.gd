extends Node
## Ghost players (Mor, 2026-12-04): three QA Archer bots, each playing its own
## whole game next to the player's, with no link to the player or to each
## other. Each game runs in a hidden viewport with its own world (map,
## physics, navigation, monsters, bosses, events), its own save
## (user://ghosts/) and its own hero, played by ghost_brain.gd through the
## hero's virtual buttons. The bot chooses where to go and what to do.
## Nothing of it is drawn or heard. ghost_watch.gd checks the game's rules on
## them and fills the bug page (user://qa_bugs/).
## Off with SETTINGS > "QA bots"; never in the tests or in the PC bots, which
## run the game with a script of their own, and never inside a ghost's game.

const MAIN_SCENE := "res://scenes/main.tscn"
const SaveFile := preload("res://scripts/player/save_file.gd")
const PlayerStats := preload("res://scripts/player/player_stats.gd")
const Settings := preload("res://scripts/settings.gd")
const HeroControls := preload("res://scripts/player/hero_controls.gd")
const GhostBrain := preload("res://scripts/bots/ghost_brain.gd")
const GhostWatch := preload("res://scripts/bots/ghost_watch.gd")
const GhostCombatLog := preload("res://scripts/bots/ghost_combat_log.gd")

const COUNT := 3
const CLASS_ID := "archer"
const MUTE_BUS := "QA Mute"
const SETTING_CHECK := 1.0

## For a test that wants ghosts although it runs its own script.
static var force_on: bool = false
## Where the ghosts keep their saves (the smoke test uses its own folder).
static var save_dir: String = "user://ghosts"

## One entry per ghost: {number, viewport, main, hero, brain}.
var ghosts: Array = []
var watch = null
var _setting_left: float = 0.0


## Whether ghosts may play in this game at all.
static func allowed(game: Node) -> bool:
	if game.has_meta("ghost_world"):
		return false  # a ghost's own game never makes ghosts of its own
	return force_on or game.get_tree().get_script() == null


func setup(_game) -> void:
	watch = GhostWatch.new()
	watch.name = "GhostWatch"
	add_child(watch)
	get_tree().node_added.connect(_on_node_added)


func _process(delta: float) -> void:
	_setting_left -= delta
	if _setting_left > 0.0:
		return
	_setting_left = SETTING_CHECK
	var wanted: bool = bool(Settings.get_value("qa_bots"))
	if wanted and ghosts.is_empty():
		_spawn_all()
	elif not wanted and not ghosts.is_empty():
		_remove_all()


func _physics_process(delta: float) -> void:
	for ghost in ghosts:
		if is_instance_valid(ghost["hero"]):
			ghost["brain"].tick(delta)


## Where each ghost is now (admin panel).
func status_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	for ghost in ghosts:
		var hero = ghost["hero"]
		if is_instance_valid(hero):
			lines.append("Bot %d: Lv%d %s, %s" % [
				ghost["number"], hero.stats.level, hero.stats.map_id, ghost["brain"].mode,
			])
	return lines


## Admin: the ghosts start again as new level 1 Archers.
func reset_heroes() -> void:
	_remove_all()
	for number in range(1, COUNT + 1):
		var path: String = _save_path(number)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_setting_left = 0.0


static func _save_path(number: int) -> String:
	return "%s/ghost_%d.cfg" % [save_dir, number]


func _spawn_all() -> void:
	_make_mute_bus()
	DirAccess.make_dir_recursive_absolute(save_dir)
	for number in range(1, COUNT + 1):
		_spawn(number)


func _spawn(number: int) -> void:
	var path: String = _save_path(number)
	if not FileAccess.file_exists(path):
		SaveFile.save_to(path, {
			"version": PlayerStats.SAVE_VERSION,
			"class": CLASS_ID,
			"name": "QA Archer %d" % number,
			"tutorial": 99,
		})
	var viewport := SubViewport.new()
	viewport.name = "GhostWorld%d" % number
	viewport.world_2d = World2D.new()  # its own map, physics and navigation
	viewport.disable_3d = true
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED  # never drawn
	viewport.gui_disable_input = true
	viewport.audio_listener_enable_2d = false
	var main: Node = load(MAIN_SCENE).instantiate()
	main.set_meta("ghost_world", number)
	var hero = main.get_node("World/Player")
	hero.is_bot = true
	hero.save_path = path
	hero.controls = HeroControls.for_bot()
	hero.combat_log = GhostCombatLog.new()
	main.get_node("TouchControls").free()  # no screen, no touch
	var hud: Node = main.get_node("Hud")
	hud.process_mode = Node.PROCESS_MODE_DISABLED  # the bot plays without windows
	add_child(viewport)
	viewport.add_child(main)
	hud.set("visible", false)
	var seed_value: int = int(Time.get_unix_time_from_system()) % 100000 * 10 + number
	var brain = GhostBrain.new()
	brain.setup(hero, watch, seed_value, number)
	watch.add_ghost(hero, brain, number, seed_value)
	ghosts.append({
		"number": number, "viewport": viewport, "main": main, "hero": hero, "brain": brain,
	})


func _remove_all() -> void:
	for ghost in ghosts:
		var hero = ghost["hero"]
		if is_instance_valid(hero):
			hero.call("_progress_changed")
			watch.remove_ghost(hero)
		if is_instance_valid(ghost["viewport"]):
			ghost["viewport"].queue_free()
	ghosts.clear()


## Every sound of a ghost's game goes to a muted bus.
func _make_mute_bus() -> void:
	if AudioServer.get_bus_index(MUTE_BUS) >= 0:
		return
	AudioServer.add_bus()
	var index: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, MUTE_BUS)
	AudioServer.set_bus_mute(index, true)


func _on_node_added(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
		if is_ancestor_of(node):
			_mute.call_deferred(node)  # after its _ready, which may pick a bus


func _mute(node: Node) -> void:
	if is_instance_valid(node):
		node.set("bus", MUTE_BUS)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		for ghost in ghosts:
			if is_instance_valid(ghost["hero"]):
				ghost["hero"].call("_progress_changed")
		if watch != null:
			watch.flush()
