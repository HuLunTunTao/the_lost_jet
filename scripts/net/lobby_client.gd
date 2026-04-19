extends Node

# 客户端持久状态，订阅 UI 层关心的服务器推送信号。

signal welcome_received(nickname: String, peer_id: int)
signal rooms_snapshot_received(rooms_array: Array)
signal room_added(summary: Dictionary)
signal room_removed(room_id: int)
signal room_summary_changed(summary: Dictionary)
signal join_accepted(room_id: int, snapshot: Dictionary)
signal room_snapshot_updated(snapshot: Dictionary)
signal left_room()
signal game_starting(countdown: int)
signal game_started(seed_value: int)
signal game_over(winning_team_id: int, stats: Dictionary)
signal room_reset()
signal error_received(code: int, msg: String)
signal server_disconnected_signal()
signal connection_failed_signal()

const _NET_ROOT_NAME: String = "NetRoot"
const _WORLD_SCENE: PackedScene = preload("res://scene/real_scene/game_scene/multiplayer_ground.tscn")

# 缓存最近一次收到的房间 snapshot，新 room_page 在 _ready 时直接读
var current_room_snapshot: Dictionary = {}


func _ready() -> void:
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.connection_failed.connect(_on_connection_failed)


func _ensure_net_root() -> Node:
	var tree: SceneTree = get_tree()
	var net_root: Node = tree.root.get_node_or_null(_NET_ROOT_NAME)
	if net_root == null:
		net_root = Node.new()
		net_root.name = _NET_ROOT_NAME
		tree.root.add_child(net_root)
		var rooms: Node = Node.new()
		rooms.name = "Rooms"
		net_root.add_child(rooms)
	return net_root


func _ensure_room_mirror(room_id: int) -> Node:
	var net_root: Node = _ensure_net_root()
	var rooms: Node = net_root.get_node("Rooms")
	var room_name := "Room_%d" % room_id
	var existing: Node = rooms.get_node_or_null(room_name)
	if existing != null: return existing
	var room_node: Node = Node.new()
	room_node.name = room_name
	rooms.add_child(room_node)
	GameLog.info("client", "room mirror created: %s" % rooms.get_path_to(room_node))
	return room_node


func _destroy_room_mirror(room_id: int) -> void:
	var net_root: Node = get_tree().root.get_node_or_null(_NET_ROOT_NAME)
	if net_root == null: return
	var rooms: Node = net_root.get_node_or_null("Rooms")
	if rooms == null: return
	var room_node: Node = rooms.get_node_or_null("Room_%d" % room_id)
	if room_node != null:
		room_node.queue_free()
		GameLog.info("client", "room mirror destroyed: Room_%d" % room_id)


func _on_server_disconnected() -> void:
	GameLog.warn("client", "server disconnected")
	Session.peer_id = -1
	Session.nickname = ""
	Session.room_id = -1
	Session.team_id = -1
	Session.is_ready = false
	Session.hud = null
	current_room_snapshot = {}
	# 清理残留的 NetRoot，防止旧 Room/World 卡在场景里
	var net_root: Node = get_tree().root.get_node_or_null(_NET_ROOT_NAME)
	if net_root != null:
		net_root.queue_free()
	server_disconnected_signal.emit()


func _on_connection_failed() -> void:
	GameLog.error("client", "connection failed")
	connection_failed_signal.emit()


# ===================== Server -> Client RPCs =====================

@rpc("authority", "reliable")
func sc_welcome(nickname: String, peer_id: int) -> void:
	if multiplayer.is_server(): return
	Session.peer_id = peer_id
	Session.nickname = nickname
	GameLog.info("client", "welcome: '%s' (peer %d)" % [nickname, peer_id])
	welcome_received.emit(nickname, peer_id)


@rpc("authority", "reliable")
func sc_error(code: int, msg: String) -> void:
	if multiplayer.is_server(): return
	GameLog.warn("client", "server error %d: %s" % [code, msg])
	error_received.emit(code, msg)


@rpc("authority", "reliable")
func sc_rooms_snapshot(rooms_array: Array) -> void:
	if multiplayer.is_server(): return
	rooms_snapshot_received.emit(rooms_array)


@rpc("authority", "reliable")
func sc_room_added(summary: Dictionary) -> void:
	if multiplayer.is_server(): return
	room_added.emit(summary)


@rpc("authority", "reliable")
func sc_room_removed(room_id: int) -> void:
	if multiplayer.is_server(): return
	room_removed.emit(room_id)


@rpc("authority", "reliable")
func sc_room_summary_changed(summary: Dictionary) -> void:
	if multiplayer.is_server(): return
	room_summary_changed.emit(summary)


@rpc("authority", "reliable")
func sc_join_accepted(room_id: int, snapshot: Dictionary) -> void:
	if multiplayer.is_server(): return
	Session.room_id = room_id
	_sync_self_from_snapshot(snapshot)
	current_room_snapshot = snapshot
	_ensure_room_mirror(room_id)
	GameLog.info("client", "joined room %d" % room_id)
	join_accepted.emit(room_id, snapshot)


@rpc("authority", "reliable")
func sc_room_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server(): return
	_sync_self_from_snapshot(snapshot)
	current_room_snapshot = snapshot
	room_snapshot_updated.emit(snapshot)


@rpc("authority", "reliable")
func sc_left_room() -> void:
	if multiplayer.is_server(): return
	var leaving_room: int = Session.room_id
	Session.room_id = -1
	Session.team_id = -1
	Session.is_ready = false
	current_room_snapshot = {}
	if leaving_room > 0:
		_destroy_room_mirror(leaving_room)
	GameLog.info("client", "left room")
	left_room.emit()


@rpc("authority", "reliable")
func sc_game_starting(countdown: int) -> void:
	if multiplayer.is_server(): return
	GameLog.info("client", "game starting in %ds" % countdown)
	game_starting.emit(countdown)


@rpc("authority", "reliable")
func sc_game_started(room_id: int, max_team_size: int, seed_value: int) -> void:
	if multiplayer.is_server(): return
	GameLog.info("client", "game started room=%d max_team_size=%d seed=%d" % [room_id, max_team_size, seed_value])
	seed(seed_value)
	var room_node: Node = _ensure_room_mirror(room_id)
	# 清理已有的 World（重连 / 重启情况）
	var existing: Node = room_node.get_node_or_null("World")
	if existing != null:
		existing.queue_free()
	var world = _WORLD_SCENE.instantiate()
	world.name = "World"
	world.max_team_size = max_team_size
	world.auto_spawn_on_ready = false
	world.world_seed = seed_value
	room_node.add_child(world, true)
	# 切换当前场景到「游戏中」占位页，避免 RoomPage UI 遮挡 world
	SceneManager.change_scene("multiplayer_in_game_page")
	game_started.emit(seed_value)


@rpc("authority", "reliable")
func sc_game_over(winning_team_id: int, stats: Dictionary) -> void:
	if multiplayer.is_server(): return
	var my_team: int = Session.team_id
	var is_win: bool = (winning_team_id == my_team)
	Session.last_game_result = {
		"winning_team": winning_team_id,
		"my_team": my_team,
		"is_win": is_win,
		"stats": stats,
	}
	GameLog.info("client", "game over; winning_team=%d is_win=%s" % [winning_team_id, str(is_win)])
	game_over.emit(winning_team_id, stats)


@rpc("authority", "reliable")
func sc_room_reset() -> void:
	if multiplayer.is_server(): return
	GameLog.info("client", "room reset")
	# 销毁本地 world，回到 room_page
	var room_id: int = Session.room_id
	if room_id > 0:
		var net_root: Node = get_tree().root.get_node_or_null(_NET_ROOT_NAME)
		if net_root != null:
			var rooms: Node = net_root.get_node_or_null("Rooms")
			if rooms != null:
				var room_node: Node = rooms.get_node_or_null("Room_%d" % room_id)
				if room_node != null:
					var world: Node = room_node.get_node_or_null("World")
					if world != null:
						world.queue_free()
	Session.is_ready = false
	Session.hud = null
	room_reset.emit()
	SceneManager.change_scene("multiplayer_room_page")


# ===================== Internal =====================

func _sync_self_from_snapshot(snapshot: Dictionary) -> void:
	if not snapshot.has("players"): return
	for p in snapshot.players:
		if int(p.peer_id) == Session.peer_id:
			Session.team_id = int(p.team_id)
			Session.is_ready = bool(p.ready)
			return
