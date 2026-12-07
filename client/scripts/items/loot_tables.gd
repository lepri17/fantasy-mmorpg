extends RefCounted
## Loot by monster family (data/loot.json, 2026-12-07). Puts each monster's
## table into its monsters.json entry when the data is read (GameData), as
## "drops", "gear_drops" ({chance, items, signature}) and "family", so the
## code that drops loot reads one place. server/data.py does the same.
##
## A monster gets its family's drops, gear and signature piece; an entry under
## "monsters" adds drops (or replaces them, "replace_drops"), and changes the
## gear chance or the signature.


static func apply(monsters: Dictionary, loot: Dictionary) -> void:
	var overrides: Dictionary = loot.get("monsters", {})
	for family_id in loot.get("families", {}):
		var family: Dictionary = loot["families"][family_id]
		for monster_id in family.get("monsters", []):
			if not monsters.has(monster_id):
				continue
			var extra: Dictionary = overrides.get(monster_id, {})
			var drops: Array = [] if extra.get("replace_drops", false) else family.get("drops", [])
			var gear: Dictionary = family.get("gear", {}).duplicate()
			gear.merge(extra.get("gear", {}), true)
			gear["signature"] = extra.get("signature", family.get("signature", {}))
			monsters[monster_id]["drops"] = drops + extra.get("drops", [])
			monsters[monster_id]["gear_drops"] = gear
			monsters[monster_id]["family"] = family_id
