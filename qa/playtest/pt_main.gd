extends SceneTree
## Playtest entry (run.py starts it on a read-only copy of the game, with
## --fixed-fps so game time runs faster than the clock):
##   godot --headless --fixed-fps 60 --path <copy> -s res://playtest/pt_main.gd
##         -- --style hunter --seed 1 --hours 8 --out <json>
## Makes a new level 1 Archer in its own user folder and plays it with
## pt_brain.gd until level 15 (plus a while at the level gate) or the hours.

const SaveFile = preload("res://scripts/player/save_file.gd")
const PlayerStats = preload("res://scripts/player/player_stats.gd")
const Brain = preload("res://playtest/pt_brain.gd")

const AFTER_GATE := 900.0  # game seconds played on at level 15

var _brain = null
var _out: String = ""
var _hours: float = 8.0
var _gate_at: float = -1.0
var _next_dump: float = 300.0


func _initialize() -> void:
	var options: Dictionary = {}
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(0, args.size() - 1, 2):
		options[args[i].trim_prefix("--")] = args[i + 1]
	_out = String(options.get("out", "user://playtest.json"))
	_hours = float(options.get("hours", "8"))
	SaveFile.path = "user://pt_hero.cfg"
	SaveFile.save_to(SaveFile.path, {
		"version": PlayerStats.SAVE_VERSION, "class": "archer",
		"name": "Playtest %s" % options.get("style", "hunter"), "tutorial": 99,
	})
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_brain = Brain.new()
	_brain.name = "PlaytestBrain"
	main.add_child(_brain)
	_brain.setup(main.get_node("World/Player"), main, String(options.get("style", "hunter")),
		int(options.get("seed", "1")))
	process_frame.connect(_watch)


func _watch() -> void:
	var time: float = _brain.log["time"]
	if _brain.hero.stats.level >= 15 and _gate_at < 0.0:
		_gate_at = time
	if time >= _next_dump:
		_next_dump += 300.0
		_dump()
		print("[PT] %s t=%dmin lv=%d task=%s" % [_brain.style, int(time / 60.0),
			_brain.hero.stats.level, _brain.task])
	if time > _hours * 3600.0 or (_gate_at >= 0.0 and time > _gate_at + AFTER_GATE):
		_dump()
		print("[PT] done")
		quit(0)


func _dump() -> void:
	_brain.read_kills()
	var log: Dictionary = _brain.log.duplicate(true)
	log["style"] = _brain.style
	log["level"] = _brain.hero.stats.level
	log["gold"] = _brain.hero.stats.gold
	log["gear"] = _brain._gear_line()
	log["skill_levels"] = _brain.hero.stats.skill_levels
	log["skill_paths"] = _brain.hero.stats.skill_paths
	log["advanced"] = _brain.hero.stats.advanced
	log["held_xp"] = _brain.hero.stats.held_xp
	var file := FileAccess.open(_out, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(log, " "))
