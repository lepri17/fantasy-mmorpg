extends RefCounted
## Where a hero's commands come from. The player's hero reads the real input
## (keys, touch buttons and joystick, which all press the same input actions).
## A bot hero (ghost player) gets virtual buttons its brain presses, so it can
## play in the same world without moving the player's hero.

## True for a bot: the buttons below, never the real input.
var virtual: bool = false

var _held: Dictionary = {}  # action -> strength (0..1)
var _pending: Dictionary = {}  # pressed since the last physics step
var _just: Dictionary = {}  # pressed this physics step


static func for_bot():
	var controls = new()
	controls.virtual = true
	return controls


## Called once at the start of the hero's physics step.
func begin_step() -> void:
	if not virtual:
		return
	_just = _pending
	_pending = {}


func get_vector(left: String, right: String, up: String, down: String) -> Vector2:
	if not virtual:
		return Input.get_vector(left, right, up, down)
	var direction := Vector2(strength(right) - strength(left), strength(down) - strength(up))
	return direction.limit_length(1.0)


func is_pressed(action: String) -> bool:
	if not virtual:
		return Input.is_action_pressed(action)
	return _held.has(action)


func just_pressed(action: String) -> bool:
	if not virtual:
		return Input.is_action_just_pressed(action)
	return _just.has(action)


func strength(action: String) -> float:
	if not virtual:
		return Input.get_action_strength(action)
	return float(_held.get(action, 0.0))


# --- for a bot's brain ---------------------------------------------------------

func press(action: String, amount: float = 1.0) -> void:
	if not _held.has(action):
		_pending[action] = true
	_held[action] = clampf(amount, 0.0, 1.0)


func release(action: String) -> void:
	_held.erase(action)


func release_all() -> void:
	_held.clear()
	_pending.clear()
