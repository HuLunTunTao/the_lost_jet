extends Control

@onready var address_edit: LineEdit = $Panel/VBox/AddressRow/AddressEdit
@onready var port_edit: LineEdit = $Panel/VBox/PortRow/PortEdit
@onready var nickname_edit: LineEdit = $Panel/VBox/NicknameRow/NicknameEdit
@onready var input_kb_button: Button = $Panel/VBox/InputRow/KbButton
@onready var input_pad_button: Button = $Panel/VBox/InputRow/PadButton
@onready var joy_id_edit: LineEdit = $Panel/VBox/InputRow/JoyIdEdit
@onready var connect_button: Button = $Panel/VBox/ButtonRow/ConnectButton
@onready var back_button: Button = $Panel/VBox/ButtonRow/BackButton
@onready var status_label: Label = $Panel/VBox/StatusLabel

var _connecting: bool = false


func _ready() -> void:
	address_edit.text = "127.0.0.1"
	port_edit.text = "43003"
	nickname_edit.text = Session.nickname if Session.nickname != "" else "Player"
	status_label.text = ""

	joy_id_edit.text = "%d" % Session.joy_id
	input_kb_button.toggle_mode = true
	input_pad_button.toggle_mode = true
	if Session.input_method == Session.InputMethod.KEYBOARD_MOUSE:
		input_kb_button.button_pressed = true
	else:
		input_pad_button.button_pressed = true
	_update_joy_id_visibility()

	input_kb_button.toggled.connect(_on_kb_toggled)
	input_pad_button.toggled.connect(_on_pad_toggled)
	connect_button.pressed.connect(_on_connect_pressed)
	back_button.pressed.connect(_on_back_pressed)

	LobbyClient.welcome_received.connect(_on_welcome)
	LobbyClient.connection_failed_signal.connect(_on_connection_failed)
	LobbyClient.server_disconnected_signal.connect(_on_server_disconnected)


func _on_kb_toggled(pressed: bool) -> void:
	if pressed:
		Session.input_method = Session.InputMethod.KEYBOARD_MOUSE
		_update_joy_id_visibility()


func _on_pad_toggled(pressed: bool) -> void:
	if pressed:
		Session.input_method = Session.InputMethod.GAMEPAD
		_update_joy_id_visibility()


func _update_joy_id_visibility() -> void:
	joy_id_edit.visible = (Session.input_method == Session.InputMethod.GAMEPAD)


func _on_connect_pressed() -> void:
	if _connecting: return
	var addr: String = address_edit.text.strip_edges()
	var port: int = int(port_edit.text)
	if addr.is_empty() or port <= 0 or port > 65535:
		status_label.text = "地址或端口无效"
		return
	# 固化输入方式 / 手柄 id 到 Session
	if Session.input_method == Session.InputMethod.GAMEPAD:
		Session.joy_id = int(joy_id_edit.text)
	else:
		Session.joy_id = -1
	_set_enabled(false)
	status_label.text = "连接中..."
	_connecting = true
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: int = peer.create_client(addr, port)
	if err != OK:
		status_label.text = "创建客户端失败 (err=%d)" % err
		_reset()
		return
	multiplayer.multiplayer_peer = peer
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server, CONNECT_ONE_SHOT)


func _on_connected_to_server() -> void:
	var nick: String = nickname_edit.text.strip_edges()
	if nick.is_empty():
		nick = "Player"
	GameLog.info("client", "ENet connected; sending cs_hello(%s)" % nick)
	LobbyServer.cs_hello.rpc_id(NetConstants.SERVER_PEER, nick)
	status_label.text = "已连接，正在分配昵称..."


func _on_welcome(_nick: String, _pid: int) -> void:
	if not _connecting: return
	_connecting = false
	SceneManager.change_scene("multiplayer_lobby_page")


func _on_connection_failed() -> void:
	status_label.text = "无法连接服务器"
	_reset()


func _on_server_disconnected() -> void:
	if _connecting:
		status_label.text = "连接被拒绝 / 服务器断开"
	_reset()


func _on_back_pressed() -> void:
	_disconnect_peer()
	SceneManager.change_scene("launch_menu")


func _set_enabled(on: bool) -> void:
	connect_button.disabled = not on
	back_button.disabled = not on
	address_edit.editable = on
	port_edit.editable = on
	nickname_edit.editable = on
	joy_id_edit.editable = on
	input_kb_button.disabled = not on
	input_pad_button.disabled = not on


func _disconnect_peer() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null


func _reset() -> void:
	_connecting = false
	_set_enabled(true)
	_disconnect_peer()
