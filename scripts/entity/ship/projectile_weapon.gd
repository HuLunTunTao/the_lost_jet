class_name ProjectileWeapon
extends Weapon

## 弹体武器。伤害类型通常是 KINETIC；规格由 WeaponLoadout.size 决定能否进槽。

const DEFAULT_BULLET_SCENE: PackedScene = preload("res://scene/entity/plane/component/bullet.tscn")

var bullet_scene: PackedScene = DEFAULT_BULLET_SCENE
var damage: int = 30
var bullet_speed: int = 600
var color: Color = Color(0.35, 0.65, 1.0, 1.0)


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


func _do_fire(_owner_ship: Node, direction: Vector2, team_id: int) -> void:
	var bullet := bullet_scene.instantiate()
	if bullet.has_method("setup"):
		bullet.setup(global_position, direction, team_id, damage, color, bullet_speed, damage_type)
	var host := get_tree().current_scene
	if host:
		host.add_child(bullet, true)
	else:
		get_tree().root.add_child(bullet, true)
