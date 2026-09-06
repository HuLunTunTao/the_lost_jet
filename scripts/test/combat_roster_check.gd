extends SceneTree

## Headless：网格按圈最近目标应与线性扫描一致。

const _Roster := preload("res://scripts/ground/combat_roster.gd")
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")


func _initialize() -> void:
	var failures: PackedStringArray = []
	var roster = _Roster.new()
	var ships: Array = []
	var placements: Array = [
		{"pos": Vector2(0, 0), "team": 0},
		{"pos": Vector2(400, 40), "team": 1},
		{"pos": Vector2(-900, 80), "team": 1},
		{"pos": Vector2(1800, -50), "team": 2},
		{"pos": Vector2(80, 1200), "team": 0},
		{"pos": Vector2(80, 1240), "team": 2},
	]
	for item in placements:
		var ship: Ship = SHIP_SCENE.instantiate()
		ship.team_id = int(item.team)
		ship.npc_profile = null
		ship.use_player_pilot = false
		root.add_child(ship)
		ship.global_position = item.pos
		ship.set_process(false)
		ship.set_physics_process(false)
		ships.append(ship)
	process_frame.connect(func() -> void:
		roster.spatial_min_count = 0
		roster.rebuild(root.get_tree())
		if roster.ships.size() != ships.size():
			failures.append("roster ships %s != spawned %s" % [roster.ships.size(), ships.size()])
		var queries: Array = [
			{"from": Vector2(0, 0), "team": 0, "range": 500.0},
			{"from": Vector2(0, 0), "team": 0, "range": 2500.0},
			{"from": Vector2(400, 40), "team": 1, "range": 2000.0},
			{"from": Vector2(2000, 2000), "team": 0, "range": 400.0},
			{"from": Vector2(80, 1220), "team": 0, "range": 300.0},
		]
		for q in queries:
			var grid_hit: Ship = roster.nearest_hostile_ship(q.from, q.team, q.range)
			var linear_hit := _linear_ship(roster, q.from, q.team, q.range)
			if grid_hit != linear_hit:
				failures.append("ship nearest mismatch from=%s team=%s range=%s" % [q.from, q.team, q.range])
			var except: Combatant = ships[0]
			var grid_c: Combatant = roster.nearest_hostile_combatant(q.from, q.team, except)
			var linear_c := _linear_combatant(roster, q.from, q.team, except)
			if grid_c != linear_c:
				failures.append("combatant nearest mismatch from=%s team=%s" % [q.from, q.team])
		for ship in ships:
			if is_instance_valid(ship):
				ship.free()
		if failures.is_empty():
			print("combat_roster_check: OK")
			quit(0)
		else:
			for line in failures:
				push_error("combat_roster_check: " + line)
			quit(1)
	, CONNECT_ONE_SHOT)


func _linear_ship(roster, from: Vector2, team_id: int, max_range: float) -> Ship:
	var best: Ship = null
	var best_d := max_range * max_range
	for ship in roster.ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		var d := from.distance_squared_to(ship.global_position)
		if d < best_d:
			best_d = d
			best = ship
	return best


func _linear_combatant(roster, from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var best: Combatant = null
	var best_d := INF
	for other in roster.combatants:
		var live := Combatant.live(other)
		if live == null or live == except or live.team_id == team_id:
			continue
		var d := live.global_position.distance_squared_to(from)
		if d < best_d:
			best_d = d
			best = live
	return best
