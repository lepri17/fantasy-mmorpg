extends RefCounted
## QA bot: writes everything a bot does and finds into its own output folder.
## Files (all inside the folder the orchestrator gives, never in the game):
##   actions.jsonl   every action, with the game state, for reproduction
##   findings.jsonl  every problem found (confirmed or suspected)
##   status.json     heartbeat for the watchdog, rewritten every few seconds
##   summary.json    progression, coverage and performance, rewritten often
##   screenshots/    pictures taken when a problem is found (and now and then)
##   saves/          a copy of the hero's save at each problem, to reproduce it

const MAX_DETAILED_REPEATS := 3  # after this, a repeated finding is only counted
const RECENT_ACTIONS := 40
const MAX_WRITTEN_REPEATS := 50  # after this, a repeat is only counted (no flood)

var out_dir: String = ""
var bot_id: int = 0
var seed_value: int = 0
var segment: int = 0
var ok: bool = false
var started_ms: int = 0
var counters: Dictionary = {}  # coverage counters kept across restarts
var recent: Array = []
var _actions: FileAccess = null
var _findings: FileAccess = null
var _finding_counts: Dictionary = {}
var _screens_taken: int = 0
var _tick: int = 0


func _init(options: Dictionary) -> void:
	out_dir = String(options.get("out", ""))
	bot_id = int(options.get("bot", 0))
	seed_value = int(options.get("seed", 0))
	segment = int(options.get("segment", 0))
	started_ms = Time.get_ticks_msec()
	if out_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("screenshots"))
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("saves"))
	_actions = _open_append(out_dir.path_join("actions.jsonl"))
	_findings = _open_append(out_dir.path_join("findings.jsonl"))
	ok = _actions != null and _findings != null
	var old: Variant = _read_json(out_dir.path_join("summary.json"))
	if old is Dictionary and old.get("bot_counters") is Dictionary:
		counters = old["bot_counters"]
	for line in _read_lines(out_dir.path_join("findings.jsonl")):
		var signature: String = String(line.get("signature", ""))
		_finding_counts[signature] = int(_finding_counts.get(signature, 0)) + 1


static func _open_append(file_path: String) -> FileAccess:
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(file_path, FileAccess.WRITE)
	if file != null:
		file.seek_end()
	return file


static func _read_json(file_path: String) -> Variant:
	if not FileAccess.file_exists(file_path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(file_path))


static func _read_lines(file_path: String) -> Array:
	var lines: Array = []
	if not FileAccess.file_exists(file_path):
		return lines
	for text in FileAccess.get_file_as_string(file_path).split("\n", false):
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			lines.append(parsed)
	return lines


func elapsed() -> float:
	return (Time.get_ticks_msec() - started_ms) / 1000.0


func count(key: String, amount: int = 1) -> void:
	counters[key] = int(counters.get(key, 0)) + amount


## One action of the bot, with where the hero was. Also printed, so the game
## log shows what the bot was doing right before any engine or script error.
func action(name: String, detail: Variant = null, state: Dictionary = {}) -> void:
	_tick += 1
	var entry := {
		"bot": bot_id,
		"seg": segment,
		"n": _tick,
		"t": snappedf(elapsed(), 0.01),
		"unix": Time.get_unix_time_from_system(),
		"action": name,
		"detail": detail,
		"state": state,
	}
	recent.append(entry)
	if recent.size() > RECENT_ACTIONS:
		recent.pop_front()
	if _actions != null:
		_actions.store_line(JSON.stringify(entry))
		_actions.flush()
	print("[QA] bot%d seg%d #%d %s %s" % [bot_id, segment, _tick, name, JSON.stringify(detail)])


## A problem. kind: "confirmed" (a rule of the game was broken for sure) or
## "suspected" (looks wrong, a person should look). Returns the record.
func finding(
	category: String,
	severity: String,
	confirmed: bool,
	title: String,
	expected: String,
	actual: String,
	state: Dictionary,
	extra: Dictionary = {},
	tree: SceneTree = null
) -> Dictionary:
	var signature: String = category + "|" + _normalize(title)
	var seen: int = int(_finding_counts.get(signature, 0))
	_finding_counts[signature] = seen + 1
	count("findings")
	if seen >= MAX_WRITTEN_REPEATS:
		count("repeat:" + signature)
		return {}
	var record := {
		"bot": bot_id,
		"seed": seed_value,
		"segment": segment,
		"t": snappedf(elapsed(), 0.01),
		"unix": Time.get_unix_time_from_system(),
		"signature": signature,
		"category": category,
		"severity": severity,
		"status": "confirmed" if confirmed else "suspected",
		"title": title,
		"expected": expected,
		"actual": actual,
		"state": state,
		"extra": extra,
		"occurrence": seen + 1,
	}
	if seen < MAX_DETAILED_REPEATS:
		record["recent_actions"] = recent.duplicate(true)
		var tag: String = "b%d_s%d_%d" % [bot_id, segment, _tick]
		if tree != null:
			record["screenshot"] = screenshot(tree, "finding_" + tag)
		record["save_copy"] = copy_save("finding_" + tag)
	if _findings != null:
		_findings.store_line(JSON.stringify(record))
		_findings.flush()
	push_warning("[QA-FINDING] %s %s: %s" % [record["status"], category, title])
	return record


## True while a finding like this one still gets screenshots and a save copy.
func detail_wanted(category: String, title: String) -> bool:
	return int(_finding_counts.get(category + "|" + _normalize(title), 0)) < MAX_DETAILED_REPEATS


## Numbers and ids change from one time to the next; the kind of problem does not.
static func _normalize(text: String) -> String:
	var regex := RegEx.new()
	regex.compile("[-+]?[0-9]+(\\.[0-9]+)?")
	return regex.sub(text, "#", true)


## A picture of the game. Empty when there is no screen (headless mode).
func screenshot(tree: SceneTree, file_name: String) -> String:
	if DisplayServer.get_name() == "headless" or tree == null:
		return ""
	var relative: String = "screenshots/%s.png" % file_name
	_capture_after_draw(tree, out_dir.path_join(relative))
	_screens_taken += 1
	return relative


## The picture is taken after the next frame is drawn, so a window that just
## opened (often the problem itself) is in it.
func _capture_after_draw(tree: SceneTree, file_path: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var texture: ViewportTexture = tree.root.get_viewport().get_texture()
	if texture == null:
		return
	var image: Image = texture.get_image()
	if image != null and not image.is_empty():
		image.save_png(file_path)


## A copy of the hero's save as it is now: loading it puts a tester where the
## bot was (QA output folder only; the real saves are never touched).
func copy_save(file_name: String) -> String:
	var source: String = "user://qa_hero.cfg"
	if not FileAccess.file_exists(source):
		return ""
	var relative: String = "saves/%s.cfg" % file_name
	var data: PackedByteArray = FileAccess.get_file_as_bytes(source)
	var file: FileAccess = FileAccess.open(out_dir.path_join(relative), FileAccess.WRITE)
	if file == null:
		return ""
	file.store_buffer(data)
	file.close()
	return relative


## Written via a temporary file and a rename, so the watchdog never reads half a file.
func write_json(file_name: String, data: Dictionary) -> void:
	var final_path: String = out_dir.path_join(file_name)
	var temp_path: String = final_path + ".tmp"
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data, " "))
	file.close()
	DirAccess.rename_absolute(temp_path, final_path)
