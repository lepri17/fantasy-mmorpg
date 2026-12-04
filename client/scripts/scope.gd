extends RefCounted
## Group lookups inside one game. The player's game and each ghost player's
## own game (scripts/bots/ghost_worlds.gd) run side by side, each in its own
## viewport (its own world, physics and navigation), so a node only ever sees
## the player, monsters, map and windows of its own game.


static func same_game(a: Node, b: Node) -> bool:
	return a.get_viewport() == b.get_viewport()


## Like get_tree().get_nodes_in_group(group), for the game `from` is in.
static func nodes(from: Node, group: StringName) -> Array:
	if from == null or not from.is_inside_tree():
		return []
	var viewport: Viewport = from.get_viewport()
	return from.get_tree().get_nodes_in_group(group).filter(
		func(node: Node) -> bool: return node.get_viewport() == viewport
	)


## Like get_tree().get_first_node_in_group(group), for the game `from` is in.
static func first(from: Node, group: StringName) -> Node:
	if from == null or not from.is_inside_tree():
		return null
	var viewport: Viewport = from.get_viewport()
	for node in from.get_tree().get_nodes_in_group(group):
		if node.get_viewport() == viewport:
			return node
	return null


## Like get_tree().call_group(group, method, ...), for the game `from` is in.
static func call_group(from: Node, group: StringName, method: StringName, args: Array = []) -> void:
	for node in nodes(from, group):
		if node.has_method(method):
			node.callv(method, args)
