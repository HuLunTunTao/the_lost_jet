class_name ProjectilePool
extends Node2D

## Ground 上的弹体池。动能弹用数组模拟，不再每发一艘 CharacterBody2D。
## 无 Ground 的验收场景仍 instantiate / queue_free 节点弹。
## 池内节点弹隐藏 AnimatedSprite；数组弹与节点弹都由本节点 MultiMesh 一次提交。
## 同队接触：只对敌方结算伤害；友军穿过去，避免旧 move_and_collide 卡在友军身上不退役。

const GROUND_GROUP := &"ground"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Platform := preload("res://scripts/combat/combat_platform.gd")
const BULLET_FRAME0: Texture2D = preload("res://resource/img/blue_bullet_frame0.png")
## 贴图已裁到可见胶囊 15×9。偏移把胶囊中心放到旧 64×32 图在 (23, 0.5) 时的同一世界位置。
const SPRITE_OFFSET := Vector2(7, -0.5)
const SPRITE_SIZE := Vector2(15, 9)
const MAX_SPRITES := 2048
const DEFAULT_LIFE := 5.0
const MM_STRIDE := 12
const STATIC_OBSTACLE_REFRESH := 15

var _inactive_by_scene: Dictionary = {}
var _live: Array = []
var _node_live: int = 0
var _mesh_inst: MultiMeshInstance2D
var _multimesh: MultiMesh

var _array_live: int = 0
var _buildings: Array = []
var _loose_obstacles: Array = []
var _space: PhysicsDirectSpaceState2D = null
var _static_index_version: int = -1
var _static_refresh_age: int = 0
var _static_ready: bool = false
var _mm_buffer: PackedFloat32Array = PackedFloat32Array()
var _simulation: RefCounted
var _simulation_resolved: bool = false
var _simulation_quarantined: bool = false
var simulation_last_error: String = ""
## 原生绘制失败后清空可见实例，不再改用脚本拼装。
var _draw_quarantined: bool = false
var draw_last_error: String = ""
var draw_failure_count: int = 0


func active_draw_backend() -> String:
	if _draw_quarantined or _simulation_quarantined:
		return "disabled"
	return "native" if _simulation != null else "unavailable"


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
	return n + (int(_simulation.call("idle_count")) if _simulation != null else 0)


func live_count() -> int:
	return kinetic_count() + _node_live


func kinetic_count() -> int:
	return int(_simulation.call("count")) if _simulation != null else 0


func kinetic_position(index: int) -> Vector2:
	if _simulation == null:
		return Vector2.INF
	return _simulation.call("position", index)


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
	_simulation_fail("ProjectileSimulation unavailable")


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
	if not _ensure_simulation():
		return
	if _draw_quarantined or _simulation_quarantined or _simulation == null:
		_multimesh.visible_instance_count = 0
		return
	var xf := global_transform.affine_inverse()
	var live_n := _array_live + _live.size()
	if live_n > MAX_SPRITES:
		_Probe.note_peak(&"projectile.sprite_cap", float(live_n))
	var n := mini(live_n, MAX_SPRITES)
	var written := 0
	var min_pos := Vector2(INF, INF)
	var max_pos := Vector2(-INF, -INF)
	var build_started := _Probe.begin()
	_mm_buffer = PackedFloat32Array()
	var draw_data: Dictionary = _simulation.call("build_draw", xf, MAX_SPRITES, SPRITE_OFFSET)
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
	_draw_quarantined = false
	draw_last_error = ""
	draw_failure_count = 0
	_mm_buffer = PackedFloat32Array()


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


func active_simulation_backend() -> String:
	if _simulation_quarantined:
		return "disabled"
	return "native" if _simulation != null else "unavailable"


func _ensure_simulation() -> bool:
	if _simulation_quarantined:
		return false
	if _simulation_resolved:
		return _simulation != null
	_simulation_resolved = true
	if _Platform.missing_native(&"ProjectileSimulation"):
		_simulation_fail("ProjectileSimulation unavailable")
		return false
	_simulation = ClassDB.instantiate(&"ProjectileSimulation") as RefCounted
	if _simulation == null:
		_simulation_fail("ProjectileSimulation unavailable")
		return false
	return true


func _simulation_fail(message: String) -> void:
	simulation_last_error = message
	_simulation_quarantined = true
	_simulation = null
	if _multimesh != null:
		_multimesh.visible_instance_count = 0
	push_error("ProjectilePool simulation: " + message)
	if _Platform.missing_native(&"ProjectileSimulation") and is_inside_tree():
		get_tree().quit(2)


func _native_apply_damage(target: Object, damage: float, damage_type: int) -> void:
	CombatDamage.apply_to(target, damage, damage_type as CombatDamage.Type)


## 检查只通过明确入口查看数值副本，不借用原生容器或维护第二份权威状态。
func kinetic_state(index: int) -> Dictionary:
	if _simulation == null:
		return {}
	return _simulation.call("inspect", index)


func set_kinetic_lifetime(index: int, life: float) -> bool:
	if _simulation == null:
		return false
	return _simulation.call("set_lifetime", index, life)


func clear_kinetic() -> void:
	if _simulation != null:
		_simulation.call("clear")
	_array_live = 0
