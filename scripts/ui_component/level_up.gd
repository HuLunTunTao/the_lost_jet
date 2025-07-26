extends Control

signal level_up_choice(choice:String)

# TODO:需要处理有人还没点升级就

func _process(delta):
	if Input.is_action_just_pressed("1"):
		level_up_choice.emit("hp")
		queue_free()
	elif Input.is_action_just_pressed("2"):
		level_up_choice.emit("power")
		queue_free()
	elif Input.is_action_just_pressed("3"):
		level_up_choice.emit("engine")
		queue_free()