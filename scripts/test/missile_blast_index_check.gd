extends "res://scripts/test/automated_check_tree.gd"

func _initialize() -> void:
	_run.call_deferred()

func _ship(host: Node2D, position: Vector2) -> Ship:
	var scene := load("res://scene/entity/ship/battlecruiser_ship.tscn") as PackedScene
	var ship := scene.instantiate() as Ship
	host.add_child(ship)
	ship.position = position
	ship.set_physics_process(false)
	return ship

func _run() -> void:
	var results: Array = []
	for indexed in [false, true]:
		OS.set_environment("COMBAT_MISSILE_BLAST_INDEX", "1" if indexed else "0")
		var host := Node2D.new()
		root.add_child(host)
		current_scene = host
		var roster := CombatRoster.new()
		var ships: Array[Ship] = []
		for x in [900.0, 20.0, 1000.0, 40.0]:
			var ship := _ship(host, Vector2(x, 0))
			ship.team_id = 1
			roster.register(ship)
			ships.append(ship)
		var visited: Array[int] = []
		roster.for_each_missile_hostile_ship(Vector2.ZERO, 0, 200.0, func(ship: Ship) -> void:
			visited.append(ships.find(ship))
			if ship == ships[1]:
				ships[2].global_position = Vector2(10, 0)
				roster.mark_transform_dirty(ships[2])
				ships[3].is_dead = true
				var extra := _ship(host, Vector2(30, 0))
				extra.team_id = 1
				ships.append(extra)
				roster.register(extra)
				roster.nearest_hostile_ship(Vector2.ZERO, 0, 200.0)
		)
		results.append(visited)
		current_scene = null
		host.free()
	if results[0] != [1, 2, 4] or results[1] != results[0]:
		push_error("missile_blast_index_check: callback visibility %s" % results)
		finish_check(1)
		return
	OS.set_environment("COMBAT_MISSILE_BLAST_INDEX", "0")
	print("missile_blast_index_check: OK ordered callback move/death visibility")
	finish_check(0)
