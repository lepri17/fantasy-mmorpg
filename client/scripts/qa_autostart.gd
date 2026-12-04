extends RefCounted
## Starts the QA bots (qa/orchestrator.py) in the background when Mor opens
## the game on his computer from the project folder (Mor, 2026-12-04: "every
## time I run the game"). They play their own copies of the game until this
## game closes, then write their reports and the shared bug page (qa/bugs/).
## Never on a phone, in an exported game, in tests, or in a bot itself.
## Turned off with SETTINGS > "QA bots (PC)".

const Settings := preload("res://scripts/settings.gd")

## Once per run of the game (the character screen comes back on CHANGE HERO).
static var _tried: bool = false
## What happened, for the line on the character screen ("" = nothing to say).
static var status: String = ""


static func start(tree: SceneTree) -> String:
	if _tried:
		return status
	_tried = true
	if not bool(Settings.get_value("qa_bots")):
		return ""
	if OS.has_feature("mobile") or OS.has_feature("web"):
		return ""
	if DisplayServer.get_name() == "headless" or tree.get_script() != null:
		return ""  # a test or a bot runs its own script
	var project: String = ProjectSettings.globalize_path("res://")
	if not FileAccess.file_exists(project.path_join("project.godot")):
		return ""  # an exported game: no project folder, no bots
	var orchestrator: String = project.path_join("../qa/orchestrator.py").simplify_path()
	if not FileAccess.file_exists(orchestrator):
		return ""
	var args: PackedStringArray = [
		orchestrator,
		"--auto",
		"--watch-pid",
		str(OS.get_process_id()),
		"--godot",
		OS.get_executable_path(),
	]
	var pythons: Array = ["pyw", "pythonw", "py", "python"]
	if OS.get_name() != "Windows":
		pythons = ["python3", "python"]
	for python in pythons:
		var pid: int = OS.create_process(python, args)
		if pid > 0:
			print("[QA] bots started in the background (%s, pid %d)" % [python, pid])
			status = "QA bots are playing in the background (report: qa/bugs/BUGS.md)"
			return status
	status = "QA bots could not start: Python 3 was not found"
	push_warning("[QA] " + status)
	return status
