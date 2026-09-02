extends Node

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

func adjust_acceleration():
	acceleration=Vector2.ZERO
	var black_holes = get_black_holes()
	if black_holes.is_empty():
		return
	for black_hole in black_holes:
		var t=black_hole.position-target_node.position
		acceleration+=t*black_hole.black_hole_mass*mass/(t.length()*t.length())*gravity_coefficient

func move(delta:float):
	target_node.velocity+=acceleration*delta
	# target_node.move_and_slide()

func _physics_process(delta: float) -> void:
	if target_node == null or not target_node.is_multiplayer_authority():
		return
	adjust_acceleration()
	if acceleration == Vector2.ZERO:
		return
	move(delta)
