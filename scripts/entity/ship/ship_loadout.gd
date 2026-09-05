class_name ShipLoadout
extends Resource

## 船体属性来源。与 default_ship_loadout.tres 对齐，避免工厂和资源两套数。
@export var hp_max: int = 500
@export var shield_max: float = 160.0
@export var shield_regen_delay: float = 3.0
@export var shield_regen_per_sec: float = 80.0
@export var fuel_amount_max: float = 100.0
@export var fuel_usage_rate: float = 2.0
## 战斗中也回；必须小于 fuel_usage_rate，喷气时净消耗。
@export var fuel_regen_rate: float = 0.4
@export var propulsion_acceleration: float = 100.0
@export var rotation_speed: float = 10.0
@export var zeta: float = 25.0
## 0..1。默认全 0，手感与无装甲时一致；测试里再单独赋值。
@export var kinetic_resist: float = 0.0
@export var energy_resist: float = 0.0
@export var explosive_resist: float = 0.0
@export var weapons: Array[WeaponLoadout] = []


func resist_for(damage_type: CombatDamage.Type) -> float:
	match damage_type:
		CombatDamage.Type.KINETIC:
			return kinetic_resist
		CombatDamage.Type.ENERGY:
			return energy_resist
		CombatDamage.Type.EXPLOSIVE:
			return explosive_resist
		_:
			return 0.0


static func make_default() -> ShipLoadout:
	var loadout := ShipLoadout.new()
	loadout.hp_max = 500
	loadout.shield_max = 160.0
	loadout.shield_regen_delay = 3.0
	loadout.shield_regen_per_sec = 80.0
	loadout.fuel_amount_max = 100.0
	loadout.fuel_usage_rate = 2.0
	loadout.fuel_regen_rate = 0.4
	loadout.propulsion_acceleration = 100.0
	loadout.rotation_speed = 10.0
	loadout.zeta = 25.0
	loadout.weapons = [
		_make_weapon(40, Color(0.35, 0.65, 1.0, 1.0), 450.0, 900.0, 600, "脉冲弹"),
		_make_laser_weapon(),
		_make_weapon(28, Color(0.3, 1.0, 0.4, 1.0), 450.0, 900.0, 600, "脉冲弹"),
		_make_melee_weapon(),
	]
	return loadout


static func _make_weapon(
		max_ammo: int,
		color: Color,
		preferred_range: float = 450.0,
		max_range: float = 900.0,
		bullet_speed: int = 600,
		display_name: String = "脉冲弹"
	) -> WeaponLoadout:
	var weapon := WeaponLoadout.new()
	weapon.kind = WeaponLoadout.Kind.PROJECTILE
	weapon.damage_type = CombatDamage.Type.KINETIC
	weapon.size = WeaponLoadout.Size.LIGHT
	weapon.display_name = display_name
	weapon.max_ammo = max_ammo
	weapon.ammo_cost = 1
	weapon.ammo_regen_per_sec = 0.4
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
	weapon.damage_type = CombatDamage.Type.ENERGY
	weapon.size = WeaponLoadout.Size.MEDIUM
	weapon.weapon_scene = preload("res://scene/entity/ship/laser_weapon.tscn")
	weapon.display_name = "聚焦激光"
	weapon.max_ammo = 100
	weapon.ammo_cost = 10 # 10% of max_ammo
	weapon.ammo_regen_per_sec = 1.2
	weapon.damage = 300 # GDQuest laser_gun.tscn damage_per_second
	weapon.cooldown = 2.0
	weapon.color = Color(0.3, 0.65, 1.0, 1.0)
	weapon.preferred_range = 250.0
	weapon.max_range = 1400.0
	return weapon


static func _make_melee_weapon() -> WeaponLoadout:
	var weapon := WeaponLoadout.new()
	## Kind 仍是圈伤发射方式；伤害类型与光束同属能量，方便装甲减免。
	weapon.kind = WeaponLoadout.Kind.MELEE
	weapon.damage_type = CombatDamage.Type.ENERGY
	weapon.size = WeaponLoadout.Size.MEDIUM
	weapon.weapon_scene = preload("res://scene/entity/ship/melee_weapon.tscn")
	weapon.display_name = "近战圈"
	weapon.max_ammo = 16
	weapon.ammo_cost = 1
	weapon.ammo_regen_per_sec = 0.25
	weapon.damage = 90
	weapon.cooldown = 1.2
	weapon.color = Color(0.2, 1.0, 0.35, 1.0)
	weapon.preferred_range = 0.0
	weapon.max_range = 0.0
	return weapon
