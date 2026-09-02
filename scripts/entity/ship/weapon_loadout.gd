class_name WeaponLoadout
extends Resource

enum Kind {
	PROJECTILE,
}

@export var kind: Kind = Kind.PROJECTILE
@export var weapon_scene: PackedScene
@export var max_ammo: int = 30
@export var damage: int = 30
@export var cooldown: float = 0.5
@export var bullet_speed: int = 600
@export var color: Color = Color(0.35, 0.65, 1.0, 1.0)
@export var bullet_scene: PackedScene
