extends "res://scripts/combat/combat_log.gd"
## A ghost player's combat log: the game's own, which also keeps each hit for
## ghost_watch.gd to check against the damage rules.

var qa_hits: Array = []


func record(hit: Dictionary) -> void:
	super.record(hit)
	if qa_hits.size() < 200:
		qa_hits.append(hit.duplicate())
