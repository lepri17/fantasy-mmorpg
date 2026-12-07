extends RefCounted
## The level gate at 15 (Mor, 2026-12-07): the Archer and the Warrior stop at
## level 15 (the Archer until the Path Awakening is built, the Warrior until
## he has one). XP past the gate is held, up to about one level, and given
## when the gate opens. The Mage has no gate. Heroes saved past 15 keep their
## level. smoke_test.gd runs it. t is the test itself.

const LevelGate = preload("res://scripts/player/level_gate.gd")
const PlayerStats = preload("res://scripts/player/player_stats.gd")
const Leveling = preload("res://scripts/player/leveling.gd")

var t = null


func run(test, _main, player, hud) -> void:
	t = test
	var saved: Dictionary = player.stats.to_dict()
	var stats = player.stats

	_hero(player, hud, "archer", 14)
	stats.xp = stats.xp_to_next() - 5
	player.gain_xp(10)
	t._check(stats.level == 15 and stats.held_xp == 0, "an Archer goes from level 14 to 15")

	player.gain_xp(stats.xp_to_next() * 3)
	t._check(
		stats.level == 15 and stats.xp == stats.xp_to_next() - 1 and LevelGate.holding(stats),
		"an Archer cannot reach level 16: the bar stops one short (%d / %d)"
		% [stats.xp, stats.xp_to_next()]
	)
	t._check(
		stats.held_xp == LevelGate.held_cap(stats) and LevelGate.held_cap(stats) > 0,
		"the XP past the gate is held, up to one level (%d)" % stats.held_xp
	)
	t._check(
		"LIMIT" in hud.get_node("PlayerPanel").gate_text,
		"the EXP bar says the level limit"
	)

	# Save and load keep the gate's numbers.
	var held: int = stats.held_xp
	var copy = PlayerStats.new()
	copy.from_dict(stats.to_dict())
	t._check(
		copy.level == 15 and copy.held_xp == held and copy.awakening == ""
		and int(stats.to_dict()["version"]) == 13,
		"save and load keep the level, the full bar and the held XP (version 13)"
	)
	var old: Dictionary = stats.to_dict()
	old.erase("held_xp")
	old.erase("awakening")
	old["version"] = 12
	copy = PlayerStats.new()
	copy.from_dict(old)
	t._check(copy.held_xp == 0 and copy.awakening == "", "a version 12 save loads, nothing held")

	# Opening the gate (the awakening, later) gives what was held: one level.
	stats.awakening = "test"
	stats.held_xp = 0
	player.gain_xp(held)
	t._check(
		stats.level == 16 and stats.held_xp == 0,
		"once the gate opens, the held XP goes in and the Archer reaches 16"
	)
	player.gain_xp(Leveling.xp_for_level(16) + Leveling.xp_for_level(17))
	t._check(stats.level >= 17, "and keeps levelling after it (now %d)" % stats.level)

	_hero(player, hud, "warrior", 15)
	player.gain_xp(stats.xp_to_next() * 2)
	t._check(
		stats.level == 15 and stats.held_xp > 0,
		"a Warrior stays at level 15, and his XP is held for later"
	)

	_hero(player, hud, "mage", 15)
	player.gain_xp(stats.xp_to_next() + 1)
	t._check(stats.level == 16 and stats.held_xp == 0, "the Mage has no gate: 15 to 16")

	# A hero saved past 15 before the gate keeps its level and stops there.
	_hero(player, hud, "archer", 20)
	var points: int = stats.free_points()
	player.gain_xp(stats.xp_to_next() * 2)
	t._check(
		stats.level == 20 and stats.free_points() == points and stats.held_xp > 0,
		"an Archer saved at level 20 keeps level 20 and its points, and stops there"
	)

	player.stats.from_dict(saved)
	player.call("_load_tuning")
	player.call("_apply_look")
	player.call("_limits_changed")
	hud.call("_refresh_progress")


func _hero(player, hud, class_id: String, level: int) -> void:
	player.stats.from_dict({"version": PlayerStats.SAVE_VERSION, "class": class_id, "name": "Gate"})
	player.stats.level = level
	player.call("_load_tuning")
	player.call("_limits_changed")
	hud.call("_refresh_progress")
