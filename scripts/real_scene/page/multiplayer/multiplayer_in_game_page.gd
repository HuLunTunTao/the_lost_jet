extends Control

@onready var status_bar: Label = $HudLayer/StatusBar
@onready var leave_button: Button = $HudLayer/LeaveButton

var _result_overlay: Node = null


func _ready() -> void:
	status_bar.text = "Room %d · 游戏中" % Session.room_id
	leave_button.pressed.connect(_on_leave_pressed)
	LobbyClient.left_room.connect(_on_left_room)
	LobbyClient.server_disconnected_signal.connect(_on_disconnected)
	LobbyClient.game_over.connect(_on_game_over)
	LobbyClient.room_reset.connect(_on_room_reset)


func _on_leave_pressed() -> void:
	LobbyServer.cs_leave_room.rpc_id(NetConstants.SERVER_PEER)


func _on_left_room() -> void:
	SceneManager.change_scene("multiplayer_lobby_page")


func _on_disconnected() -> void:
	SceneManager.change_scene("launch_menu")


func _on_game_over(_winning_team_id: int, _stats: Dictionary) -> void:
	# 复用已有的胜负画面；它会从 Session.last_game_result 读取结果
	_show_result_overlay()


func _on_room_reset() -> void:
	_clear_result_overlay()


const RESULT_OVERLAY_COUNTDOWN: int = 8


func _show_result_overlay() -> void:
	_clear_result_overlay()
	# 复用 Global 里已成功 preload 的那份 PackedScene
	var scene: PackedScene = Global.game_result_overlay_scene
	if scene == null:
		GameLog.error("ingame", "Global.game_result_overlay_scene is null")
		return
	var inst: Node = scene.instantiate()
	if inst == null:
		GameLog.error("ingame", "failed to instantiate game_result_overlay.tscn")
		return
	_result_overlay = inst
	add_child(_result_overlay)
	if _result_overlay.has_method("start_countdown"):
		_result_overlay.start_countdown(RESULT_OVERLAY_COUNTDOWN)


func _clear_result_overlay() -> void:
	if _result_overlay != null and is_instance_valid(_result_overlay):
		_result_overlay.queue_free()
	_result_overlay = null
