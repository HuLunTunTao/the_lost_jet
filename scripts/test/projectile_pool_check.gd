extends SceneTree

## Headless：弹体池 acquire/release 复用节点；动能数组可增长、无同时存活上限。

const _Assert := preload("res://scripts/test/check_assert.gd")

const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
const BULLET_SCENE := preload("res://scene/entity/plane/component/bullet.tscn")


func _initialize() -> void:
	var failures: PackedStringArray = []
	if _Pool == null:
		failures.append("missing projectile_pool.gd")
		_finish(failures)
		return
	var pool = _Pool.new()
	pool.name = "ProjectilePool"
	root.add_child(pool)
	_Assert.keep(not (pool.get("MAX_LIVE") != null), "ProjectilePool should not cap MAX_LIVE", failures)
	if not pool.has_method("acquire") or not pool.has_method("release"):
		failures.append("pool missing acquire/release")
		_finish(failures)
		return
	if not pool.has_method("spawn_kinetic"):
		failures.append("pool missing spawn_kinetic")
		_finish(failures)
		return
	var first = pool.acquire(BULLET_SCENE)
	if first == null:
		failures.append("acquire should return a bullet")
		_finish(failures)
		return
	root.add_child(first)
	pool.release(first)
	var second = pool.acquire(BULLET_SCENE)
	_Assert.keep(not (second != first), "release then acquire should reuse the same bullet", failures)
	var extras: Array = []
	for _i in 300:
		var bullet = pool.acquire(BULLET_SCENE)
		if bullet == null:
			failures.append("acquire should grow past former 256 cap")
			break
		extras.append(bullet)
	for bullet in extras:
		pool.release(bullet)
	if second:
		pool.release(second)

	var before := int(pool.live_count())
	for _j in 300:
		pool.spawn_kinetic(Vector2.ZERO, Vector2.RIGHT, 0, 30, Color.WHITE, 600, 1, null)
	_Assert.keep(not (int(pool.live_count()) != before + 300), "spawn_kinetic should grow live_count, got %s" % pool.live_count(), failures)
	var start: Vector2 = pool.kinetic_position(0)
	pool.tick(0.1)
	var moved: Vector2 = pool.kinetic_position(0)
	_Assert.keep(not (start.distance_to(moved) < 40.0), "kinetic bullet should travel over time, start=%s now=%s" % [start, moved], failures)
	# MultiMesh 节点在 _ready 里创建；SceneTree._initialize 当帧还没 flush ready。
	_check_batch_mesh.call_deferred(pool, failures)


func _check_batch_mesh(pool, failures: PackedStringArray) -> void:
	var sprites = pool.get_node_or_null("ProjectileSprites")
	if sprites == null or not (sprites is MultiMeshInstance2D):
		failures.append("pool should expose ProjectileSprites MultiMeshInstance2D")
		_finish(failures)
		return
	var mm_inst := sprites as MultiMeshInstance2D
	_Assert.keep(not (mm_inst.texture is AtlasTexture), "MultiMesh texture must be the cropped frame PNG, not AtlasTexture", failures)
	var tex := mm_inst.texture
	if tex == null or tex.get_width() != 15 or tex.get_height() != 9:
		failures.append("MultiMesh texture must be 15x9 frame0, got %sx%s" % [
			tex.get_width() if tex else 0,
			tex.get_height() if tex else 0,
		])
	var mm: MultiMesh = mm_inst.multimesh
	if mm == null or mm.mesh == null:
		failures.append("ProjectileSprites missing mesh")
		_finish(failures)
		return
	if not (mm.mesh is QuadMesh):
		failures.append("ProjectileSprites mesh must be QuadMesh, got %s" % mm.mesh.get_class())
	elif (mm.mesh as QuadMesh).size != Vector2(15, 9):
		failures.append("QuadMesh size must be 15x9, got %s" % (mm.mesh as QuadMesh).size)
	failures.append_array(_check_native_draw_buffer(pool, mm))
	_finish(failures)


## 绘制缓冲由原生模拟生成。整缓冲赋值后 get_instance_* 不会读回同一组数。
func _check_native_draw_buffer(pool, mm: MultiMesh) -> PackedStringArray:
	var failures: PackedStringArray = []
	var native: PackedFloat32Array = mm.buffer
	if native.is_empty():
		failures.append("native draw buffer empty")
		return failures
	if native.size() != mm.instance_count * 12:
		failures.append("native buffer size %s expected %s" % [native.size(), mm.instance_count * 12])
		return failures
	_Assert.keep(mm.visible_instance_count == pool.kinetic_count(),
		"visible instances %s != kinetic %s" % [mm.visible_instance_count, pool.kinetic_count()], failures)
	var info: Dictionary = pool._simulation.call("inspect", 0)
	var pos: Vector2 = info.get("position", Vector2.INF)
	var vel: Vector2 = info.get("velocity", Vector2.ZERO)
	var expected := _native_instance(pos, vel, Color.WHITE)
	for i in 12:
		var tol := 0.02 if i == 3 or i == 7 else 0.001
		if absf(native[i] - expected[i]) > tol:
			failures.append("native buffer[%s]=%s expected %s from %s vel %s" % [i, native[i], expected[i], pos, vel])
			break
	return failures


func _native_instance(position: Vector2, velocity: Vector2, color: Color) -> PackedFloat32Array:
	var offset := Vector2(7.0, -0.5)
	var angle := 0.0 if velocity.length_squared() <= 0.0001 else velocity.angle()
	var basis := Vector2.RIGHT.rotated(angle)
	var origin := position + offset.rotated(angle)
	return PackedFloat32Array([
		basis.x, -basis.y, 0.0, origin.x,
		basis.y, basis.x, 0.0, origin.y,
		color.r, color.g, color.b, color.a,
	])


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("projectile_pool_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("projectile_pool_check: " + line)
		quit(1)
