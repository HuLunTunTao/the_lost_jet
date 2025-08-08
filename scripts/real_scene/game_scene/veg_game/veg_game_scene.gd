extends Node2D



@onready var player_multiplayer_spawner: MultiplayerSpawner = $PlayerMultiplayerSpawner
var player_scene:PackedScene=preload("uid://y2ikxj7vnald") # veg_spaceship.tscn

@onready var players_info:Dictionary=Global.multiplayer_game_players_info

func _ready():
	

	player_multiplayer_spawner.spawn_function=func(data):
		var player=player_scene.instantiate()
		player.name=str(data.peer_id)
		player.input_multiplayer_authority=data.peer_id
		player.set_multiplayer_authority(1)
		player.team_id=players_info[data.peer_id]["team"]
		return player

	# peer_ready.rpc_id(1)

	
	# 只有服务器执行生成逻辑
	if not multiplayer.is_server():
		return # 如果不是服务器，下面的代码不执行

	await get_tree().create_timer(0.1).timeout
	# 服务器为所有已连接的客户端生成玩家
	for peer_id in multiplayer.get_peers():
		# get_peers() 返回所有其他已连接的对等体ID
		player_multiplayer_spawner.spawn({"peer_id": peer_id})

	# 服务器为自己生成玩家
	player_multiplayer_spawner.spawn({"peer_id": multiplayer.get_unique_id()})


# @rpc("any_peer","call_local","reliable") #call_local表示可在本地或远程调用
# func peer_ready():
# 	var sender_id=multiplayer.get_remote_sender_id()
# 	player_multiplayer_spawner.spawn({"peer_id":sender_id})


func get_black_holes():
	return [$BlackHole]
