extends "res://scripts/test/automated_check_tree.gd"

## 原脚本与原生输出差分：数值、容量、混合节点弹、AABB 与输入拒绝。
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
var _failures: PackedStringArray = []
var _max_error: float = 0.0


func _initialize() -> void:
	if not ClassDB.class_exists(&"ProjectileDrawBuilder"):
		push_error("projectile_draw_check: native extension missing")
		finish_check(1)
		return
	_run.call_deferred()


func _run() -> void:
	var pool := _Pool.new()
	root.add_child(pool)
	var builder: RefCounted = ClassDB.instantiate(&"ProjectileDrawBuilder")
	var rng := RandomNumberGenerator.new()
	rng.seed = 84107
	for count in [0, 1, 64, 2048, 4096]:
		pool._pos.resize(count)
		pool._vel.resize(count)
		pool._color.resize(count)
		for i in count:
			pool._pos[i] = Vector2(rng.randf_range(-10000, 10000), rng.randf_range(-10000, 10000))
			pool._vel[i] = Vector2(rng.randf_range(-600, 600), rng.randf_range(-600, 600))
			pool._color[i] = Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		if count > 0:
			pool._vel[0] = Vector2.ZERO
		if count > 3:
			pool._vel[1] = Vector2(0, 0.0099)
			pool._vel[2] = Vector2(0, 0.0101)
			pool._vel[3] = Vector2.LEFT * 600
		for xf in [Transform2D.IDENTITY, Transform2D(0.7, Vector2(1500, -900)),
			Transform2D(Vector2(0.5, 0.25), Vector2(-0.2, 1.7), Vector2(-2400, 1400)),
			Transform2D(Vector2(-1.0, 0.0), Vector2(0.0, 2.0), Vector2(10, 20))]:
			var expected := pool.build_script_draw_data(count, xf, maxi(count, 8))
			var actual: Dictionary = builder.call("build", pool._pos, pool._vel, pool._color, count, xf, maxi(count, 8), pool.SPRITE_OFFSET)
			var origin_scale := PackedVector2Array()
			origin_scale.resize(count)
			for i in count:
				# 三角函数末位差异会使位置加偏移跨过 float32 舍入边界；坐标相消不能只看最终值。
				var magnitude := pool._pos[i].abs() + Vector2.ONE * pool.SPRITE_OFFSET.length()
				origin_scale[i] = Vector2(absf(xf.x.x) * magnitude.x + absf(xf.y.x) * magnitude.y + absf(xf.origin.x),
					absf(xf.x.y) * magnitude.x + absf(xf.y.y) * magnitude.y + absf(xf.origin.y))
			_compare(expected, actual, count, origin_scale)
	# 容器增长后旧输出必须仍然保持独立，不得留下悬空借用。
	var saved: Dictionary = builder.call("build", pool._pos, pool._vel, pool._color, 1, Transform2D.IDENTITY, 8, pool.SPRITE_OFFSET)
	var before: PackedFloat32Array = (saved["buffer"] as PackedFloat32Array).duplicate()
	builder.call("build", pool._pos, pool._vel, pool._color, 4096, Transform2D.IDENTITY, 4096, pool.SPRITE_OFFSET)
	if saved["buffer"] != before:
		_failures.append("previous result changed after resize")
	for bad in [[-1, 8], [9, 8], [5000, 5000], [0, -1], [0, 9223372036854775807]]:
		var result: Dictionary = builder.call("build", pool._pos, pool._vel, pool._color, bad[0], Transform2D.IDENTITY, bad[1], pool.SPRITE_OFFSET)
		if bool(result.get("ok", false)):
			_failures.append("invalid count/capacity accepted %s" % [bad])
	pool._pos[0] = Vector2.INF
	var invalid: Dictionary = builder.call("build", pool._pos, pool._vel, pool._color, 1, Transform2D.IDENTITY, 8, pool.SPRITE_OFFSET)
	if bool(invalid.get("ok", false)):
		_failures.append("non-finite position accepted")
	pool.free()
	_check_mixed_pool()
	print("projectile_draw_check max_abs_error=%s" % _max_error)
	if _failures.is_empty():
		print("projectile_draw_check: OK")
		finish_check(0)
	else:
		for failure in _failures:
			push_error(failure)
		finish_check(1)


func _compare(expected: Dictionary, actual: Dictionary, count: int, origin_scale: PackedVector2Array = PackedVector2Array()) -> void:
	if not bool(actual.get("ok", false)) or actual.get("written") != count:
		_failures.append("build failed count=%s %s" % [count, actual])
		return
	var a: PackedFloat32Array = expected["buffer"]
	var b: PackedFloat32Array = actual["buffer"]
	if a.size() != b.size():
		_failures.append("buffer length mismatch")
		return
	for i in count * 12:
		var error := absf(a[i] - b[i])
		_max_error = maxf(_max_error, error)
		# 矩阵/颜色保持严格绝对误差；坐标按变换各项的幅度限制 float32 前向误差。
		var tolerance := 0.000002
		if i % 12 in [3, 7]:
			var scale := absf(a[i])
			if origin_scale.size() == count:
				var axis_scale := origin_scale[i / 12].x if i % 12 == 3 else origin_scale[i / 12].y
				scale = maxf(scale, axis_scale)
			tolerance += scale * 0.0000003
		if error > tolerance:
			_failures.append("buffer mismatch at %s: %s vs %s tolerance=%s" % [i, a[i], b[i], tolerance])
			return
	for key in ["min", "max"]:
		var left: Vector2 = expected[key]
		var right: Vector2 = actual[key]
		if left.distance_to(right) > 0.005:
			_failures.append("bounds mismatch %s" % key)


func _check_mixed_pool() -> void:
	var reference := _Pool.new()
	var native := _Pool.new()
	root.add_child(reference)
	root.add_child(native)
	reference.configure_draw_backend("script")
	if not native.configure_draw_backend("native"):
		_failures.append("native pool unavailable")
	reference.configure_simulation_backend("script")
	native.configure_simulation_backend("native")
	for pool in [reference, native]:
		pool.transform = Transform2D(0.4, Vector2(1300, -800))
		pool.spawn_kinetic(Vector2(1800, -400), Vector2.DOWN, 0, 30, Color.RED, 600, 1, null)
		var node := Node2D.new()
		pool.add_child(node)
		node.global_position = Vector2(1600, -500)
		node.global_rotation = 1.2
		node.modulate = Color(0.3, 0.5, 0.7, 0.4)
		pool._live.append(node)
		pool._upload_sprites()
	_compare({"buffer": reference._mm_buffer, "min": Vector2.ZERO, "max": Vector2.ZERO},
		{"ok": true, "buffer": native._mm_buffer, "written": 2, "min": Vector2.ZERO, "max": Vector2.ZERO}, 2)
	if reference._multimesh.custom_aabb != native._multimesh.custom_aabb:
		_failures.append("mixed pool AABB differs")
	for pool in [reference, native]:
		pool.clear_kinetic()
		pool._live.clear()
		pool._upload_sprites()
		if pool._multimesh.visible_instance_count != 0 or pool._multimesh.custom_aabb.size != Vector3.ZERO:
			_failures.append("empty pool keeps draw count/bounds")
		pool.free()
