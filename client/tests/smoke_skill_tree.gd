extends RefCounted
## The skill tree part of the smoke test (the Archer's, 2026-12-03): points
## from levels, learning and raising skills, what they need, the two paths of
## Multi Shot and Piercing Arrow, the passives, the book and the job skill,
## a reset, saving and older saves, and the SKILLS window. Every change is
## also checked in the running game: the arrows a cast fires and what they do.
## smoke_test.gd runs it last. t is the test itself (a SceneTree).

const PlayerStats = preload("res://scripts/player/player_stats.gd")
const SkillTree = preload("res://scripts/player/skill_tree.gd")
const SkillIcons = preload("res://scripts/ui/skill_icons.gd")
## Where the monsters not in a test wait, frozen.
const PARK := Vector2(2300, 1350)

var t = null


func run(test, main, player, hud) -> void:
	t = test
	var saved: Dictionary = player.stats.to_dict()
	main.change_map("field", "default")
	await t._frames(6)
	player.global_position = Vector2(1100, 760)
	await _check_points(player, hud)
	await _check_upgrades(player)
	await _check_paths(player)
	await _check_passives(player)
	_check_book_job_reset(player)
	_check_saves()
	await _check_window(player, hud)
	_release()
	player.stats.from_dict(saved)
	_refresh_hero(player, hud)


## A new archer at a level, as from the character screen.
func _fresh_archer(player, hud, level: int) -> void:
	player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": "archer", "name": "Tree"})
	player.stats.level = level
	_refresh_hero(player, hud)


func _refresh_hero(player, hud) -> void:
	player.call("_load_tuning")
	player.call("_apply_look")
	player.call("_limits_changed")
	player.hp = player.max_hp
	hud.call("_refresh_progress")


## Points come with levels; the first two skills are there from level 1;
## Eagle Eye opens at level 3 and needs Bow Mastery and a point.
func _check_points(player, hud) -> void:
	_fresh_archer(player, hud, 1)
	var stats = player.stats
	var skills_button: Button = hud.get_node("SkillsButton")
	t._check(
		(
			stats.skill_points() == 0
			and SkillTree.level(stats, "multi_shot") == 1
			and SkillTree.level(stats, "piercing_arrow") == 1
			and SkillTree.level(stats, "eagle_eye") == 0
			and player.skill_lock("eagle_eye") == "Lv3"
			and skills_button.visible
			and skills_button.text == "SKILLS"
		),
		"a new archer: no points yet, Multi Shot and Piercing Arrow at Lv1, a SKILLS button"
	)
	player.gain_xp(stats.xp_to_next() - stats.xp)
	t._check(
		stats.skill_points() == 1 and skills_button.text == "SKILLS\n+1",
		"level 2 gives a skill point, and SKILLS shows it"
	)
	var no_eagle: bool = SkillTree.raise(stats, "eagle_eye") != ""
	player.raise_skill("bow_mastery")
	t._check(
		(
			no_eagle
			and is_equal_approx(stats.extra_bonus("attack_percent"), 0.03)
			and is_equal_approx(stats.total("accuracy"), 0.02)
		),
		"Eagle Eye waits for level 3; Bow Mastery Lv1 adds 3% attack and 2% accuracy"
	)
	player.gain_xp(stats.xp_to_next() - stats.xp)
	hud.call("_update_action_buttons")
	var badge: String = _button(hud, "skill_3").get("badge")
	player.raise_skill("eagle_eye")
	_ready_to_cast(player)
	t._check(
		(
			badge == "SP"
			and player.use_skill("eagle_eye")
			and is_equal_approx(player.get("_crit_bonus"), 0.25)
		),
		"at level 3 Eagle Eye shows SP until a point learns it, then it works"
	)


## Levels make the real skill stronger: the arrow it fires hits harder.
func _check_upgrades(player) -> void:
	var stats = player.stats
	stats.level = 6
	var first: Node2D = _cast(player, "piercing_arrow")
	var damage_lv1: int = first.damage if first != null else 0
	player.raise_skill("piercing_arrow")
	player.raise_skill("piercing_arrow")
	var third: Node2D = _cast(player, "piercing_arrow")
	t._check(
		(
			SkillTree.level(stats, "piercing_arrow") == 3
			and third != null
			and third.damage > damage_lv1
			and player.skill_entry("piercing_arrow")["cooldown"] < 4.0
		),
		"Piercing Arrow Lv3 hits harder (%d -> %d) and comes back sooner" % [
			damage_lv1, third.damage if third != null else 0
		]
	)
	var no_rain: String = SkillTree.raise(stats, "arrow_rain")
	stats.level = 9
	player.raise_skill("multi_shot")
	player.raise_skill("arrow_rain")
	t._check(
		"Multi Shot Lv2" in no_rain and SkillTree.level(stats, "arrow_rain") == 1,
		"Arrow Rain needs Multi Shot Lv2 first (%s), then a point learns it" % no_rain
	)


## The two paths change what the skill does in the game.
func _check_paths(player) -> void:
	var stats = player.stats
	t._check(
		SkillTree.choose(stats, "multi_shot", "volley") != "",
		"Multi Shot cannot take a path before Lv3"
	)
	player.raise_skill("multi_shot")
	player.choose_skill_path(["multi_shot", "volley"])
	_cast(player, "multi_shot")
	t._check(
		_shots().size() == 7 and SkillTree.choose(stats, "multi_shot", "focus") != "",
		"Volley: seven arrows a cast, and the path stays until a reset"
	)
	var line: Array = _line_up(player, [Vector2(150, 0), Vector2(260, 0)])
	var before: Array = line.map(func(enemy): return enemy.hp)
	player.choose_skill_path(["piercing_arrow", "heartseeker"])
	_cast(player, "piercing_arrow")
	await t._frames(30)
	t._check(
		(
			line[0].hp < before[0]
			and line[1].hp == before[1]
			and line[0].statuses.is_active("stun")
		),
		"Heartseeker stops at the first slime, and stuns it"
	)
	SkillTree.reset(stats)
	player.raise_skill("piercing_arrow")
	player.raise_skill("piercing_arrow")
	player.choose_skill_path(["piercing_arrow", "lance"])
	line = _line_up(player, [Vector2(150, 0), Vector2(260, 0)])
	before = line.map(func(enemy): return enemy.hp)
	var lance: Node2D = _cast(player, "piercing_arrow")
	var wide: bool = lance != null and lance.radius >= 20.0
	await t._frames(30)
	t._check(
		wide and line[0].hp < before[0] and line[1].hp < before[1],
		"after a reset, Lance: a wide arrow through the whole line"
	)
	player.raise_skill("multi_shot")
	player.raise_skill("multi_shot")
	player.choose_skill_path(["multi_shot", "focus"])
	var target: Node2D = _line_up(player, [Vector2(150, 0)])[0]
	target.defense = 0
	var hp_before: int = target.hp
	var arrow: Node2D = _cast(player, "multi_shot")
	var three: bool = _shots().size() == 3 and arrow != null and arrow.cast == 0
	var one_arrow: int = arrow.damage if arrow != null else 0
	await t._frames(30)
	t._check(
		three and hp_before - target.hp > roundi(one_arrow * 1.8),
		"Focus Fire: three arrows, and more than one hits the same slime (%d damage, an arrow %d)" % [
			hp_before - target.hp, one_arrow
		]
	)


## The passives change the hero's numbers and how fast the hero runs.
func _check_passives(player) -> void:
	var stats = player.stats
	stats.level = 20
	var attack_before: int = stats.attack_damage()
	for _i in 5:
		player.raise_skill("bow_mastery")
	t._check(
		stats.attack_damage() > attack_before,
		"Bow Mastery Lv5: the attack really grows (%d -> %d)" % [attack_before, stats.attack_damage()]
	)
	player.raise_skill("eagle_eye")
	player.raise_skill("keen_eyes")
	var crit_one: float = stats.crit_chance()
	player.raise_skill("keen_eyes")
	t._check(
		is_equal_approx(stats.crit_chance() - crit_one, 0.02) and stats.total("crit_damage") > 0.0,
		"Keen Eyes: +2% crit and harder crits a level"
	)
	player.raise_skill("arrow_rain")  # Fleet Foot needs it
	_line_up(player, [])  # every monster far away
	player.global_position = Vector2(1280, 768)
	var normal: float = await _run_speed(player)
	for _i in 3:
		player.raise_skill("fleet_foot")
	var fleet: float = await _run_speed(player)
	t._check(
		SkillTree.level(stats, "fleet_foot") == 3 and fleet > normal * 1.08,
		"Fleet Foot Lv3: the archer really runs faster (%d -> %d px/s)" % [normal, fleet]
	)


## The book teaches Arrow Rain for free (a point back if it was bought), the
## job skill comes with the advancement, a reset gives every point back.
func _check_book_job_reset(player) -> void:
	var stats = player.stats
	var points: int = stats.skill_points()
	player.add_item("book_arrow_rain")
	player.use_from_bag(t._bag_index(player, "book_arrow_rain"))
	t._check(
		stats.skill_points() == points + 1 and SkillTree.level(stats, "arrow_rain") >= 1,
		"reading the book after paying for Arrow Rain gives the point back"
	)
	var no_spirit: bool = SkillTree.level(stats, "spirit_arrow") == 0
	stats.advanced = true
	t._check(
		(
			no_spirit
			and SkillTree.level(stats, "spirit_arrow") == 1
			and player.skill_lock("spirit_arrow") == ""
		),
		"Spirit Arrow comes with the job advancement, at Lv1 for free"
	)
	stats.level = 12
	stats.gold = 0
	player.reset_skills()
	var refused: bool = SkillTree.points_spent(stats) > 0
	stats.gold = stats.reset_cost()
	player.reset_skills()
	t._check(
		(
			refused
			and stats.gold == 0
			and SkillTree.points_spent(stats) == 0
			and stats.skill_paths.is_empty()
			and stats.skill_points() == 11
			and SkillTree.level(stats, "multi_shot") == 1
			and SkillTree.level(stats, "arrow_rain") == 1
		),
		"from level 10 a reset costs gold; it gives every point back, the free levels stay"
	)


## Saving keeps levels and paths; an older save keeps the skills it had open.
func _check_saves() -> void:
	var archer = PlayerStats.new()
	archer.from_dict({"version": PlayerStats.SAVE_VERSION, "class": "archer", "name": "S"})
	archer.level = 8
	SkillTree.raise(archer, "piercing_arrow")
	SkillTree.raise(archer, "piercing_arrow")
	SkillTree.choose(archer, "piercing_arrow", "lance")
	var loaded = PlayerStats.new()
	loaded.from_dict(archer.to_dict())
	t._check(
		(
			SkillTree.level(loaded, "piercing_arrow") == 3
			and loaded.skill_paths == {"piercing_arrow": "lance"}
			and loaded.skill_points() == archer.skill_points()
		),
		"the save keeps the skill levels, the path and the points (version %d)" % PlayerStats.SAVE_VERSION
	)
	var old = PlayerStats.new()
	old.from_dict(
		{"version": 11, "class": "archer", "level": 5, "equipment": {}, "learned_skills": ["arrow_rain"]}
	)
	t._check(
		(
			SkillTree.level(old, "eagle_eye") == 1
			and SkillTree.level(old, "arrow_rain") == 1
			and old.skill_points() == 3
		),
		"an archer saved before the tree keeps Eagle Eye and the book's Arrow Rain, with 3 points"
	)
	var warrior = PlayerStats.new()
	warrior.from_dict({"version": 11, "class": "warrior", "level": 5})
	t._check(
		(
			warrior.skill_points() == 0
			and not SkillTree.has_tree("warrior")
			and not SkillTree.has_tree("mage")
		),
		"the Warrior and the Mage have no tree, as before"
	)


## The SKILLS window: a button per skill with its level, the chosen skill's
## numbers, LEARN / UPGRADE, the paths, K to open and close it.
func _check_window(player, hud) -> void:
	_fresh_archer(player, hud, 5)
	hud.toggle_skills()
	var panel = hud.get_node("SkillTree")
	await t._frames(2)
	panel.select("arrow_rain")
	var waits: String = panel.details_text()
	panel.select("multi_shot")
	var raise: Button = panel.get("_raise_button")
	raise.pressed.emit()
	raise.pressed.emit()
	await t._frames(1)
	var path_buttons: Array = panel.get("_path_box").get_children().filter(
		func(child): return child is Button
	)
	t._check(
		(
			panel.visible
			and "Multi Shot Lv2" in waits
			and SkillTree.level(player.stats, "multi_shot") == 3
			and "Lv 3 / 5" in panel.node_text("multi_shot")
			and path_buttons.size() == 2
		),
		"SKILLS: Arrow Rain says it needs Multi Shot Lv2; UPGRADE twice; then the two paths"
	)
	if path_buttons.size() == 2:
		path_buttons[1].pressed.emit()
	await t._frames(1)
	t._check(
		(
			player.stats.skill_paths.get("multi_shot", "") == "focus"
			and "Focus Fire" in panel.node_text("multi_shot")
		),
		"a path button takes that path, and the skill's button shows it"
	)
	hud.call("_refresh_progress")
	var round_button: Control = _button(hud, "skill")
	var node_button: Button = panel.get("_node_buttons")["multi_shot"]
	var focus_icon: Texture2D = SkillIcons.for_skill("multi_shot", "focus")
	t._check(
		(
			focus_icon != null and focus_icon != SkillIcons.for_skill("multi_shot")
			and round_button.get("icon") == focus_icon
			and not round_button.get_node("Label").visible
			and node_button.icon == focus_icon
			and SkillIcons.for_skill("spin_slash") == null
		),
		"skill icons: Multi Shot's round button and its button in the window show Focus Fire's picture"
	)
	Input.action_press("skills")
	await t._frames(2)
	Input.action_release("skills")
	await t._frames(1)
	var closed: bool = not panel.visible
	_become_warrior(player, hud)
	hud.toggle_skills()
	t._check(
		closed and not panel.visible and not hud.get_node("SkillsButton").visible,
		"K closes it; a Warrior has no SKILLS button and no tree"
	)
	var spin: Control = _button(hud, "skill")
	t._check(
		spin.get("icon") == null and spin.get_node("Label").visible
		and spin.get_node("Label").text == "SPIN",
		"the Warrior's skill buttons keep their words (no icons yet)"
	)


func _become_warrior(player, hud) -> void:
	player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": "warrior", "name": "W"})
	_refresh_hero(player, hud)


## Casts a skill at once (full stamina, no cooldown) and returns the last shot
## it fired, or null.
func _cast(player, skill_id: String) -> Node2D:
	for shot in _shots():
		shot.free()
	_ready_to_cast(player)
	player.facing = "right"
	player.use_skill(skill_id)
	var shots: Array = _shots()
	return shots[-1] if not shots.is_empty() else null


func _shots() -> Array:
	return t.get_nodes_in_group("hero_shots").filter(
		func(shot): return not shot.is_queued_for_deletion()
	)


## Average speed walking right for a moment, with nothing in the way.
func _run_speed(player) -> float:
	var start: Vector2 = player.global_position
	Input.action_press("move_right")
	await t._frames(20)
	Input.action_release("move_right")
	await t._frames(1)
	var moved: float = player.global_position.x - start.x
	player.global_position = start
	return moved / (21.0 / 60.0)


func _ready_to_cast(player) -> void:
	player.stamina = player.max_stamina
	player.get("_skill_cooldowns").clear()


## Every monster parked far away and frozen, and one at each offset from the
## hero: no evasion and plenty of HP, so every hit shows.
func _line_up(player, offsets: Array) -> Array:
	for shot in _shots():
		shot.free()
	var enemies: Array = t.get_nodes_in_group("enemies").filter(func(enemy): return not enemy.is_dead)
	t._freeze(enemies, true)
	for enemy in enemies:
		enemy.global_position = PARK
	var placed: Array = []
	for i in mini(offsets.size(), enemies.size()):
		var enemy: Node2D = enemies[i]
		enemy.global_position = player.global_position + offsets[i]
		enemy.evasion = 0.0
		enemy.max_hp = 5000
		enemy.hp = 5000
		enemy.statuses.clear()
		placed.append(enemy)
	return placed


func _release() -> void:
	t._freeze(t.get_nodes_in_group("enemies"), false)


func _button(hud, action: String) -> Control:
	for button in hud.get_tree().get_nodes_in_group("action_buttons"):
		if button.get("action") == action:
			return button
	return null
