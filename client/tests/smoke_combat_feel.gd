extends RefCounted
## The Archer's fights ask for choices (2026-12-07, ROADMAP U1-U4):
## - a hit wakes the monsters round it; a melee monster hit from afar rushes in
##   (monster_temper.gd), a monster that shoots does not;
## - arrows aim where a moving target will be (player.gd lead_point);
## - no hit is critical more often than combat.json "max_crit";
## - each skill has its use: Piercing Arrow stops a charge, Arrow Rain slows.
## smoke_test.gd runs it. t is the test itself.

const PlayerStats = preload("res://scripts/player/player_stats.gd")
const CombatRules = preload("res://scripts/combat/combat_rules.gd")
const GameData = preload("res://scripts/data/game_data.gd")
const MonsterTemper = preload("res://scripts/enemies/monster_temper.gd")

var t = null


func run(test, main, player, hud) -> void:
	t = test
	var saved: Dictionary = player.stats.to_dict()
	main.change_map("field", "default")
	await t._frames(4)
	_archer(player, hud, 6)
	await _check_pack(player)
	await _check_lead(player)
	_check_crit()
	_check_skills()
	await _check_rain(player)
	player.stats.from_dict(saved)
	player.call("_load_tuning")
	player.call("_apply_look")
	player.call("_limits_changed")
	hud.call("_refresh_progress")


func _check_pack(player) -> void:
	var enemies: Array = t.get_nodes_in_group("enemies")
	t._freeze(enemies, true)
	var hit = null
	var near = null
	for a in enemies:
		for b in enemies:
			if a != b and a.global_position.distance_to(b.global_position) < 200.0:
				hit = a
				near = b
		if hit != null:
			break
	var far = null
	for e in enemies:
		if hit != null and e.global_position.distance_to(hit.global_position) > 600.0:
			far = e
			break
	if hit == null or far == null:
		t._check(false, "a group of monsters stands on the meadow")
		return
	player.global_position = hit.global_position + Vector2(300, 0)
	hit.take_damage(1, player.global_position, false, player)
	t._check(
		near._threat.has(player) and not far._threat.has(player),
		"a hit wakes the monsters round it, not the ones far away"
	)
	t._check(
		hit.temper == "aggressive" and hit._fury_left > 0.0 and MonsterTemper.speed(hit) > 1.5,
		"a slime hit from afar rushes in for a moment"
	)
	var shroom: Dictionary = GameData.table("monsters")["spore_shroom"]
	t._check(
		MonsterTemper.temper(shroom) == "cautious",
		"a monster that shoots is cautious: it keeps its distance and does not rush"
	)
	for e in enemies:
		e._threat.clear()
		e._fury_left = 0.0
	await t._frames(1)


func _check_lead(player) -> void:
	var enemies: Array = t.get_nodes_in_group("enemies")
	var target = enemies[0]
	player.global_position = target.global_position + Vector2(-300, 0)
	target.velocity = Vector2(0, 120)  # walking down across the line of fire
	var spot: Vector2 = player.lead_point(target, 640.0)
	t._check(
		spot.y > target.global_position.y + 30.0 and spot.y < target.global_position.y + 150.0,
		"an arrow aims ahead of a monster that walks (%d px ahead)" % (spot.y - target.global_position.y)
	)
	target.velocity = Vector2.ZERO
	t._check(
		player.lead_point(target, 640.0).distance_to(target.global_position) < 1.0,
		"and straight at one that stands still"
	)
	await t._frames(1)


func _check_crit() -> void:
	var crits: int = 0
	for i in 2000:
		if CombatRules.resolve_hit(100, 0.95, 0, 0.0)["crit"]:
			crits += 1
	t._check(
		CombatRules.max_crit == 0.6 and crits < 1300,
		"no more than 60% of hits are critical, whatever is added (%d of 2000)" % crits
	)


func _check_skills() -> void:
	var skills: Dictionary = GameData.table("skills")
	t._check(
		float(skills["piercing_arrow"].get("knockback", 1.0)) >= 2.0
		and float(skills["piercing_arrow"]["damage_multiplier"]) > 3.0,
		"Piercing Arrow hits hard and pushes a charging monster back"
	)
	t._check(
		str(skills["arrow_rain"].get("slow", {}).get("effect", "")) == "slow",
		"Arrow Rain slows what it hits: a way to keep a pack off"
	)


## A real Arrow Rain on a frozen slime: it is hit and slowed.
func _check_rain(player) -> void:
	player.stats.learned_skills.append("arrow_rain")
	player.stats.skill_levels["arrow_rain"] = 1
	var enemies: Array = t.get_nodes_in_group("enemies").filter(func(e): return not e.is_dead)
	t._freeze(enemies, true)
	var target = enemies[0]
	for e in enemies:
		e.hp = e.max_hp
	player.global_position = target.global_position + Vector2(-200, 0)
	player.stamina = player.max_stamina
	player.get("_skill_cooldowns").clear()
	player.use_skill("arrow_rain")
	await t._frames(50)
	var slowed: Array = enemies.filter(
		func(e): return e.hp < e.max_hp and e.statuses.is_active("slow")
	)
	t._check(
		not slowed.is_empty(),
		"a real Arrow Rain hits the slimes under it and slows them (%d)" % slowed.size()
	)


func _archer(player, hud, level: int) -> void:
	player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": "archer", "name": "Feel"})
	player.stats.level = level
	player.call("_load_tuning")
	player.call("_apply_look")
	player.call("_limits_changed")
	hud.call("_refresh_progress")
