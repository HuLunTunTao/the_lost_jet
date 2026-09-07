class_name ProjectileWeapon
extends Weapon

## 弹体武器。伤害类型通常是 KINETIC；规格由 WeaponLoadout.size 决定能否进槽。

const DEFAULT_BULLET_SCENE: PackedScene = preload("res://scene/entity/plane/component/bullet.tscn")
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")

var display_name: String = "脉冲弹"
var bullet_scene: PackedScene = DEFAULT_BULLET_SCENE
var damage: int = 30
var bullet_speed: int = 600
var color: Color = Color(0.35, 0.65, 1.0, 1.0)
var _pool = null


func configure_from_loadout(def: WeaponLoadout, fallback_bullet_scene: PackedScene = null) -> void:
	super.configure_from_loadout(def, fallback_bullet_scene)
	if def == null:
		return
	damage = def.damage
	bullet_speed = def.bullet_speed
	color = def.color
	if def.bullet_scene != null:
		bullet_scene = def.bullet_scene
	elif fallback_bullet_scene != null:
		bullet_scene = fallback_bullet_scene
	elif bullet_scene == null:
		bullet_scene = DEFAULT_BULLET_SCENE


func try_fire(owner_ship: Node, direction: Vector2, team_id: int) -> bool:
	if bullet_scene == null:
		return false
	return super.try_fire(owner_ship, direction, team_id)


func _do_fire(owner_ship: Node, direction: Vector2, team_id: int) -> void:
	var started := _Probe.begin()
	if _pool == null or not is_instance_valid(_pool):
		_pool = _Pool.from_node(self)
	var pool = _pool
	if pool != null and pool.has_method("spawn_kinetic"):
		# Ground 池：数组弹，无 CharacterBody2D。
		pool.spawn_kinetic(
			global_position,
			direction,
			team_id,
			damage,
			color,
			bullet_speed,
			int(damage_type),
			owner_ship
		)
		_Probe.end(&"ProjectileWeapon.spawn", started)
		return
	var bullet: Node = bullet_scene.instantiate()
	if bullet.has_method("setup"):
		bullet.setup(global_position, direction, team_id, damage, color, bullet_speed, damage_type)
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	if bullet.get_parent() != host:
		if bullet.get_parent():
			bullet.get_parent().remove_child(bullet)
		host.add_child(bullet, true)
	_clear_collision_exceptions(bullet)
	_add_owner_exception(bullet, owner_ship)
	_Probe.end(&"ProjectileWeapon.spawn", started)


func _clear_collision_exceptions(bullet: Node) -> void:
	if not (bullet is CollisionObject2D) or not bullet.is_inside_tree():
		return
	var proj := bullet as CollisionObject2D
	var others: Array = proj.get_collision_exceptions()
	for other in others:
		if other == null or not is_instance_valid(other):
			continue
		proj.remove_collision_exception_with(other)


func _add_owner_exception(bullet: Node, owner_ship: Node) -> void:
	if not (bullet is CollisionObject2D) or owner_ship == null:
		return
	var proj := bullet as CollisionObject2D
	if owner_ship is CollisionObject2D:
		proj.add_collision_exception_with(owner_ship as CollisionObject2D)
	if owner_ship.has_method("host_body"):
		var found: Variant = owner_ship.call("host_body")
		if found is CollisionObject2D and found != owner_ship:
			proj.add_collision_exception_with(found as CollisionObject2D)
			for child in found.get_children():
				if child != owner_ship and child.is_in_group("station_turret") and child is CollisionObject2D:
					proj.add_collision_exception_with(child as CollisionObject2D)
