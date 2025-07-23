extends Node2D

@onready var multiplayer_spawner:MultiplayerSpawner=$MultiplayerSpawner

var player_scene:PackedScene=preload("res://scene/plane/multiplayer_plane.tscn")

func _ready():
	

	multiplayer_spawner.spawn_function=func(data):
		var player=player_scene.instantiate()
		player.is_game_started=true
		player.name=str(data.peer_id)
		player.input_multiplayer_authority=data.peer_id
		player.owner_peer_id=data.peer_id
		return player

	peer_ready.rpc_id(1)

	# 初始化HUD
	
	var plane_hud_scene=preload("res://scene/ui_component/plane_hud.tscn")
	Global.hud=plane_hud_scene.instantiate()
	get_tree().current_scene.add_child(Global.hud)

	

@rpc("any_peer","call_local","reliable") #call_local表示可在本地或远程调用
func peer_ready():
	var sender_id=multiplayer.get_remote_sender_id()
	multiplayer_spawner.spawn({"peer_id":sender_id})
