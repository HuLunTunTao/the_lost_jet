class_name MultiplauerInputProcessNode extends Node

@export var plane:multiplayer_plane

var is_thrusting:bool
var is_player_firing:bool 
var toward_direction:Vector2=Vector2.ZERO

func _process(_delta: float) -> void:
	if is_multiplayer_authority():
		gather_input()



func gather_input():

	if get_window().has_focus(): # 只有在窗口聚焦时执行
		var mouse_pos = get_parent().get_global_mouse_position()
		toward_direction = (mouse_pos - get_parent().position).normalized()
		is_thrusting= Input.is_action_pressed("move_forward")

		is_player_firing= Input.is_action_just_pressed("fire")

		return {"is_input":true,"is_thrusting":is_thrusting,"is_player_firing":is_player_firing,"toward_direction":toward_direction}
	else:
		return {"is_input":false}
