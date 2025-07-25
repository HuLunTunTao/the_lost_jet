extends MultiplayerSynchronizer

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
		if Input.is_action_pressed("move_forward"):
			is_thrusting=true
		else:
			is_thrusting=false
		if Input.is_action_just_pressed("fire"):
			is_player_firing=true
		else:
			is_player_firing=false