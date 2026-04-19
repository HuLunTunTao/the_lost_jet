extends Control

@onready var room_label: Label = $TopBar/HBox/RoomLabel
@onready var state_label: Label = $TopBar/HBox/StateLabel
@onready var leave_button: Button = $TopBar/HBox/LeaveButton
@onready var players_vbox: VBoxContainer = $MainPanel/VBox/PlayersScroll/PlayersVBox
@onready var team_picker_hbox: HBoxContainer = $MainPanel/VBox/TeamPickerHBox
@onready var ready_button: Button = $BottomBar/HBox/ReadyButton
@onready var start_button: Button = $BottomBar/HBox/StartButton
@onready var status_label: Label = $BottomBar/HBox/StatusLabel

var current_snapshot: Dictionary = {}


func _ready() -> void:
	ready_button.toggle_mode = true
	leave_button.pressed.connect(_on_leave_pressed)
	ready_button.toggled.connect(_on_ready_toggled)
	start_button.pressed.connect(_on_start_pressed)

	LobbyClient.room_snapshot_updated.connect(_on_snapshot)
	LobbyClient.join_accepted.connect(_on_join_accepted)
	LobbyClient.left_room.connect(_on_left_room)
	LobbyClient.game_starting.connect(_on_game_starting)
	LobbyClient.error_received.connect(_on_error)
	LobbyClient.server_disconnected_signal.connect(_on_server_disconnected)

	status_label.text = ""
	# 如果 LobbyClient 里已经缓存了最近一次 snapshot（常见：sc_join_accepted 在本页 _ready 之前就触发了），
	# 直接渲染；否则给一个最小占位。
	if not LobbyClient.current_room_snapshot.is_empty():
		_render(LobbyClient.current_room_snapshot)
	else:
		_render({
			"id": Session.room_id,
			"name": "...",
			"state": "waiting",
			"players": [],
			"max_team_size": 8,
			"creator_peer": -1,
			"max_players": 0,
		})


func _on_join_accepted(_rid: int, snapshot: Dictionary) -> void:
	_render(snapshot)


func _on_snapshot(snapshot: Dictionary) -> void:
	_render(snapshot)


func _render(snapshot: Dictionary) -> void:
	current_snapshot = snapshot
	var rid: int = int(snapshot.get("id", -1))
	room_label.text = "[Room %d] %s" % [rid, String(snapshot.get("name", ""))]
	var state: String = String(snapshot.get("state", "waiting"))
	state_label.text = "  ·  " + ("等待开始" if state == "waiting" else "游戏中")
	state_label.modulate = Color("#7FE3A0") if state == "waiting" else Color("#FFC634")

	_render_players(snapshot)
	_rebuild_team_picker(int(snapshot.get("max_team_size", 2)))

	ready_button.set_pressed_no_signal(Session.is_ready)
	ready_button.text = "取消准备" if Session.is_ready else "准备"
	ready_button.disabled = (state != "waiting")

	var is_host: bool = (Session.peer_id == int(snapshot.get("creator_peer", -1)))
	start_button.visible = is_host
	start_button.disabled = not _can_start(snapshot)


func _render_players(snapshot: Dictionary) -> void:
	for c in players_vbox.get_children():
		c.queue_free()
	var creator: int = int(snapshot.get("creator_peer", -1))
	for p in snapshot.get("players", []):
		players_vbox.add_child(_build_player_row(p, creator))


func _build_player_row(p: Dictionary, creator: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 36)

	var swatch: ColorRect = ColorRect.new()
	swatch.custom_minimum_size = Vector2(28, 28)
	swatch.color = NetConstants.team_color(int(p.team_id))
	row.add_child(swatch)

	var name_label: Label = Label.new()
	var txt: String = "%s  (peer %d)" % [String(p.nickname), int(p.peer_id)]
	if int(p.peer_id) == creator:
		txt += "  [HOST]"
	if int(p.peer_id) == Session.peer_id:
		txt += "  ← 你"
	name_label.text = txt
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 16)
	row.add_child(name_label)

	var team_tag: Label = Label.new()
	team_tag.custom_minimum_size = Vector2(90, 0)
	team_tag.text = NetConstants.team_name(int(p.team_id))
	team_tag.add_theme_font_size_override("font_size", 14)
	team_tag.modulate = NetConstants.team_color(int(p.team_id))
	row.add_child(team_tag)

	var ready_tag: Label = Label.new()
	ready_tag.custom_minimum_size = Vector2(70, 0)
	ready_tag.text = "✓ READY" if bool(p.ready) else "…未准备"
	ready_tag.modulate = Color("#7FE3A0") if bool(p.ready) else Color(0.7, 0.7, 0.7)
	ready_tag.add_theme_font_size_override("font_size", 14)
	row.add_child(ready_tag)

	return row


func _rebuild_team_picker(max_team_size: int) -> void:
	for c in team_picker_hbox.get_children():
		c.queue_free()
	var label: Label = Label.new()
	label.text = "选择队伍: "
	label.add_theme_font_size_override("font_size", 16)
	team_picker_hbox.add_child(label)
	for t in range(max_team_size):
		var btn: Button = Button.new()
		btn.toggle_mode = true
		btn.text = NetConstants.team_name(t)
		btn.custom_minimum_size = Vector2(100, 40)
		btn.add_theme_font_size_override("font_size", 16)
		var is_mine: bool = (t == Session.team_id)
		btn.set_pressed_no_signal(is_mine)
		# 用 modulate 明显标记颜色
		btn.modulate = NetConstants.team_color(t) if is_mine else Color(1, 1, 1, 0.75)
		var tt: int = t
		btn.pressed.connect(func() -> void:
			LobbyServer.cs_set_team.rpc_id(NetConstants.SERVER_PEER, tt)
		)
		team_picker_hbox.add_child(btn)


func _can_start(snapshot: Dictionary) -> bool:
	if String(snapshot.get("state", "")) != "waiting": return false
	var players: Array = snapshot.get("players", [])
	if players.size() < 2: return false
	var teams_used: Dictionary = {}
	for p in players:
		if not bool(p.ready): return false
		teams_used[int(p.team_id)] = true
	return teams_used.size() >= 2


func _on_ready_toggled(pressed: bool) -> void:
	LobbyServer.cs_set_ready.rpc_id(NetConstants.SERVER_PEER, pressed)


func _on_start_pressed() -> void:
	LobbyServer.cs_request_start.rpc_id(NetConstants.SERVER_PEER)


func _on_leave_pressed() -> void:
	LobbyServer.cs_leave_room.rpc_id(NetConstants.SERVER_PEER)


func _on_left_room() -> void:
	SceneManager.change_scene("multiplayer_lobby_page")


func _on_game_starting(countdown: int) -> void:
	status_label.text = "游戏即将开始 (%ds)..." % countdown


func _on_error(code: int, msg: String) -> void:
	status_label.text = "[err %d] %s" % [code, msg]


func _on_server_disconnected() -> void:
	SceneManager.change_scene("launch_menu")
