extends Area2D
## A glowing swirl that takes the warrior to another map when he walks in.
## The name of the place it leads to floats above it.

const Scope = preload("res://scripts/scope.gd")
const GameData := preload("res://scripts/data/game_data.gd")
const SWIRL := Color(0.55, 0.85, 1.0)
const RINGS := 3
## A moment after a map loads before its portals work. The hero is moved to
## his spawn point as the map loads; without this, a portal standing where he
## was on the last map could send him on at once.
const ARM_SECONDS := 0.25

@export var to_map: String = ""
@export var to_spawn: String = "default"

var _spin: float = 0.0
## The name of the place it leads to (edge_exit.gd moves it).
var _label: Label
var _armed_in: float = ARM_SECONDS


func _ready() -> void:
	add_to_group("portals")
	body_entered.connect(_on_body_entered)
	_label = Label.new()
	_label.text = GameData.table("maps")["maps"].get(to_map, {}).get("name", to_map)
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.15))
	_label.add_theme_constant_override("outline_size", 6)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.size = Vector2(200, 24)
	_label.position = Vector2(-100, -84)
	add_child(_label)


func _process(delta: float) -> void:
	_armed_in = maxf(0.0, _armed_in - delta)
	_spin += delta * 2.5
	queue_redraw()


func _draw() -> void:
	draw_circle(Vector2.ZERO, 38.0, Color(SWIRL.r, SWIRL.g, SWIRL.b, 0.18))
	for ring in RINGS:
		var radius: float = 14.0 + ring * 10.0
		var start: float = _spin * (1.0 + ring * 0.4) + ring
		draw_arc(Vector2.ZERO, radius, start, start + PI * 1.3, 24, SWIRL, 3.0)
	draw_circle(Vector2.ZERO, 8.0, Color(1, 1, 1, 0.8))


func _on_body_entered(body: Node) -> void:
	if _armed_in > 0.0:
		return
	if body.is_in_group("player") and not body.get("is_dead"):
		Scope.call_group(self, "game", "change_map", [to_map, to_spawn])
