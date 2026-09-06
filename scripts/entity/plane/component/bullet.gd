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


func _ready():
	if multiplayer.get_unique_id() != 1:
		set_process(false)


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
	set_process(true)


func _process(delta):
	if not _alive:
		return
	var started := _Probe.begin()
	lifetime -= delta
	if lifetime <= 0.0:
		_Probe.end(&"Bullet.process", started)
		_retire()
		return
	var collision = move_and_collide(velocity * delta)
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
	var pool = _Pool.from_node(self)
	if pool:
		pool.release(self)
		return
	queue_free()
