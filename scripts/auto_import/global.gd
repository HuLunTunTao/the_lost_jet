extends Node


#var pre_path:String="res://"
var pre_path:String="./"

var mode_dic={
	0:"普通模式",
	1:"陨石模式"
}

var hud

enum InputMethod { KEYBOARD_MOUSE, GAMEPAD }
var input_method:int = InputMethod.GAMEPAD

var joy_id:int=0
var team_id:int=0

var back_to_home_page_button_scene:PackedScene=preload("res://scene/ui_component/back_to_home_page_button.tscn")

var is_last_game_win:bool=true

func win_or_lose(is_win:bool):
	var back_to_home_page_button=back_to_home_page_button_scene.instantiate()

	get_tree().current_scene.add_child(back_to_home_page_button)
	
	# await back_to_home_page_button.tree_entered
	# back_to_home_page_button.setup(is_win)
