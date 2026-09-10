class_name LaserVfxBatch
extends Node2D

## 把所有激光的线与粒子合成一次 Canvas 提交。伤害仍由各 LaserBeam2D 射线结算。
## 无 Ground 的场景不创建本节点，光束走原来的 Line2D / GPUParticles。

const GROUND_GROUP := &"ground"
const GROUP := &"laser_vfx_batch"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const PARTICLE_TEX: Texture2D = preload("res://scene/vfx/laser_beam/glowing_circle.png")
const CAST_COUNT := 8
const MAX_PARTICLES := 1024

var _beams: Dictionary = {}
var _mesh_inst: MultiMeshInstance2D
var _multimesh: MultiMesh
var _particle_age: PackedFloat32Array = PackedFloat32Array()
var _particle_life: PackedFloat32Array = PackedFloat32Array()
var _particle_pos: PackedVector2Array = PackedVector2Array()
var _particle_vel: PackedVector2Array = PackedVector2Array()
var _particle_scale: PackedFloat32Array = PackedFloat32Array()
var _particle_color: PackedColorArray = PackedColorArray()
var _particle_count: int = 0
var _rng := RandomNumberGenerator.new()
var _mm_buffer: PackedFloat32Array = PackedFloat32Array()
const MM_STRIDE := 12


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 20
	_rng.randomize()
	_mesh_inst = MultiMeshInstance2D.new()
	_mesh_inst.name = "LaserParticles"
	_mesh_inst.texture = PARTICLE_TEX
	_multimesh = _make_multimesh(MAX_PARTICLES, PARTICLE_TEX.get_size() if PARTICLE_TEX else Vector2(32, 32))
	_mesh_inst.multimesh = _multimesh
	_mesh_inst.modulate = Color(1.5, 1.5, 1.5, 1.0)
	add_child(_mesh_inst)
	_particle_age.resize(MAX_PARTICLES)
	_particle_life.resize(MAX_PARTICLES)
	_particle_pos.resize(MAX_PARTICLES)
	_particle_vel.resize(MAX_PARTICLES)
	_particle_scale.resize(MAX_PARTICLES)
	_particle_color.resize(MAX_PARTICLES)
	set_process(false)


func _make_multimesh(count: int, quad_size: Vector2) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = quad_size
	mm.mesh = quad
	mm.instance_count = count
	mm.visible_instance_count = 0
	return mm


func beam_count() -> int:
	return _beams.size()


func sync_beam(
		beam_id: int,
		origin: Vector2,
		tip: Vector2,
		width: float,
		color: Color,
		hit: bool,
		hit_normal: Vector2,
		active: bool
	) -> void:
	if not active:
		_beams.erase(beam_id)
		queue_redraw()
		if _beams.is_empty() and _particle_count == 0:
			set_process(false)
			_multimesh.visible_instance_count = 0
		return
	set_process(true)
	var b: Dictionary = _beams.get(beam_id, {})
	var just := b.is_empty()
	var acc := float(b.get("hit_acc", 0.0))
	if hit:
		acc += 16.0 * (1.0 / 60.0) / 0.3
		while acc >= 1.0:
			acc -= 1.0
			_burst_hit_one(tip, hit_normal, color)
	b["origin"] = origin
	b["tip"] = tip
	b["width"] = width
	b["color"] = color
	b["hit"] = hit
	b["hit_n"] = hit_normal
	b["hit_acc"] = acc
	_beams[beam_id] = b
	if just:
		_burst_muzzle(origin, tip, color)


func _process(delta: float) -> void:
	var started := _Probe.begin()
	_integrate_particles(delta)
	_upload()
	if _beams.is_empty() and _particle_count == 0:
		set_process(false)
	_Probe.end(&"LaserVfxBatch.update", started)


func _upload() -> void:
	if _particle_count == 0:
		if _multimesh:
			_multimesh.visible_instance_count = 0
			_multimesh.custom_aabb = AABB(Vector3.ZERO, Vector3.ZERO)
		queue_redraw()
		return
	_ensure_mm_buffer()
	var xf := global_transform.affine_inverse()
	var i := mini(_particle_count, MAX_PARTICLES)
	var min_local := Vector2(INF, INF)
	var max_local := Vector2(-INF, -INF)
	for p_i in i:
		var local := xf * _particle_pos[p_i]
		_pack_mm(p_i, local, _particle_scale[p_i], _particle_color[p_i])
		min_local = min_local.min(local)
		max_local = max_local.max(local)
	_sync_particle_aabb(i, min_local, max_local)
	_multimesh.visible_instance_count = i
	_multimesh.buffer = _mm_buffer
	queue_redraw()


## MultiMesh 的 AABB 在相机远离原点后会过期，整批粒子被视锥剔除、看起来"不显示"。
## 按当前粒子范围重设 custom_aabb；粒子只是小圆点，用固定半径兜住即可。
func _sync_particle_aabb(count: int, min_local: Vector2, max_local: Vector2) -> void:
	if count <= 0 or not is_finite(min_local.x):
		_multimesh.custom_aabb = AABB(Vector3.ZERO, Vector3.ZERO)
		return
	var pad := PARTICLE_TEX.get_size().length() + 8.0
	min_local -= Vector2(pad, pad)
	max_local += Vector2(pad, pad)
	var size := Vector2(maxf(max_local.x - min_local.x, 1.0), maxf(max_local.y - min_local.y, 1.0))
	_multimesh.custom_aabb = AABB(Vector3(min_local.x, min_local.y, -1.0), Vector3(size.x, size.y, 2.0))


func _ensure_mm_buffer() -> void:
	var need := MAX_PARTICLES * MM_STRIDE
	if _mm_buffer.size() != need:
		_mm_buffer.resize(need)


func _pack_mm(i: int, local: Vector2, scl: float, color: Color) -> void:
	var o := i * MM_STRIDE
	_mm_buffer[o] = scl
	_mm_buffer[o + 1] = 0.0
	_mm_buffer[o + 2] = 0.0
	_mm_buffer[o + 3] = local.x
	_mm_buffer[o + 4] = 0.0
	_mm_buffer[o + 5] = scl
	_mm_buffer[o + 6] = 0.0
	_mm_buffer[o + 7] = local.y
	_mm_buffer[o + 8] = color.r
	_mm_buffer[o + 9] = color.g
	_mm_buffer[o + 10] = color.b
	_mm_buffer[o + 11] = color.a


func _draw() -> void:
	for key in _beams.keys():
		var b: Dictionary = _beams[key]
		var bw := float(b["width"])
		if bw <= 0.4:
			continue
		var origin: Vector2 = to_local(b["origin"])
		var tip: Vector2 = to_local(b["tip"])
		if origin.distance_squared_to(tip) < 1.0:
			continue
		var c: Color = b["color"]
		var color := Color(c.r * 1.5, c.g * 1.5, c.b * 1.5, c.a)
		draw_line(origin, tip, color, bw)


func _burst_muzzle(origin: Vector2, tip: Vector2, color: Color) -> void:
	var dir := (tip - origin).normalized()
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	for _i in CAST_COUNT:
		var vel := dir.rotated(_rng.randf_range(-0.25, 0.25)) * 100.0
		_add_particle(origin, vel, 0.3, 0.5, color)


func _burst_hit_one(tip: Vector2, hit_normal: Vector2, color: Color) -> void:
	var n := hit_normal
	if n.length_squared() < 0.0001:
		n = Vector2.LEFT
	else:
		n = n.normalized()
	var vel := n.rotated(_rng.randf_range(-0.87, 0.87)) * 300.0
	_add_particle(tip, vel, 0.3, 0.5, color)


func _add_particle(pos: Vector2, vel: Vector2, life: float, scl: float, color: Color) -> void:
	if _particle_count >= MAX_PARTICLES:
		return
	var i := _particle_count
	_particle_count += 1
	_particle_age[i] = 0.0
	_particle_life[i] = life
	_particle_pos[i] = pos
	_particle_vel[i] = vel
	_particle_scale[i] = scl
	_particle_color[i] = color


func _integrate_particles(delta: float) -> void:
	var write := 0
	for i in _particle_count:
		var age := _particle_age[i] + delta
		var life := _particle_life[i]
		if age >= life:
			continue
		_particle_age[write] = age
		_particle_life[write] = life
		_particle_pos[write] = _particle_pos[i] + _particle_vel[i] * delta
		_particle_vel[write] = _particle_vel[i]
		_particle_scale[write] = _particle_scale[i]
		var fade := 1.0 - age / life
		var c := _particle_color[i]
		c.a = fade
		_particle_color[write] = c
		write += 1
	_particle_count = write


static func from_node(node: Node):
	if node == null or not node.is_inside_tree():
		return null
	var walk: Node = node
	while walk:
		if walk.is_in_group(GROUND_GROUP) and walk.get("laser_vfx_batch") != null:
			return walk.get("laser_vfx_batch")
		walk = walk.get_parent()
	var found := node.get_tree().get_first_node_in_group(GROUP)
	return found
