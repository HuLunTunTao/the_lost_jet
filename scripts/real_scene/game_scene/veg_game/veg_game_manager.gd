extends Node

var time_left:int=180 #剩余时间 单位秒

func wating_for_starting():
	pass





func game_start():
	pass


func time_tick():
	while time_left>0:
		await get_tree().create_timer(1).timeout
		time_left-=1
		set_hud_time(time_left)


func set_hud_time(time:int):
	pass