extends Control

@onready var ip_text_edit:TextEdit=$ipTextEdit
@onready var joy_id_text_edit:TextEdit=$JoyIdTextEdit
@onready var joy_id_label:Label=$JoyIdLabel
@onready var team_id_text_edit: TextEdit = $TeamIdTextEdit
@onready var port_text_edit: TextEdit = $PortTextEdit
@onready var keyboard_mouse_button: Button = $KeyboardMouseButton
@onready var gamepad_button: Button = $GamepadButton

# const PORT:int=43003


func _ready():
	multiplayer.connected_to_server.connect(_on_connected_to_server) # 作为客户端连接到服务器时发出的信号
	set_joy_id_label(Global.joy_id)

	# 根据 Global.input_method 初始化选中状态
	if Global.input_method == Global.InputMethod.KEYBOARD_MOUSE:
		keyboard_mouse_button.button_pressed = true
	else:
		gamepad_button.button_pressed = true
	_update_joy_id_row_visibility()

func _on_host_button_pressed() -> void:
	if Global.input_method == Global.InputMethod.GAMEPAD:
		Global.joy_id=int(joy_id_text_edit.text)
	else:
		Global.joy_id=-1
	Global.team_id=int(team_id_text_edit.text)
	_sync_to_session()


	var server_peer:=ENetMultiplayerPeer.new()

	var port=int(port_text_edit.text)
	server_peer.create_server(port)
	multiplayer.multiplayer_peer=server_peer


	SceneManager.change_scene("multiplayer_sceen")

func _on_join_button_pressed() -> void:
	if Global.input_method == Global.InputMethod.GAMEPAD:
		Global.joy_id=int(joy_id_text_edit.text)
	else:
		Global.joy_id=-1
	Global.team_id=int(team_id_text_edit.text)
	_sync_to_session()

	var client_peer := ENetMultiplayerPeer.new()
	var port=int(port_text_edit.text)
	client_peer.create_client(ip_text_edit.text,port)
	multiplayer.multiplayer_peer=client_peer


func _sync_to_session() -> void:
	# 把 legacy Global 值复制到 Session，让新的同步器/飞机脚本能读到
	Session.joy_id = Global.joy_id
	Session.input_method = Global.input_method
	Session.team_id = Global.team_id



func _on_connected_to_server(): #作为客户端连接到服务器时执行
	SceneManager.change_scene("multiplayer_sceen")

func set_joy_id_label(joy_id:int):
	joy_id_text_edit.text="%d"%joy_id


func _on_keyboard_mouse_button_toggled(pressed: bool) -> void:
	if pressed:
		Global.input_method = Global.InputMethod.KEYBOARD_MOUSE
		_update_joy_id_row_visibility()

func _on_gamepad_button_toggled(pressed: bool) -> void:
	if pressed:
		Global.input_method = Global.InputMethod.GAMEPAD
		_update_joy_id_row_visibility()

func _update_joy_id_row_visibility() -> void:
	var show_joy_id := Global.input_method == Global.InputMethod.GAMEPAD
	joy_id_label.visible = show_joy_id
	joy_id_text_edit.visible = show_joy_id
