extends RefCounted
## Skill icons (Mor, 2026-12-05): a picture for a skill, so it reads at a
## glance (like MapleStory's skill icons). Drawn by tools/generate_skill_icons.py
## into assets/ui/skills/<id>.png. A skill whose path was taken shows the
## path's picture (Volley, Focus Fire, Lance, Heartseeker). For now only the
## Archer has icons: a skill without one keeps its word on the button.

const DIR := "res://assets/ui/skills/"

static var _cache: Dictionary = {}


## The picture for a skill (or for its path, if one was taken), or null.
static func for_skill(skill_id: String, path_id: String = "") -> Texture2D:
	if path_id != "":
		var path_icon: Texture2D = _load(path_id)
		if path_icon != null:
			return path_icon
	return _load(skill_id)


static func _load(id: String) -> Texture2D:
	if not _cache.has(id):
		var file: String = DIR + id + ".png"
		_cache[id] = load(file) if ResourceLoader.exists(file) else null
	return _cache[id]
