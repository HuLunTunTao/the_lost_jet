class_name ProjectilePool
extends Node2D

## Ground 上的动能弹池。数值状态在原生模拟里，这里只负责发射、计数和把绘制缓冲交给 MultiMesh。
## 同队接触：只对敌方结算伤害；友军穿过去，避免旧 move_and_collide 卡在友军身上不退役。

const GROUND_GROUP := &"ground"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Kinetic := preload("res://scripts/entity/ship/projectile_kinetic.gd")
const _Sprites := preload("res://scripts/entity/ship/projectile_sprites.gd")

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
	return _kinetic.idle_count()


func live_count() -> int:
	return kinetic_count()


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


func tick(delta: float) -> void:
	var sim_started := _Probe.begin()
	if not _kinetic.ensure(self):
		return
	if not _kinetic.advance(self, delta):
		return
	_Probe.end(&"ProjectilePool.sim", sim_started)
	var upload_started := _Probe.begin()
	_upload_sprites()
	_Probe.end(&"ProjectilePool.upload", upload_started)


func _upload_sprites() -> void:
	_sprites.upload(self, _kinetic)


func _exit_tree() -> void:
	_kinetic.release_native()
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
		if walk is ProjectilePool:
			return walk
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
