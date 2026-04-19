extends CanvasLayer

@onready var stats_label: Label = $Margin/VBox/StatsLabel
@onready var rooms_vbox: VBoxContainer = $Margin/VBox/Tabs/Rooms/RoomsScroll/RoomsVBox
@onready var logs_rtl: RichTextLabel = $Margin/VBox/Tabs/Logs


func _ready() -> void:
	LobbyServer.peer_count_changed.connect(_on_peer_count_changed)
	LobbyServer.rooms_list_changed.connect(_refresh_rooms)
	GameLog.log_emitted.connect(_on_log)
	_refresh_stats()
	_refresh_rooms()
	GameLog.info("dashboard", "dashboard ready")


func _on_peer_count_changed(_count: int) -> void:
	_refresh_stats()


func _refresh_stats() -> void:
	var peer_count: int = LobbyServer.peers.size()
	var room_count: int = 0
	if LobbyServer.rooms_container != null:
		room_count = LobbyServer.rooms_container.get_child_count()
	stats_label.text = "Peers: %d    Rooms: %d" % [peer_count, room_count]


func _refresh_rooms() -> void:
	_refresh_stats()
	for c in rooms_vbox.get_children():
		c.queue_free()
	if LobbyServer.rooms_container == null:
		return
	for room in LobbyServer.rooms_container.get_children():
		var lbl: Label = Label.new()
		lbl.text = "[Room %d] %s   state=%s   %d/%d   max_teams=%d   host=%d" % [
			room.room_id, room.room_name, String(room.state),
			room.players.size(), room.max_players,
			room.max_team_size, room.creator_peer,
		]
		lbl.add_theme_font_size_override("font_size", 16)
		rooms_vbox.add_child(lbl)
		# 每个房间列出成员
		for pid in room.players:
			var pl: Dictionary = room.players[pid]
			var pline: Label = Label.new()
			pline.text = "    - peer %d '%s' team=%d ready=%s" % [
				pid, pl.nickname, pl.team_id, str(pl.ready)
			]
			pline.add_theme_font_size_override("font_size", 13)
			pline.modulate = Color(0.75, 0.85, 0.95)
			rooms_vbox.add_child(pline)


func _on_log(level: int, _tag: String, line: String) -> void:
	var color: Color = _color_for(level)
	logs_rtl.append_text("[color=#%s]%s[/color]\n" % [color.to_html(false), line])
	# 控制滚动：最新总在底部
	logs_rtl.scroll_to_line(max(0, logs_rtl.get_line_count() - 1))


func _color_for(level: int) -> Color:
	match level:
		GameLog.Level.WARN:
			return Color("#FFC634")
		GameLog.Level.ERROR:
			return Color("#FF4D4D")
		_:
			return Color("#E8E8E8")
