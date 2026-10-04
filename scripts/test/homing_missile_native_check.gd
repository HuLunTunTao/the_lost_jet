extends "res://scripts/test/automated_check_tree.gd"

const ScriptScene := preload("res://scene/entity/ship/homing_missile.tscn")
var _failures: PackedStringArray = []

class CallbackTarget extends Combatant:
	var shot: Node
	func is_combat_dead() -> bool:
		if is_instance_valid(shot):
			shot.queue_free()
		return false

class RadiusTarget extends Ship:
	var shot: Node
	func _ready() -> void:
		pass
	func hull_radius() -> float:
		if is_instance_valid(shot):
			shot.queue_free()
		return 48.0

class ScriptSwapTarget extends Ship:
	var checks: int = 0
	func _ready() -> void:
		pass
	func is_combat_dead() -> bool:
		checks += 1
		if checks == 2:
			set_script(load("res://scripts/entity/combatant.gd"))
		return false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var native_scene := load("res://scene/entity/ship/native_homing_missile.tscn") as PackedScene
	if native_scene == null or not ClassDB.class_exists(&"HomingMissileBody"):
		push_error("native missile unavailable")
		finish_check(1)
		return
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var target := Combatant.new()
	host.add_child(target)
	target.global_position = Vector2(5000, 3700)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261004
	for i in 128:
		OS.set_environment("COMBAT_MISSILE_LOGIC_OPTIMIZED", "0" if i < 64 else "1")
		var script = ScriptScene.instantiate()
		var native = native_scene.instantiate()
		host.add_child(script)
		host.add_child(native)
		script.set_physics_process(false)
		native.set_physics_process(false)
		script.collision_mask = 0
		native.collision_mask = 0
		var origin := Vector2(rng.randf_range(-500, 500), rng.randf_range(-500, 500))
		var direction := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		var speed := rng.randf_range(10, 1000)
		script.setup(origin, direction, 0, 40, speed, CombatDamage.Type.EXPLOSIVE, 52, target, null)
		native.setup(origin, direction, 0, 40, speed, CombatDamage.Type.EXPLOSIVE, 52, target, null)
		if script.global_position != native.global_position or script.velocity != native.velocity or script.rotation != native.rotation or script.lifetime != native.lifetime:
			_failures.append("initial state %s" % i)
		for delta in [0.001, 1.0/60.0, 0.05, 0.1, 0.2, 0.5]:
			script._physics_process(delta)
			native.step(delta)
			if script.global_position != native.global_position or script.velocity != native.velocity or script.rotation != native.rotation or script.lifetime != native.lifetime:
				_failures.append("motion %s delta=%s script=%s/%s native=%s/%s" % [i, delta, script.global_position, script.velocity, native.global_position, native.velocity])
				break
		script.free()
		native.free()
	for distance in [51.99, 52.0, 52.01]:
		target.global_position = Vector2(distance, 0)
		var outcomes: Array = []
		for packed in [ScriptScene, native_scene]:
			var shot = packed.instantiate()
			host.add_child(shot)
			shot.set_physics_process(false)
			shot.collision_mask = 0
			shot.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 0, CombatDamage.Type.EXPLOSIVE, 52, target, null)
			if packed == ScriptScene:
				shot._physics_process(0.001)
			else:
				shot.step(0.001)
			outcomes.append(shot.is_queued_for_deletion())
			if not shot.is_queued_for_deletion():
				shot.free()
			await process_frame
		if outcomes[0] != outcomes[1] or bool(outcomes[1]) != (distance <= 52.0):
			_failures.append("fuse boundary %s %s" % [distance, outcomes])
	target.global_position = Vector2(5000, 3700)
	# 碰撞必须在引擎物理空间登记后比较；船体同队仍挡住但不引爆，保持旧契约。
	for kind in ["hostile", "ally", "obstacle"]:
		var collider: CharacterBody2D
		if kind == "obstacle":
			collider = CharacterBody2D.new()
			collider.collision_layer = 4
		else:
			collider = preload("res://scene/entity/ship/ship.tscn").instantiate()
			collider.team_id = 0 if kind == "ally" else 1
			collider.use_player_pilot = false
			collider.invincible = true
		collider.collision_mask = 0
		var shape := CollisionShape2D.new()
		shape.shape = CircleShape2D.new()
		shape.shape.radius = 20
		collider.add_child(shape)
		host.add_child(collider)
		collider.global_position = Vector2(80, 0)
		collider.set_process(false)
		collider.set_physics_process(false)
		await physics_frame
		await process_frame
		var outcomes: Array = []
		for packed in [ScriptScene, native_scene]:
			var shot = packed.instantiate()
			host.add_child(shot)
			shot.set_physics_process(false)
			shot.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 1000, CombatDamage.Type.EXPLOSIVE, 52, null, null)
			if packed == ScriptScene:
				shot._physics_process(0.1)
			else:
				shot.step(0.1)
			outcomes.append([shot.global_position, shot.velocity, shot.lifetime, shot.is_queued_for_deletion()])
			if not shot.is_queued_for_deletion():
				shot.free()
			await process_frame
		if outcomes[0] != outcomes[1] or bool(outcomes[1][3]) != (kind != "ally"):
			_failures.append("collision parity %s %s" % [kind, outcomes])
		collider.free()
		await physics_frame
	for callback_target in [CallbackTarget.new(), RadiusTarget.new()]:
		if callback_target is RadiusTarget:
			var rotation := Node2D.new()
			rotation.name = "RotationNode"
			var sprite := AnimatedSprite2D.new()
			sprite.name = "AnimatedSprite2D"
			rotation.add_child(sprite)
			callback_target.add_child(rotation)
		host.add_child(callback_target)
		callback_target.set_process(false)
		callback_target.set_physics_process(false)
		callback_target.global_position = Vector2(5000, 3700)
		var shot = native_scene.instantiate()
		host.add_child(shot)
		shot.set_physics_process(false)
		shot.collision_mask = 0
		shot.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 320, CombatDamage.Type.EXPLOSIVE, 52, callback_target, null)
		callback_target.shot = shot
		shot.step(0.01)
		if not shot.is_queued_for_deletion():
			_failures.append("callback did not retire missile")
			shot.free()
		callback_target.free()
	# 第二次存活回调换脚本，类型缓存不能沿用旧Ship分类调用hull_radius。
	var swapped: Array = []
	for packed in [ScriptScene, native_scene]:
		var swap_target = preload("res://scene/entity/ship/ship.tscn").instantiate()
		swap_target.set_script(ScriptSwapTarget)
		host.add_child(swap_target)
		swap_target.set_process(false)
		swap_target.set_physics_process(false)
		swap_target.global_position = Vector2(51.5, 0)
		var shot = packed.instantiate()
		host.add_child(shot)
		shot.set_physics_process(false)
		shot.collision_mask = 0
		shot.setup(Vector2.ZERO, Vector2.RIGHT, 0, 0, 0, CombatDamage.Type.EXPLOSIVE, 52, swap_target, null)
		if packed == ScriptScene:
			shot._physics_process(0.001)
		else:
			shot.step(0.001)
		swapped.append(shot.is_queued_for_deletion())
		if not shot.is_queued_for_deletion():
			shot.free()
		swap_target.free()
		await process_frame
	if swapped != [true, true]:
		_failures.append("callback script change %s" % [swapped])
	# ObjectID 不保活，真实释放后保持直飞并清掉目标，不重选敌人。
	var missile = native_scene.instantiate()
	host.add_child(missile)
	missile.set_physics_process(false)
	missile.collision_mask = 0
	missile.setup(Vector2.ZERO, Vector2.RIGHT, 0, 40, 320, CombatDamage.Type.EXPLOSIVE, 52, target, null)
	target.free()
	missile.step(0.01)
	if missile.target != null or missile.velocity != Vector2(320, 0):
		_failures.append("released target must continue straight")
	var before: Vector2 = missile.global_position
	var life: float = missile.lifetime
	missile.step(NAN)
	missile.step(-1)
	if missile.global_position != before or missile.lifetime != life:
		_failures.append("invalid delta mutated state")
	missile.lifetime = 0.001
	missile.step(0.01)
	if not missile.is_queued_for_deletion() or not missile.get_exploded():
		_failures.append("expiry did not detonate")
	host.queue_free()
	current_scene = null
	if _failures.is_empty():
		print("homing_missile_native_check: OK 128x6 exact motion, freed target, invalid delta, expiry")
	else:
		for failure in _failures:
			push_error(failure)
	finish_check(0 if _failures.is_empty() else 1)
