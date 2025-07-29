extends Node2D

@onready var multiplayer_spawner:MultiplayerSpawner=$MultiplayerSpawner


var player_scene:PackedScene=preload("uid://y2ikxj7vnald") # veg_spaceship.tscn


func _ready():
	

	multiplayer_spawner.spawn_function=func(data):
		var player=player_scene.instantiate()
		player.name=str(data.peer_id)
		player.input_multiplayer_authority=data.peer_id
		player.set_multiplayer_authority(data.peer_id)
		return player

	peer_ready.rpc_id(1)


@rpc("any_peer","call_local","reliable") #call_local表示可在本地或远程调用
func peer_ready():
	var sender_id=multiplayer.get_remote_sender_id()
	multiplayer_spawner.spawn({"peer_id":sender_id})


func get_black_holes():
	return $BlackHoles.get_children()
