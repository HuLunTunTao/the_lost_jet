extends Node

const launch_menu_scene = preload("res://scene/boot/boot.tscn")

const start_scene = preload("res://scene/real_scene/page/start_page.tscn")

var base_scene = preload("res://scene/real_scene/game_scene/base_scene.tscn")

var rock_scene = preload("res://scene/real_scene/game_scene/rock_scene.tscn")

var multiplayer_sceen = preload("res://scene/real_scene/game_scene/multiplayer_ground.tscn")

var multiplayer_connect_page=preload("res://scene/real_scene/page/multiplayer_connect_page.tscn")

const multiplayer_login_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_login_page.tscn")
const multiplayer_lobby_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_lobby_page.tscn")
const multiplayer_room_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_room_page.tscn")
const multiplayer_in_game_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_in_game_page.tscn")

var plane_hud_scene=preload("res://scene/ui_component/plane_hud.tscn")

func change_scene(scene_name:String) ->void:
	var scene_to_load
	match scene_name:
		"launch_menu":
			scene_to_load=launch_menu_scene
		"start_page":
			scene_to_load=start_scene
		"base_scene":
			scene_to_load=base_scene
		"rock_scene":
			scene_to_load=rock_scene
		"multiplayer_sceen":
			scene_to_load=multiplayer_sceen
		"multiplayer_connect_page":
			scene_to_load=multiplayer_connect_page
		"multiplayer_login_page":
			scene_to_load=multiplayer_login_page_scene
		"multiplayer_lobby_page":
			scene_to_load=multiplayer_lobby_page_scene
		"multiplayer_room_page":
			scene_to_load=multiplayer_room_page_scene
		"multiplayer_in_game_page":
			scene_to_load=multiplayer_in_game_page_scene

	if scene_to_load != null :
		get_tree().change_scene_to_packed(scene_to_load)
		scene_init(scene_name)

func scene_init(scene_name:String):
	match scene_name:
		"launch_menu":
			pass
		"start_page":
			pass
		"base_scene":
			pass
		"rock_scene":
			pass
			# 处理hud初始化
			# Global.hud=plane_hud_scene.instantiate()
			# get_tree().current_scene.add_child(Global.hud)
		"multiplayer_sceen":
			pass
		"multiplayer_connect_page":
			pass
		"multiplayer_login_page":
			pass
		"multiplayer_lobby_page":
			pass
		"multiplayer_room_page":
			pass
		"multiplayer_in_game_page":
			pass



#func change_to_main(plane_name:String) -> void:
	#var scene_to_load
	#scene_to_load=main_scene.instantiate()
	#
	#match plane_name:
		#"plane":
			#Global.plane_scene=load("res://scene/plane/plane.tscn")
		#"vip_plane":
			#Global.plane_scene=load("res://scene/plane/vip_plane.tscn")
		#"blue_plane":
			#Global.plane_scene=load("res://scene/plane/blue_plane.tscn")
	#change_scene("main")
