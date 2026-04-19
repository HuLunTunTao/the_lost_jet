extends RefCounted

const NET_ROOT_NAME: String = "NetRoot"
const DEFAULT_PORT: int = 43003
const MAX_CLIENTS: int = 128

const SERVER_ROOT_SCENE: String = "res://scene/net/server_root.tscn"


static func start(port: int, headless: bool) -> void:
	GameLog.info("net", "starting ENet server on port %d (headless=%s)" % [port, str(headless)])
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: int = peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		GameLog.error("net", "create_server failed: err=%d" % err)
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.get_multiplayer().multiplayer_peer = peer
	GameLog.info("net", "ENet listening on %d (max_clients=%d)" % [port, MAX_CLIENTS])

	# NetRoot / Rooms（持久化，挂在 /root 下作为 current_scene 的兄弟）
	var existing: Node = tree.root.get_node_or_null(NET_ROOT_NAME)
	if existing != null:
		existing.queue_free()
	var net_root: Node = Node.new()
	net_root.name = NET_ROOT_NAME
	tree.root.add_child(net_root)
	var rooms: Node = Node.new()
	rooms.name = "Rooms"
	net_root.add_child(rooms)
	LobbyServer.rooms_container = rooms
	GameLog.info("net", "NetRoot created at /root/%s" % NET_ROOT_NAME)

	if headless:
		GameLog.info("net", "running in headless mode; dashboard skipped")
		_start_headless_heartbeat(tree)
	else:
		var scene: PackedScene = load(SERVER_ROOT_SCENE)
		if scene == null:
			GameLog.error("net", "failed to load server_root scene: %s" % SERVER_ROOT_SCENE)
			return
		tree.change_scene_to_packed(scene)
		GameLog.info("net", "dashboard loaded (server_root.tscn)")


static func _start_headless_heartbeat(tree: SceneTree) -> void:
	var timer: Timer = Timer.new()
	timer.wait_time = 30.0
	timer.autostart = true
	timer.one_shot = false
	timer.timeout.connect(func() -> void:
		var peer_count: int = LobbyServer.peers.size()
		var room_count: int = LobbyServer.rooms_container.get_child_count() if LobbyServer.rooms_container != null else 0
		GameLog.info("heartbeat", "peers=%d rooms=%d" % [peer_count, room_count])
	)
	tree.root.add_child(timer)
