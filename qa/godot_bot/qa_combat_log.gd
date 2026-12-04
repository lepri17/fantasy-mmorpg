extends "res://scripts/combat/combat_log.gd"
## QA bot: the game's own combat log, unchanged, that also keeps each hit for
## the monitor to check against the rules (damage too high, zero or below).
## Put on the hero at run time; the game's file is not touched.

var qa_hits: Array = []


func record(hit: Dictionary) -> void:
	super.record(hit)
	if qa_hits.size() < 400:
		qa_hits.append(hit.duplicate())
