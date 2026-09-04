class_name WeaponLoadout
extends Resource

enum Kind {
	PROJECTILE,
	LASER,
	MELEE,
}

@export var kind: Kind = Kind.PROJECTILE
@export var weapon_scene: PackedScene
@export var max_ammo: int = 30
## Units consumed per successful shot. Laser W uses 10 of 100 (10%).
@export var ammo_cost: int = 1
## Projectile hit damage, laser damage-per-second, or melee pulse damage.
@export var damage: int = 30
@export var cooldown: float = 0.5
@export var bullet_speed: int = 600
@export var color: Color = Color(0.35, 0.65, 1.0, 1.0)
@export var bullet_scene: PackedScene
## AI 用：理想交战距离与最大有效距离。近战的 max_range 即脉冲半径。
@export var preferred_range: float = 450.0
@export var max_range: float = 900.0
