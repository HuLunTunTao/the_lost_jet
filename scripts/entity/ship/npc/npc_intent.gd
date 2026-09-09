class_name NpcIntent
extends RefCounted

enum Mode { IDLE, ATTACK, FLEE, GUARD, RETURN, TRAVEL }

var mode: Mode = Mode.IDLE
var target: Combatant
var move_goal: Vector2 = Vector2.ZERO
var desired_range: float = 450.0
var allow_fire: bool = false
var allow_thrust: bool = false
## TRAVEL / ATTACK(绕障接近) / FLEE / RETURN / GUARD：nav_grid 给 steering 做局部避障与绕路。
var feedforward_velocity: Vector2 = Vector2.ZERO
var nav_grid
## GUARD 护航：绕保护对象的圆环 / 外扩轮廓，避免直线穿心或穿壳。
var orbit_center: Vector2 = Vector2.ZERO
var orbit_radius: float = 0.0
var contour_active: bool = false
var contour_closest: Vector2 = Vector2.ZERO
var contour_normal: Vector2 = Vector2.RIGHT
var contour_sdf: float = 0.0


func reset() -> void:
	mode = Mode.IDLE
	target = null
	move_goal = Vector2.ZERO
	desired_range = 450.0
	allow_fire = false
	allow_thrust = false
	feedforward_velocity = Vector2.ZERO
	nav_grid = null
	orbit_center = Vector2.ZERO
	orbit_radius = 0.0
	contour_active = false
	contour_closest = Vector2.ZERO
	contour_normal = Vector2.RIGHT
	contour_sdf = 0.0
