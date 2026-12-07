extends RefCounted
## An elite is not just a stronger monster (2026-12-07): each gets one trait
## (combat.json elite "traits"), named before its kind ("Elite Swift Slime"):
## - Swift: runs and attacks faster;
## - Armored: takes less damage, but is slower;
## - Brutal (melee only): every few attacks a ground slam, with a warning circle;
## - Caller: its first hit wakes monsters twice as far round it.
## slime.gd make_elite() calls add_trait().
##
## Each stage of a region has a role (U10, maps.json "stage"): "elite" scales
## how often elites appear there (I: few, III: many), "gear" how often gear
## drops (II). chance() and stage() read it from the map the monster is in.

const CombatRules := preload("res://scripts/combat/combat_rules.gd")


## Gives the monster one trait that fits it: `wanted` if it fits, else one at
## random (map_memory.gd asks for the one an elite had before).
## How likely this monster is to be an elite, in the map it is in.
static func chance(monster) -> float:
	var base: float = float(CombatRules.settings["elite"]["chance"])
	return base * float(stage(monster).get("elite", 1.0))


## The role of the stage the monster is in (maps.json "stage"), or {}.
static func stage(monster) -> Dictionary:
	var map = monster.get_parent()
	var data = map.get("data") if map != null else null
	return data.get("stage", {}) if data is Dictionary else {}


static func add_trait(monster, wanted: String = "") -> void:
	var traits: Dictionary = CombatRules.settings["elite"].get("traits", {})
	var fitting: Array = []
	for id in traits:
		var data: Dictionary = traits[id]
		if data.get("melee_only", false) and not monster.ranged.is_empty():
			continue
		if data.has("special") and not monster.special.is_empty():
			continue  # it has a slam of its own already
		fitting.append(id)
	if fitting.is_empty():
		return
	var id: String = wanted if wanted in fitting else fitting.pick_random()
	var data: Dictionary = traits[id]
	monster.elite_trait = id
	monster.move_speed *= float(data.get("move_speed", 1.0))
	monster.attack_cooldown *= float(data.get("attack_cooldown", 1.0))
	monster.damage_taken *= float(data.get("damage_taken", 1.0))
	monster.pack_radius *= float(data.get("pack_radius", 1.0))
	if data.has("special"):
		monster.special = data["special"]
	monster.display_name = monster.display_name.replace(
		"Elite ", "Elite %s " % str(data.get("name", id.capitalize()))
	)
