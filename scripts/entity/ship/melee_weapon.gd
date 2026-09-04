class_name MeleeWeapon
extends Weapon

## 瞬时近战圈伤：半径 = 船体最大长度 * 0.5 * 1.6。判定为与敌船体相交。

const PULSE_SCENE: PackedScene = preload("res://scene/vfx/melee_pulse.tscn")
const SHIP_GROUP := &"plane"
const HULL_RANGE_SCALE := 2.51

var damage: int = 90
var color: Color = Color(0.2, 1.0, 0.35, 1.0)


func configure_from_loadout(def: WeaponLoadout, fallback_bullet_scene: PackedScene = null) -> void:
	super.configure_from_loadout(def, fallback_bullet_scene)
	if def == null:
		return
	if def.damage > 0:
		damage = def.damage
	color = def.color


static func pulse_radius_for_ship(ship: Ship) -> float:
	if ship == null:
		return 0.0
	return ship.hull_max_length() * 0.5 * HULL_RANGE_SCALE


static func can_reach(attacker: Ship, target: Ship) -> bool:
	if attacker == null or target == null:
		return false
	var reach := pulse_radius_for_ship(attacker) + target.hull_radius()
	return attacker.global_position.distance_to(target.global_position) <= reach


func _do_fire(owner_ship: Node, _direction: Vector2, team_id: int) -> void:
	if _is_damage_authority():
		_hit_area(owner_ship, team_id)
	_broadcast_pulse()


func _hit_area(owner_ship: Node, team_id: int) -> void:
	if owner_ship == null or not owner_ship.is_inside_tree():
		return
	var origin := (owner_ship as Node2D).global_position if owner_ship is Node2D else global_position
	var pulse_r := pulse_radius_for_ship(owner_ship as Ship) if owner_ship is Ship else 0.0
	for node in owner_ship.get_tree().get_nodes_in_group(SHIP_GROUP):
		if node == owner_ship or not is_instance_valid(node) or not (node is Ship):
			continue
		var other := node as Ship
		if other.is_dead or other.team_id == team_id:
			continue
		if origin.distance_to(other.global_position) > pulse_r + other.hull_radius():
			continue
		if other.has_method("hit"):
			other.hit(damage)


func _broadcast_pulse() -> void:
	if is_inside_tree() and multiplayer.multiplayer_peer != null:
		_play_pulse.rpc()
	else:
		_play_pulse()


@rpc("authority", "call_local", "reliable")
func _play_pulse() -> void:
	var host := _find_owner_ship()
	if host == null:
		host = self
	var pulse := PULSE_SCENE.instantiate() as Node2D
	host.add_child(pulse)
	pulse.position = Vector2.ZERO
	var radius := pulse_radius_for_ship(host as Ship) if host is Ship else 32.0
	if pulse.has_method("play"):
		pulse.play(radius, color)


func _find_owner_ship() -> Node:
	var node: Node = self
	while node:
		if node is Ship:
			return node
		node = node.get_parent()
	return null


func _is_damage_authority() -> bool:
	if not is_inside_tree():
		return true
	if multiplayer.multiplayer_peer == null:
		return true
	return is_multiplayer_authority()
