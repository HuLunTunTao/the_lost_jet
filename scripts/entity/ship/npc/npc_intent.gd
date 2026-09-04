class_name NpcIntent
extends RefCounted

enum Mode { IDLE, ATTACK, FLEE, GUARD, RETURN, TRAVEL }

var mode: Mode = Mode.IDLE
var target_ship: Ship
var move_goal: Vector2 = Vector2.ZERO
var desired_range: float = 450.0
var allow_fire: bool = false
var allow_thrust: bool = false
## TRAVEL / GUARD：编队锚点或保护对象速度前馈；nav_grid 给 steering 做局部避障。
var feedforward_velocity: Vector2 = Vector2.ZERO
var nav_grid
