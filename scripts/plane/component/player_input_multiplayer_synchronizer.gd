extends MultiplayerSynchronizer

var is_thrusting:bool
var toward_direction:Vector2=Vector2.ZERO

func _process(_delta: float) -> void:
	if is_multiplayer_authority():
		gather_input()

func gather_input():
	# var mouse_pos
	# var direction
	if Input.is_action_pressed("move_forward"):
		is_thrusting=true
		#  mouse_pos=Vector2(DisplayServer.mouse_get_position().x,DisplayServer.mouse_get_position().y)
		# var screen_center = get_viewport().get_visible_rect().size / 2
		var mouse_pos = get_parent().get_global_mouse_position()
		toward_direction = (mouse_pos - get_parent().position).normalized()
		# toward_direction=(mouse_pos-screen_center).normalized()
	else:
		is_thrusting=false
