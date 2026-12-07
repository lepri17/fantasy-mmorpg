extends RefCounted
## The level gate (Mor, 2026-12-07): classes.json "level_gate" stops a class at
## a level until its next advancement. The Archer and the Warrior stop at 15:
## the Archer until his Path Awakening, the Warrior until he gets one. The Mage
## has no gate. XP past the gate is held (PlayerStats.held_xp), up to about
## one level, and given when the gate opens (PlayerStats.awakening != "").
## PlayerStats.add_xp applies it.

const ClassDb := preload("res://scripts/player/class_db.gd")
const Leveling := preload("res://scripts/player/leveling.gd")

const NO_CAP := 1 << 30


## The class's gate ({"level", "awakening", "message"}), or {}.
static func of(stats) -> Dictionary:
	return ClassDb.info(stats.class_id).get("level_gate", {})


## The highest level for now. A hero already past the gate (saved before it)
## keeps its level and stops there; the awakening opens the gate for good.
static func cap(stats) -> int:
	var gate: Dictionary = of(stats)
	if gate.is_empty() or stats.awakening != "":
		return NO_CAP
	return maxi(int(gate["level"]), stats.level)


## Held at the gate: the level is the cap and the bar is full.
static func holding(stats) -> bool:
	return stats.level >= cap(stats) and stats.xp >= stats.xp_to_next() - 1


## The most XP held: one level past the gate, minus one, so opening it gives
## at most one level at once.
static func held_cap(stats) -> int:
	return Leveling.xp_for_level(stats.level + 1) - 1
