extends PanelContainer
## Hidden admin / debug panel. Reached by tapping the "MENU" heading five
## times. It lives inside the game menu and uses the same button helpers.
##
## Features
## --------
## • Set level (1–50)        • Give gold (1 000 / 10 000 / 100 000)
## • Quests: finish the goal of the quest shown, take the next one, hand in,
##   reset, or jump to any quest of the adventure (the ones before it done)
## • Summon a boss next to the hero
## • Teleport to any map     • God mode (invincible)
## • Kill all on-screen      • Give potions (x50)
## • Show FPS overlay        • Full heal
## • Reset tutorial          • Clear bag

signal back_pressed

const LevelGate := preload("res://scripts/player/level_gate.gd")
const Scope = preload("res://scripts/scope.gd")
const UiStyle := preload("res://scripts/ui/ui_style.gd")
const GameData := preload("res://scripts/data/game_data.gd")
const ItemDb := preload("res://scripts/items/item_db.gd")
const Leveling := preload("res://scripts/player/leveling.gd")
const QuestLog := preload("res://scripts/player/quest_log.gd")
const SaveFile := preload("res://scripts/player/save_file.gd")
const GREEN := Color(0.22, 0.48, 0.3)
const BLUE := Color(0.22, 0.32, 0.55)
const RED := Color(0.6, 0.18, 0.18)
const BROWN := Color(0.5, 0.3, 0.18)
const PURPLE := Color(0.42, 0.22, 0.55)
const WIDTH := 500.0

## Other scripts check this to skip damage.
static var god_mode: bool = false
var _fps_label: Label = null
var _god_button: Button = null
var _level_label: Label = null
var _quest_label: Label = null
var _scroll: ScrollContainer = null


func _ready() -> void:
	name = "AdminPanel"
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_theme_stylebox_override("panel", UiStyle.frame_style())
	custom_minimum_size = Vector2(WIDTH, 0.0)
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -WIDTH / 2.0
	offset_right = WIDTH / 2.0
	offset_top = -20.0
	offset_bottom = 20.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(0, 500)
	add_child(_scroll)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(stack)

	var title := UiStyle.label("ADMIN PANEL", 26, Color(1.0, 0.3, 0.3))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(title)

	# -- Level ---------------------------------------------------------------
	var level_section := UiStyle.label("LEVEL", 20, UiStyle.GOLD_TEXT)
	level_section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(level_section)

	_level_label = UiStyle.label("Current: 1", 18, Color.WHITE)
	_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(_level_label)

	var level_row := HBoxContainer.new()
	level_row.add_theme_constant_override("separation", 8)
	level_row.alignment = BoxContainer.ALIGNMENT_CENTER
	for lv in [1, 5, 10, 15, 20, 25, 30, 40, 50]:
		var b := _small_button("Lv%d" % lv, BLUE, _set_level.bind(lv))
		level_row.add_child(b)
	stack.add_child(level_row)

	# -- Gold ----------------------------------------------------------------
	var gold_section := UiStyle.label("GOLD", 20, UiStyle.GOLD_TEXT)
	gold_section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(gold_section)

	var gold_row := HBoxContainer.new()
	gold_row.add_theme_constant_override("separation", 8)
	gold_row.alignment = BoxContainer.ALIGNMENT_CENTER
	gold_row.add_child(_small_button("+1K", GREEN, _add_gold.bind(1000)))
	gold_row.add_child(_small_button("+10K", GREEN, _add_gold.bind(10000)))
	gold_row.add_child(_small_button("+100K", GREEN, _add_gold.bind(100000)))
	stack.add_child(gold_row)

	# -- Quests and bosses ---------------------------------------------------
	_add_quest_tools(stack)
	_add_gate_tools(stack)
	_add_boss_tools(stack)

	# -- Teleport ------------------------------------------------------------
	var tp_section := UiStyle.label("TELEPORT", 20, UiStyle.GOLD_TEXT)
	tp_section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(tp_section)

	var maps: Dictionary = GameData.table("maps").get("maps", {})
	var tp_grid := GridContainer.new()
	tp_grid.columns = 3
	tp_grid.add_theme_constant_override("h_separation", 6)
	tp_grid.add_theme_constant_override("v_separation", 6)
	for map_id in maps:
		var map_name: String = maps[map_id].get("name", map_id)
		var short: String = map_name.left(14)
		tp_grid.add_child(_small_button(short, PURPLE, _teleport.bind(map_id)))
	stack.add_child(tp_grid)

	# -- Combat / Items ------------------------------------------------------
	var combat_section := UiStyle.label("COMBAT & ITEMS", 20, UiStyle.GOLD_TEXT)
	combat_section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(combat_section)

	_god_button = _button("GOD MODE: OFF", RED, _toggle_god)
	stack.add_child(_god_button)
	stack.add_child(_button("KILL ALL MONSTERS", RED, _kill_all))
	stack.add_child(_button("FULL HEAL", GREEN, _full_heal))
	stack.add_child(_button("+50 POTIONS", GREEN, _give_potions))

	# -- Misc ----------------------------------------------------------------
	var misc_section := UiStyle.label("MISC", 20, UiStyle.GOLD_TEXT)
	misc_section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(misc_section)

	stack.add_child(_button("TOGGLE FPS", BLUE, _toggle_fps))
	stack.add_child(_button("RESET TUTORIAL", BROWN, _reset_tutorial))
	stack.add_child(_button("CLEAR BAG", RED, _clear_bag))
	_add_qa_tools(stack)

	# -- Back ----------------------------------------------------------------
	stack.add_child(_button("BACK", BROWN, func() -> void: back_pressed.emit()))

	_refresh_level()


func _process(_delta: float) -> void:
	if _fps_label != null and _fps_label.visible:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()


# -- Helpers -----------------------------------------------------------------

func _player() -> Node:
	return Scope.first(self, "player")


func _game() -> Node:
	return Scope.first(self, "game")


func _refresh_level() -> void:
	var p := _player()
	if p == null:
		return
	_level_label.text = "Current: Lv%d  XP: %d/%d  Gold: %d" % [
		p.stats.level, p.stats.xp, Leveling.xp_for_level(p.stats.level), p.stats.gold
	]
	var quest_id: String = _focus_quest()
	var today: String = QuestLog.today()
	if quest_id == "":
		var next_id: String = p.stats.quests.next_story(p.stats, today)
		_quest_label.text = "No quest on. Next: %s" % (
			QuestLog.list[next_id]["name"] if next_id != "" else "none"
		)
	else:
		_quest_label.text = "%s: %s (%d/%d)" % [
			QuestLog.list[quest_id]["name"],
			p.stats.quests.state(quest_id, p.stats, today),
			p.stats.quests.progress(quest_id, p.stats),
			p.stats.quests.goal_count(quest_id),
		]


## The ghost QA bots' bug page: how many bugs, copy it (to paste to Claude),
## clear it, or start the bots again at level 1.
func _add_qa_tools(stack: VBoxContainer) -> void:
	var section := UiStyle.label("QA BOTS", 20, UiStyle.GOLD_TEXT)
	section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(section)
	var watch = _ghost_watch()
	var game = _game()
	var note := UiStyle.label(
		"Bots off (SETTINGS > QA bots)" if watch == null
		else "%d bugs on the page" % watch.open_count(),
		16, Color(0.85, 0.85, 0.9)
	)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(note)
	# Live status of each bot, on its own line so copy and clear never hide it.
	var status := UiStyle.label("", 15, Color(0.7, 0.9, 0.7))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(status)
	var refresh := func() -> void:
		var g = _game()
		if g == null or g.ghosts == null or g.ghosts.ghosts.is_empty():
			status.text = "No bots running"
		else:
			status.text = "\n".join(g.ghosts.status_lines())
	refresh.call()
	var timer := Timer.new()
	timer.wait_time = 2.0
	timer.timeout.connect(refresh)
	stack.add_child(timer)
	timer.start()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_small_button("COPY BUG PAGE", BLUE, func() -> void:
		var w = _ghost_watch()
		if w != null:
			w.flush()
			DisplayServer.clipboard_set(w.page_text())
			note.text = "Copied %d bugs - paste them to Claude" % w.open_count()
	))
	row.add_child(_small_button("CLEAR PAGE", RED, func() -> void:
		var w = _ghost_watch()
		if w != null:
			w.clear_page()
			note.text = "Page cleared"
	))
	row.add_child(_small_button("BOTS TO LV1", BROWN, func() -> void:
		if game != null and game.ghosts != null:
			game.ghosts.reset_heroes()
			note.text = "Bots start again at level 1"
	))
	stack.add_child(row)


func _ghost_watch():
	var game = _game()
	if game == null or game.ghosts == null or game.ghosts.ghosts.is_empty():
		return null
	return game.ghosts.watch


## Quest tools: the quest the tracker shows, and buttons for it; then one
## button per quest of the adventure ("Ch1 ..."), to jump there.
## The level gate at 15 (Mor, 2026-12-07): where the hero stands and quick
## setups to test it. Only on the test hero (SaveFile.TEST_SLOT), so the real
## heroes can never be changed by mistake.
func _add_gate_tools(stack: VBoxContainer) -> void:
	var section := UiStyle.label("LEVEL GATE", 20, UiStyle.GOLD_TEXT)
	section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(section)
	var note := UiStyle.label("", 15, Color.WHITE)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(note)
	if not is_test_hero():
		note.text = "Only on the test hero (PLAY TEST on the hero screen)."
		return
	var refresh := func() -> void:
		var p := _player()
		if p == null:
			return
		var gate: Dictionary = LevelGate.of(p.stats)
		note.text = (
			"No gate for this class." if gate.is_empty()
			else "Gate Lv%d: %s. Held %d / %d EXP." % [
				int(gate["level"]),
				"open" if p.stats.awakening != "" else "closed",
				p.stats.held_xp, LevelGate.held_cap(p.stats),
			]
		)
	refresh.call()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_small_button("LV15 FULL BAR", BLUE, _gate_setup.bind(15, refresh)))
	row.add_child(_small_button("+5K EXP", GREEN, _gate_exp.bind(5000, refresh)))
	row.add_child(_small_button("VETERAN LV20", BLUE, _gate_setup.bind(20, refresh)))
	stack.add_child(row)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	row2.add_child(_small_button("OPEN GATE", GREEN, _gate_open.bind(true, refresh)))
	row2.add_child(_small_button("CLOSE GATE", RED, _gate_open.bind(false, refresh)))
	stack.add_child(row2)


## Playing the test hero (its own save file), not one of the three heroes.
static func is_test_hero() -> bool:
	return SaveFile.path == SaveFile.slot_path(SaveFile.TEST_SLOT)


## The test hero at `level`, gate closed, nothing held. At 15 the bar is one
## short of full, so the next kill fills it.
func _gate_setup(level: int, refresh: Callable) -> void:
	var p := _player()
	if p == null:
		return
	p.stats.awakening = ""
	p.stats.held_xp = 0
	_set_level(level)
	p.stats.xp = p.stats.xp_to_next() - 2
	p.call("_progress_changed")
	refresh.call()


func _gate_exp(amount: int, refresh: Callable) -> void:
	var p := _player()
	if p != null:
		p.gain_xp(amount)
		refresh.call()


## Opens the gate as the awakening will (and gives what was held), or closes it.
func _gate_open(open: bool, refresh: Callable) -> void:
	var p := _player()
	if p == null:
		return
	if open:
		p.stats.awakening = "admin_test"
		var held: int = p.stats.held_xp
		p.stats.held_xp = 0
		p.gain_xp(held)
	else:
		p.stats.awakening = ""
	p.call("_progress_changed")
	_refresh_level()
	refresh.call()


func _add_quest_tools(stack: VBoxContainer) -> void:
	var section := UiStyle.label("QUESTS", 20, UiStyle.GOLD_TEXT)
	section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(section)
	_quest_label = UiStyle.label("", 15, Color.WHITE)
	_quest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_quest_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_small_button("FINISH GOAL", GREEN, _finish_goal))
	row.add_child(_small_button("TAKE NEXT", BLUE, _take_next))
	row.add_child(_small_button("HAND IN", GREEN, _hand_in))
	row.add_child(_small_button("RESET", RED, _reset_quests))
	stack.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for quest_id in QuestLog.list:
		var quest: Dictionary = QuestLog.list[quest_id]
		if quest.has("chapter") and not quest.get("daily", false):
			var text: String = "Ch%d %s" % [int(quest["chapter"]), quest["name"]]
			grid.add_child(_small_button(text.left(22), PURPLE, _jump_to.bind(quest_id)))
	stack.add_child(grid)


## Boss tools: each boss of monsters.json, made right next to the hero.
func _add_boss_tools(stack: VBoxContainer) -> void:
	var section := UiStyle.label("SUMMON BOSS", 20, UiStyle.GOLD_TEXT)
	section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(section)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var monsters: Dictionary = GameData.table("monsters")
	for monster_id in monsters:
		if monsters[monster_id].has("boss"):
			var text: String = String(monsters[monster_id]["name"]).left(14)
			row.add_child(_small_button(text, RED, _summon.bind(monster_id)))
	stack.add_child(row)


## The quest the tools work on: the one the tracker shows.
func _focus_quest() -> String:
	var p := _player()
	return "" if p == null else p.stats.quests.focus(p.stats, QuestLog.today())


## After a quest tool: marks, tracker, save, and this panel's lines.
func _after_quest_change() -> void:
	var p := _player()
	if p == null:
		return
	p.call("_quests_changed")
	p.call("_progress_changed")
	_refresh_level()


# -- Actions -----------------------------------------------------------------

func _set_level(target: int) -> void:
	var p := _player()
	if p == null:
		return
	p.stats.level = maxi(1, target)
	p.stats.xp = 0
	p.stats.stat_points = {}
	p.stats.learned_skills = []
	p.stats.skill_levels = {}  # the skill tree's points follow the new level
	p.stats.skill_paths = {}
	# Refresh HP and stats.
	p.max_hp = p.stats.max_hp()
	p.hp = p.max_hp
	p.emit_signal("hp_changed", p.hp, p.max_hp)
	p.call("_limits_changed")
	_after_quest_change()  # quests waiting for this level open


## The quest shown reaches its goal: kills and the like counted, the items to
## collect put in the bag, or the level it asks for.
func _finish_goal() -> void:
	var p := _player()
	var quest_id: String = _focus_quest()
	if p == null or quest_id == "":
		return
	var quests = p.stats.quests
	var goal: Dictionary = QuestLog.list[quest_id]["goal"]
	var missing: int = quests.goal_count(quest_id) - quests.progress(quest_id, p.stats)
	if missing > 0:
		match String(goal["type"]):
			"collect":
				p.stats.add_item(goal["item"], missing)
			"level":
				_set_level(int(goal["count"]))
			_:
				quests.active[quest_id] = quests.goal_count(quest_id)
	_after_quest_change()


## Takes the next quest of the adventure where the hero stands (the level it
## waits for, if needed).
func _take_next() -> void:
	var p := _player()
	if p == null:
		return
	var quest_id: String = p.stats.quests.next_story(p.stats, QuestLog.today())
	if quest_id == "":
		return
	var level: int = int(QuestLog.list[quest_id].get("level", 1))
	if p.stats.level < level:
		_set_level(level)
	p.accept_quest(quest_id)
	_after_quest_change()


## Hands the quest shown in, wherever the hero is (its reward comes as usual).
func _hand_in() -> void:
	var p := _player()
	var quest_id: String = _focus_quest()
	if p != null and quest_id != "":
		p.turn_in_quest(quest_id)
	_after_quest_change()


func _reset_quests() -> void:
	var p := _player()
	if p == null:
		return
	p.stats.quests.active = {}
	p.stats.quests.done = {}
	_after_quest_change()


## Jumps to a quest of the adventure: every chapter quest before it is done,
## the level is at least its level, and it is taken. A quick way to test any
## part of the adventure; a real hero gets there by playing.
func _jump_to(quest_id: String) -> void:
	var p := _player()
	if p == null:
		return
	var quests = p.stats.quests
	quests.active = {}
	quests.done = {}
	for earlier in QuestLog.list:
		if earlier == quest_id:
			break
		if QuestLog.list[earlier].has("chapter") and not QuestLog.list[earlier].get("daily", false):
			quests.done[earlier] = QuestLog.today()
	var level: int = int(QuestLog.list[quest_id].get("level", 1))
	if p.stats.level < level:
		_set_level(level)
	p.accept_quest(quest_id)
	_after_quest_change()


func _summon(monster_id: String) -> void:
	var g := _game()
	if g == null:
		return
	g.call("admin_summon", monster_id)
	back_pressed.emit()


func _add_gold(amount: int) -> void:
	var p := _player()
	if p == null:
		return
	p.stats.gold += amount
	_refresh_level()


func _teleport(map_id: String) -> void:
	var g := _game()
	if g == null:
		return
	back_pressed.emit()  # close admin + menu
	g.call("change_map", map_id)


func _toggle_god() -> void:
	god_mode = not god_mode
	_god_button.text = "GOD MODE: %s" % ("ON" if god_mode else "OFF")
	var p := _player()
	if p == null:
		return
	if god_mode:
		p.hp = p.max_hp
		p.emit_signal("hp_changed", p.hp, p.max_hp)


func _kill_all() -> void:
	for mob in Scope.nodes(self, "enemies"):
		if "hp" in mob:
			mob.hp = 0


func _full_heal() -> void:
	var p := _player()
	if p == null:
		return
	p.hp = p.max_hp
	p.emit_signal("hp_changed", p.hp, p.max_hp)


func _give_potions() -> void:
	var p := _player()
	if p == null:
		return
	# Find the basic potion (first usable item).
	var potion_id: String = ""
	for item_id in ItemDb.items:
		if ItemDb.items[item_id].get("usable", false):
			potion_id = item_id
			break
	if potion_id == "":
		return
	p.stats.add_item(potion_id, 50)


func _toggle_fps() -> void:
	if _fps_label == null:
		_fps_label = UiStyle.label("FPS: 0", 18, Color(1, 1, 0))
		_fps_label.position = Vector2(10, 10)
		_fps_label.z_index = 100
		# Add to the HUD's parent so it's always visible.
		var hud := Scope.first(self, "hud")
		if hud:
			hud.add_child(_fps_label)
		else:
			get_parent().add_child(_fps_label)
		_fps_label.visible = true
	else:
		_fps_label.visible = not _fps_label.visible


func _reset_tutorial() -> void:
	var p := _player()
	if p == null:
		return
	p.stats.tutorial = 0


func _clear_bag() -> void:
	var p := _player()
	if p == null:
		return
	p.stats.bag = []


# -- UI builders (mirror the game menu's style) ------------------------------

func _button(text: String, color: Color, action: Callable) -> Button:
	var button := UiStyle.button(text, color, Vector2(0, 52))
	button.pressed.connect(action)
	button.pressed.connect(func() -> void: print("[QA] player: admin %s" % text))
	return button


func _small_button(text: String, color: Color, action: Callable) -> Button:
	var button := UiStyle.button(text, color, Vector2(0, 40))
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(action)
	button.pressed.connect(func() -> void: print("[QA] player: admin %s" % text))
	return button
