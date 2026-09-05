class_name WeaponLoadout
extends Resource

## 发射方式：实例化哪种子类、NPC 是否对准、距离怎么算。
## 不是伤害类型，也不是槽位规格。
enum Kind {
	PROJECTILE,
	LASER,
	MELEE,
	MISSILE, ## 先锁定再齐射；伤害走 EXPLOSIVE。点防拦截尚未做。
}

## 槽位硬点规格。战机槽只吃轻/中；巡洋槽只吃中/重。
enum Size {
	LIGHT,
	MEDIUM,
	HEAVY,
	SUPER_HEAVY,
}

@export var kind: Kind = Kind.PROJECTILE
## 装甲按这个减免；近战圈伤也标 ENERGY，与光束同类。
@export var damage_type: CombatDamage.Type = CombatDamage.Type.KINETIC
@export var size: Size = Size.LIGHT
@export var weapon_scene: PackedScene
## 可选覆盖。空着则用 Weapon 子类自己的名字。
@export var display_name: String = ""
@export var max_ammo: int = 30
## 每发消耗。激光 W 用 10/100（10%）；导弹一键是一整轮齐射，通常为 1。
@export var ammo_cost: int = 1
## 战斗中也回；应小于 ammo_cost / cooldown，连射时净消耗。
@export var ammo_regen_per_sec: float = 0.4
## 弹体命中、激光每秒、近战脉冲，或导弹爆炸半径内的单次伤害。
@export var damage: int = 30
@export var cooldown: float = 0.5
## 弹体初速；导弹同样读这个当巡航速度。
@export var bullet_speed: int = 600
@export var color: Color = Color(0.35, 0.65, 1.0, 1.0)
@export var bullet_scene: PackedScene
## AI 用：理想交战距离与最大有效距离。近战的 max_range 即脉冲半径；导弹可飞出扇面再拐弯。
@export var preferred_range: float = 450.0
@export var max_range: float = 900.0
