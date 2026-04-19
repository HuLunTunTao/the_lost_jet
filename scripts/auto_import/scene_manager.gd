extends Node

const launch_menu_scene = preload("res://scene/boot/boot.tscn")
const start_scene = preload("res://scene/real_scene/page/start_page.tscn")

var base_scene = preload("res://scene/real_scene/game_scene/base_scene.tscn")
var rock_scene = preload("res://scene/real_scene/game_scene/rock_scene.tscn")

const multiplayer_login_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_login_page.tscn")
const multiplayer_lobby_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_lobby_page.tscn")
const multiplayer_room_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_room_page.tscn")
const multiplayer_in_game_page_scene = preload("res://scene/real_scene/page/multiplayer/multiplayer_in_game_page.tscn")

var plane_hud_scene = preload("res://scene/ui_component/plane_hud.tscn")


func change_scene(scene_name: String) -> void:
	var scene_to_load
	match scene_name:
		"launch_menu":
			scene_to_load = launch_menu_scene
		"start_page":
			scene_to_load = start_scene
		"base_scene":
			scene_to_load = base_scene
		"rock_scene":
			scene_to_load = rock_scene
		"multiplayer_login_page":
			scene_to_load = multiplayer_login_page_scene
		"multiplayer_lobby_page":
			scene_to_load = multiplayer_lobby_page_scene
		"multiplayer_room_page":
			scene_to_load = multiplayer_room_page_scene
		"multiplayer_in_game_page":
			scene_to_load = multiplayer_in_game_page_scene

	if scene_to_load != null:
		get_tree().change_scene_to_packed(scene_to_load)
