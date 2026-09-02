extends Control

@onready var ip_text_edit:TextEdit=$ipTextEdit
@onready var joy_id_text_edit:TextEdit=$JoyIdTextEdit
@onready var team_id_text_edit: TextEdit = $TeamIdTextEdit
@onready var port_text_edit: TextEdit = $PortTextEdit

# const PORT:int=43003


func _ready():
	multiplayer.connected_to_server.connect(_on_connected_to_server) # 作为客户端连接到服务器时发出的信号
	set_joy_id_label(Global.joy_id)

func _on_host_button_pressed() -> void:
	Global.joy_id=int(joy_id_text_edit.text)
	Global.team_id=int(team_id_text_edit.text)


	var server_peer:=ENetMultiplayerPeer.new()

	var port=int(port_text_edit.text)
	server_peer.create_server(port)
	multiplayer.multiplayer_peer=server_peer
	

	SceneManager.change_scene("multiplayer_scene")

func _on_join_button_pressed() -> void:
	Global.joy_id=int(joy_id_text_edit.text)
	Global.team_id=int(team_id_text_edit.text)

	var client_peer := ENetMultiplayerPeer.new()
	var port=int(port_text_edit.text)
	client_peer.create_client(ip_text_edit.text,port)
	multiplayer.multiplayer_peer=client_peer

	

func _on_connected_to_server(): #作为客户端连接到服务器时执行
	SceneManager.change_scene("multiplayer_scene")

func set_joy_id_label(joy_id:int):
	joy_id_text_edit.text="%d"%joy_id
