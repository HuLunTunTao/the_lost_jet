class_name NpcIntent
extends RefCounted

enum Mode { IDLE, ATTACK, FLEE, GUARD, RETURN }

var mode: Mode = Mode.IDLE
var target_ship: Ship
var move_goal: Vector2 = Vector2.ZERO
var desired_range: float = 450.0
var allow_fire: bool = false
var allow_thrust: bool = false
