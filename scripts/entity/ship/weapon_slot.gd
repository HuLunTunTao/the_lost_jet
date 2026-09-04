class_name WeaponSlot
extends Node2D

@export var bullet_scene: PackedScene

var weapon: Weapon

var max_ammo: int:
	get:
		return weapon.max_ammo if is_instance_valid(weapon) else 0

@export var ammo: int:
	get:
		return weapon.ammo if is_instance_valid(weapon) else 0
	set(value):
		if is_instance_valid(weapon):
			weapon.ammo = value


func apply_definition(def: WeaponLoadout) -> void:
	if def == null:
		return
	_ensure_weapon(def)
	weapon.configure_from_loadout(def, bullet_scene)


func ammo_percent() -> int:
	if not is_instance_valid(weapon):
		return 0
	return weapon.ammo_percent()


func try_fire(direction: Vector2, team_id: int) -> bool:
	if not is_instance_valid(weapon):
		return false
	return weapon.try_fire(_owner_ship(), direction, team_id)


func _ensure_weapon(def: WeaponLoadout) -> void:
	if is_instance_valid(weapon):
		return
	weapon = _find_weapon_child()
	if weapon != null:
		return
	weapon = _instantiate_weapon(def)
	weapon.name = "Weapon"
	add_child(weapon)


func _find_weapon_child() -> Weapon:
	for child in get_children():
		if child is Weapon:
			return child
	return null


func _instantiate_weapon(def: WeaponLoadout) -> Weapon:
	if def.weapon_scene != null:
		var node := def.weapon_scene.instantiate()
		if node is Weapon:
			return node
		push_error("WeaponLoadout.weapon_scene is not a Weapon")
		if is_instance_valid(node):
			node.free()
	match def.kind:
		WeaponLoadout.Kind.LASER:
			return LaserWeapon.new()
		WeaponLoadout.Kind.MELEE:
			return MeleeWeapon.new()
		_:
			return ProjectileWeapon.new()


func _owner_ship() -> Node:
	var node: Node = self
	while node:
		if node is Ship:
			return node
		node = node.get_parent()
	return null
