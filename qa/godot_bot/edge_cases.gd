extends RefCounted
## QA bot: unusual action combinations a player might hit by accident (many
## keys at once, windows during a fight, keys while the map changes...). The
## monitor checks the game's rules after each one; some cases check their own.

const MapGuide = preload("res://scripts/maps/map_guide.gd")
const GameData = preload("res://scripts/data/game_data.gd")
const PlayerStats = preload("res://scripts/player/player_stats.gd")

const CASES := [
	"skill_spam", "potion_full_hp", "window_juggle", "dash_wall", "exit_bounce",
	"auto_toggle_spam", "attack_in_window", "no_weapon_fight", "zero_stamina",
	"keys_during_map_change", "talk_spam", "pause_while_moving",
]


static func run(b) -> String:
	var name: String = CASES[b.rng.randi() % CASES.size()]
	b.rec.count("edge:" + name)
	b.rec.action("edge_case", name, b.mon.state())
	match name:
		"skill_spam":
			await b.tree.physics_frame
			for action in b.SKILL_ACTIONS + ["attack", "dash", "use_potion"]:
				Input.action_press(action)
			await b._frames(2)
			b._release_all()
			await b._frames(5)
		"potion_full_hp":
			var potions: int = b.player.stats.potions
			if b.player.hp == b.player.max_hp and potions > 0:
				await b._tap("use_potion")
				await b._frames(2)
				b.rec.action("potion_at_full_hp", {"before": potions, "after": b.player.stats.potions})
		"window_juggle":
			for action in ["inventory", "skills", "character", "inventory", "character"]:
				await b._tap(action)
			await b._frames(3)
			await b._close_windows()
		"dash_wall":
			var direction := Vector2.from_angle(b.rng.randf() * TAU)
			for i in 5:
				b._steer(direction)
				await b._tap("dash")
				await b._seconds(0.4)
			b._steer(Vector2.ZERO)
		"exit_bounce":
			var here: String = b.player.stats.map_id
			var options: Array = []
			for portal in b.tree.get_nodes_in_group("portals"):
				var to: String = String(portal.get("to_map"))
				if to != "" and not MapGuide.maps().get(to, {}).has("dungeon"):
					options.append(to)
			if not options.is_empty():
				var target: String = options[b.rng.randi() % options.size()]
				if await b._travel_on_foot(target, 120.0) == "arrived":
					await b._travel_on_foot(here, 120.0)
		"auto_toggle_spam":
			var start: bool = b.player.auto.hunting
			var taps: int = b.rng.randi_range(3, 7)
			for i in taps:
				await b._tap("auto_hunt")
			await b._frames(2)
			if not b._map_safe() and not MapGuide.monsters_in(b.player.stats.map_id).is_empty():
				var expected: bool = start != (taps % 2 == 1)
				if b.player.auto.hunting != expected:
					b.mon.report("auto", "medium", true, "AUTO state wrong after %d taps" % taps,
						"hunting = %s" % expected, "hunting = %s" % b.player.auto.hunting)
			b.player.auto.stop()
		"attack_in_window":
			await b._tap("inventory")
			await b._hold("attack", 1.0)
			await b._close_windows()
		"no_weapon_fight":
			var stats = b.player.stats
			if not stats.equipment.get("weapon", {}).is_empty() and stats.bag.size() < PlayerStats.bag_size:
				b.player.unequip("weapon")
				await b._hold("attack", 1.5)
				for index in stats.bag.size():
					var data: Dictionary = GameData.table("items")["items"].get(
						String(stats.bag[index]["id"]), {}
					)
					if String(data.get("slot", "")) == "weapon":
						b.player.equip_from_bag(index)
						break
		"zero_stamina":
			for i in 8:
				var pool: Array = b._skills()
				await b._use_skill(pool[b.rng.randi() % pool.size()])
		"keys_during_map_change":
			var options: Array = b._unvisited_maps()
			if options.is_empty():
				options = [GameData.table("maps")["town"]]
			b.player.auto.walk_goal = {"map": options[0]}
			var start_map: String = b.player.stats.map_id
			var until: float = b.rec.elapsed() + 90.0
			while b.player.stats.map_id == start_map and b.rec.elapsed() < until and b.player.auto.active():
				await b.tree.physics_frame
			for action in b.SKILL_ACTIONS + ["attack", "dash"]:
				Input.action_press(action)
			await b._frames(3)
			b._release_all()
			b.player.auto.stop()
		"talk_spam":
			for i in 5:
				await b._tap("talk")
			await b._close_windows()
		"pause_while_moving":
			b._steer(Vector2.from_angle(b.rng.randf() * TAU))
			await b._frames(5)
			b.hud.toggle_menu()
			await b._frames(1)
			var where: Vector2 = b.player.global_position
			await b._seconds_real(1.0)
			if b.player.global_position.distance_to(where) > 1.0:
				b.mon.report("ui", "high", true, "Hero moved while the game was paused",
					"No movement while paused",
					"Moved %d px" % roundi(b.player.global_position.distance_to(where)))
			b.hud.toggle_menu()
			b._steer(Vector2.ZERO)
	return name
