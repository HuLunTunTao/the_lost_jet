extends Node

@export var mass:float=100
@export var target_node:Node
var gravity_coefficient:float=120

var acceleration:Vector2


# 找到承载 get_black_holes() 的祖先（world 不再保证是 current_scene，
# Phase 3 之后 world 挂在 /root/NetRoot/Rooms/Room_<id>/World 下）。
func get_gd():
	var n: Node = target_node
	while n != null:
		if n.has_method("get_black_holes"):
			return n
		n = n.get_parent()
	var cs = get_tree().current_scene
	if cs != null and cs.has_method("get_black_holes"):
		return cs
	return null


func adjust_acceleration():
	acceleration=Vector2.ZERO
	var gd = get_gd()
	if gd == null:
		return
	for black_hole in gd.get_black_holes():
		var t=black_hole.position-target_node.position
		acceleration+=t*black_hole.black_hole_mass*mass/(t.length()*t.length())*gravity_coefficient


func move(delta:float):
	target_node.velocity+=acceleration*delta


func _physics_process(delta: float) -> void:
	adjust_acceleration()
	move(delta)
