extends RefCounted
## An elite is not just a stronger monster (2026-12-07): each gets one trait
## (combat.json elite "traits"), named before its kind ("Elite Swift Slime"):
## - Swift: runs and attacks faster;
## - Armored: takes less damage, but is slower;
## - Brutal (melee only): every few attacks a ground slam, with a warning circle;
## - Caller: its first hit wakes monsters twice as far round it.
## slime.gd make_elite() calls add_trait().

const CombatRules := preload("res://scripts/combat/combat_rules.gd")


static func add_trait(monster) -> void:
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
	var id: String = fitting.pick_random()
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
