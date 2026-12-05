extends Node
## Watches the ghost players (ghost_players.gd) and the game around them, and
## keeps one bug page that grows from run to run, on the device:
##   user://qa_bugs/bugs.json   every bug once (same kind of problem = one bug)
##   user://qa_bugs/BUGS.md     the page to read or copy (admin panel: QA BOTS)
##   user://qa_bugs/evidence/   the ghost's save at the first time of each bug
## It only reads the game and reports. It never fixes anything; the one thing
## it does to the game is QA recovery: a ghost stuck for long is moved.

## How many log lines before an engine error go on the bug page.
const LOG_CONTEXT := 8
const PlayerStats := preload("res://scripts/player/player_stats.gd")
const SkillTree := preload("res://scripts/player/skill_tree.gd")
const ItemDb := preload("res://scripts/items/item_db.gd")
const GameData := preload("res://scripts/data/game_data.gd")
const CombatRules := preload("res://scripts/combat/combat_rules.gd")
const SaveFile := preload("res://scripts/player/save_file.gd")
const Scope := preload("res://scripts/scope.gd")

const LOG_PATH := "user://logs/godot.log"
const CHECK_EVERY := 1.0
const LOG_EVERY := 10.0
const WRITE_EVERY := 30.0
const STUCK_SECONDS := 10.0
const RECENT := 15
const SEVERITY := {"critical": 4, "high": 3, "medium": 2, "low": 1}

## Where the bug page is kept (the smoke test uses its own folder).
static var dir: String = "user://qa_bugs"

var db: Dictionary = {"next_id": 1, "sessions": 0, "bugs": {}}
var session: String = ""
var _ghosts: Dictionary = {}  # hero -> info
var _check_left: float = CHECK_EVERY
var _log_left: float = LOG_EVERY
var _write_left: float = WRITE_EVERY
var _dirty: bool = false
var _log_offset: int = -1
var _pending_skills: Array = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir + "/evidence")
	if FileAccess.file_exists(_db_path()):
		var loaded: Variant = JSON.parse_string(FileAccess.get_file_as_string(_db_path()))
		if loaded is Dictionary and loaded.has("bugs"):
			db = loaded
	db["sessions"] = int(db.get("sessions", 0)) + 1
	session = Time.get_datetime_string_from_system().replace("T", " ")
	_dirty = true


static func _db_path() -> String:
	return dir + "/bugs.json"


static func _page_path() -> String:
	return dir + "/BUGS.md"


func add_ghost(hero, brain, number: int, seed_value: int) -> void:
	_ghosts[hero] = {
		"brain": brain, "number": number, "seed": seed_value, "recent": [],
		"level_max": int(hero.stats.level), "still_for": 0.0, "last_pos": hero.global_position,
		"dead_for": 0.0,
	}
	action(hero, "start", {"seed": seed_value, "level": hero.stats.level})


func remove_ghost(hero) -> void:
	_ghosts.erase(hero)


## One step of a ghost, kept with any bug found right after it.
func action(hero, what: String, detail: Variant) -> void:
	if not _ghosts.has(hero):
		return
	var recent: Array = _ghosts[hero]["recent"]
	recent.append("%s %s %s (Lv%d %s, HP %d/%d)" % [
		Time.get_time_string_from_system(), what, JSON.stringify(detail),
		hero.stats.level, hero.stats.map_id, hero.hp, hero.max_hp,
	])
	if recent.size() > RECENT:
		recent.pop_front()


## Skill presses are checked in physics steps: the hero reads its buttons in
## its physics step, and there can be many drawn frames in one step.
func _physics_process(_delta: float) -> void:
	_check_skills()


func _process(delta: float) -> void:
	_check_left -= delta
	if _check_left <= 0.0:
		_check_left = CHECK_EVERY
		for hero in _ghosts.keys():
			if is_instance_valid(hero) and hero.visible:
				_check_hero(hero, CHECK_EVERY)
	_log_left -= delta
	if _log_left <= 0.0:
		_log_left = LOG_EVERY
		_scan_log()
	_write_left -= delta
	if _write_left <= 0.0:
		_write_left = WRITE_EVERY
		flush()


# --- the game's rules on each ghost ---------------------------------------------

func _check_hero(hero, step: float) -> void:
	var info: Dictionary = _ghosts[hero]
	var stats = hero.stats
	if hero.max_hp <= 0 or hero.hp < 0 or hero.hp > hero.max_hp:
		report(hero, "invariant", "high", true, "Hero HP out of range",
			"0 <= HP <= max HP", "HP %d / %d" % [hero.hp, hero.max_hp])
	if hero.stamina < -0.01 or hero.stamina > hero.max_stamina + 0.01:
		report(hero, "invariant", "medium", true, "Stamina out of range",
			"0 <= stamina <= max", "%.1f / %.1f" % [hero.stamina, hero.max_stamina])
	if stats.gold < 0 or stats.xp < 0:
		report(hero, "invariant", "high", true, "Negative gold or EXP",
			"gold >= 0 and EXP >= 0", "gold %d, EXP %d" % [stats.gold, stats.xp])
	if stats.level < int(info["level_max"]):
		report(hero, "progression", "high", true, "Level went down",
			"Level never goes down", "Lv %d after Lv %d" % [stats.level, info["level_max"]])
	info["level_max"] = maxi(int(info["level_max"]), int(stats.level))
	if stats.xp_to_next() > 0 and stats.xp >= stats.xp_to_next():
		report(hero, "progression", "medium", true, "EXP is above what the next level needs",
			"EXP below %d" % stats.xp_to_next(), "EXP %d" % stats.xp)
	if SkillTree.has_tree(stats.class_id) and stats.skill_points() < 0:
		report(hero, "skills", "high", true, "Negative skill points", ">= 0",
			str(stats.skill_points()))
	if stats.free_points() < 0:
		report(hero, "progression", "high", true, "Negative stat points", ">= 0",
			str(stats.free_points()))
	if stats.bag.size() > PlayerStats.bag_size:
		report(hero, "inventory", "high", true, "Bag holds more than it has room for",
			"At most %d stacks" % PlayerStats.bag_size, "%d stacks" % stats.bag.size())
	var map = Scope.first(hero, "maps")
	if map != null and map.has_method("bounds"):
		var bounds: Rect2 = map.bounds()
		if bounds.size != Vector2.ZERO and not bounds.grow(96.0).has_point(hero.global_position):
			report(hero, "invariant", "high", true, "Hero walked out of the map",
				"Inside %s" % str(bounds), "At %s" % str(hero.global_position))
	if hero.is_dead:
		info["dead_for"] = float(info["dead_for"]) + step
		if float(info["dead_for"]) > float(stats.rule("respawn_seconds")) + 15.0:
			info["dead_for"] = -1000.0
			report(hero, "death", "high", true, "Hero did not get up after dying",
				"Up after %s s" % str(stats.rule("respawn_seconds")), "Still dead after 15 s more")
	else:
		info["dead_for"] = 0.0
	_check_stuck(hero, info, step)
	_check_hits(hero)


func _check_stuck(hero, info: Dictionary, step: float) -> void:
	var brain = info["brain"]
	var moved: float = hero.global_position.distance_to(info["last_pos"])
	var blocked: bool = (
		brain.wants_to_move and not hero.is_dead and not hero.statuses.is_active("stun")
	)
	if blocked and moved < 3.0:
		info["still_for"] = float(info["still_for"]) + step
	else:
		info["still_for"] = 0.0
		info["last_pos"] = hero.global_position
	if float(info["still_for"]) >= STUCK_SECONDS:
		info["still_for"] = 0.0
		report(hero, "stuck", "medium", false, "Hero stuck in %s" % hero.stats.map_id,
			"Holding a direction moves the hero", "No movement for %d s" % int(STUCK_SECONDS),
			{"position": [roundi(hero.global_position.x), roundi(hero.global_position.y)]})
		var nav: RID = hero.get_world_2d().navigation_map
		var free_spot: Vector2 = NavigationServer2D.map_get_random_point(nav, 1, false)
		if free_spot != Vector2.ZERO:
			hero.global_position = free_spot  # QA recovery, so the ghost plays on
		info["last_pos"] = hero.global_position


func _check_hits(hero) -> void:
	var log = hero.combat_log
	if not "qa_hits" in log or log.qa_hits.is_empty():
		return
	var hits: Array = log.qa_hits
	log.qa_hits = []
	var ceiling: float = _damage_ceiling(hero)
	for hit in hits:
		if hit.get("miss", false):
			continue
		var damage: int = int(hit.get("damage", 0))
		if damage < 1:
			report(hero, "damage", "high", true, "A hit did %d damage" % damage,
				"Every hit that lands does at least 1", JSON.stringify(hit))
		elif damage > ceiling * 3.0:
			report(hero, "damage", "high", true, "A hit did far more than the rules allow",
				"At most about %d" % roundi(ceiling), str(damage))


func _damage_ceiling(hero) -> float:
	var stats = hero.stats
	var best: float = float(CombatRules.settings.get("combo_finisher_multiplier", 1.6))
	for skill_id in hero.class_skills():
		best = maxf(best, float(hero.skill_entry(skill_id).get("damage_multiplier", 1.0)))
	var spread: float = 1.0 + float(CombatRules.settings.get("damage_spread", 0.2))
	var crit: float = (
		float(CombatRules.settings.get("crit_multiplier", 1.5)) + stats.total("crit_damage")
	)
	var bonus: float = 1.0 + maxf(float(hero.get("_damage_bonus")), 0.5)
	return (
		stats.attack_damage() * best * (1.0 + stats.skill_damage_bonus())
		* spread * crit * bonus * 1.5 + 5.0
	)


# --- actions the brain asks the watch to do and check ---------------------------

## A skill press: if it was ready, it must fire; if not, it must not.
func before_skill(hero, skill_id: String) -> void:
	var entry: Dictionary = hero.skill_entry(skill_id)
	var action_name: String = String(hero.skills_data()[skill_id]["action"])
	var ready: bool = hero.can_use(skill_id) and not hero.statuses.is_active("stun")
	var borderline: bool = (
		not ready and hero.skill_lock(skill_id) == ""
		and float(hero.cooldown_left(action_name)) < 0.25
		and hero.stamina + 4.0 >= float(entry.get("stamina", 0.0))
	)
	_pending_skills.append({
		"hero": hero, "skill": skill_id, "ready": ready, "borderline": borderline,
		"used": int(hero.stats.record.counters.get("skills_used", 0)), "frames": 3,
	})


func _check_skills() -> void:
	for pending in _pending_skills.duplicate():
		pending["frames"] = int(pending["frames"]) - 1
		if int(pending["frames"]) > 0:
			continue
		_pending_skills.erase(pending)
		var hero = pending["hero"]
		if not is_instance_valid(hero) or hero.is_dead or not hero.is_physics_processing():
			continue  # gone, dead, or paused for a map change: no verdict
		var fired: bool = int(hero.stats.record.counters.get("skills_used", 0)) > int(pending["used"])
		if pending["ready"] and not fired and not hero.statuses.is_active("stun"):
			report(hero, "skill", "medium", false, "%s did not fire though it was ready" % pending["skill"],
				"Pressing a ready skill uses it", "Nothing happened")
		elif not pending["ready"] and fired and not pending["borderline"]:
			report(hero, "skill", "high", true, "%s fired though it was not ready" % pending["skill"],
				"A skill on cooldown, locked or without stamina does not fire", "It fired")


func check_raise(hero, skill_id: String) -> void:
	var stats = hero.stats
	var problem: String = SkillTree.raise_problem(stats, skill_id)
	var level: int = SkillTree.level(stats, skill_id)
	var points: int = SkillTree.free_points(stats)
	hero.raise_skill(skill_id)
	var after: int = SkillTree.level(stats, skill_id)
	if problem == "" and after != level + 1:
		report(hero, "skills", "high", true, "Raising %s did nothing" % skill_id,
			"Lv %d" % (level + 1), "Lv %d" % after)
	elif problem != "" and after != level:
		report(hero, "skills", "high", true, "Raised %s though: %s" % [skill_id, problem],
			"Lv %d stays" % level, "Lv %d" % after)
	elif SkillTree.free_points(stats) > points:
		report(hero, "skills", "high", true, "Raising a skill gave points",
			"%d or less" % points, str(SkillTree.free_points(stats)))


func check_upgrade(hero, slot: String) -> void:
	var stats = hero.stats
	var plus: int = int(stats.equipment[slot].get("plus", 0))
	var gold: int = stats.gold
	hero.upgrade_equipped(slot, false)
	var after: int = int(stats.equipment[slot].get("plus", 0))
	if after < plus or after > plus + 1:
		report(hero, "upgrade", "high", true, "Upgrade changed + by more than one or lowered it",
			"+%d or +%d" % [plus, plus + 1], "+%d" % after)
	elif after == plus + 1 and stats.gold >= gold:
		report(hero, "upgrade", "high", true, "Upgrade was free", "Gold goes down",
			"%d -> %d" % [gold, stats.gold])


func check_equip(hero, index: int) -> void:
	var stats = hero.stats
	var item_id: String = String(stats.bag[index]["id"])
	var item: Dictionary = GameData.table("items")["items"].get(item_id, {})
	var slot: String = String(item.get("slot", ""))
	var classes: Array = item.get("classes", [])
	var can_wear: bool = (
		(classes.is_empty() or stats.class_id in classes)
		and ItemDb.required_level(item_id) <= int(stats.level)
	)
	var had: String = String(stats.equipment.get(slot, {}).get("id", ""))
	hero.equip_from_bag(index)
	var worn: String = String(stats.equipment.get(slot, {}).get("id", ""))
	if can_wear and worn != item_id:
		report(hero, "inventory", "medium", false, "Could not wear %s" % item_id,
			"Gear of the class at the hero's level is worn", "%s still wears %s" % [slot, worn])
	elif not can_wear and worn == item_id and had != item_id:
		report(hero, "inventory", "high", true, "Wore %s it should not wear" % item_id,
			"Other class or higher level gear is refused", "It was worn")


# --- script and engine errors (the game's own log) --------------------------------

func _scan_log() -> void:
	if not FileAccess.file_exists(LOG_PATH):
		return
	var file: FileAccess = FileAccess.open(LOG_PATH, FileAccess.READ)
	if file == null:
		return
	var length: int = file.get_length()
	if _log_offset < 0 or _log_offset > length:
		_log_offset = length  # this run's errors only, from now on
		return
	file.seek(_log_offset)
	var text: String = file.get_buffer(length - _log_offset).get_string_from_utf8()
	_log_offset = length
	var lines: PackedStringArray = text.split("\n")
	for i in lines.size():
		var line: String = lines[i]
		var kind: String = ""
		for prefix in ["SCRIPT ERROR: ", "USER SCRIPT ERROR: ", "USER ERROR: ", "ERROR: "]:
			if line.begins_with(prefix):
				kind = prefix.trim_suffix(": ")
				break
		if kind == "" or "[QA" in line or "leaked at exit" in line:
			continue
		var message: String = line.substr(kind.length() + 2)
		var where: String = lines[i + 1].strip_edges().trim_prefix("at: ") if i + 1 < lines.size() else ""
		var script: bool = "SCRIPT" in kind
		report(null, "script_error" if script else "engine_error", "high" if script else "medium",
			script, "%s: %s" % [kind, message.left(200)], "No errors in the game log",
			"%s at %s" % [message, where], {"location": where, "log_before": _lines_before(lines, i)})


## The few log lines just before an error (the "[QA]" marks say what the player
## and the bots were doing), so an engine error with no script line can be traced.
static func _lines_before(lines: PackedStringArray, index: int) -> PackedStringArray:
	var before := PackedStringArray()
	var i: int = index - 1
	while i >= 0 and before.size() < LOG_CONTEXT:
		var line: String = lines[i].strip_edges()
		if line != "" and not line.begins_with("at: "):
			before.insert(0, line.left(160))
		i -= 1
	return before


# --- the bug page --------------------------------------------------------------------

func report(hero, category: String, severity: String, confirmed: bool, title: String,
		expected: String, actual: String, extra: Dictionary = {}) -> void:
	var regex := RegEx.new()
	regex.compile("[-+]?[0-9]+(\\.[0-9]+)?")
	var signature: String = category + "|" + regex.sub(title, "#", true)
	if extra.has("location"):
		signature += "|" + regex.sub(String(extra["location"]), "#", true)
	var bugs: Dictionary = db["bugs"]
	var bug: Dictionary = bugs.get(signature, {})
	if bug.is_empty():
		bug = {
			"id": "BUG-%04d" % int(db["next_id"]), "signature": signature, "category": category,
			"severity": severity, "status": "suspected", "title": title, "count": 0,
			"sessions": [], "first_seen": session, "expected": expected, "actual": actual,
		}
		db["next_id"] = int(db["next_id"]) + 1
		bugs[signature] = bug
		_save_evidence(hero, bug)
		push_warning("[QA-GHOST] new bug %s: %s" % [bug["id"], title])
	bug["count"] = int(bug["count"]) + 1
	bug["last_seen"] = session
	if not session in bug["sessions"]:
		bug["sessions"].append(session)
	if SEVERITY.get(severity, 0) > SEVERITY.get(bug["severity"], 0):
		bug["severity"] = severity
	if confirmed:
		bug["status"] = "confirmed"
	if int(bug["count"]) <= 3 and hero != null and _ghosts.has(hero):
		bug["actual"] = actual
		bug["where"] = "%s at (%d, %d), Lv %d, HP %d/%d, bot %d (seed %d)" % [
			hero.stats.map_id, roundi(hero.global_position.x), roundi(hero.global_position.y),
			hero.stats.level, hero.hp, hero.max_hp, _ghosts[hero]["number"], _ghosts[hero]["seed"],
		]
		bug["recent"] = _ghosts[hero]["recent"].duplicate()
	if extra.has("location"):
		bug["location"] = extra["location"]
	if extra.has("log_before") and int(bug["count"]) <= 3:
		bug["log_before"] = Array(extra["log_before"])
	_dirty = true


func _save_evidence(hero, bug: Dictionary) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var path: String = "%s/evidence/%s.cfg" % [dir, bug["id"]]
	SaveFile.save_to(path, hero.stats.to_dict())
	bug["save"] = path


func flush() -> void:
	if not _dirty:
		return
	_dirty = false
	var file: FileAccess = FileAccess.open(_db_path(), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(db, " "))
		file.close()
	var page: FileAccess = FileAccess.open(_page_path(), FileAccess.WRITE)
	if page != null:
		page.store_string(page_text())
		page.close()


func open_count() -> int:
	return db["bugs"].size()


func page_text() -> String:
	var bugs: Array = db["bugs"].values()
	bugs.sort_custom(func(a, b) -> bool:
		var rank_a: int = SEVERITY.get(a["severity"], 0) * 2 + int(a["status"] == "confirmed")
		var rank_b: int = SEVERITY.get(b["severity"], 0) * 2 + int(b["status"] == "confirmed")
		return rank_a > rank_b if rank_a != rank_b else int(a["count"]) > int(b["count"])
	)
	var lines: PackedStringArray = [
		"# BUGS - found by the ghost QA bots (phone)",
		"",
		"%d bugs from %d sessions; updated %s. Device: %s %s." % [
			bugs.size(), int(db.get("sessions", 0)), session, OS.get_name(), OS.get_model_name(),
		],
		"confirmed = a game rule was broken for sure; suspected = needs a person to look.",
		"",
		"| ID | Severity | Status | Seen | Sessions | Title |",
		"|---|---|---|---|---|---|",
	]
	for bug in bugs:
		lines.append("| %s | %s | %s | %d | %d | %s |" % [
			bug["id"], bug["severity"], bug["status"], int(bug["count"]),
			bug["sessions"].size(), String(bug["title"]).left(80),
		])
	for bug in bugs:
		lines.append("")
		lines.append("## %s [%s, %s] %s" % [bug["id"], bug["severity"], bug["status"], bug["title"]])
		lines.append("- Seen %d times in %d session(s); first %s, last %s" % [
			int(bug["count"]), bug["sessions"].size(), bug["first_seen"], bug.get("last_seen", ""),
		])
		lines.append("- Expected: %s" % bug["expected"])
		lines.append("- Actual: %s" % bug["actual"])
		if bug.has("where"):
			lines.append("- Where: %s" % bug["where"])
		if bug.has("location"):
			lines.append("- Code: %s" % bug["location"])
		if bug.has("save"):
			lines.append("- Save of the bot at the first time: %s" % bug["save"])
		if bug.has("log_before"):
			lines.append("- Log lines just before it:")
			for line in bug["log_before"]:
				lines.append("  - %s" % line)
		if bug.has("recent"):
			lines.append("- Last steps of the bot:")
			for step in bug["recent"]:
				lines.append("  - %s" % step)
	return "\n".join(lines) + "\n"


func clear_page() -> void:
	db = {"next_id": int(db["next_id"]), "sessions": 0, "bugs": {}}
	_dirty = true
	flush()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		flush()
