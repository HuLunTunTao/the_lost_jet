extends "res://scripts/test/automated_check_tree.gd"

const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
var _failures: PackedStringArray = []

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, label: String) -> void:
	if not ok:
		_failures.append(label)

func _run() -> void:
	_check_building_geometry()
	_check_cancel(false)
	_check_cancel(true)
	var reference := _Pool.new()
	var native := _Pool.new()
	root.add_child(reference)
	root.add_child(native)
	_expect(reference.configure_simulation_backend("script"), "script config")
	_expect(native.configure_simulation_backend("native"), "native config")
	for pool in [reference, native]:
		for empty_frame in 16:
			pool.tick(0.01)
		_expect(pool._static_refresh_age == 0, "empty pool must not advance obstacle refresh clock")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261004
	for i in 256:
		var pos := Vector2(rng.randf_range(-2000, 2000), rng.randf_range(-2000, 2000))
		var dir := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if i == 0:
			dir = Vector2.ZERO
		var speed := rng.randi_range(320, 900)
		for pool in [reference, native]:
			pool.spawn_kinetic(pos, dir, 0, i, Color.WHITE, speed, 1, null)
			pool.set_kinetic_lifetime(i, 0.01 if i % 7 == 0 else 5.0)
	for delta in [0.016, 0.031, 0.002, 0.1, 0.5, 0.25]:
		reference.tick(delta)
		native.tick(delta)
		_expect(reference.kinetic_count() == native.kinetic_count(), "count parity")
		for i in reference.kinetic_count():
			var expected := reference.kinetic_state(i)
			var actual := native.kinetic_state(i)
			if expected != actual and _failures.size() < 3:
				print("parity delta=%s index=%s expected=%s actual=%s" % [delta, i, expected, actual])
			_expect(expected == actual, "exact movement/life/swap parity %s" % i)
	var simulation: RefCounted = native._simulation
	var failure_roster := FailedRoster.new()
	var untouched := native.kinetic_state(0)
	_expect(not simulation.call("tick", 0.01, failure_roster, [], null, native), "index failure rejected")
	_expect(not failure_roster.fallback_called, "failed index must not script retry")
	_expect(native.kinetic_position(0) == untouched["position"], "failed index moved projectile")
	var before := native.kinetic_count()
	_expect(not simulation.call("spawn", {}), "reject missing spawn fields")
	_expect(not simulation.call("tick", NAN, null, [], null, native), "reject invalid delta")
	_expect(native.kinetic_count() == before, "rejected input changed storage")
	_expect(not simulation.call("set_lifetime", -1, 1.0), "reject invalid lifetime index")
	_expect(simulation.call("inspect", -1).is_empty(), "invalid inspection")
	for bad in [-1, 9223372036854775807]:
		_expect(not simulation.call("build_draw", Transform2D.IDENTITY, bad, Vector2.ZERO).get("ok", false), "reject draw capacity")
	var saved: Dictionary = simulation.call("build_draw", Transform2D.IDENTITY, 4096, Vector2.ZERO)
	var copy: PackedFloat32Array = saved["buffer"].duplicate()
	simulation.call("build_draw", Transform2D.IDENTITY, 8, Vector2(7, -0.5))
	_expect(saved["buffer"] == copy, "old draw output retained")
	native.clear_kinetic()
	_expect(native.kinetic_count() == 0, "native clear")
	simulation = null
	reference.free()
	native.free()
	if _failures.is_empty():
		print("projectile_simulation_check: OK")
		finish_check(0)
	else:
		for label in _failures:
			push_error(label)
		finish_check(1)


class GeometryGround extends Node2D:
	var combat_roster := CombatRoster.new()
	var projectile_pool

func _check_building_geometry() -> void:
	var ground := GeometryGround.new()
	root.add_child(ground)
	ground.combat_roster.candidate_backend = "native"
	var target := Building.new()
	target.team_id = 1
	target.invincible = true
	var collider := CollisionShape2D.new()
	collider.shape = CircleShape2D.new()
	target.add_child(collider)
	ground.add_child(target)
	target.position = Vector2(70, 0)
	ground.combat_roster.register(target)
	var reference := _Pool.new()
	var native := _Pool.new()
	ground.add_child(reference)
	ground.add_child(native)
	reference.configure_simulation_backend("script")
	native.configure_simulation_backend("native")
	var circle := CircleShape2D.new()
	circle.radius = 12.0
	var rect := RectangleShape2D.new()
	rect.size = Vector2(20, 30)
	var capsule := CapsuleShape2D.new()
	capsule.radius = 12.0
	capsule.height = 60.0
	for shape in [circle, rect, capsule]:
		collider.shape = shape
		for xf in [Transform2D.IDENTITY, Transform2D(0.75, Vector2.ZERO), Transform2D(Vector2(-1, 0), Vector2(0, 1.5), Vector2.ZERO)]:
			collider.transform = xf
			for y in range(-80, 81, 2):
				for pool in [reference, native]:
					pool.clear_kinetic()
					pool.spawn_kinetic(Vector2(0, y), Vector2.RIGHT, 0, 1, Color.WHITE, 600, 1, null)
					pool.tick(0.15)
				_expect(reference.kinetic_count() == native.kinetic_count(), "building geometry parity")
				if reference.kinetic_count() > 0:
					_expect(reference.kinetic_state(0) == native.kinetic_state(0), "building miss position parity")
	ground.free()


class FailedRoster extends RefCounted:
	var fallback_called: bool = false
	func prepare_projectile_query(_from: Vector2, _radius: float) -> Variant:
		return -1
	func collect_near(_from: Vector2, _radius: float, _out: Array) -> void:
		fallback_called = true


class StopTarget extends Combatant:
	var simulation: RefCounted
	var bridge: Node
	var armed: bool = false
	var reenter: bool = false
	var hits: int = 0
	func _ready() -> void:
		super._ready()
		add_to_group("station_turret")
		collision_layer = 0
	func is_combat_dead() -> bool:
		if armed:
			armed = false
			if reenter:
				simulation.call("tick", 0.01, null, [], null, bridge)
			else:
				simulation.call("clear")
		return false
	func hit(_damage, _type: CombatDamage.Type = CombatDamage.Type.UNTYPED) -> void:
		hits += 1

func _check_cancel(reenter: bool) -> void:
	var ground := GeometryGround.new()
	root.add_child(ground)
	ground.combat_roster.candidate_backend = "native"
	ground.projectile_pool = _Pool.new()
	ground.add_child(ground.projectile_pool)
	ground.projectile_pool.configure_simulation_backend("native")
	var simulation: RefCounted = ground.projectile_pool._simulation
	var target := StopTarget.new()
	target.simulation = simulation
	target.bridge = ground.projectile_pool
	target.reenter = reenter
	target.team_id = 1
	ground.add_child(target)
	target.position = Vector2(40, 0)
	ground.combat_roster.register(target)
	ground.projectile_pool.spawn_kinetic(Vector2.ZERO, Vector2.RIGHT, 0, 1, Color.WHITE, 600, 1, null)
	target.armed = true
	_expect(not simulation.call("tick", 0.1, ground.combat_roster, [], null, ground.projectile_pool), "cancel/reentry must fail")
	_expect(target.hits == 0, "cancelled simulation committed damage")
	_expect(simulation.call("count") == (1 if reenter else 0), "cancel/reentry storage state")
	target.simulation = null
	simulation = null
	ground.free()
