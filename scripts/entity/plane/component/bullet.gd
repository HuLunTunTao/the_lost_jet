extends CharacterBody2D

const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")

var speed: int = 600
var direction: Vector2
var bullet_owner: Node2D = null
var team_id: int
var damage: int = 30
var damage_type: CombatDamage.Type = CombatDamage.Type.KINETIC
var lifetime: float = 5.0
var _alive: bool = true
var _pool = null
var _sync: MultiplayerSynchronizer
var _gravity: Node


func _ready():
	_sync = get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	_gravity = get_node_or_null("GravityAgent")
	_apply_offline_components()
	if _pool != null:
		set_process(false)
		return
	if multiplayer.get_unique_id() != 1:
		set_process(false)


func prepare_pooled() -> void:
	if has_meta(&"projectile_pool"):
		_pool = get_meta(&"projectile_pool")
	set_process(false)
	set_physics_process(false)
	_hide_local_sprite()
	_apply_offline_components()


func _hide_local_sprite() -> void:
	visible = false
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null:
		return
	sprite.visible = false
	sprite.pause()
	sprite.process_mode = Node.PROCESS_MODE_DISABLED


func setup(new_global_position: Vector2, new_direction: Vector2, new_team_id: int, new_damage: int = 30, new_color: Color = Color.WHITE, new_speed: int = -1, new_damage_type: CombatDamage.Type = CombatDamage.Type.KINETIC):
	global_position = new_global_position
	team_id = new_team_id
	direction = new_direction
	damage = new_damage
	damage_type = new_damage_type
	rotation = new_direction.angle()
	var use_speed: int = speed if new_speed < 0 else new_speed
	velocity = new_direction * use_speed
	modulate = new_color
	lifetime = 5.0
	_alive = true
	add_to_group(&"projectile")
	if has_meta(&"projectile_pool"):
		_pool = get_meta(&"projectile_pool")
	if _pool != null:
		set_process(false)
	else:
		set_process(true)
	_apply_offline_components()
	if _gravity:
		_gravity.set_physics_process(false)


func _apply_offline_components() -> void:
	if _sync == null:
		_sync = get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if _gravity == null:
		_gravity = get_node_or_null("GravityAgent")
	var online := false
	if is_inside_tree():
		var peer := multiplayer.multiplayer_peer
		online = peer != null and not (peer is OfflineMultiplayerPeer)
	if _sync:
		_sync.process_mode = Node.PROCESS_MODE_INHERIT if online else Node.PROCESS_MODE_DISABLED
	if _gravity and not online:
		_gravity.set_physics_process(false)


func _process(delta):
	batch_tick(delta)


func batch_tick(delta: float) -> void:
	if not _alive:
		return
	var started := _Probe.begin()
	lifetime -= delta
	if lifetime <= 0.0:
		_Probe.end(&"Bullet.process", started)
		_retire()
		return
	var collision_started := _Probe.begin()
	var collision = move_and_collide(velocity * delta)
	_Probe.end(&"Bullet.move_collision", collision_started)
	if collision:
		var collider = collision.get_collider()
		if collider is CharacterBody2D:
			if collider.get("team_id") == team_id:
				_Probe.end(&"Bullet.process", started)
				return
			if collider.has_method("hit"):
				CombatDamage.apply_to(collider, float(damage), damage_type)
			_Probe.end(&"Bullet.process", started)
			_retire()
			return
		if collider is StaticBody2D:
			if collider.has_method("hit"):
				CombatDamage.apply_to(collider, float(damage), damage_type)
			_Probe.end(&"Bullet.process", started)
			_retire()
			return
	_Probe.end(&"Bullet.process", started)


func _retire() -> void:
	if not _alive:
		return
	_alive = false
	var pool = _pool
	if pool == null or not is_instance_valid(pool):
		pool = _Pool.from_node(self)
		_pool = pool
	if pool:
		pool.release(self)
		return
	queue_free()
