extends "res://scripts/test/automated_check_tree.gd"

var _errors: PackedStringArray = []
var _events: Array[Dictionary] = []

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, label: String) -> void:
	if not ok:
		_errors.append(label)

func _parameters(position: Vector2, owner: Node = null) -> Dictionary:
	return {"position": position, "velocity": Vector2(1000, 0), "speed": 1000.0, "rotation": 0.0,
		"team": 0, "damage": 0, "damage_type": CombatDamage.Type.EXPLOSIVE, "radius": 52.0,
		"target": null, "owner": owner, "life": 3.5, "turn": 5.5, "padding": 28.0}

func _body(position: Vector2, shape: Shape2D) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	var collider := CollisionShape2D.new()
	collider.shape = shape
	body.add_child(collider)
	current_scene.add_child(body)
	body.global_position = position
	return body

func _run() -> void:
	OS.set_environment("COMBAT_MISSILE_MOTION", "circle_ccd")
	OS.set_environment("COMBAT_MISSILE_CCD_TRUST_NODE_WORLD", "1")
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var batch = ClassDB.instantiate(&"MissileSimulation")
	host.add_child(batch)
	batch._ccd_node_added(null)
	batch._ccd_node_removed(null)
	batch.set_physics_process(false)
	batch.set_process(false)
	batch.detonated.connect(func(event: Dictionary) -> void: _events.append(event))
	var circle := CircleShape2D.new()
	circle.radius = 48.0
	var far := _body(Vector2(500, 0), circle)
	var near := _body(Vector2(200, 0), circle)
	await physics_frame
	batch.spawn(_parameters(Vector2.ZERO))
	batch.step(1.0)
	_expect(_events.size() == 1 and absf(_events[0].position.x - 147.92) < 0.001, "earliest circle / high-speed sweep")
	_expect(batch.get_motion_stats(false).native_motion_steps == 1, "native path used")
	_events.clear()
	batch.clear()
	batch.spawn(_parameters(Vector2.ZERO, near))
	batch.step(1.0)
	_expect(_events.size() == 1 and absf(_events[0].position.x - 447.92) < 0.001, "owner excluded")
	_events.clear()
	batch.clear()
	# 待删除owner仍在物理空间，但不再有引擎碰撞例外；CCD须使用同一排除资格。
	near.queue_free()
	batch.spawn(_parameters(Vector2.ZERO, near))
	batch.step(1.0)
	_expect(_events.size() == 1 and absf(_events[0].position.x - 147.92) < 0.001, "queued owner matches engine exception eligibility")
	_events.clear()
	batch.clear()
	near.free()
	far.free()
	var friendly = preload("res://scene/entity/ship/battlecruiser_ship.tscn").instantiate()
	host.add_child(friendly)
	friendly.set_physics_process(false)
	friendly.team_id = 0
	friendly.global_position = Vector2(200, 0)
	await physics_frame
	var handle: int = batch.spawn(_parameters(Vector2.ZERO))
	batch.step(1.0)
	var state: Dictionary = batch.get_state(handle)
	_expect(not state.is_empty() and _events.is_empty() and absf(state.position.x - 147.92) < 0.001, "friendly blocks without exploding")
	batch.clear()
	batch.spawn(_parameters(Vector2(190, 0)))
	batch.step(0.01)
	_expect(batch.get_motion_stats(false).overlap_fallback > 0, "initial overlap uses engine recovery")
	batch.clear()
	friendly.free()
	var wall_shape := RectangleShape2D.new()
	wall_shape.size = Vector2(10, 100)
	var wall := _body(Vector2(100, 0), wall_shape)
	var enemy := _body(Vector2(200, 0), circle)
	await physics_frame
	_events.clear()
	batch.spawn(_parameters(Vector2.ZERO))
	batch.step(1.0)
	_expect(_events.size() == 1 and _events[0].position.x < 100, "nearer rectangle falls back whole motion")
	_expect(batch.get_motion_stats(false).complex_fallback > 0, "complex fallback counted")
	batch.clear()
	wall.free()
	enemy.free()
	# 第一发引爆回调移动第二个体：后续弹不得使用旧快照。
	var moved := _body(Vector2(500, 0), circle)
	var first := _body(Vector2(200, 0), circle)
	await physics_frame
	_events.clear()
	var move_callback := func(_event: Dictionary) -> void:
		moved.global_position = Vector2(100, 200)
		moved.force_update_transform()
	batch.detonated.connect(move_callback, CONNECT_ONE_SHOT)
	batch.spawn(_parameters(Vector2.ZERO))
	batch.spawn(_parameters(Vector2(0, 200)))
	batch.step(1.0)
	_expect(_events.size() == 2 and absf(_events[1].position.x - 47.92) < 0.001, "callback refreshes collider transform")
	batch.clear()
	moved.free()
	first.free()
	# 通过Server直接追加、不属于Node owner的形状，必须明确拒绝原生世界。
	var unknown := _body(Vector2(500, 0), circle)
	var extra := PhysicsServer2D.circle_shape_create()
	PhysicsServer2D.shape_set_data(extra, 48.0)
	PhysicsServer2D.body_add_shape(unknown.get_rid(), extra)
	await physics_frame
	batch.get_motion_stats(true)
	batch.spawn(_parameters(Vector2.ZERO))
	batch.step(1.0)
	_expect(batch.get_motion_stats(false).engine_motion_steps == 1, "unaccounted server shape fallback")
	batch.clear()
	unknown.free()
	PhysicsServer2D.free_rid(extra)
	if _errors.is_empty():
		print("missile_circle_ccd_check: OK sweep/owner/friendly/overlap/complex/callback/unknown")
		finish_check(0)
	else:
		for error in _errors:
			push_error(error)
		finish_check(1)
