class_name WeaponSlot
extends Node2D

@export var bullet_scene: PackedScene

var max_ammo: int = 30
@export var ammo: int = 30
var damage: int = 30
var cooldown: float = 0.5
var bullet_speed: int = 600
var color: Color = Color(0.35, 0.65, 1.0, 1.0)

var can_fire: bool = true
var cooldown_left: float = 0.0


func apply_definition(def: WeaponLoadout) -> void:
	if def == null:
		return
	max_ammo = def.max_ammo
	ammo = def.max_ammo
	damage = def.damage
	cooldown = def.cooldown
	bullet_speed = def.bullet_speed
	color = def.color
	if def.bullet_scene != null:
		bullet_scene = def.bullet_scene


func ammo_percent() -> int:
	if max_ammo <= 0:
		return 0
	return int(100.0 * float(ammo) / float(max_ammo))


func try_fire(direction: Vector2, team_id: int) -> bool:
	if not can_fire or ammo <= 0 or bullet_scene == null:
		return false
	var bullet := bullet_scene.instantiate()
	if bullet.has_method("setup"):
		bullet.setup(global_position, direction, team_id, damage, color, bullet_speed)
	var host := get_tree().current_scene
	if host:
		host.add_child(bullet, true)
	else:
		get_tree().root.add_child(bullet, true)
	ammo -= 1
	can_fire = false
	cooldown_left = cooldown
	return true


func _process(delta: float) -> void:
	if can_fire:
		return
	cooldown_left -= delta
	if cooldown_left <= 0.0:
		can_fire = true
		cooldown_left = 0.0
