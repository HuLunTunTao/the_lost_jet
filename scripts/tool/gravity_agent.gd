extends Node

@export var mass:float=100
@export var target_node:Node
var gravity_coefficient:float=120

var acceleration:Vector2
#获取当前的ground
func get_gd():
	return get_tree().current_scene
# func target_node():
#     return get_parent()

func adjust_acceleration():
	acceleration=Vector2.ZERO
	for black_hole in get_gd().get_black_holes():
		var t=black_hole.position-target_node.position
		acceleration+=t*black_hole.black_hole_mass*mass/(t.length()*t.length())*gravity_coefficient

func move(delta:float):
	target_node.velocity+=acceleration*delta
	# target_node.move_and_slide()

func _physics_process(delta: float) -> void:
	adjust_acceleration()
	move(delta)
