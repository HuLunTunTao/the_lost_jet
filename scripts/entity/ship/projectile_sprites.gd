extends RefCounted

## 弹体 MultiMesh。数组弹走原生绘制缓冲，节点弹接在同一缓冲尾部。

const _Probe := preload("res://scripts/debug/perf_probe.gd")
const BULLET_FRAME0: Texture2D = preload("res://resource/img/blue_bullet_frame0.png")
## 贴图已裁到可见胶囊 15×9。偏移把胶囊中心放到旧 64×32 图在 (23, 0.5) 时的同一世界位置。
const SPRITE_OFFSET := Vector2(7, -0.5)
const SPRITE_SIZE := Vector2(15, 9)
const MAX_SPRITES := 2048
const MM_STRIDE := 12

var draw_last_error: String = ""
var draw_failure_count: int = 0
var _draw_quarantined: bool = false
var _mesh_inst: MultiMeshInstance2D
var _multimesh: MultiMesh
var _mm_buffer: PackedFloat32Array = PackedFloat32Array()


func attach(pool) -> void:
	_mesh_inst = MultiMeshInstance2D.new()
	_mesh_inst.name = "ProjectileSprites"
	_mesh_inst.texture = BULLET_FRAME0
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_2D
	_multimesh.use_colors = true
	var quad := QuadMesh.new()
	quad.size = SPRITE_SIZE
	_multimesh.mesh = quad
	_multimesh.instance_count = MAX_SPRITES
	_multimesh.visible_instance_count = 0
	_mesh_inst.multimesh = _multimesh
	pool.add_child(_mesh_inst)


func upload(pool, kinetic) -> void:
	if _multimesh == null:
		return
	if not kinetic.ensure(pool):
		return
	if _draw_quarantined or kinetic._simulation_quarantined or kinetic._simulation == null:
		_multimesh.visible_instance_count = 0
		return
	var xf: Transform2D = pool.global_transform.affine_inverse()
	var live: Array = pool._live
	var live_n: int = int(kinetic._array_live) + live.size()
	if live_n > MAX_SPRITES:
		_Probe.note_peak(&"projectile.sprite_cap", float(live_n))
	var n := mini(live_n, MAX_SPRITES)
	var written := 0
	var min_pos := Vector2(INF, INF)
	var max_pos := Vector2(-INF, -INF)
	var build_started := _Probe.begin()
	_mm_buffer = PackedFloat32Array()
	var draw_data: Dictionary = kinetic._simulation.call("build_draw", xf, MAX_SPRITES, SPRITE_OFFSET)
	_Probe.end(&"ProjectilePool.draw_build", build_started)
	if not bool(draw_data.get("ok", false)):
		_draw_quarantined = true
		draw_last_error = "%s: %s" % [draw_data.get("status", "output_failure"), draw_data.get("error", "unknown")]
		draw_failure_count += 1
		_multimesh.visible_instance_count = 0
		push_error("ProjectilePool: draw build failed: " + draw_last_error)
		return
	_mm_buffer = draw_data["buffer"]
	written = int(draw_data["written"])
	if written > 0:
		min_pos = draw_data["min"]
		max_pos = draw_data["max"]
	var remain := n - written
	for j in remain:
		var bullet = live[j]
		if not (bullet is Node2D):
			continue
		var node := bullet as Node2D
		var origin: Vector2 = xf * node.to_global(SPRITE_OFFSET)
		var basis: Vector2 = xf.basis_xform(Vector2.RIGHT.rotated(node.global_rotation))
		var t := Transform2D(basis, Vector2(-basis.y, basis.x), origin)
		_pack_mm(written, t, node.modulate)
		written += 1
		min_pos = min_pos.min(origin)
		max_pos = max_pos.max(origin)
	_sync_sprite_aabb(written, min_pos, max_pos)
	_multimesh.visible_instance_count = written
	var submit_started := _Probe.begin()
	if written > 0:
		_multimesh.buffer = _mm_buffer
	_Probe.end(&"ProjectilePool.draw_submit", submit_started)


func reset() -> void:
	_draw_quarantined = false
	draw_last_error = ""
	draw_failure_count = 0
	_mm_buffer = PackedFloat32Array()


func _sync_sprite_aabb(written: int, min_pos: Vector2, max_pos: Vector2) -> void:
	if written <= 0:
		_multimesh.custom_aabb = AABB(Vector3.ZERO, Vector3.ZERO)
		return
	var pad := SPRITE_SIZE.length() + 4.0
	min_pos -= Vector2(pad, pad)
	max_pos += Vector2(pad, pad)
	var size := Vector2(maxf(max_pos.x - min_pos.x, 1.0), maxf(max_pos.y - min_pos.y, 1.0))
	_multimesh.custom_aabb = AABB(Vector3(min_pos.x, min_pos.y, -1.0), Vector3(size.x, size.y, 2.0))


func _pack_mm(i: int, t: Transform2D, c: Color) -> void:
	var o := i * MM_STRIDE
	_mm_buffer[o] = t.x.x
	# MultiMesh 按矩阵行打包；Transform2D.x/y 是列，不能直接顺序展开。
	_mm_buffer[o + 1] = t.y.x
	_mm_buffer[o + 2] = 0.0
	_mm_buffer[o + 3] = t.origin.x
	_mm_buffer[o + 4] = t.x.y
	_mm_buffer[o + 5] = t.y.y
	_mm_buffer[o + 6] = 0.0
	_mm_buffer[o + 7] = t.origin.y
	_mm_buffer[o + 8] = c.r
	_mm_buffer[o + 9] = c.g
	_mm_buffer[o + 10] = c.b
	_mm_buffer[o + 11] = c.a
