class_name ProjectilePool
extends Node2D

## Ground 上的弹体池。动能弹用数组模拟，不再每发一艘 CharacterBody2D。
## 无 Ground 的验收场景仍 instantiate / queue_free 节点弹。
## 池内节点弹隐藏 AnimatedSprite；数组弹与节点弹都由本节点 MultiMesh 一次提交。
## 同队接触：只对敌方结算伤害；友军穿过去，避免旧 move_and_collide 卡在友军身上不退役。

const GROUND_GROUP := &"ground"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")
const BULLET_FRAME0: Texture2D = preload("res://resource/img/blue_bullet_frame0.png")
## 贴图已裁到可见胶囊 15×9。偏移把胶囊中心放到旧 64×32 图在 (23, 0.5) 时的同一世界位置。
const SPRITE_OFFSET := Vector2(7, -0.5)
const SPRITE_SIZE := Vector2(15, 9)
const MAX_SPRITES := 2048
const BULLET_RADIUS := 7.0
## 舰/炮塔只扫短半径格子；站与炮塔在障碍层，用射线补大外形，避免每发扫 400px。
const CIRCLE_PAD := 88.0
## layer 3 障碍（含 Building / StationTurret 的 collision_layer = 4）。
const OBSTACLE_MASK := 4
const STEP_PX := 24.0
const DEFAULT_LIFE := 5.0
const MM_STRIDE := 12
const STATIC_OBSTACLE_REFRESH := 15

var _inactive_by_scene: Dictionary = {}
var _live: Array = []
var _node_live: int = 0
var _mesh_inst: MultiMeshInstance2D
var _multimesh: MultiMesh

var _pos: PackedVector2Array = PackedVector2Array()
var _vel: PackedVector2Array = PackedVector2Array()
var _color: PackedColorArray = PackedColorArray()
var _life: PackedFloat32Array = PackedFloat32Array()
var _team: PackedInt32Array = PackedInt32Array()
var _damage: PackedInt32Array = PackedInt32Array()
var _dtype: PackedInt32Array = PackedInt32Array()
var _owner_id: PackedInt64Array = PackedInt64Array()
var _host_id: PackedInt64Array = PackedInt64Array()
var _array_live: int = 0
var _hit_scratch: Array = []
var _buildings: Array = []
var _loose_obstacles: Array = []
var _space: PhysicsDirectSpaceState2D = null
var _static_index_version: int = -1
var _static_refresh_age: int = 0
var _static_ready: bool = false
var _mm_buffer: PackedFloat32Array = PackedFloat32Array()
## native 必须成功加载；script 用于对照；auto 在没有扩展的工作区使用脚本。
var draw_backend: String = "auto"
## script 保留差分；auto 仅在已验收的 macOS 且扩展存在时选择原生。
var simulation_backend: String = "auto"
var _simulation: RefCounted
var _simulation_resolved: bool = false
var _simulation_quarantined: bool = false
var simulation_last_error: String = ""

var _draw_builder: RefCounted
var _draw_backend_resolved: bool = false
## 原生运行故障后清空绘制并隔离；不将同一坏数据交给脚本重试。
var _draw_quarantined: bool = false
var draw_last_error: String = ""
var draw_failure_count: int = 0


func configure_draw_backend(backend: String) -> bool:
	if backend not in ["auto", "script", "native"]:
		push_error("ProjectilePool: unknown draw backend %s" % backend)
		return false
	draw_backend = backend
	_draw_quarantined = false
	draw_last_error = ""
	draw_failure_count = 0
	_draw_builder = null
	_draw_backend_resolved = true
	if backend != "script" and ClassDB.class_exists(&"ProjectileDrawBuilder"):
		_draw_builder = ClassDB.instantiate(&"ProjectileDrawBuilder") as RefCounted
	if backend == "native" and _draw_builder == null:
		push_error("ProjectilePool: native draw backend unavailable")
		return false
	return true


func active_draw_backend() -> String:
	if _draw_quarantined or _simulation_quarantined:
		return "disabled"
	return "native" if _draw_builder != null or _simulation != null else "script"


func _ready() -> void:
	z_index = 8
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
	add_child(_mesh_inst)


func idle_count() -> int:
	var n := 0
	for key in _inactive_by_scene.keys():
		n += (_inactive_by_scene[key] as Array).size()
	return n + (int(_simulation.call("idle_count")) if _simulation != null else maxi(0, _pos.size() - _array_live))


func live_count() -> int:
	return kinetic_count() + _node_live


func kinetic_count() -> int:
	return int(_simulation.call("count")) if _simulation != null else _array_live


func kinetic_position(index: int) -> Vector2:
	if _simulation != null:
		return _simulation.call("position", index)
	if index < 0 or index >= _array_live:
		return Vector2.INF
	return _pos[index]


func spawn_kinetic(
	origin: Vector2,
	direction: Vector2,
	team_id: int,
	damage: int,
	color: Color,
	speed: int,
	damage_type: int,
	owner: Node
) -> void:
	if not _ensure_simulation():
		return
	if _simulation != null:
		var owner_id := 0
		var host_id := 0
		if is_instance_valid(owner):
			owner_id = owner.get_instance_id()
			host_id = owner_id
			if owner.has_method("host_body"):
				var found: Variant = owner.call("host_body")
				if found is Node and is_instance_valid(found):
					host_id = found.get_instance_id()
		var ok: bool = _simulation.call("spawn", {"origin": origin, "direction": direction,
			"team": team_id, "damage": damage, "color": color, "speed": speed,
			"damage_type": damage_type, "owner": owner_id, "host": host_id, "life": DEFAULT_LIFE})
		if not ok:
			_simulation_fail(String(_simulation.call("get_last_error")))
			return
		_array_live = kinetic_count()
		_Probe.bump(&"projectile.acquire")
		_Probe.note_peak(&"projectile.live", float(live_count()))
		return
	var dir := direction
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	else:
		dir = dir.normalized()
	var i := _array_live
	_ensure_array_cap(i + 1)
	_pos[i] = origin
	_vel[i] = dir * float(speed)
	_color[i] = color
	_life[i] = DEFAULT_LIFE
	_team[i] = team_id
	_damage[i] = damage
	_dtype[i] = damage_type
	var owner_id := 0
	var host_id := 0
	if owner != null and is_instance_valid(owner):
		owner_id = owner.get_instance_id()
		host_id = owner_id
		if owner.has_method("host_body"):
			var found: Variant = owner.call("host_body")
			if found is Node and is_instance_valid(found):
				host_id = (found as Node).get_instance_id()
	_owner_id[i] = owner_id
	_host_id[i] = host_id
	_array_live += 1
	_Probe.bump(&"projectile.acquire")
	_Probe.note_peak(&"projectile.live", float(live_count()))


func acquire(scene: PackedScene) -> Node:
	if scene == null:
		return null
	var key := scene.resource_path
	if key.is_empty():
		key = str(scene.get_instance_id())
	var idle: Array = _inactive_by_scene.get(key, [])
	var bullet: Node = null
	while not idle.is_empty() and bullet == null:
		var candidate = idle.pop_back()
		if is_instance_valid(candidate):
			bullet = candidate
	_inactive_by_scene[key] = idle
	if bullet == null:
		bullet = scene.instantiate()
		bullet.set_meta(&"pool_scene_key", key)
		_Probe.bump(&"projectile.alloc")
	else:
		_Probe.bump(&"projectile.reuse")
	bullet.set_meta(&"projectile_pool", self)
	_node_live += 1
	_live.append(bullet)
	_Probe.bump(&"projectile.acquire")
	_Probe.note_peak(&"projectile.live", float(live_count()))
	_Probe.note_peak(&"projectile.idle", float(idle_count()))
	if bullet.has_method("prepare_pooled"):
		bullet.call("prepare_pooled")
	else:
		bullet.set_process(false)
	return bullet


func tick(delta: float) -> void:
	var sim_started := _Probe.begin()
	if not _ensure_simulation():
		return
	if _simulation != null:
		var roster = null
		# 与脚本链一致：没有数组弹时不推进障碍刷新时钟。
		if _array_live > 0:
			roster = _roster()
			_refresh_static_targets(roster)
		var simulation := _simulation # 保活至主线程回调返回；退出树可清空成员。
		var ok: bool = simulation.call("tick", delta, roster, _buildings, _space, self)
		if _simulation != simulation:
			return
		_array_live = kinetic_count()
		_Probe.bump(&"projectile.release", int(simulation.call("retired_count")))
		if not ok:
			_simulation_fail(String(_simulation.call("get_last_error")))
	else:
		_tick_array(delta)
	var write := 0
	for i in _live.size():
		var bullet = _live[i]
		if not is_instance_valid(bullet):
			continue
		if bullet.get_parent() != null and bullet.has_method("batch_tick"):
			bullet.call("batch_tick", delta)
		if is_instance_valid(bullet) and bullet.get_parent() != null:
			_live[write] = bullet
			write += 1
	if write != _live.size():
		_live.resize(write)
	_node_live = write
	_Probe.end(&"ProjectilePool.sim", sim_started)
	var upload_started := _Probe.begin()
	_upload_sprites()
	_Probe.end(&"ProjectilePool.upload", upload_started)


func _tick_array(delta: float) -> void:
	if _array_live <= 0:
		return
	var roster = _roster()
	_refresh_static_targets(roster)
	var i := 0
	while i < _array_live:
		_life[i] -= delta
		if _life[i] <= 0.0:
			_retire_array(i)
			continue
		var collide_started := _Probe.begin()
		var hit := _advance_one(i, delta, roster)
		_Probe.end(&"ProjectilePool.collide", collide_started)
		if hit:
			_retire_array(i)
			continue
		i += 1


func _refresh_static_targets(roster) -> void:
	_static_refresh_age += 1
	var version := -1
	if roster != null:
		version = int(roster.index_version)
	var membership_changed := version != _static_index_version
	var obstacle_due := (_static_refresh_age % STATIC_OBSTACLE_REFRESH) == 1
	if _static_ready and not membership_changed and not obstacle_due:
		return
	if membership_changed:
		_buildings.clear()
		if roster != null:
			for other in roster.combatants:
				if other is Building and Combatant.live(other) != null:
					_buildings.append(other)
		_static_index_version = version
	_loose_obstacles.clear()
	_space = null
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("obstacle"):
		if node is Combatant or not is_instance_valid(node):
			continue
		_loose_obstacles.append(node)
	if not _loose_obstacles.is_empty():
		var world := get_world_2d()
		if world != null:
			_space = world.direct_space_state
	_static_ready = true


func _advance_one(i: int, delta: float, roster) -> bool:
	var travel := _vel[i] * delta
	var dist := travel.length()
	var steps := 1
	if dist > STEP_PX:
		steps = maxi(1, int(ceil(dist / STEP_PX)))
	var step := travel / float(steps)
	_hit_scratch.clear()
	if roster != null:
		roster.collect_near(_pos[i], CIRCLE_PAD + dist, _hit_scratch)
	var p0 := _pos[i]
	for _s in steps:
		var p1 := p0 + step
		if _collide_segment(i, p0, p1, _hit_scratch):
			_pos[i] = p1
			return true
		p0 = p1
	_pos[i] = p0
	return false


func _collide_segment(i: int, p0: Vector2, p1: Vector2, near: Array) -> bool:
	var team := _team[i]
	var owner_id := _owner_id[i]
	var host_id := _host_id[i]
	var dmg := _damage[i]
	var dtype := _dtype[i]
	for item in near:
		if not is_instance_valid(item) or not (item is Combatant):
			continue
		var combatant := item as Combatant
		if combatant is Building:
			continue
		if _try_hit_combatant(combatant, p0, p1, team, owner_id, host_id, dmg, dtype):
			return true
	for building in _buildings:
		if not is_instance_valid(building) or not (building is Node2D):
			continue
		if p0.distance_squared_to((building as Node2D).global_position) > 250000.0:
			continue
		if _try_hit_combatant(building as Combatant, p0, p1, team, owner_id, host_id, dmg, dtype):
			return true
	if _space == null:
		return false
	var query := PhysicsRayQueryParameters2D.create(p0, p1)
	query.collision_mask = OBSTACLE_MASK
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.hit_from_inside = true
	var hit := _space.intersect_ray(query)
	if hit.is_empty():
		return false
	var collider = hit.get("collider")
	if collider == null or not is_instance_valid(collider):
		return false
	if collider is Combatant:
		return false
	if collider.has_method("hit"):
		CombatDamage.apply_to(collider, float(dmg), dtype as CombatDamage.Type)
	return true


func _try_hit_combatant(
	combatant: Combatant,
	p0: Vector2,
	p1: Vector2,
	team: int,
	owner_id: int,
	host_id: int,
	dmg: int,
	dtype: int
) -> bool:
	if _is_shooter_side(combatant, owner_id, host_id):
		return false
	if combatant.team_id == team:
		return false
	if not _hits_body(combatant, p0, p1):
		return false
	CombatDamage.apply_to(combatant, float(dmg), dtype as CombatDamage.Type)
	return true


func _is_shooter_side(combatant: Combatant, owner_id: int, host_id: int) -> bool:
	var id := combatant.get_instance_id()
	if id == owner_id or (host_id != 0 and id == host_id):
		return true
	if host_id != 0 and combatant.is_in_group("station_turret"):
		var parent := combatant.get_parent()
		if parent != null and parent.get_instance_id() == host_id:
			return true
	return false


func _hits_body(body: Node, p0: Vector2, p1: Vector2) -> bool:
	if body is Ship or body.is_in_group("station_turret"):
		if not (body is Node2D):
			return false
		var origin := (body as Node2D).global_position
		var radius := BULLET_RADIUS + _body_radius(body)
		return _dist_seg_sq(origin, p0, p1) <= radius * radius
	var items = _Hull.shape_list(body)
	if items.is_empty():
		return _hits_shapes(body, body, p0, p1)
	for item in items:
		if _shape_hits(item.shape, item.xf, p0, p1):
			return true
	return false


func _body_radius(body: Node) -> float:
	if body is Ship:
		return maxf((body as Ship).hull_radius(), 16.0)
	if body is Node2D:
		var node := body as Node2D
		var scl := maxf(absf(node.global_scale.x), absf(node.global_scale.y))
		if body.is_in_group("station_turret"):
			return 30.0 * scl
	return 24.0


func _hits_shapes(root: Node, node: Node, p0: Vector2, p1: Vector2) -> bool:
	if node is Area2D:
		return false
	if node != root and node is Combatant:
		return false
	if node is CollisionShape2D:
		var col := node as CollisionShape2D
		if not col.disabled and col.shape != null:
			if _shape_hits(col.shape, col.global_transform, p0, p1):
				return true
	for child in node.get_children():
		if _hits_shapes(root, child, p0, p1):
			return true
	return false


func _shape_hits(shape: Shape2D, xf: Transform2D, p0: Vector2, p1: Vector2) -> bool:
	if _Hull.sdf_shape(shape, xf, p0, BULLET_RADIUS) <= 0.0:
		return true
	if _Hull.sdf_shape(shape, xf, p1, BULLET_RADIUS) <= 0.0:
		return true
	if shape is CircleShape2D:
		var r: float = (shape as CircleShape2D).radius * _max_scale(xf) + BULLET_RADIUS
		return _dist_seg_sq(xf.origin, p0, p1) <= r * r
	# 矩形走中点再测一次，短步长下足够；不把弹道改成 hitscan。
	var mid := (p0 + p1) * 0.5
	return _Hull.sdf_shape(shape, xf, mid, BULLET_RADIUS) <= 0.0


func _max_scale(xf: Transform2D) -> float:
	return maxf(xf.get_scale().x, xf.get_scale().y)


func _dist_seg_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var ab_len_sq := ab.length_squared()
	var t := 0.0
	if ab_len_sq > 0.0001:
		t = clampf((p - a).dot(ab) / ab_len_sq, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


func _retire_array(i: int) -> void:
	var last := _array_live - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_color[i] = _color[last]
		_life[i] = _life[last]
		_team[i] = _team[last]
		_damage[i] = _damage[last]
		_dtype[i] = _dtype[last]
		_owner_id[i] = _owner_id[last]
		_host_id[i] = _host_id[last]
	_array_live = last
	_Probe.bump(&"projectile.release")


func _ensure_array_cap(need: int) -> void:
	var cap := _pos.size()
	if cap >= need:
		return
	var next_cap := 64 if cap == 0 else cap
	while next_cap < need:
		next_cap *= 2
	_pos.resize(next_cap)
	_vel.resize(next_cap)
	_color.resize(next_cap)
	_life.resize(next_cap)
	_team.resize(next_cap)
	_damage.resize(next_cap)
	_dtype.resize(next_cap)
	_owner_id.resize(next_cap)
	_host_id.resize(next_cap)


func _roster():
	var parent := get_parent()
	if parent != null:
		var roster = parent.get("combat_roster")
		if roster != null:
			return roster
	if is_inside_tree():
		var ground := get_tree().get_first_node_in_group(GROUND_GROUP)
		if ground != null:
			return ground.get("combat_roster")
	return null


func _upload_sprites() -> void:
	if _multimesh == null:
		return
	if not _draw_backend_resolved:
		var selected := OS.get_environment("COMBAT_DRAW_BACKEND")
		if selected.is_empty():
			selected = draw_backend
		if not configure_draw_backend(selected):
			get_tree().quit(2)
			return
	if _draw_quarantined or _simulation_quarantined:
		_multimesh.visible_instance_count = 0
		return
	_ensure_mm_buffer()
	var xf := global_transform.affine_inverse()
	var live_n := _array_live + _live.size()
	if live_n > MAX_SPRITES:
		_Probe.note_peak(&"projectile.sprite_cap", float(live_n))
	var n := mini(live_n, MAX_SPRITES)
	var written := 0
	var array_n := mini(_array_live, n)
	var min_pos := Vector2(INF, INF)
	var max_pos := Vector2(-INF, -INF)
	var build_started := _Probe.begin()
	var draw_data: Dictionary
	if _simulation != null:
		_mm_buffer = PackedFloat32Array()
		draw_data = _simulation.call("build_draw", xf, MAX_SPRITES, SPRITE_OFFSET)
	elif _draw_builder != null:
		# 放掉脚本持有的旧输出；渲染端可能仍共享数据，不能假设 ptrw 永远不复制。
		_mm_buffer = PackedFloat32Array()
		draw_data = _draw_builder.call("build", _pos, _vel, _color, array_n, xf, MAX_SPRITES, SPRITE_OFFSET)
	else:
		draw_data = build_script_draw_data(array_n, xf, MAX_SPRITES)
	_Probe.end(&"ProjectilePool.draw_build", build_started)
	if not bool(draw_data.get("ok", false)):
		_draw_quarantined = true
		draw_last_error = "%s: %s" % [draw_data.get("status", "output_failure"), draw_data.get("error", "unknown")]
		draw_failure_count += 1
		_multimesh.visible_instance_count = 0
		if draw_backend == "auto":
			push_warning("ProjectilePool draw disabled: " + draw_last_error)
		else:
			push_error("ProjectilePool: draw build failed: " + draw_last_error)
			get_tree().quit(2)
		return
	_mm_buffer = draw_data["buffer"]
	written = int(draw_data["written"])
	if written > 0:
		min_pos = draw_data["min"]
		max_pos = draw_data["max"]
	var remain := n - written
	for j in remain:
		var bullet = _live[j]
		if not (bullet is Node2D):
			continue
		var node := bullet as Node2D
		var origin := xf * node.to_global(SPRITE_OFFSET)
		var basis := xf.basis_xform(Vector2.RIGHT.rotated(node.global_rotation))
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


## 原脚本循环作为差分参考；测试容量可放大，正式池仍使用 MAX_SPRITES。
func build_script_draw_data(count: int, xf: Transform2D, capacity: int) -> Dictionary:
	if count < 0 or capacity < 0 or count > capacity or count > _pos.size() or count > _vel.size() or count > _color.size():
		return {"ok": false, "error": "invalid draw input"}
	if _mm_buffer.size() != capacity * MM_STRIDE:
		_mm_buffer.resize(capacity * MM_STRIDE)
	var min_pos := Vector2(INF, INF)
	var max_pos := Vector2(-INF, -INF)
	for i in count:
		var vel := _vel[i]
		var angle := vel.angle() if vel.length_squared() > 0.0001 else 0.0
		var basis := xf.basis_xform(Vector2.RIGHT.rotated(angle))
		var origin := xf * (_pos[i] + SPRITE_OFFSET.rotated(angle))
		var t := Transform2D(basis, Vector2(-basis.y, basis.x), origin)
		_pack_mm(i, t, _color[i])
		min_pos = min_pos.min(origin)
		max_pos = max_pos.max(origin)
	return {"ok": true, "buffer": _mm_buffer, "written": count,
		"min": min_pos if count > 0 else Vector2.ZERO, "max": max_pos if count > 0 else Vector2.ZERO}


## MultiMesh 的 AABB 在相机远离原点后会过期，导致弹体被视锥剔除、看起来"不显示"。
## 每帧按真实弹位重设 custom_aabb，避免整批 MultiMesh 被整块裁掉。
func _sync_sprite_aabb(written: int, min_pos: Vector2, max_pos: Vector2) -> void:
	if written <= 0:
		_multimesh.custom_aabb = AABB(Vector3.ZERO, Vector3.ZERO)
		return
	var pad := SPRITE_SIZE.length() + 4.0
	min_pos -= Vector2(pad, pad)
	max_pos += Vector2(pad, pad)
	var size := Vector2(maxf(max_pos.x - min_pos.x, 1.0), maxf(max_pos.y - min_pos.y, 1.0))
	_multimesh.custom_aabb = AABB(Vector3(min_pos.x, min_pos.y, -1.0), Vector3(size.x, size.y, 2.0))


func _ensure_mm_buffer() -> void:
	var need := MAX_SPRITES * MM_STRIDE
	if _mm_buffer.size() != need:
		_mm_buffer.resize(need)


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


func release(bullet: Node) -> void:
	if not is_instance_valid(bullet):
		return
	_node_live = maxi(0, _node_live - 1)
	var parent := bullet.get_parent()
	if parent:
		parent.remove_child(bullet)
	if bullet.has_method("set_process"):
		bullet.set_process(false)
	if bullet is CharacterBody2D:
		(bullet as CharacterBody2D).velocity = Vector2.ZERO
	var key := String(bullet.get_meta(&"pool_scene_key", ""))
	if key.is_empty() and bullet.scene_file_path:
		key = bullet.scene_file_path
	if not _inactive_by_scene.has(key):
		_inactive_by_scene[key] = []
	(_inactive_by_scene[key] as Array).append(bullet)
	_Probe.bump(&"projectile.release")
	_Probe.note_peak(&"projectile.idle", float(idle_count()))


func _exit_tree() -> void:
	if _simulation != null:
		_simulation.call("clear")
	_simulation = null
	_simulation_resolved = false
	for bullet in _live:
		if is_instance_valid(bullet) and bullet.get_parent() == null:
			bullet.free()
	_live.clear()
	for key in _inactive_by_scene.keys():
		for bullet in _inactive_by_scene[key]:
			if is_instance_valid(bullet):
				bullet.free()
	_inactive_by_scene.clear()
	_node_live = 0
	_array_live = 0
	_static_ready = false
	_static_index_version = -1
	_draw_builder = null
	_draw_backend_resolved = false
	_draw_quarantined = false
	draw_last_error = ""
	draw_failure_count = 0
	_mm_buffer = PackedFloat32Array()
	_pos = PackedVector2Array()
	_vel = PackedVector2Array()
	_color = PackedColorArray()
	_life = PackedFloat32Array()
	_team = PackedInt32Array()
	_damage = PackedInt32Array()
	_dtype = PackedInt32Array()
	_owner_id = PackedInt64Array()
	_host_id = PackedInt64Array()


static func from_node(node: Node):
	if node == null:
		return null
	if node.has_meta(&"projectile_pool"):
		var cached = node.get_meta(&"projectile_pool")
		if cached != null and is_instance_valid(cached):
			return cached
	if not node.is_inside_tree():
		return null
	var walk: Node = node
	while walk:
		if walk.is_in_group(GROUND_GROUP) and walk.get("projectile_pool") != null:
			return walk.get("projectile_pool")
		walk = walk.get_parent()
	var ground := node.get_tree().get_first_node_in_group(GROUND_GROUP)
	if ground != null and ground.get("projectile_pool") != null:
		return ground.get("projectile_pool")
	return null


func configure_simulation_backend(backend: String) -> bool:
	if backend not in ["auto", "script", "native"] or kinetic_count() > 0:
		return false
	simulation_backend = backend
	_simulation = null
	_simulation_resolved = true
	_simulation_quarantined = false
	simulation_last_error = ""
	var use_native := backend == "native" or (backend == "auto" and OS.get_name() == "macOS")
	if use_native and ClassDB.class_exists(&"ProjectileSimulation"):
		_simulation = ClassDB.instantiate(&"ProjectileSimulation") as RefCounted
	if backend == "native" and _simulation == null:
		_simulation_fail("native simulation unavailable")
		return false
	return true


func active_simulation_backend() -> String:
	if _simulation_quarantined:
		return "disabled"
	return "native" if _simulation != null else "script"


func _ensure_simulation() -> bool:
	if _simulation_quarantined:
		return false
	if not _simulation_resolved:
		var selected := OS.get_environment("COMBAT_PROJECTILE_BACKEND")
		return configure_simulation_backend(simulation_backend if selected.is_empty() else selected)
	return true


func _simulation_fail(message: String) -> void:
	simulation_last_error = message
	_simulation_quarantined = true
	if _multimesh != null:
		_multimesh.visible_instance_count = 0
	push_error("ProjectilePool simulation: " + message)
	if simulation_backend != "auto" and is_inside_tree():
		get_tree().quit(2)


func _native_apply_damage(target: Object, damage: float, damage_type: int) -> void:
	CombatDamage.apply_to(target, damage, damage_type as CombatDamage.Type)


## 检查只通过明确入口查看数值副本，不借用原生容器或维护第二份权威状态。
func kinetic_state(index: int) -> Dictionary:
	if _simulation != null:
		return _simulation.call("inspect", index)
	if index < 0 or index >= _array_live:
		return {}
	return {"position": _pos[index], "velocity": _vel[index], "life": _life[index], "damage": _damage[index]}


func set_kinetic_lifetime(index: int, life: float) -> bool:
	if _simulation != null:
		return _simulation.call("set_lifetime", index, life)
	if index < 0 or index >= _array_live or not is_finite(life):
		return false
	_life[index] = life
	return true


func clear_kinetic() -> void:
	if _simulation != null:
		_simulation.call("clear")
	_array_live = 0
