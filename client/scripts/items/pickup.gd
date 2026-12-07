extends Area2D
## Loot lying on the ground. The warrior collects it by walking over it.
## Whoever drops it sets kind ("gold" or "item"), amount, item_id for items,
## and lifetime / pickup_delay if they should differ, before adding it.

const Scope = preload("res://scripts/scope.gd")
const FloatingText = preload("res://scripts/ui/floating_text.gd")
const Burst = preload("res://scripts/combat/burst.gd")
const ItemDb := preload("res://scripts/items/item_db.gd")
const COIN_TEXTURE := preload("res://assets/items/coin.png")
## Q7: loot this close to the warrior drifts to him, at this speed.
const MAGNET_RADIUS := 90.0
## A bot hero's loot comes to it from further (bots do not walk to loot).
const BOT_MAGNET_RADIUS := 420.0
const MAGNET_SPEED := 280.0
## Loot blinks for this long before it disappears.
const BLINK_SECONDS := 5.0
## Inventory icons are 64 px; on the ground they are shown at about half size.
const ICON_SCALE_ON_GROUND := 0.55
## Rare and better gear stands in a beam of light in its rarity colour.
const BEAM_FROM_RANK := 2
const BEAM_HEIGHT := 150.0
const BEAM_WIDTH := 30.0

var kind: String = "gold"
var item_id: String = ""
var amount: int = 1
## For gear: the whole entry (rarity, upgrades, options) that goes into the bag.
var stack: Dictionary = {}
## Drifts to a warrior close by (Q7). Off for what the warrior drops himself,
## so a thrown-away item does not come straight back.
var magnetic: bool = true
## Seconds before it disappears.
var lifetime: float = 30.0
## Seconds before it can be picked up, so a dropped item is not picked straight
## back up by the warrior who dropped it.
var pickup_delay: float = 0.0
## Loot of a bot hero's kill: only that hero picks it up (null: the player's).
var owner_hero: Node2D = null
## Dropped by a monster just now: a treasure (Rare or better, or a unique)
## says so as it lands: its name, a chime and a line in the log.
var announce: bool = false

var _age: float = 0.0
var _waiting_for_delay: bool = true

@onready var _sprite: Sprite2D = $Sprite


func _ready() -> void:
	add_to_group("pickups")
	var target_scale: float = 1.0
	if kind == "item":
		if not ItemDb.items.has(item_id):
			queue_free()
			return
		var item: Dictionary = ItemDb.items[item_id]
		if item.has("world_icon"):
			_sprite.texture = load(item["world_icon"])
		else:
			_sprite.texture = load(item["icon"])
			target_scale = ICON_SCALE_ON_GROUND
	else:
		_sprite.texture = COIN_TEXTURE
	if not stack.is_empty() and ItemDb.is_special(stack):
		queue_redraw()  # a glow in the rarity color under the item
	if announce and not stack.is_empty() and ItemDb.is_treasure(stack):
		_announce()
	_sprite.scale = Vector2.ONE * target_scale * 0.3
	create_tween().tween_property(_sprite, "scale", Vector2.ONE * target_scale, 0.25)
	body_entered.connect(_on_body_entered)


func _draw() -> void:
	if not stack.is_empty() and ItemDb.is_special(stack):
		var glow: Color = ItemDb.rarity_color(stack)
		if has_beam():
			_draw_beam(glow)
		draw_circle(Vector2(0, 8), 18.0, Color(glow.r, glow.g, glow.b, 0.22))
		draw_arc(Vector2(0, 8), 18.0, 0.0, TAU, 32, Color(glow.r, glow.g, glow.b, 0.7), 2.0)


## A soft beam in the rarity colour with a bright core, fading upward and
## pulsing, so a good drop shows from across the screen.
func _draw_beam(glow: Color) -> void:
	var pulse: float = 0.8 + sin(_age * 3.0) * 0.2
	var core: Color = glow.lerp(Color.WHITE, 0.55)
	for layer in [[BEAM_WIDTH, glow, 0.6], [BEAM_WIDTH * 0.3, core, 0.95]]:
		var half: float = layer[0] * 0.5
		var color: Color = layer[1]
		var bottom := Color(color.r, color.g, color.b, layer[2] * pulse)
		var top := Color(color.r, color.g, color.b, 0.0)
		draw_polygon(
			PackedVector2Array(
				[
					Vector2(-half, 8),
					Vector2(half, 8),
					Vector2(half * 0.5, 8 - BEAM_HEIGHT),
					Vector2(-half * 0.5, 8 - BEAM_HEIGHT)
				]
			),
			PackedColorArray([bottom, bottom, top, top])
		)


## True for rare and better gear: it stands in a beam of light.
func has_beam() -> bool:
	return (
		not stack.is_empty()
		and (ItemDb.rarity_rank(stack.get("rarity", "")) >= BEAM_FROM_RANK
			or ItemDb.is_unique(item_id))
	)


## A treasure landed: its rarity and name over it, a sparkle, a chime and a
## line in the log of the hero it is for (not for a bot's drop: no screen).
func _announce() -> void:
	var hero: Node2D = _taker()
	if hero == null or hero.get("is_bot"):
		return
	var color: Color = ItemDb.rarity_color(stack)
	var tag: String = "UNIQUE" if ItemDb.is_unique(item_id) else ItemDb.rarity_name(stack).to_upper()
	FloatingText.spawn(self, "%s! %s" % [tag, ItemDb.items[item_id]["name"]], color, 90.0, 24)
	Burst.spawn(self, Vector2(0, -10), color, 26, 160.0)
	Scope.call_group(self, "sfx", "play", ["treasure"])
	hero.call("_say", "A %s %s dropped!" % [tag.capitalize(), ItemDb.items[item_id]["name"]], color)


func _process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	var left: float = lifetime - _age
	visible = left > BLINK_SECONDS or int(left * 8.0) % 2 == 0
	if has_beam():
		queue_redraw()  # the beam pulses
	if magnetic and _age >= pickup_delay:
		var player: Node2D = _taker()
		if player != null and not player.get("is_dead"):
			var reach: float = BOT_MAGNET_RADIUS if owner_hero != null else MAGNET_RADIUS
			if global_position.distance_to(player.global_position) < reach:
				global_position = global_position.move_toward(
					player.global_position, MAGNET_SPEED * delta
				)
	if _waiting_for_delay and _age >= pickup_delay:
		# Someone may already be standing on it; body_entered will not fire again.
		_waiting_for_delay = false
		for body in get_overlapping_bodies():
			_on_body_entered(body)


## Who may take this: its bot hero, or else the player.
func _taker() -> Node2D:
	if owner_hero != null:
		return owner_hero if is_instance_valid(owner_hero) else null
	return Scope.first(self, "player") as Node2D


func _on_body_entered(body: Node) -> void:
	if _age < pickup_delay or is_queued_for_deletion() or body != _taker():
		return
	if kind == "item":
		var picked: bool = (
			body.call("add_stack", stack)
			if not stack.is_empty()
			else body.call("add_item", item_id, amount)
		)
		if not picked:
			return  # bag full: the item stays on the ground
	else:
		body.call("add_gold", amount)
	queue_free()
