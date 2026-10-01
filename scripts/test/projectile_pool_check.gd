extends SceneTree

## Headless：弹体池 acquire/release 复用节点；动能数组可增长、无同时存活上限。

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
	if pool.get("MAX_LIVE") != null:
		failures.append("ProjectilePool should not cap MAX_LIVE")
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
	if second != first:
		failures.append("release then acquire should reuse the same bullet")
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
	if int(pool.live_count()) != before + 300:
		failures.append("spawn_kinetic should grow live_count, got %s" % pool.live_count())
	var start: Vector2 = pool.kinetic_position(0)
	pool.tick(0.1)
	var moved: Vector2 = pool.kinetic_position(0)
	if start.distance_to(moved) < 40.0:
		failures.append("kinetic bullet should travel over time, start=%s now=%s" % [start, moved])
	# MultiMesh 节点在 _ready 里创建；SceneTree._initialize 当帧还没 flush ready。
	_check_batch_mesh.call_deferred(pool, failures)


func _check_batch_mesh(pool, failures: PackedStringArray) -> void:
	var sprites = pool.get_node_or_null("ProjectileSprites")
	if sprites == null or not (sprites is MultiMeshInstance2D):
		failures.append("pool should expose ProjectileSprites MultiMeshInstance2D")
		_finish(failures)
		return
	var mm_inst := sprites as MultiMeshInstance2D
	if mm_inst.texture is AtlasTexture:
		failures.append("MultiMesh texture must be the cropped frame PNG, not AtlasTexture")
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
	failures.append_array(_check_mm_buffer_layout(mm))
	_finish(failures)


func _check_mm_buffer_layout(mm: MultiMesh) -> PackedStringArray:
	var failures: PackedStringArray = []
	if mm == null:
		failures.append("missing MultiMesh for buffer layout check")
		return failures
	var t := Transform2D(Vector2(2.0, 0.25), Vector2(-0.5, 1.5), Vector2(11.0, -7.0))
	var c := Color(0.2, 0.4, 0.6, 0.8)
	mm.set_instance_transform_2d(0, t)
	mm.set_instance_color(0, c)
	var stride := 12
	var native: PackedFloat32Array = mm.buffer
	if native.is_empty():
		print("projectile_pool_check: MultiMesh.buffer empty on this renderer; skip readback")
		return failures
	print("projectile_pool_check native_buffer_size=%s first12=%s" % [native.size(), native.slice(0, mini(12, native.size()))])
	if native.size() != mm.instance_count * stride:
		failures.append("native buffer size %s expected %s" % [native.size(), mm.instance_count * stride])
		return failures
	var packed := native.duplicate()
	_pack_mm_instance(packed, 0, t, c)
	mm.buffer = packed
	mm.visible_instance_count = 1
	var got := mm.get_instance_transform_2d(0)
	var got_c := mm.get_instance_color(0)
	if got.origin.distance_to(t.origin) > 0.01:
		failures.append("multimesh buffer origin %s expected %s" % [got.origin, t.origin])
	if got.x.distance_to(t.x) > 0.01 or got.y.distance_to(t.y) > 0.01:
		failures.append("multimesh buffer axes mismatch got x=%s y=%s" % [got.x, got.y])
	if absf(got_c.r - c.r) > 0.01 or absf(got_c.a - c.a) > 0.01:
		failures.append("multimesh buffer color %s expected %s" % [got_c, c])
	return failures


func _pack_mm_instance(buf: PackedFloat32Array, i: int, t: Transform2D, c: Color) -> void:
	var o := i * 12
	buf[o] = t.x.x
	buf[o + 1] = t.y.x
	buf[o + 2] = 0.0
	buf[o + 3] = t.origin.x
	buf[o + 4] = t.x.y
	buf[o + 5] = t.y.y
	buf[o + 6] = 0.0
	buf[o + 7] = t.origin.y
	buf[o + 8] = c.r
	buf[o + 9] = c.g
	buf[o + 10] = c.b
	buf[o + 11] = c.a


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("projectile_pool_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("projectile_pool_check: " + line)
		quit(1)
