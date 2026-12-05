extends PanelContainer
## The skill tree window (SKILLS button or K), for a class with a tree (the
## Archer so far, skill_tree.gd). Left: the branches, one big button per skill
## with its level, and a bar from a skill down to the one that needs it (gold
## once the need is met). Right: the chosen skill: what it does now and at the
## next level, what it needs, its two paths, and the button that spends a
## point. Only shows state: each change is a request that the HUD passes on to
## the player ("raise_skill", "choose_skill_path", "reset_skills").

signal close_requested
signal request(method: String, argument: Variant)

const UiStyle := preload("res://scripts/ui/ui_style.gd")
const SkillTree := preload("res://scripts/player/skill_tree.gd")
const SkillIcons := preload("res://scripts/ui/skill_icons.gd")
## The picture on a skill's button in the window, and on a path's button.
const ICON_SIDE := 50
const NODE_SIZE := Vector2(158, 76)
const DETAILS_WIDTH := 330.0
const LEARNED := Color(0.2, 0.4, 0.3)
const CAN_RAISE := Color(0.32, 0.5, 0.22)
const LOCKED := Color(0.24, 0.2, 0.28)
const SELECTED_BORDER := Color(1.0, 0.86, 0.45)
const BORDER := Color(0.5, 0.42, 0.3)
const LINK_ON := Color(1.0, 0.8, 0.35)
const LINK_OFF := Color(0.38, 0.34, 0.44)
const DIM_TEXT := Color(0.78, 0.75, 0.84)
const POINTS_COLOR := Color(0.55, 1.0, 0.6)
const NEED_COLOR := Color(1.0, 0.6, 0.55)
const GREEN := Color(0.22, 0.48, 0.3)
const BROWN := Color(0.5, 0.3, 0.18)
const PURPLE := Color(0.42, 0.26, 0.55)
## How a passive's numbers read: "+9% Attack".
const BONUS_WORDS := {
	"attack_percent": "Attack",
	"accuracy": "Accuracy",
	"crit_chance": "Crit",
	"crit_damage": "Crit damage",
	"run_speed": "Run speed",
	"evasion": "Evasion",
}

## The skill shown on the right.
var selected: String = ""
var _class_id: String = ""
var _stats = null
var _points_label: Label
var _reset_button: Button
var _branches: HBoxContainer
## Skill id -> its Button, and -> the bar above it (to the skill it needs).
var _node_buttons: Dictionary = {}
var _links: Dictionary = {}
var _name_label: Label
var _kind_label: Label
var _text_label: Label
var _now_label: Label
var _next_label: Label
var _need_label: Label
var _path_box: VBoxContainer
var _raise_button: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", UiStyle.frame_style())
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	column.add_child(_title_row())
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	_branches = HBoxContainer.new()
	_branches.add_theme_constant_override("separation", 12)
	body.add_child(_branches)
	body.add_child(_details())


## stats is a player_stats.gd object.
func refresh(stats) -> void:
	_stats = stats
	if stats.class_id != _class_id:
		_class_id = stats.class_id
		_build_branches()
		selected = ""
	if selected == "" and not SkillTree.skill_ids(_class_id).is_empty():
		selected = SkillTree.skill_ids(_class_id)[0]
	var points: int = stats.skill_points()
	_points_label.text = "SKILL POINTS %d" % points
	_points_label.add_theme_color_override("font_color", POINTS_COLOR if points > 0 else DIM_TEXT)
	var cost: int = stats.reset_cost()
	_reset_button.text = "RESET (%d G)" % cost if cost > 0 else "RESET (FREE)"
	var anything: bool = SkillTree.points_spent(stats) > 0 or not stats.skill_paths.is_empty()
	UiStyle.set_enabled(_reset_button, anything and stats.gold >= cost)
	for skill_id in _node_buttons:
		_paint_node(skill_id)
	_show_details()


## Shows a skill on the right (a tap on its button).
func select(skill_id: String) -> void:
	selected = skill_id
	if _stats != null:
		refresh(_stats)


## The text on a skill's button now (the tests read it).
func node_text(skill_id: String) -> String:
	return _node_buttons[skill_id].text if _node_buttons.has(skill_id) else ""


## The text of the right side now: name, what it does, what it needs (tests).
func details_text() -> String:
	return "\n".join(
		[_name_label.text, _now_label.text, _next_label.text, _need_label.text, _raise_button.text]
	)


func _title_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var heading := UiStyle.label("SKILL TREE", 22, UiStyle.GOLD_TEXT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(heading)
	_points_label = UiStyle.label("", 20, POINTS_COLOR)
	row.add_child(_points_label)
	_reset_button = UiStyle.button("RESET", BROWN, Vector2(150, 40))
	_reset_button.pressed.connect(func() -> void: request.emit("reset_skills", null))
	row.add_child(_reset_button)
	var close := UiStyle.button("X", Color(0.55, 0.2, 0.25), Vector2(46, 40))
	close.pressed.connect(func() -> void: close_requested.emit())
	row.add_child(close)
	return row


## One column per branch: its name, then its skills top to bottom, with a bar
## between a skill and the one under it.
func _build_branches() -> void:
	for child in _branches.get_children():
		_branches.remove_child(child)
		child.queue_free()
	_node_buttons.clear()
	_links.clear()
	for branch in SkillTree.of(_class_id).get("branches", []):
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 0)
		column.add_child(_centered(UiStyle.label(branch["name"], 18, UiStyle.GOLD_TEXT)))
		column.add_child(_centered(UiStyle.label(branch.get("text", ""), 13, DIM_TEXT)))
		var first: bool = true
		for skill_id in branch["skills"]:
			var link := ColorRect.new()
			link.custom_minimum_size = Vector2(6, 26 if not first else 10)
			link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			link.color = Color(0, 0, 0, 0)
			column.add_child(link)
			_links[skill_id] = link
			var button := Button.new()
			button.custom_minimum_size = NODE_SIZE
			button.focus_mode = Control.FOCUS_NONE
			button.add_theme_font_size_override("font_size", 14)
			button.add_theme_constant_override("icon_max_width", ICON_SIDE)
			button.add_theme_constant_override("h_separation", 6)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.pressed.connect(select.bind(skill_id))
			column.add_child(button)
			_node_buttons[skill_id] = button
			first = false
		_branches.add_child(column)


## A skill's button: name, level, path; green when a point can go in, darker
## when learned, grey when closed; a gold edge on the one shown.
func _paint_node(skill_id: String) -> void:
	var button: Button = _node_buttons[skill_id]
	var level: int = SkillTree.level(_stats, skill_id)
	var most: int = SkillTree.max_level(_class_id, skill_id)
	var info: Dictionary = SkillTree.info(_class_id, skill_id)
	var lines: Array = [String(info.get("name", skill_id)), "Lv %d / %d" % [level, most]]
	var path_id: String = String(_stats.skill_paths.get(skill_id, ""))
	if path_id != "":
		lines.append(String(SkillTree.paths(_class_id, skill_id)[path_id]["name"]))
	elif SkillTree.is_passive(_class_id, skill_id):
		lines.append("passive")
	button.text = "\n".join(lines)
	button.icon = SkillIcons.for_skill(skill_id, path_id)
	var open: bool = SkillTree.raise_problem(_stats, skill_id) == ""
	var fill: Color = CAN_RAISE if open else (LEARNED if level > 0 else LOCKED)
	for state in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = fill.lightened(0.12) if state == "pressed" else fill
		box.border_color = SELECTED_BORDER if skill_id == selected else BORDER
		box.set_border_width_all(4 if skill_id == selected else 2)
		box.set_corner_radius_all(10)
		button.add_theme_stylebox_override(state, box)
	var faded: bool = level == 0 and not open
	button.add_theme_color_override("font_color", DIM_TEXT if faded else Color.WHITE)
	var needs: Dictionary = SkillTree.node(_class_id, skill_id).get("requires", {})
	var link: ColorRect = _links[skill_id]
	link.color = Color(0, 0, 0, 0)
	for needed in needs:  # a bar only to the skill right above it in the branch
		if _above(skill_id) == needed:
			var met: bool = SkillTree.level(_stats, needed) >= int(needs[needed])
			link.color = LINK_ON if met else LINK_OFF


## The skill just above this one in its branch, or "".
func _above(skill_id: String) -> String:
	for branch in SkillTree.of(_class_id).get("branches", []):
		var index: int = branch["skills"].find(skill_id)
		if index > 0:
			return branch["skills"][index - 1]
	return ""


func _details() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(DETAILS_WIDTH, 0)
	box.add_theme_constant_override("separation", 4)
	_name_label = UiStyle.label("", 22, UiStyle.GOLD_TEXT)
	box.add_child(_name_label)
	_kind_label = UiStyle.label("", 15, DIM_TEXT)
	box.add_child(_kind_label)
	_text_label = _wrapped(UiStyle.label("", 15, Color.WHITE))
	box.add_child(_text_label)
	_now_label = _wrapped(UiStyle.label("", 15, Color.WHITE))
	box.add_child(_now_label)
	_next_label = _wrapped(UiStyle.label("", 15, POINTS_COLOR))
	box.add_child(_next_label)
	_need_label = _wrapped(UiStyle.label("", 15, NEED_COLOR))
	box.add_child(_need_label)
	_path_box = VBoxContainer.new()
	_path_box.add_theme_constant_override("separation", 6)
	box.add_child(_path_box)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(space)
	_raise_button = UiStyle.button("LEARN", GREEN, Vector2(0, 64))
	_raise_button.pressed.connect(func() -> void: request.emit("raise_skill", selected))
	box.add_child(_raise_button)
	return box


func _show_details() -> void:
	if selected == "" or _stats == null:
		return
	var level: int = SkillTree.level(_stats, selected)
	var most: int = SkillTree.max_level(_class_id, selected)
	var info: Dictionary = SkillTree.info(_class_id, selected)
	var path_id: String = String(_stats.skill_paths.get(selected, ""))
	_name_label.text = String(info.get("name", selected))
	var kind: String = "Passive" if SkillTree.is_passive(_class_id, selected) else "Skill"
	_kind_label.text = "%s, Lv %d / %d" % [kind, level, most]
	_text_label.text = String(info.get("text", ""))
	_now_label.text = "Now: " + _effect_text(selected, level, path_id) if level > 0 else ""
	_next_label.text = ""
	if level < most:
		_next_label.text = "Next: " + _effect_text(selected, level + 1, path_id)
	var problem: String = SkillTree.raise_problem(_stats, selected)
	_need_label.text = problem if level < most else ""
	_show_paths(level, path_id)
	if level >= most:
		_raise_button.text = "MAX"
	else:
		_raise_button.text = ("LEARN" if level == 0 else "UPGRADE") + "  (1 SKILL POINT)"
	UiStyle.set_enabled(_raise_button, problem == "")


## The two paths: what each does, and a button for each once the skill is at
## their level; the one taken, once it is chosen.
func _show_paths(level: int, path_id: String) -> void:
	for child in _path_box.get_children():
		_path_box.remove_child(child)
		child.queue_free()
	var options: Dictionary = SkillTree.paths(_class_id, selected)
	if options.is_empty():
		return
	if path_id != "":
		var taken: Dictionary = options[path_id]
		var line: String = "Path: %s. %s" % [taken["name"], taken["text"]]
		_path_box.add_child(_wrapped(UiStyle.label(line, 15, UiStyle.GOLD_TEXT)))
		return
	var at: int = SkillTree.path_level(_class_id, selected)
	var heading: String = "Choose a path:" if level >= at else "At Lv%d, one of two paths:" % at
	_path_box.add_child(UiStyle.label(heading, 15, UiStyle.GOLD_TEXT))
	for option_id in options:
		var option: Dictionary = options[option_id]
		if level >= at:
			var button := UiStyle.button(String(option["name"]).to_upper(), PURPLE, Vector2(0, 52))
			button.icon = SkillIcons.for_skill(option_id)
			button.add_theme_constant_override("icon_max_width", 40)
			var choice: Array = [selected, option_id]
			button.pressed.connect(func() -> void: request.emit("choose_skill_path", choice))
			_path_box.add_child(button)
		var about: String = "%s: %s" % [option["name"], option["text"]]
		_path_box.add_child(_wrapped(UiStyle.label(about, 13, DIM_TEXT)))


## What the skill does at a level and path, in a few words: "Damage x1.64,
## 5 arrows, Cooldown 1.4s", or a passive's "+9% Attack, +6% Accuracy".
func _effect_text(skill_id: String, at_level: int, path_id: String) -> String:
	var parts := PackedStringArray()
	if SkillTree.is_passive(_class_id, skill_id):
		var bonus: Dictionary = SkillTree.node(_class_id, skill_id).get("bonus", {})
		for stat in bonus:
			var value: float = float(bonus[stat]) * at_level * 100.0
			parts.append("+%d%% %s" % [roundi(value), BONUS_WORDS.get(stat, stat)])
		return ", ".join(parts)
	var skill: Dictionary = SkillTree.entry_at(_stats, skill_id, at_level, path_id)
	if skill.has("damage_multiplier"):
		parts.append("Damage x%.2f" % float(skill["damage_multiplier"]))
	if skill.has("arrows"):
		parts.append("%d arrows" % int(skill["arrows"]))
	if skill.has("waves"):
		parts.append("%d waves" % int(skill["waves"]))
	if skill.get("type", "") == "rain":
		parts.append("area %d" % roundi(float(skill["radius"])))
	if skill.has("crit_bonus"):
		var crit: int = roundi(float(skill["crit_bonus"]) * 100.0)
		parts.append("+%d%% crit for %.1fs" % [crit, float(skill["seconds"])])
	if skill.get("pierce", true) == false:
		parts.append("stops at the first enemy")
	if skill.has("elite_bonus"):
		parts.append("+%d%% on elites" % roundi(float(skill["elite_bonus"]) * 100.0))
	if skill.has("stun_seconds"):
		parts.append("stun %.1fs" % float(skill["stun_seconds"]))
	parts.append("cooldown %.1fs" % float(skill["cooldown"]))
	parts.append("stamina %d" % roundi(float(skill["stamina"])))
	return ", ".join(parts)


func _wrapped(label: Label) -> Label:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(DETAILS_WIDTH, 0)
	return label


func _centered(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
