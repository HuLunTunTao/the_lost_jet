extends CharacterBody2D

func _process(delta):
	if multiplayer.get_unique_id()!=1: # 非主机时 不处理物理
			process_mode=PROCESS_MODE_DISABLED
	else:
		move_and_slide()

func hit():
	if multiplayer.get_unique_id()==1:
		print("rock %s was hit"%name)
		queue_free()