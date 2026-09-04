class_name ShipLoadout
extends Resource

## 对应旧 JetPlane 在 hp_level/power_level/engine_level 均为 0 时的数值。
@export var hp_max: int = 150
@export var fuel_amount_max: float = 100.0
@export var fuel_usage_rate: float = 2.0
@export var propulsion_acceleration: float = 100.0
@export var rotation_speed: float = 10.0
@export var zeta: float = 25.0
@export var weapons: Array[WeaponLoadout] = []


static func make_default() -> ShipLoadout:
	var loadout := ShipLoadout.new()
	loadout.hp_max = 150
	loadout.fuel_amount_max = 100.0
	loadout.fuel_usage_rate = 2.0
	loadout.propulsion_acceleration = 100.0
	loadout.rotation_speed = 10.0
	loadout.zeta = 25.0
	loadout.weapons = [
		_make_weapon(40, Color(0.35, 0.65, 1.0, 1.0), 450.0, 900.0, 600),
		_make_laser_weapon(),
		_make_weapon(28, Color(0.3, 1.0, 0.4, 1.0), 450.0, 900.0, 600),
		_make_melee_weapon(),
	]
	return loadout


static func _make_weapon(
		max_ammo: int,
		color: Color,
		preferred_range: float = 450.0,
		max_range: float = 900.0,
		bullet_speed: int = 600
	) -> WeaponLoadout:
	var weapon := WeaponLoadout.new()
	weapon.kind = WeaponLoadout.Kind.PROJECTILE
	weapon.max_ammo = max_ammo
	weapon.ammo_cost = 1
	weapon.damage = 30
	weapon.cooldown = 0.5
	weapon.bullet_speed = bullet_speed
	weapon.color = color
	weapon.preferred_range = preferred_range
	weapon.max_range = max_range
	return weapon


static func _make_laser_weapon() -> WeaponLoadout:
	var weapon := WeaponLoadout.new()
	weapon.kind = WeaponLoadout.Kind.LASER
	weapon.weapon_scene = preload("res://scene/entity/ship/laser_weapon.tscn")
	weapon.max_ammo = 100
	weapon.ammo_cost = 10 # 10% of max_ammo
	weapon.damage = 300 # GDQuest laser_gun.tscn damage_per_second
	weapon.cooldown = 2.0
	weapon.color = Color(0.3, 0.65, 1.0, 1.0)
	weapon.preferred_range = 250.0
	weapon.max_range = 600.0
	return weapon


static func _make_melee_weapon() -> WeaponLoadout:
	var weapon := WeaponLoadout.new()
	weapon.kind = WeaponLoadout.Kind.MELEE
	weapon.weapon_scene = preload("res://scene/entity/ship/melee_weapon.tscn")
	weapon.max_ammo = 16
	weapon.ammo_cost = 1
	weapon.damage = 90
	weapon.cooldown = 1.2
	weapon.color = Color(0.2, 1.0, 0.35, 1.0)
	weapon.preferred_range = 0.0
	weapon.max_range = 0.0
	return weapon
