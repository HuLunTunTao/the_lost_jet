class_name MissileWeapon
extends Weapon

## 一键齐射：从船体中点扇出 6 枚导弹，追踪朝向半球内最近的敌舰。
## 发射方式是 MISSILE；伤害类型是 EXPLOSIVE。点防拦截本轮不做。

const MISSILE_SCENE: PackedScene = preload("res://scene/entity/ship/homing_missile.tscn")
const SHIP_GROUP := &"plane"
const VOLLEY_COUNT := 6
## 相邻两枚至少差这么多度，否则从中点齐射会叠成一束。
const STEP_DEG := 30.0

var display_name: String = "制导导弹"
var damage: int = 40
var missile_speed: float = 320.0
var blast_radius: float = 52.0


func configure_from_loadout(def: WeaponLoadout, fallback_bullet_scene: PackedScene = null) -> void:
	super.configure_from_loadout(def, fallback_bullet_scene)
	if def == null:
		return
	if def.damage > 0:
		damage = def.damage
	if def.bullet_speed > 0:
		missile_speed = float(def.bullet_speed)


func _do_fire(owner_ship: Node, direction: Vector2, team_id: int) -> void:
	# 起点是船体中心，不是六个硬点；方向差靠 yaw 扇开。
	var origin := _origin_of(owner_ship)
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	var target := find_forward_target(origin, facing, team_id, owner_ship)
	for i in VOLLEY_COUNT:
		_spawn_missile(origin, facing.rotated(yaw_for_index(i)), team_id, target, owner_ship)


## 6 发时相对朝向为 -75°…+75°，保证相邻 30°。
static func yaw_for_index(index: int) -> float:
	return deg_to_rad((float(index) - float(VOLLEY_COUNT - 1) * 0.5) * STEP_DEG)


## 只锁朝向半球内最近的敌人，背后的船不追，避免掉头打自己侧翼。
static func find_forward_target(origin: Vector2, facing: Vector2, team_id: int, from_node: Node) -> Ship:
	if from_node == null or not from_node.is_inside_tree():
		return null
	var face := facing.normalized() if facing.length_squared() > 0.0001 else Vector2.RIGHT
	var best: Ship = null
	var best_d := INF
	for node in from_node.get_tree().get_nodes_in_group(SHIP_GROUP):
		if node == from_node or not is_instance_valid(node) or not (node is Ship):
			continue
		var other := node as Ship
		if other.is_dead or other.team_id == team_id:
			continue
		var to := other.global_position - origin
		if to.length_squared() < 1.0:
			continue
		if to.normalized().dot(face) <= 0.0:
			continue
		var dist := to.length()
		if dist < best_d:
			best_d = dist
			best = other
	return best


func _spawn_missile(origin: Vector2, fly_dir: Vector2, team_id: int, target: Ship, owner_ship: Node) -> void:
	var missile := MISSILE_SCENE.instantiate()
	var host := get_tree().current_scene
	if host:
		host.add_child(missile, true)
	else:
		get_tree().root.add_child(missile, true)
	if missile.has_method("setup"):
		missile.setup(origin, fly_dir, team_id, damage, missile_speed, damage_type, blast_radius, target, owner_ship)


func _origin_of(owner_ship: Node) -> Vector2:
	if owner_ship is Node2D:
		return (owner_ship as Node2D).global_position
	return global_position
