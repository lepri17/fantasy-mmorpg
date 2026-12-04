extends SceneTree
## QA bot entry point. The orchestrator (qa/orchestrator.py) starts one Godot
## per bot on a read-only copy of the game:
##   godot --path <snapshot> -s res://qa_bot/bot_main.gd -- --bot 1 --seed 123
##         --segment 0 --minutes 480 --out <bot folder> [--resume] [--probe <path>]
## It makes (or, after a crash, loads) its own level 1 Archer in its own user
## folder, checks that it cannot write to the game, then plays until the time
## is up. Exit codes: 0 done, 3 bad options, 4 not sandboxed (refused to run).

const SaveFile = preload("res://scripts/player/save_file.gd")
const Settings = preload("res://scripts/settings.gd")
const PlayerStats = preload("res://scripts/player/player_stats.gd")
const Recorder = preload("res://qa_bot/recorder.gd")
const Monitor = preload("res://qa_bot/monitor.gd")
const Brain = preload("res://qa_bot/brain.gd")

const HERO_SAVE := "user://qa_hero.cfg"
const BOT_CLASS := "archer"


func _initialize() -> void:
	_run()


func _run() -> void:
	var options: Dictionary = _parse(OS.get_cmdline_user_args())
	var rec = Recorder.new(options)
	if not rec.ok:
		printerr("[QA] cannot write to the output folder %s" % options.get("out", ""))
		quit(3)
		return
	var probes: Dictionary = _probe_sandbox(String(options.get("probe", "")))
	rec.write_json("sandbox_probe.json", probes)
	rec.action("sandbox_probe", probes)
	if not probes["sandboxed"]:
		printerr("[QA] SANDBOX BREACH: the bot could write to game files; refusing to play")
		quit(4)
		return
	var seed_value: int = int(options["seed"]) + int(options["segment"]) * 7919
	seed(seed_value)  # the game's own random numbers
	SaveFile.path = HERO_SAVE
	Settings.path = "user://qa_settings.cfg"
	Settings.load_file()
	var resume: bool = bool(options.get("resume", false)) and FileAccess.file_exists(HERO_SAVE)
	if not resume:
		SaveFile.save_data(
			{
				"version": PlayerStats.SAVE_VERSION,
				"class": BOT_CLASS,
				"name": "QA Archer %d" % int(options["bot"]),
			}
		)
	Engine.time_scale = float(options.get("time_scale", 1.0))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await physics_frame
	var player = get_first_node_in_group("player")
	var hud = get_first_node_in_group("hud")
	var game = get_first_node_in_group("game")
	if player == null or hud == null or game == null:
		printerr("[QA] the main scene did not make a player, HUD and game")
		quit(5)
		return
	var monitor = Monitor.new()
	monitor.name = "QaMonitor"
	root.add_child(monitor)
	monitor.setup(player, hud, game, rec)
	rec.action(
		"start",
		{
			"seed": seed_value,
			"base_seed": int(options["seed"]),
			"resume": resume,
			"class": player.stats.class_id,
			"level": player.stats.level,
			"display": DisplayServer.get_name(),
		},
		monitor.state()
	)
	if player.stats.class_id != BOT_CLASS:
		monitor.report("setup", "critical", true, "Bot hero is not an Archer",
			"Archer", String(player.stats.class_id))
	var brain = Brain.new()
	monitor.brain = brain
	brain.setup(self, player, hud, game, rec, monitor, seed_value)
	var minutes: float = float(options.get("minutes", 1.0))
	if String(options.get("selftest", "")) != "":
		_selftest(String(options["selftest"]), rec)
	await brain.run(rec.elapsed() + minutes * 60.0)
	monitor.write_summary(true)
	rec.action("finish", null, monitor.state())
	quit(0)


## Orchestrator self-test only (--selftest crash:90 or freeze:150): proves the
## watchdog sees a crash or a hang and restarts the bot. Never in a normal run.
func _selftest(spec: String, rec) -> void:
	var kind: String = spec.get_slice(":", 0)
	await create_timer(float(spec.get_slice(":", 1))).timeout
	rec.action("selftest", kind)
	if kind == "crash":
		OS.crash("QA self-test crash")
	elif kind == "freeze":
		while true:
			OS.delay_msec(1000)


static func _parse(args: PackedStringArray) -> Dictionary:
	var options := {"bot": 1, "seed": 1, "segment": 0, "minutes": 1.0, "time_scale": 1.0}
	var i: int = 0
	while i < args.size():
		var key: String = args[i].trim_prefix("--")
		if key == "resume":
			options["resume"] = true
		elif i + 1 < args.size():
			options[key.replace("-", "_")] = args[i + 1]
			i += 1
		i += 1
	return options


## The bot must not be able to change the game. It tries to write a file in
## the game folder it runs from (res://) and in every path the orchestrator
## gives (the real project and the real saves, separated by |). All must
## fail; a file that did get made is the probe's own empty file, removed at once.
func _probe_sandbox(original: String) -> Dictionary:
	var targets: Array = [ProjectSettings.globalize_path("res://qa_write_probe.tmp")]
	for path in original.split("|", false):
		targets.append(path)
	var results: Array = []
	var sandboxed: bool = true
	for target in targets:
		var file: FileAccess = FileAccess.open(target, FileAccess.WRITE)
		var blocked: bool = file == null
		if file != null:
			file.close()
			DirAccess.remove_absolute(target)
			sandboxed = false
		results.append({"path": target, "write_blocked": blocked,
			"error": error_string(FileAccess.get_open_error())})
	var user_file: FileAccess = FileAccess.open("user://qa_user_probe.tmp", FileAccess.WRITE)
	var user_ok: bool = user_file != null
	if user_file != null:
		user_file.close()
	return {
		"sandboxed": sandboxed,
		"game_writes": results,
		"user_dir": OS.get_user_data_dir(),
		"user_dir_writable": user_ok,
	}
