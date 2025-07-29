extends MultiplayerSynchronizer

var roat:int=0
var orbit_trans:int=0
var toward_direction:Vector2=Vector2(0,0)



func _process(delta):
	if is_multiplayer_authority():
		handle_input()
	#print("当前的ID:%s 飞机的控制者:%s"%[multiplayer.get_unique_id(),get_multiplayer_authority()])
	

func handle_input():
	if get_window().has_focus(): # 只有在窗口聚焦时执行
		var mouse_pos = get_parent().get_global_mouse_position()
		toward_direction = (mouse_pos - get_parent().position).normalized()

		if Input.is_action_pressed("veg_spaceship_cw"):
			roat=1
			# print("%s %s"%[multiplayer.get_unique_id(),"veg_spaceship_cw"])
		elif Input.is_action_pressed("veg_spaceship_ccw"):
			roat=-1
			# print("%s %s"%[multiplayer.get_unique_id(),"veg_spaceship_ccw"])
		else:
			roat=0

		if Input.is_action_just_pressed("veg_spaceship_ascend"):
			# print("%s %s"%[multiplayer.get_unique_id(),"veg_spaceship_ascend"])
			orbit_trans=1
		elif Input.is_action_just_pressed("veg_spaceship_descend"):
			# print("%s %s"%[multiplayer.get_unique_id(),"veg_spaceship_descend"])
			orbit_trans=-1
		else:
			orbit_trans=0
		
		# if multiplayer.get_unique_id()!=1:
		# 	print("aaa")