extends Node

const _Probe := preload("res://scripts/debug/perf_probe.gd")

@export var mass:float=100
@export var target_node:Node
var gravity_coefficient:float=120

var acceleration:Vector2
#获取当前的ground
func get_ground():
	return get_tree().current_scene

func get_black_holes():
	var ground = get_ground()
	if ground and ground.has_method("get_black_holes"):
		return ground.get_black_holes()
	return []

func _physics_process(delta: float) -> void:
	if target_node == null or not target_node.is_multiplayer_authority():
		return
	var started := _Probe.begin()
	var black_holes = get_black_holes()
	if black_holes.is_empty():
		set_physics_process(false)
		_Probe.end(&"GravityAgent.physics", started)
		return
	adjust_acceleration_from(black_holes)
	if acceleration == Vector2.ZERO:
		_Probe.end(&"GravityAgent.physics", started)
		return
	move(delta)
	_Probe.end(&"GravityAgent.physics", started)


func adjust_acceleration() -> void:
	adjust_acceleration_from(get_black_holes())


func adjust_acceleration_from(black_holes) -> void:
	acceleration = Vector2.ZERO
	if black_holes == null or black_holes.is_empty():
		return
	for black_hole in black_holes:
		var t = black_hole.position - target_node.position
		acceleration += t * black_hole.black_hole_mass * mass / (t.length() * t.length()) * gravity_coefficient


func move(delta: float) -> void:
	target_node.velocity += acceleration * delta
