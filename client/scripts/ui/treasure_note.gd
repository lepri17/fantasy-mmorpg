extends Control
## A note at the top when a treasure goes into the bag (a Rare or better
## piece, or a family's unique, data/loot.json): its name in its colour and
## "TAP TO SEE". A tap opens the bag on it, so its numbers are one tap away.
## It goes after a few seconds. hud.gd makes it.

const UiStyle := preload("res://scripts/ui/ui_style.gd")
const ItemDb := preload("res://scripts/items/item_db.gd")

const SECONDS := 7.0
const SIZE := Vector2(520, 50)

var hud = null
var _index: int = -1
var _left: float = 0.0
var _button: Button = null


func _ready() -> void:
	name = "TreasureNote"
	size = SIZE
	position = Vector2((1280.0 - SIZE.x) / 2.0, 118.0)
	_button = UiStyle.button("", Color(0.16, 0.12, 0.22), SIZE)
	_button.add_theme_font_size_override("font_size", 18)
	_button.pressed.connect(open)
	add_child(_button)
	hide()


## A treasure went into the hero's bag at `index`.
func show_treasure(index: int) -> void:
	var player = hud.get("_player")
	if player == null or index < 0 or index >= player.stats.bag.size():
		return
	var stack: Dictionary = player.stats.bag[index]
	_index = index
	var tag: String = (
		"UNIQUE" if ItemDb.is_unique(stack["id"]) else ItemDb.rarity_name(stack).to_upper()
	)
	_button.text = "%s  %s   TAP TO SEE" % [tag, ItemDb.display_name(stack)]
	_button.add_theme_color_override("font_color", ItemDb.rarity_color(stack))
	_left = SECONDS
	show()


func _process(delta: float) -> void:
	if visible:
		_left -= delta
		if _left <= 0.0:
			hide()


## Opens the bag with the treasure picked, its numbers showing.
func open() -> void:
	hide()
	var inventory = hud.get_node("Inventory")
	if not inventory.visible:
		hud.toggle_inventory()
	if _index >= 0 and _index < inventory.bag_slots.size():
		inventory.call("_on_slot_tapped", inventory.bag_slots[_index])
