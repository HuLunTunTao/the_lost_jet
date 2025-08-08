extends Control

signal game_started

#==============================================================================
# 节点引用
#==============================================================================
@onready var multiplayer_synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer
@onready var waiting_label: Label = $CanvasLayer/WaitingLabel
@onready var current_team_label: Label = $CanvasLayer/CurrentTeamLabel
@onready var left_team_member_num_label: Label = $CanvasLayer/LeftTeamMemberNumLabel
@onready var right_team_member_num_label: Label = $CanvasLayer/RightTeamMemberNumLabel
@onready var current_tnum_of_people_label: Label = $CanvasLayer/CurrentTNumOfPeopleLabel
@onready var ready_label: Label = $CanvasLayer/ReadyLabel
@onready var start_game_button: Button = $CanvasLayer/StartGameButton
@onready var ready_button: Button = $CanvasLayer/ReadyButton
@onready var choose_team_button_0: Button = $CanvasLayer/ChooseTeamButton0
@onready var choose_team_button_1: Button = $CanvasLayer/ChooseTeamButton1

#==============================================================================
# 属性
#==============================================================================
var team_id_to_name:Array[String] = ["土豆队", "番茄队"]
var _current_team_id: int = -1
var current_team_id:
	get: return _current_team_id
	set(value):
		_current_team_id = value
		if is_instance_valid(current_team_label):
			current_team_label.text = "当前队伍: %s" % (team_id_to_name[value] if value != -1 else "未选择")

var _left_team_num := 0
var left_team_num:
	get: return _left_team_num
	set(value):
		_left_team_num = value
		if is_instance_valid(left_team_member_num_label):
			left_team_member_num_label.text = "%02d" % _left_team_num

var _right_team_num : int=0
var right_team_num:
	get: return _right_team_num
	set(value):
		_right_team_num = value
		if is_instance_valid(right_team_member_num_label):
			right_team_member_num_label.text = "%02d" % _right_team_num
			
var _current_tnum_of_people:int=0
var current_tnum_of_people:
	get: return _current_tnum_of_people
	set(value):
		_current_tnum_of_people = value
		if is_instance_valid(current_tnum_of_people_label):
			current_tnum_of_people_label.text = "当前房间人数: %d" % _current_tnum_of_people
		_update_ready_label()

var _ready_num:int=0
var ready_num:
	get: return _ready_num
	set(value):
		_ready_num = value
		_update_ready_label()

var players_info: Dictionary = {}

#==============================================================================
# Godot & 信号处理
#==============================================================================
func _ready() -> void:
	multiplayer.peer_connected.connect(_on_player_connected)
	multiplayer.peer_disconnected.connect(_on_player_disconnected)
	
	if multiplayer.is_server():
		# 服务器添加自己
		_add_player(1)
	else:
		# 客户端向服务器(ID=1)请求注册
		request_register_player.rpc_id(1)
	
	_update_ui_for_role()
	_animate_waiting_label()

# 按钮处理：明确区分服务器本地调用和客户端远程调用
func _on_choose_team_button_0_pressed() -> void:
	if multiplayer.is_server():
		_server_handle_change_team(1, 0)
	else:
		request_change_team.rpc_id(1, 0)

func _on_choose_team_button_1_pressed() -> void:
	if multiplayer.is_server():
		_server_handle_change_team(1, 1)
	else:
		request_change_team.rpc_id(1, 1)

func _on_ready_button_pressed() -> void:
	if multiplayer.is_server():
		_server_handle_toggle_ready(1)
	else:
		request_toggle_ready.rpc_id(1)

func _on_start_game_button_pressed() -> void:
	if not multiplayer.is_server():return
	if ready_num == current_tnum_of_people and current_tnum_of_people > 0:
		start_game.rpc()

func _on_player_connected(id: int):
	if multiplayer.is_server():
		print("Player connected (low-level): %d" % id)

func _on_player_disconnected(id: int):
	if multiplayer.is_server() and players_info.has(id):
		print("Player disconnected: %d" % id)
		_remove_player(id)

#==============================================================================
# RPC 函数 (仅由客户端调用)
#==============================================================================
@rpc("any_peer", "reliable")
func request_register_player():
	# 将 authority 检查放在函数内部，增加调试清晰度
	if not multiplayer.is_server(): return
	var id = multiplayer.get_remote_sender_id()
	_add_player(id)

@rpc("any_peer", "reliable")
func request_change_team(team_id: int):
	if not multiplayer.is_server(): return
	var player_id = multiplayer.get_remote_sender_id()
	_server_handle_change_team(player_id, team_id)

@rpc("any_peer", "reliable")
func request_toggle_ready():
	if not multiplayer.is_server(): return
	var player_id = multiplayer.get_remote_sender_id()
	_server_handle_toggle_ready(player_id)

@rpc("any_peer", "call_local", "reliable")
func confirm_team_change(team_id: int):
	self.current_team_id = team_id

@rpc("any_peer", "call_local", "reliable")
func confirm_ready_status(is_ready: bool):
	ready_button.text = "取消准备" if is_ready else "准备"

@rpc("any_peer", "call_local", "reliable")
func start_game():
	# self.hide()
	game_started.emit()
	print("game start!")
	Global.multiplayer_game_players_info=players_info.duplicate()
	SceneManager.change_scene("veg_game_scene")

#==============================================================================
# 内部逻辑 (服务器端)
#==============================================================================
func _server_handle_change_team(player_id: int, team_id: int):
	if players_info.has(player_id) and not players_info[player_id]["is_ready"]:
		players_info[player_id]["team"] = team_id
		# 服务器通过RPC更新对应客户端的UI
		confirm_team_change.rpc_id(player_id, team_id)
		_recalculate_and_sync_all()

func _server_handle_toggle_ready(player_id: int):
	if players_info.has(player_id) and players_info[player_id]["team"] != -1:
		var is_ready = not players_info[player_id]["is_ready"]
		players_info[player_id]["is_ready"] = is_ready
		confirm_ready_status.rpc_id(player_id, is_ready)
		_recalculate_and_sync_all()

func _add_player(id: int):
	if not multiplayer.is_server() or players_info.has(id): return
	players_info[id] = {"team": -1, "is_ready": false}
	_recalculate_and_sync_all()

func _remove_player(id: int):
	if not multiplayer.is_server() or not players_info.has(id): return
	players_info.erase(id)
	_recalculate_and_sync_all()

func _recalculate_and_sync_all():
	if not multiplayer.is_server(): return
	var new_left_num = 0
	var new_right_num = 0
	var new_ready_num = 0
	for player_data in players_info.values():
		if player_data["team"] == 0: new_left_num += 1
		elif player_data["team"] == 1: new_right_num += 1
		if player_data["is_ready"]: new_ready_num += 1
	
	self.left_team_num = new_left_num
	self.right_team_num = new_right_num
	self.ready_num = new_ready_num
	self.current_tnum_of_people = players_info.size()

func _update_ready_label():
	if is_instance_valid(ready_label):
		ready_label.text="已准备人数: %d/%d"%[_ready_num, _current_tnum_of_people]

func _update_ui_for_role():
	if multiplayer.is_server():
		start_game_button.disabled = false
	else:
		start_game_button.disabled = true
		start_game_button.text = "等待房主开始"
	ready_button.text = "准备"
	self.current_team_id = -1

func _animate_waiting_label():
	var texts := ["等待开始中", "等待开始中.", "等待开始中..", "等待开始中..."]
	var index := 0
	while is_instance_valid(self):
		if is_instance_valid(waiting_label):
			waiting_label.text = texts[index]
		index = (index + 1) % texts.size()
		await get_tree().create_timer(0.5).timeout