extends Node

# 服务器端权威状态。仅当进程为服务器时生效。

signal peer_count_changed(count: int)
signal rooms_list_changed()

var rooms_container: Node = null  # 由 ServerBootstrap 设置为 NetRoot/Rooms

var next_room_id: int = 1
var nicknames_taken: Dictionary = {}  # nickname -> true
# peer_id -> { "nickname": String, "room_id": int }
var peers: Dictionary = {}

const _ROOM_SCRIPT: Script = preload("res://scripts/net/room.gd")
const _WORLD_SCENE: PackedScene = preload("res://scene/real_scene/game_scene/multiplayer_ground.tscn")


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


# ===================== Peer lifecycle =====================

func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server(): return
	GameLog.info("lobby", "peer connected: %d" % peer_id)
	peer_count_changed.emit(peers.size())


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server(): return
	GameLog.info("lobby", "peer disconnected: %d" % peer_id)
	if peers.has(peer_id):
		var info: Dictionary = peers[peer_id]
		nicknames_taken.erase(info.nickname)
		var room_id: int = info.get("room_id", -1)
		peers.erase(peer_id)
		if room_id > 0:
			_internal_leave_room(peer_id, room_id, true)
	peer_count_changed.emit(peers.size())


# ===================== Client -> Server RPCs =====================

@rpc("any_peer", "reliable")
func cs_hello(requested_nickname: String) -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	var assigned: String = _allocate_nickname(requested_nickname)
	peers[peer_id] = {"nickname": assigned, "room_id": -1}
	GameLog.info("lobby", "peer %d welcome as '%s'" % [peer_id, assigned])
	LobbyClient.sc_welcome.rpc_id(peer_id, assigned, peer_id)
	peer_count_changed.emit(peers.size())


@rpc("any_peer", "reliable")
func cs_list_rooms() -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	LobbyClient.sc_rooms_snapshot.rpc_id(peer_id, _all_room_summaries())


@rpc("any_peer", "reliable")
func cs_create_room(name_raw: String, max_players_req: int, max_team_size_req: int) -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not peers.has(peer_id):
		_send_error(peer_id, 400, "not_authenticated"); return
	if peers[peer_id].room_id > 0:
		_send_error(peer_id, 409, "already_in_room"); return
	var mp: int = clampi(max_players_req, 2, NetConstants.MAX_ROOM_PLAYERS)
	var mt: int = clampi(max_team_size_req, 2, NetConstants.MAX_ROOM_TEAMS)
	var room_name: String = name_raw.strip_edges()
	if room_name.is_empty():
		room_name = "Room_%d" % next_room_id
	var room := _create_room_internal(room_name, mp, mt, peer_id)
	_internal_join_room(peer_id, room.room_id)


@rpc("any_peer", "reliable")
func cs_join_room(room_id: int) -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not peers.has(peer_id):
		_send_error(peer_id, 400, "not_authenticated"); return
	if peers[peer_id].room_id > 0:
		_send_error(peer_id, 409, "already_in_room"); return
	if not _has_room(room_id):
		_send_error(peer_id, 404, "room_not_found"); return
	var room: Node = _get_room(room_id)
	if room.state != &"waiting":
		_send_error(peer_id, 409, "room_in_game"); return
	if room.players.size() >= room.max_players:
		_send_error(peer_id, 409, "room_full"); return
	_internal_join_room(peer_id, room_id)


@rpc("any_peer", "reliable")
func cs_leave_room() -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not peers.has(peer_id): return
	var room_id: int = peers[peer_id].room_id
	if room_id < 0: return
	_internal_leave_room(peer_id, room_id, false)


@rpc("any_peer", "reliable")
func cs_set_team(team_id_req: int) -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not peers.has(peer_id): return
	var room_id: int = peers[peer_id].room_id
	if room_id < 0: return
	var room: Node = _get_room(room_id)
	if room.state != &"waiting": return
	var team_id: int = clampi(team_id_req, 0, room.max_team_size - 1)
	if room.players[peer_id].team_id == team_id: return
	var per_team_cap: int = max(1, int(ceil(float(room.max_players) / float(room.max_team_size))))
	var count: int = 0
	for pid in room.players:
		if pid != peer_id and room.players[pid].team_id == team_id:
			count += 1
	if count >= per_team_cap:
		_send_error(peer_id, 409, "team_full"); return
	room.players[peer_id].team_id = team_id
	room.players[peer_id].ready = false
	_broadcast_room_snapshot(room)
	_broadcast_room_summary(room_id)


@rpc("any_peer", "reliable")
func cs_set_ready(ready_flag: bool) -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not peers.has(peer_id): return
	var room_id: int = peers[peer_id].room_id
	if room_id < 0: return
	var room: Node = _get_room(room_id)
	if room.state != &"waiting": return
	room.players[peer_id].ready = ready_flag
	_broadcast_room_snapshot(room)


@rpc("any_peer", "reliable")
func cs_request_start() -> void:
	if not multiplayer.is_server(): return
	var peer_id: int = multiplayer.get_remote_sender_id()
	if not peers.has(peer_id): return
	var room_id: int = peers[peer_id].room_id
	if room_id < 0: return
	var room: Node = _get_room(room_id)
	if peer_id != room.creator_peer:
		_send_error(peer_id, 403, "not_room_host"); return
	if room.state != &"waiting":
		_send_error(peer_id, 409, "already_started"); return
	if room.players.size() < 2:
		_send_error(peer_id, 409, "need_at_least_2_players"); return
	for pid in room.players:
		if not room.players[pid].ready:
			_send_error(peer_id, 409, "not_all_ready"); return
	var teams_used: Dictionary = {}
	for pid in room.players:
		teams_used[room.players[pid].team_id] = true
	if teams_used.size() < 2:
		_send_error(peer_id, 409, "need_at_least_2_teams"); return
	# Phase 3：驱动完整开局序列
	room.state = &"in_game"
	GameLog.info("room %d" % room_id, "start_game triggered")
	for pid in room.players:
		LobbyClient.sc_game_starting.rpc_id(pid, 3)
	_broadcast_room_summary(room_id)
	_run_start_sequence(room)


# ===================== Phase 3 开局序列 =====================

func _run_start_sequence(room: Node) -> void:
	# 3 秒倒计时供 UI 渲染
	await get_tree().create_timer(3.0).timeout
	if not is_instance_valid(room): return
	if room.state != &"in_game":
		GameLog.warn("room %d" % room.room_id, "abort start: state changed to %s" % String(room.state))
		return
	# 重置存活状态
	for pid in room.players:
		room.players[pid].alive = true
	# 通知各客户端实例化 world
	var seed_value: int = randi()
	for pid in room.players:
		LobbyClient.sc_game_started.rpc_id(pid, room.room_id, room.max_team_size, seed_value)
	# 服务器侧实例化 world
	var world = _WORLD_SCENE.instantiate()
	world.name = "World"
	world.max_team_size = room.max_team_size
	world.auto_spawn_on_ready = false
	world.world_seed = seed_value
	var players_entries: Array = []
	for pid in room.players:
		players_entries.append({"peer_id": pid, "team_id": room.players[pid].team_id})
	world.room_players = players_entries
	room.add_child(world, true)
	GameLog.info("room %d" % room.room_id, "server world instantiated; waiting for clients to catch up")
	# 等客户端有时间 instantiate 自己的 world
	await get_tree().create_timer(1.5).timeout
	if not is_instance_valid(world) or not is_instance_valid(room): return
	world.spawn_room_players()
	GameLog.info("room %d" % room.room_id, "spawned %d players" % players_entries.size())


# 由 multiplayer_plane.hit() 在服务器端调用（hp<=0 时）
func on_player_died(peer_id: int) -> void:
	if not multiplayer.is_server(): return
	if not peers.has(peer_id): return
	var room_id: int = peers[peer_id].room_id
	if room_id < 0: return
	if not _has_room(room_id): return
	var room: Node = _get_room(room_id)
	if room.state != &"in_game": return
	if not room.players.has(peer_id): return
	if not room.players[peer_id].get("alive", true): return  # 已处理过

	room.players[peer_id].alive = false
	var dead_team: int = int(room.players[peer_id].team_id)
	GameLog.info("room %d" % room_id, "peer %d ('%s') died (team %d)" % [
		peer_id, String(room.players[peer_id].nickname), dead_team,
	])

	# 统计每队存活数
	var team_alive: Dictionary = {}
	for pid in room.players:
		var p: Dictionary = room.players[pid]
		if p.get("alive", true):
			team_alive[int(p.team_id)] = int(team_alive.get(int(p.team_id), 0)) + 1

	var alive_teams: Array = team_alive.keys()
	if alive_teams.size() <= 1:
		var winner: int = -1
		if alive_teams.size() == 1:
			winner = int(alive_teams[0])
		_end_game_for_room(room, winner)


func _end_game_for_room(room: Node, winning_team_id: int) -> void:
	room.state = &"game_over"
	GameLog.info("room %d" % room.room_id, "game over; winning_team=%d" % winning_team_id)
	var stats: Dictionary = _build_game_stats(room)
	for pid in room.players:
		LobbyClient.sc_game_over.rpc_id(pid, winning_team_id, stats)
	_broadcast_room_summary(room.room_id)
	# 8 秒后回到等待大厅
	await get_tree().create_timer(8.0).timeout
	if not is_instance_valid(room): return
	_reset_room(room)


func _build_game_stats(room: Node) -> Dictionary:
	var entries: Array = []
	for pid in room.players:
		var p: Dictionary = room.players[pid]
		entries.append({
			"peer_id": pid,
			"nickname": String(p.nickname),
			"team_id": int(p.team_id),
			"alive": bool(p.get("alive", true)),
		})
	return {"players": entries}


func _reset_room(room: Node) -> void:
	GameLog.info("room %d" % room.room_id, "resetting room to waiting state")
	# 1. 先释放服务器侧 world——MultiplayerSpawner 会给所有客户端广播 despawn
	var world: Node = room.get_node_or_null("World")
	if world != null:
		world.queue_free()
	# 2. 给 despawn 广播 0.3s 飞向客户端；这段时间两端的 spawner 都还活着
	await get_tree().create_timer(0.3).timeout
	if not is_instance_valid(room): return
	# 3. 清空 ready / alive，切回 waiting
	for pid in room.players:
		room.players[pid].ready = false
		room.players[pid].alive = true
	room.state = &"waiting"
	# 4. 现在再通知客户端释放它们本地的 world 外壳
	for pid in room.players:
		LobbyClient.sc_room_reset.rpc_id(pid)
	_broadcast_room_snapshot(room)
	_broadcast_room_summary(room.room_id)


# ===================== Internal =====================

func _allocate_nickname(raw: String) -> String:
	var base: String = _normalize_nickname(raw)
	if not nicknames_taken.has(base):
		nicknames_taken[base] = true
		return base
	var suffix: int = 2
	while true:
		var candidate: String = "%s_%d" % [base, suffix]
		if not nicknames_taken.has(candidate):
			nicknames_taken[candidate] = true
			return candidate
		suffix += 1
	return base


func _normalize_nickname(raw: String) -> String:
	var n: String = raw.strip_edges()
	if n.is_empty():
		return "Player"
	if n.length() > 24:
		n = n.substr(0, 24)
	return n


func _create_room_internal(room_name: String, mp: int, mt: int, creator_peer: int) -> Node:
	var room: Node = Node.new()
	room.set_script(_ROOM_SCRIPT)
	var room_id: int = next_room_id
	next_room_id += 1
	room.name = "Room_%d" % room_id
	room.room_id = room_id
	room.room_name = room_name
	room.max_players = mp
	room.max_team_size = mt
	room.creator_peer = creator_peer
	rooms_container.add_child(room, true)
	GameLog.info("lobby", "room created: id=%d name='%s' creator_peer=%d mp=%d mt=%d" % [
		room_id, room_name, creator_peer, mp, mt
	])
	var summary: Dictionary = _room_summary(room)
	for pid in peers:
		if peers[pid].room_id < 0:
			LobbyClient.sc_room_added.rpc_id(pid, summary)
	rooms_list_changed.emit()
	return room


func _destroy_room_internal(room_id: int) -> void:
	if not _has_room(room_id): return
	var room: Node = _get_room(room_id)
	var rname: String = room.room_name
	room.queue_free()
	GameLog.info("lobby", "room destroyed: id=%d name='%s'" % [room_id, rname])
	for pid in peers:
		if peers[pid].room_id < 0:
			LobbyClient.sc_room_removed.rpc_id(pid, room_id)
	rooms_list_changed.emit()


func _internal_join_room(peer_id: int, room_id: int) -> void:
	var room: Node = _get_room(room_id)
	var nickname: String = peers[peer_id].nickname
	var auto_team: int = _pick_open_team(room)
	room.players[peer_id] = {"nickname": nickname, "team_id": auto_team, "ready": false, "alive": true}
	peers[peer_id].room_id = room_id
	GameLog.info("room %d" % room_id, "peer %d ('%s') joined; auto team=%d" % [peer_id, nickname, auto_team])
	var snapshot: Dictionary = _room_snapshot(room)
	LobbyClient.sc_join_accepted.rpc_id(peer_id, room_id, snapshot)
	for other_pid in room.players:
		if other_pid == peer_id: continue
		LobbyClient.sc_room_snapshot.rpc_id(other_pid, snapshot)
	_broadcast_room_summary(room_id)
	rooms_list_changed.emit()


func _internal_leave_room(peer_id: int, room_id: int, silent: bool) -> void:
	if not _has_room(room_id): return
	var room: Node = _get_room(room_id)
	if not room.players.has(peer_id): return
	var nick: String = room.players[peer_id].nickname
	room.players.erase(peer_id)
	if peers.has(peer_id):
		peers[peer_id].room_id = -1
	GameLog.info("room %d" % room_id, "peer %d ('%s') left; remaining=%d%s" % [
		peer_id, nick, room.players.size(), (" (disconnect)" if silent else "")
	])
	if not silent:
		LobbyClient.sc_left_room.rpc_id(peer_id)
	if room.players.is_empty():
		_destroy_room_internal(room_id)
		return
	if room.creator_peer == peer_id:
		var pids: Array = room.players.keys()
		room.creator_peer = pids[0]
		GameLog.info("room %d" % room_id, "new host: %d" % room.creator_peer)
	_broadcast_room_snapshot(room)
	_broadcast_room_summary(room_id)
	rooms_list_changed.emit()


func _pick_open_team(room: Node) -> int:
	var counts: Dictionary = {}
	for pid in room.players:
		var t: int = room.players[pid].team_id
		counts[t] = counts.get(t, 0) + 1
	var best_team: int = 0
	var best_count: int = 1_000_000
	for t in range(room.max_team_size):
		var c: int = counts.get(t, 0)
		if c < best_count:
			best_count = c
			best_team = t
	return best_team


func _has_room(room_id: int) -> bool:
	return rooms_container != null and rooms_container.has_node("Room_%d" % room_id)


func _get_room(room_id: int) -> Node:
	return rooms_container.get_node("Room_%d" % room_id)


func _all_room_summaries() -> Array:
	var out: Array = []
	if rooms_container == null: return out
	for child in rooms_container.get_children():
		out.append(_room_summary(child))
	return out


func _room_summary(room: Node) -> Dictionary:
	return {
		"id": room.room_id,
		"name": room.room_name,
		"state": String(room.state),
		"player_count": room.players.size(),
		"max_players": room.max_players,
		"max_team_size": room.max_team_size,
	}


func _room_snapshot(room: Node) -> Dictionary:
	var arr: Array = []
	for pid in room.players:
		arr.append({
			"peer_id": pid,
			"nickname": room.players[pid].nickname,
			"team_id": room.players[pid].team_id,
			"ready": room.players[pid].ready,
		})
	return {
		"id": room.room_id,
		"name": room.room_name,
		"state": String(room.state),
		"max_players": room.max_players,
		"max_team_size": room.max_team_size,
		"creator_peer": room.creator_peer,
		"players": arr,
	}


func _broadcast_room_snapshot(room: Node) -> void:
	var snap: Dictionary = _room_snapshot(room)
	for pid in room.players:
		LobbyClient.sc_room_snapshot.rpc_id(pid, snap)


func _broadcast_room_summary(room_id: int) -> void:
	if not _has_room(room_id): return
	var room: Node = _get_room(room_id)
	var summary: Dictionary = _room_summary(room)
	for pid in peers:
		if peers[pid].room_id < 0:
			LobbyClient.sc_room_summary_changed.rpc_id(pid, summary)
	rooms_list_changed.emit()


func _send_error(peer_id: int, code: int, msg: String) -> void:
	GameLog.warn("lobby", "peer %d err %d: %s" % [peer_id, code, msg])
	LobbyClient.sc_error.rpc_id(peer_id, code, msg)
