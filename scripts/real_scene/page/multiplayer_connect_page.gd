extends Control

@export var ip_text_edit:TextEdit
@export var port_text_edit:TextEdit


func _ready():
	multiplayer.connected_to_server.connect(_on_connected_to_server) # 作为客户端连接到服务器时发出的信号

func _on_host_button_pressed() -> void:
	var server_peer:=ENetMultiplayerPeer.new()
	server_peer.create_server(int(port_text_edit.text))
	multiplayer.multiplayer_peer=server_peer

	# SceneManager.change_scene("multiplayer_sceen")
	# SceneManager.change_scene("veg_game_scene")
	SceneManager.change_scene("waiting_scene")

func _on_join_button_pressed() -> void:
	var client_peer := ENetMultiplayerPeer.new()
	client_peer.create_client(ip_text_edit.text,int(port_text_edit.text))
	multiplayer.multiplayer_peer=client_peer

	

func _on_connected_to_server(): #作为客户端连接到服务器时执行
	# SceneManager.change_scene("multiplayer_sceen")
	# SceneManager.change_scene("veg_game_scene")
	SceneManager.change_scene("waiting_scene")
