class_name ProjectilePool
extends Node2D

## Ground 上的弹体池。节点弹在这里复用；动能模拟和 MultiMesh 分别交给旁边的脚本。
## 无 Ground 的验收场景仍 instantiate / queue_free 节点弹。
## 同队接触：只对敌方结算伤害；友军穿过去，避免旧 move_and_collide 卡在友军身上不退役。

const GROUND_GROUP := &"ground"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Kinetic := preload("res://scripts/entity/ship/projectile_kinetic.gd")
const _Sprites := preload("res://scripts/entity/ship/projectile_sprites.gd")

var _inactive_by_scene: Dictionary = {}
var _live: Array = []
var _node_live: int = 0
var _kinetic = _Kinetic.new()
var _sprites = _Sprites.new()

var _array_live: int:
	get:
		return _kinetic._array_live
	set(value):
		_kinetic._array_live = value

var _simulation: RefCounted:
	get:
		return _kinetic._simulation

var _multimesh: MultiMesh:
	get:
		return _sprites._multimesh

var simulation_last_error: String:
	get:
		return _kinetic.simulation_last_error
	set(value):
		_kinetic.simulation_last_error = value

var draw_last_error: String:
	get:
		return _sprites.draw_last_error
	set(value):
		_sprites.draw_last_error = value

var draw_failure_count: int:
	get:
		return _sprites.draw_failure_count
	set(value):
		_sprites.draw_failure_count = value


func active_draw_backend() -> String:
	if _sprites._draw_quarantined or _kinetic._simulation_quarantined:
		return "disabled"
	return "native" if _kinetic._simulation != null else "unavailable"


func _ready() -> void:
	z_index = 8
	_sprites.attach(self)


func idle_count() -> int:
	var n := 0
	for key in _inactive_by_scene.keys():
		n += (_inactive_by_scene[key] as Array).size()
	return n + _kinetic.idle_count()


func live_count() -> int:
	return kinetic_count() + _node_live


func kinetic_count() -> int:
	return _kinetic.count()


func kinetic_position(index: int) -> Vector2:
	return _kinetic.position(index)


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
	_kinetic.spawn(self, origin, direction, team_id, damage, color, speed, damage_type, owner)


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
	if not _kinetic.ensure(self):
		return
	if not _kinetic.advance(self, delta):
		return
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


func _upload_sprites() -> void:
	_sprites.upload(self, _kinetic)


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
	_kinetic.release_native()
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
	_kinetic.reset_static()
	_sprites.reset()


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
	if _kinetic._simulation_quarantined:
		return "disabled"
	return "native" if _kinetic._simulation != null else "unavailable"


func _native_apply_damage(target: Object, damage: float, damage_type: int) -> void:
	CombatDamage.apply_to(target, damage, damage_type as CombatDamage.Type)
