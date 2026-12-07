extends RefCounted
## How a monster reacts to being hit (2026-12-07), so a fight asks for choices
## and monsters are not all the same:
## - the pack: the first hit from a hero wakes the monsters round it, so
##   shooting into a group brings the group;
## - "aggressive" (melee monsters, by default): hit from beyond its reach, it
##   rushes in for a moment, so a slow monster still closes on an archer;
## - "cautious" (monsters that shoot): no rush; they keep their distance and
##   sidestep between shots, changing side now and then (strafe());
## - "skittish" (the Golden Slime): runs from the hero (flee()).
## monsters.json "temper" can set it; slime.gd calls on_hit() and speed().

const Scope = preload("res://scripts/scope.gd")

## How far round a hit monster the others join in, in pixels.
const PACK_RADIUS := 320.0
## The rush of an aggressive monster hit from afar: seconds, and speed times.
const FURY_SECONDS := 1.8
const FURY_SPEED := 1.7
## A cautious monster sidesteps at this part of its speed, turning every so often.
const STRAFE_SPEED := 0.45
const STRAFE_SECONDS := 1.5


static func temper(data: Dictionary) -> String:
	return str(data.get("temper", "cautious" if data.has("ranged") else "aggressive"))


## Before the hit's threat is counted: a first hit from this attacker wakes
## the pack and makes an aggressive monster rush.
static func on_hit(monster, attacker: Node2D) -> void:
	if attacker == null or monster._threat.has(attacker):
		return
	for other in Scope.nodes(monster, "enemies"):
		if other == monster or other.is_dead or not other.boss.is_empty():
			continue
		if other.moves != null and other.moves.dormant():
			continue  # a statue or a chest asleep stays asleep
		if other.global_position.distance_to(monster.global_position) <= monster.pack_radius:
			if not other._threat.has(attacker):
				other._threat[attacker] = 1
	if monster.temper == "aggressive":
		var gap: float = monster.global_position.distance_to(attacker.global_position)
		if gap > monster.attack_range + 80.0:
			monster._fury_left = FURY_SECONDS


## The chase speed now: faster while it rushes.
static func speed(monster) -> float:
	return FURY_SPEED if monster._fury_left > 0.0 else 1.0


## A cautious monster's step between shots: across the hero's line of fire,
## turning the other way every STRAFE_SECONDS or so.
static func strafe(monster, target: Node2D, delta: float) -> Vector2:
	var left: float = float(monster.get_meta(&"strafe_left", 0.0)) - delta
	var side: float = float(monster.get_meta(&"strafe_side", 1.0))
	if left <= 0.0:
		side = -side if randf() < 0.7 else side
		left = randf_range(STRAFE_SECONDS * 0.6, STRAFE_SECONDS * 1.4)
		monster.set_meta(&"strafe_side", side)
	monster.set_meta(&"strafe_left", left)
	var to_hero: Vector2 = monster.global_position.direction_to(target.global_position)
	return to_hero.orthogonal() * side * STRAFE_SPEED


## A skittish monster's way: straight away from the hero.
static func flee(monster, target: Node2D) -> Vector2:
	return target.global_position.direction_to(monster.global_position)

