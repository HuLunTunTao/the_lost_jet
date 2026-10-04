extends "res://scripts/test/automated_check_tree.gd"

const ScriptScene := preload("res://scene/entity/ship/homing_missile.tscn")
var _errors: PackedStringArray = []
var _events: Array[Dictionary] = []

class ClearTarget extends Combatant:
	var simulation: Node
	func is_combat_dead() -> bool:
		simulation.clear()
		return false


class DetachTarget extends Combatant:
	var simulation: Node
	func is_combat_dead() -> bool:
		if simulation.get_parent():
			simulation.get_parent().remove_child(simulation)
		return false

class ClockShot extends HomingMissile:
	var first_frame: int = -1
	func _physics_process(delta: float) -> void:
		if first_frame < 0:
			first_frame = Engine.get_physics_frames()
		super._physics_process(delta)

class ClockSpawner extends Node2D:
	var simulation: Node
	var parameters: Dictionary
	var shot: ClockShot
	var handle: int = 0
	func _physics_process(_delta: float) -> void:
		if shot == null:
			shot = ClockShot.new()
			shot.collision_mask = 0
			add_child(shot)
			shot.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 320.0, CombatDamage.Type.EXPLOSIVE, 0.0, null, null)
			handle = simulation.spawn(parameters)
			set_physics_process(false)

class ClockObserver extends Node2D:
	var spawner: ClockSpawner
	var first_frame: int = -1
	func _physics_process(_delta: float) -> void:
		if spawner.handle > 0 and first_frame < 0:
			var state: Dictionary = spawner.simulation.get_state(spawner.handle)
			if not state.is_empty() and state.position != Vector2.ZERO:
				first_frame = Engine.get_physics_frames()

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, label: String) -> void:
	if not ok:
		_errors.append(label)

func _parameters(position: Vector2, direction: Vector2, target: Node = null, life: float = 3.5) -> Dictionary:
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	return {"position": position, "velocity": facing * 320.0, "speed": 320.0, "rotation": facing.angle(),
		"team": 0, "damage": 0, "damage_type": CombatDamage.Type.EXPLOSIVE, "radius": 52.0,
		"target": target, "owner": null, "life": life, "turn": 5.5, "padding": 28.0}

func _run() -> void:
	if not ClassDB.class_exists(&"MissileSimulation"):
		push_error("missile batch class missing")
		finish_check(1)
		return
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var batch = ClassDB.instantiate(&"MissileSimulation")
	host.add_child(batch)
	batch.set_physics_process(false)
	batch.set_process(false)
	batch.detonated.connect(func(event: Dictionary) -> void: _events.append(event))
	var target := Combatant.new()
	host.add_child(target)
	target.global_position = Vector2(5000, 3700)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261004
	for i in 64:
		var script = ScriptScene.instantiate()
		host.add_child(script)
		script.set_physics_process(false)
		var origin := Vector2(rng.randf_range(-500, 500), rng.randf_range(-500, 500))
		var dir := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		script.setup(origin, dir, 0, 0, 320.0, CombatDamage.Type.EXPLOSIVE, 52.0, target, null)
		var handle: int = batch.spawn(_parameters(origin, dir, target))
		for delta in [0.001, 1.0 / 60.0, 0.033, 0.1, 0.02, 0.017]:
			script._physics_process(delta)
			batch.step(delta)
			var state: Dictionary = batch.get_state(handle)
			_expect(not state.is_empty(), "state unexpectedly retired")
			if not state.is_empty():
				_expect(state.position == script.global_position, "position %s %s/%s" % [i, state.position, script.global_position])
				_expect(state.velocity == script.velocity, "velocity %s" % i)
				_expect(state.rotation == script.rotation, "rotation %s %.12f/%.12f" % [i, state.rotation, script.rotation])
				_expect(state.life == script.lifetime, "life %s" % i)
		batch.clear()
		_expect(batch.get_state(handle).is_empty(), "clear invalidates handle")
		script.free()
	var first: int = batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT, null, 0.001))
	batch.step(0.01)
	_expect(batch.get_state(first).is_empty(), "expire invalidates handle")
	var second: int = batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT))
	_expect(second != first and batch.get_state(first).is_empty(), "generation reuse")
	var unchanged: Dictionary = batch.get_state(second)
	batch.step(NAN)
	batch.step(-1.0)
	_expect(batch.get_state(second) == unchanged, "invalid delta changed state")
	target.free()
	batch.clear()
	var clear_target := ClearTarget.new()
	clear_target.simulation = batch
	host.add_child(clear_target)
	batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT, clear_target))
	batch.step(0.01)
	_expect(batch.get_live_count() == 0, "target callback clear")
	clear_target.free()
	var detach_target := DetachTarget.new()
	detach_target.simulation = batch
	host.add_child(detach_target)
	batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT, detach_target))
	batch.step(0.01)
	_expect(not batch.is_inside_tree() and batch.get_live_count() == 0, "callback detach cleanup")
	host.add_child(batch)
	batch.set_physics_process(false)
	batch.set_process(false)
	detach_target.free()
	var deleted := Combatant.new()
	host.add_child(deleted)
	var lost: int = batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT, deleted))
	deleted.free()
	batch.step(0.01)
	_expect(batch.get_state(lost).target_id == 0, "deleted target dropped")
	batch.clear()
	await _collision(host, batch)
	batch.clear()
	await _ship_collision(host, batch, true)
	batch.clear()
	await _ship_collision(host, batch, false)
	batch.clear()
	_events.clear()
	var spawned: Array[int] = []
	var callback := func(_event: Dictionary) -> void:
		for i in 130:
			spawned.append(batch.spawn(_parameters(Vector2(10000 + i, 10000), Vector2.RIGHT)))
	batch.detonated.connect(callback, CONNECT_ONE_SHOT)
	batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT, null, 0.001))
	batch.step(0.01)
	_expect(batch.get_live_count() == 130, "callback expansion/active ordering")
	for handle in spawned:
		_expect(batch.get_state(handle).life == 3.5, "birth frame advanced")
	var capacity: int = batch.get_capacity()
	batch.clear()
	_expect(batch.get_live_count() == 0 and batch.get_capacity() == 0, "clear RID state")
	_expect(capacity >= 130, "capacity reports peak")
	await _clock(host, batch)
	var previous := OS.get_environment("COMBAT_MISSILE_BACKEND")
	OS.set_environment("COMBAT_MISSILE_BACKEND", "batch")
	var weapon := MissileWeapon.new()
	host.add_child(weapon)
	for i in 6:
		weapon._spawn_missile(Vector2(10000, 10000), Vector2.RIGHT, 0, null, null)
	var launched := host.get_node_or_null("MissileBatch")
	_expect(launched != null and launched.get_live_count() == 6, "weapon batch launch integration")
	OS.set_environment("COMBAT_MISSILE_BACKEND", previous)
	if launched:
		launched.set_physics_process(false)
		launched.set_process(true)
		await process_frame
		await process_frame
		launched.set_process(false)
		var drawn := 0
		for child in launched.get_children():
			if child is MultiMeshInstance2D:
				drawn += child.multimesh.visible_instance_count
		_expect(drawn == 6, "batch animation buffers contain all six missiles")
		launched.clear()
	if _errors.is_empty():
		print("missile_batch_check: OK 64x6 exact trajectories, collision, generation, callback expansion")
		finish_check(0)
	else:
		for error in _errors:
			push_error("missile_batch_check: " + error)
		finish_check(1)

func _collision(host: Node2D, batch: Node) -> void:
	var wall := StaticBody2D.new()
	wall.collision_layer = 4
	wall.collision_mask = 0
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 8.0
	shape.shape = circle
	wall.add_child(shape)
	host.add_child(wall)
	wall.position = Vector2(80, 0)
	await physics_frame
	await process_frame
	var script = ScriptScene.instantiate()
	host.add_child(script)
	script.set_physics_process(false)
	script.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 320.0, CombatDamage.Type.EXPLOSIVE, 0.0, null, null)
	var handle: int = batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT))
	_events.clear()
	script._physics_process(0.5)
	batch.step(0.5)
	_expect(script._exploded and batch.get_state(handle).is_empty() and _events.size() == 1, "collision detonation")
	if not _events.is_empty():
		_expect(_events[0].position == script.global_position, "collision travel mismatch %s/%s" % [_events[0].position, script.global_position])
	wall.queue_free()


func _clock(host: Node2D, batch: Node) -> void:
	var spawner := ClockSpawner.new()
	spawner.process_physics_priority = -100
	spawner.simulation = batch
	spawner.parameters = _parameters(Vector2.ZERO, Vector2.RIGHT)
	var observer := ClockObserver.new()
	observer.process_physics_priority = 100
	observer.spawner = spawner
	host.add_child(spawner)
	host.add_child(observer)
	batch.set_physics_process(true)
	for i in 8:
		await physics_frame
		await process_frame
	batch.set_physics_process(false)
	_expect(spawner.shot.first_frame >= 0 and observer.first_frame == spawner.shot.first_frame,
		"first physics clock %s/%s" % [observer.first_frame, spawner.shot.first_frame])
	batch.clear()
	spawner.queue_free()
	observer.queue_free()


func _ship_collision(host: Node2D, batch: Node, friendly: bool) -> void:
	var blocker := _cruiser(host)
	blocker.team_id = 0 if friendly else 1
	blocker.global_position = Vector2(80, 0)
	await physics_frame
	await process_frame
	var script = ScriptScene.instantiate()
	host.add_child(script)
	script.set_physics_process(false)
	script.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 320.0, CombatDamage.Type.EXPLOSIVE, 0.0, null, null)
	var handle: int = batch.spawn(_parameters(Vector2.ZERO, Vector2.RIGHT))
	_events.clear()
	script._physics_process(0.5)
	batch.step(0.5)
	if friendly:
		var state: Dictionary = batch.get_state(handle)
		_expect(not script._exploded and not state.is_empty() and _events.is_empty(), "friendly blocks without blast")
		if not state.is_empty():
			_expect(state.position == script.global_position, "friendly collision position")
		script.queue_free()
	else:
		_expect(script._exploded and batch.get_state(handle).is_empty() and _events.size() == 1, "enemy collision detonates")
		if not _events.is_empty():
			_expect(_events[0].position == script.global_position, "enemy collision position")
	blocker.queue_free()
	await process_frame

func _cruiser(host: Node2D) -> Ship:
	var packed := load("res://scene/entity/ship/battlecruiser_ship.tscn") as PackedScene
	var ship := packed.instantiate() as Ship
	host.add_child(ship)
	ship.set_physics_process(false)
	return ship
