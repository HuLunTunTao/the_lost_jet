extends Node2D

@onready var multiplayer_spawner:MultiplayerSpawner=$MultiplayerSpawner


# 地图范围
var min_x=50
var max_x=300
var min_y=50
var max_y=300




var player_scene:PackedScene=preload("res://scene/plane/multiplayer_plane.tscn")

# var rock_scene:PackedScene=preload("res://scene/obstacle/rock.tscn")
# var fuel_scene:PackedScene=preload("res://scene/obstacle/fuel.tscn")

var rock_scene:PackedScene=preload("res://scene/obstacle/rock_with_gravity.tscn")
var fuel_scene:PackedScene=preload("res://scene/obstacle/fuel.tscn")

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

	if multiplayer.get_unique_id()==1:
		generate(30,rock_scene)
		generate(10,fuel_scene)

	

@rpc("any_peer","call_local","reliable") #call_local表示可在本地或远程调用
func peer_ready():
	var sender_id=multiplayer.get_remote_sender_id()
	multiplayer_spawner.spawn({"peer_id":sender_id})



func generate(num: int, what: PackedScene)->void:
	for i in range(num):
		var node=what.instantiate()
		var random_x=randf_range(min_x,max_x)
		var random_y=randf_range(min_y,max_y)
		node.position=Vector2(random_x,random_y)
		add_child(node,true)

func get_black_holes():
	return $BlackHoles.get_children()
