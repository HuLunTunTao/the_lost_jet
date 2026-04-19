extends Control

@onready var nickname_label: Label = $TopBar/HBox/NicknameLabel
@onready var peer_id_label: Label = $TopBar/HBox/PeerIdLabel
@onready var refresh_button: Button = $TopBar/HBox/RefreshButton
@onready var create_button: Button = $TopBar/HBox/CreateButton
@onready var leave_button: Button = $TopBar/HBox/LeaveButton
@onready var rooms_vbox: VBoxContainer = $Rooms/ScrollContainer/RoomsVBox
@onready var status_label: Label = $StatusBar/StatusLabel
@onready var create_dialog: AcceptDialog = $CreateDialog
@onready var create_name_edit: LineEdit = $CreateDialog/VBox/NameEdit
@onready var create_max_players_spin: SpinBox = $CreateDialog/VBox/MaxPlayersSpin
@onready var create_max_teams_spin: SpinBox = $CreateDialog/VBox/MaxTeamsSpin

var rooms_cache: Dictionary = {}  # id -> summary


func _ready() -> void:
	nickname_label.text = "昵称: %s" % Session.nickname
	peer_id_label.text = "peer %d" % Session.peer_id
	status_label.text = ""

	refresh_button.pressed.connect(_refresh)
	create_button.pressed.connect(_show_create_dialog)
	leave_button.pressed.connect(_leave_server)
	create_dialog.confirmed.connect(_on_create_confirmed)

	LobbyClient.rooms_snapshot_received.connect(_on_rooms_snapshot)
	LobbyClient.room_added.connect(_on_room_added)
	LobbyClient.room_removed.connect(_on_room_removed)
	LobbyClient.room_summary_changed.connect(_on_room_summary_changed)
	LobbyClient.join_accepted.connect(_on_join_accepted)
	LobbyClient.error_received.connect(_on_error)
	LobbyClient.server_disconnected_signal.connect(_on_server_disconnected)

	# 默认值
	create_name_edit.text = "%s 的房间" % Session.nickname
	create_max_players_spin.min_value = 2
	create_max_players_spin.max_value = NetConstants.MAX_ROOM_PLAYERS
	create_max_players_spin.value = 4
	create_max_teams_spin.min_value = 2
	create_max_teams_spin.max_value = NetConstants.MAX_ROOM_TEAMS
	create_max_teams_spin.value = 2

	_refresh()


func _refresh() -> void:
	status_label.text = "刷新中..."
	LobbyServer.cs_list_rooms.rpc_id(NetConstants.SERVER_PEER)


func _show_create_dialog() -> void:
	create_dialog.popup_centered()


func _on_create_confirmed() -> void:
	var room_name: String = create_name_edit.text
	var mp: int = int(create_max_players_spin.value)
	var mt: int = int(create_max_teams_spin.value)
	LobbyServer.cs_create_room.rpc_id(NetConstants.SERVER_PEER, room_name, mp, mt)


func _leave_server() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	SceneManager.change_scene("launch_menu")


func _on_rooms_snapshot(arr: Array) -> void:
	rooms_cache.clear()
	for r in arr:
		rooms_cache[int(r.id)] = r
	status_label.text = ""
	_rebuild_view()


func _on_room_added(summary: Dictionary) -> void:
	rooms_cache[int(summary.id)] = summary
	_rebuild_view()


func _on_room_removed(room_id: int) -> void:
	rooms_cache.erase(room_id)
	_rebuild_view()


func _on_room_summary_changed(summary: Dictionary) -> void:
	rooms_cache[int(summary.id)] = summary
	_rebuild_view()


func _on_join_accepted(_room_id: int, _snapshot: Dictionary) -> void:
	SceneManager.change_scene("multiplayer_room_page")


func _on_error(code: int, msg: String) -> void:
	status_label.text = "[err %d] %s" % [code, msg]


func _on_server_disconnected() -> void:
	SceneManager.change_scene("launch_menu")


func _rebuild_view() -> void:
	for c in rooms_vbox.get_children():
		c.queue_free()
	if rooms_cache.is_empty():
		var empty: Label = Label.new()
		empty.text = "(当前没有房间，点击「创建房间」新建一个)"
		empty.modulate = Color(0.7, 0.7, 0.7)
		rooms_vbox.add_child(empty)
		return
	var ids: Array = rooms_cache.keys()
	ids.sort()
	for rid in ids:
		var s: Dictionary = rooms_cache[rid]
		rooms_vbox.add_child(_build_row(s))


func _build_row(s: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 44)

	var state_label: Label = Label.new()
	state_label.custom_minimum_size = Vector2(90, 0)
	state_label.text = "等待开始" if String(s.state) == "waiting" else "游戏中"
	state_label.modulate = Color("#7FE3A0") if String(s.state) == "waiting" else Color("#FFC634")
	state_label.add_theme_font_size_override("font_size", 16)
	row.add_child(state_label)

	var name_label: Label = Label.new()
	name_label.text = "[%d] %s" % [int(s.id), String(s.name)]
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 18)
	row.add_child(name_label)

	var count_label: Label = Label.new()
	count_label.custom_minimum_size = Vector2(120, 0)
	count_label.text = "%d / %d 人  (至多 %d 队)" % [int(s.player_count), int(s.max_players), int(s.max_team_size)]
	count_label.add_theme_font_size_override("font_size", 14)
	row.add_child(count_label)

	var join_btn: Button = Button.new()
	join_btn.text = "加入"
	join_btn.custom_minimum_size = Vector2(80, 36)
	join_btn.disabled = (String(s.state) != "waiting" or int(s.player_count) >= int(s.max_players))
	var rid: int = int(s.id)
	join_btn.pressed.connect(func() -> void:
		LobbyServer.cs_join_room.rpc_id(NetConstants.SERVER_PEER, rid)
	)
	row.add_child(join_btn)

	return row
