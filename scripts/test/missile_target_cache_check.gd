extends "res://scripts/test/automated_check_tree.gd"

var _errors: PackedStringArray = []

class MutatingTarget extends Combatant:
	var ship: Ship
	func is_combat_dead() -> bool:
		ship.global_position = Vector2(-5000, -3700)
		return false

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, label: String) -> void:
	if not ok:
		_errors.append(label)

func _parameters(origin: Vector2, target: Node, life: float = 3.5) -> Dictionary:
	return {"position": origin, "velocity": Vector2(320, 0), "speed": 320.0, "rotation": 0.0,
		"team": 0, "damage": 0, "damage_type": CombatDamage.Type.EXPLOSIVE, "radius": 52.0,
		"target": target, "owner": null, "life": life, "turn": 5.5, "padding": 28.0}

func _ship(host: Node2D) -> Ship:
	var ship: Ship = preload("res://scene/entity/ship/battlecruiser_ship.tscn").instantiate()
	host.add_child(ship)
	ship.set_process(false)
	ship.set_physics_process(false)
	ship.collision_layer = 0
	ship.global_position = Vector2(5000, 3700)
	return ship

func _batch(host: Node2D, cached: bool) -> Node:
	OS.set_environment("COMBAT_MISSILE_BATCH_CACHE", "1" if cached else "0")
	var batch = ClassDB.instantiate(&"MissileSimulation")
	host.add_child(batch)
	batch.set_process(false)
	batch.set_physics_process(false)
	return batch

func _snapshot(state: Dictionary) -> Array:
	if state.is_empty():
		return []
	for key in ["position", "velocity", "rotation", "life", "target_id"]:
		if not state.has(key):
			_errors.append("missing state field " + key)
			return []
	return [state.position, state.velocity, state.rotation, state.life, state.target_id != 0]

func _scenario(host: Node2D, cached: bool, mode: String) -> Array:
	var ship := _ship(host)
	var batch := _batch(host, cached)
	var custom := MutatingTarget.new()
	custom.ship = ship
	host.add_child(custom)
	if mode == "radius":
		ship.global_position = Vector2.ZERO
		var collider := ship.get_node("CollisionShape2D") as CollisionShape2D
		collider.shape = collider.shape.duplicate()
	var first: int = batch.spawn(_parameters(Vector2(-200, 0) if mode == "radius" else Vector2.ZERO, ship))
	if mode == "custom":
		batch.spawn(_parameters(Vector2.ZERO, custom))
	else:
		batch.spawn(_parameters(Vector2(10000, 10000), null, 0.001))
		batch.detonated.connect(func(_event: Dictionary) -> void:
			if mode == "move": ship.global_position = Vector2(-5000, -3700)
			elif mode == "dead": ship.is_dead = true
			elif mode == "free": ship.free()
			elif mode == "radius":
				(ship.get_node("CollisionShape2D").shape as CircleShape2D).radius = 96.0
				ship._cached_hull_max_length = -1.0
		, CONNECT_ONE_SHOT)
	var third: int = batch.spawn(_parameters(Vector2(110, 0) if mode == "radius" else Vector2.ZERO, ship))
	batch.step(0.01)
	var result := [_snapshot(batch.get_state(first)), _snapshot(batch.get_state(third))]
	if mode == "radius":
		_expect(result[1].is_empty(), "changed radius visible after callback")
	batch.clear()
	batch.free()
	custom.free()
	if is_instance_valid(ship): ship.free()
	return result

func _run() -> void:
	var previous_cache := OS.get_environment("COMBAT_MISSILE_BATCH_CACHE")
	var previous_motion := OS.get_environment("COMBAT_MISSILE_MOTION")
	OS.set_environment("COMBAT_MISSILE_MOTION", "engine")
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var reference := _batch(host, false)
	var cached := _batch(host, true)
	var ship := _ship(host)
	var handles_a: Array[int] = []
	var handles_b: Array[int] = []
	for i in 64:
		var p := _parameters(Vector2(i * 3, i * -2), ship)
		OS.set_environment("COMBAT_MISSILE_BATCH_CACHE", "0")
		handles_a.append(reference.spawn(p))
		OS.set_environment("COMBAT_MISSILE_BATCH_CACHE", "1")
		handles_b.append(cached.spawn(p))
	for delta in [0.001, 1.0 / 60.0, 0.033, 0.1, 0.02, 0.017]:
		# 下一次step重新采样，不能跨帧保留位置。
		ship.global_position += Vector2(37, -19)
		reference.step(delta)
		cached.step(delta)
		for i in 64:
			_expect(_snapshot(reference.get_state(handles_a[i])) == _snapshot(cached.get_state(handles_b[i])), "64x6 exact trajectory %d" % i)
	_expect(not reference.get_motion_stats(false).target_cache_enabled, "reference cache disabled")
	var stats: Dictionary = cached.get_motion_stats(false)
	_expect(stats.target_cache_enabled and stats.target_cache_hits >= 6 * 63, "cache actually reused shared target")
	reference.clear()
	cached.clear()
	reference.free()
	cached.free()
	ship.free()
	for mode in ["move", "dead", "free", "radius", "custom"]:
		_expect(_scenario(host, false, mode) == _scenario(host, true, mode), "callback equality " + mode)
	OS.set_environment("COMBAT_MISSILE_BATCH_CACHE", previous_cache)
	OS.set_environment("COMBAT_MISSILE_MOTION", previous_motion)
	if _errors.is_empty():
		print("missile_target_cache_check: OK 64x6 exact, step/move/dead/free/radius/custom invalidation")
		finish_check(0)
	else:
		for error in _errors: push_error(error)
		finish_check(1)
