extends Node2D

@onready var multiplayer_spawner: MultiplayerSpawner = $MultiplayerSpawner

# ===================== 🌍 地图参数 =====================
var min_x = 0
var max_x = 1500
var min_y = 0
var max_y = 1500

# ===================== ⚫ 黑洞与区域配置 =====================
const BLACK_HOLE_COUNT := 2
const BLACK_HOLE_MASS: float = 0.3
const REGION_MIN_SIZE := Vector2(200, 200)
const REGION_MAX_SIZE := Vector2(300, 300)
const REGION_PLACEMENT_MAX_ATTEMPTS := 200

# 队伍数量（由 Room 在 instantiate 后设置；legacy 两人模式沿用默认 8）
@export var max_team_size: int = 8

# 是否沿用旧的 Host/Join 2 人流程（client 主动 peer_ready）
@export var is_legacy_flow: bool = true

# Phase 3：new flow 下服务器会延迟手动调 spawn_room_players()，避免 client 世界未建好
@export var auto_spawn_on_ready: bool = true

# 所有分配出来的矩形（前 BLACK_HOLE_COUNT 个给黑洞，剩下给队伍）
var regions: Array[Rect2] = []
# 每队一块
var team_regions: Array[Rect2] = []
# 供 Room / lobby_client 在 instantiate 前注入的玩家名单：[{peer_id, team_id}]
var room_players: Array = []
var player_regions = {}

# ===================== 🌌 节点引用 =====================
@onready var danger_area: ColorRect = $DangerArea
@onready var target_safe_area: ColorRect = $TargetSafeArea
@onready var safe_area: Area2D = $SafeArea
@onready var safe_area_collision_shape = $SafeArea/CollisionShape2D

@onready var down_collision_shape_2d: CollisionShape2D = $GroundBoundary/DownCollisionShape2D
@onready var right_collision_shape_2d: CollisionShape2D = $GroundBoundary/RightCollisionShape2D

# ===================== 📦 场景资源 =====================
var player_scene: PackedScene = preload("res://scene/plane/multiplayer_plane.tscn")
var rock_scene: PackedScene = preload("res://scene/obstacle/rock_with_gravity.tscn")
var fuel_scene: PackedScene = preload("res://scene/item/fuel.tscn")
var black_hole: PackedScene = preload("res://scene/obstacle/black_hole.tscn")

var team_player_id_dict: Dictionary = {}


# ===================== 🚀 初始化 =====================
func _ready():
	adjust_safe_area_instant(Vector2(min_x, min_y), Vector2(max_x, max_y))

	# 🎲 随机生成队伍 + 黑洞出生区
	generate_random_regions()

	multiplayer_spawner.spawn_function = func(data):
		var player = player_scene.instantiate() as multiplayer_plane
		player.is_game_started = true
		player.name = str(data.peer_id)
		player.input_multiplayer_authority = data.peer_id
		player.owner_peer_id = data.peer_id
		player.team_id = int(data.team_id)

		player.position = assign_spawn_position(int(data.team_id))

		if !team_player_id_dict.has(data.team_id):
			team_player_id_dict[data.team_id] = {}
		team_player_id_dict[data.team_id][data.peer_id] = true
		return player

	# HUD：客户端 / 非独立服务器进程才需要。
	# Phase 3 新流程下 room_players 非空 + 服务器进程 == dedicated，不挂 HUD。
	var is_dedicated_server := multiplayer.is_server() and not is_legacy_flow
	if not is_dedicated_server:
		var plane_hud_scene = preload("res://scene/ui_component/plane_hud.tscn")
		var hud = plane_hud_scene.instantiate()
		add_child(hud)
		Session.hud = hud
		Global.hud = hud

	if multiplayer.is_server() and not is_legacy_flow:
		# Phase 3：环境物体立即生成；玩家 spawn 等 LobbyServer 调 spawn_room_players() 再触发
		generate(30, rock_scene)
		generate(10, fuel_scene)
		if auto_spawn_on_ready:
			spawn_room_players()
	elif multiplayer.is_server() and is_legacy_flow:
		# Legacy Host：服务器自己也生成环境物体，并作为玩家 spawn
		generate(30, rock_scene)
		generate(10, fuel_scene)
		if Global.team_id >= 0:
			peer_ready(Global.team_id)

	# Legacy 客户端：通知服务器为自己 spawn
	if is_legacy_flow and not multiplayer.is_server():
		peer_ready.rpc_id(1, Global.team_id)


# Phase 3：由 LobbyServer.start_game 延时调用，以确保 client 的 world 已 instantiate
func spawn_room_players() -> void:
	if not multiplayer.is_server(): return
	for entry in room_players:
		multiplayer_spawner.spawn({"peer_id": int(entry.peer_id), "team_id": int(entry.team_id)})


# ===================== 🌀 区域生成 =====================
func generate_random_regions() -> void:
	var all_map = Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x, max_y - min_y))
	regions.clear()
	team_regions.clear()

	var needed: int = BLACK_HOLE_COUNT + max_team_size
	var attempts: int = 0
	while regions.size() < needed and attempts < REGION_PLACEMENT_MAX_ATTEMPTS:
		attempts += 1
		var candidate = random_region_in(all_map)
		var overlaps := false
		for r in regions:
			if r.intersects(candidate):
				overlaps = true
				break
		if not overlaps:
			regions.append(candidate)

	if regions.size() < needed:
		if has_node("/root/GameLog"):
			GameLog.warn("world", "random region placement failed after %d tries; using grid fallback (needed=%d placed=%d)" % [REGION_PLACEMENT_MAX_ATTEMPTS, needed, regions.size()])
		else:
			print("[world] fallback grid placement for %d regions" % needed)
		regions.clear()
		_fill_regions_grid(all_map, needed)

	# 黑洞
	for i in range(BLACK_HOLE_COUNT):
		var r = regions[i]
		var center = r.position + r.size / 2
		generate_black_hole(center)

	# 队伍出生区
	for t in range(max_team_size):
		team_regions.append(regions[BLACK_HOLE_COUNT + t])


func _fill_regions_grid(area: Rect2, count: int) -> void:
	var cols: int = int(ceil(sqrt(float(count))))
	var rows: int = int(ceil(float(count) / float(cols)))
	var cell_w: float = area.size.x / float(cols)
	var cell_h: float = area.size.y / float(rows)
	var region_size: Vector2 = Vector2(
		min(REGION_MIN_SIZE.x, cell_w * 0.8),
		min(REGION_MIN_SIZE.y, cell_h * 0.8),
	)
	var placed: int = 0
	for row in range(rows):
		for col in range(cols):
			if placed >= count:
				return
			var cell_origin = area.position + Vector2(col * cell_w, row * cell_h)
			var cell_center = cell_origin + Vector2(cell_w, cell_h) * 0.5
			var rect_pos = cell_center - region_size * 0.5
			regions.append(Rect2(rect_pos, region_size))
			placed += 1


func random_region_in(area: Rect2) -> Rect2:
	var size_v = Vector2(
		randf_range(REGION_MIN_SIZE.x, REGION_MAX_SIZE.x),
		randf_range(REGION_MIN_SIZE.y, REGION_MAX_SIZE.y)
	)
	var pos = Vector2(
		randf_range(area.position.x, area.position.x + area.size.x - size_v.x),
		randf_range(area.position.y, area.position.y + area.size.y - size_v.y)
	)
	return Rect2(pos, size_v)


# ===================== 🪨 环境物体 =====================
func generate(num: int, what: PackedScene) -> void:
	for i in range(num):
		var pos: Vector2
		while true:
			var random_x = randf_range(min_x, max_x)
			var random_y = randf_range(min_y, max_y)
			pos = Vector2(random_x, random_y)
			var in_region := false
			for r in regions:
				if r.has_point(pos):
					in_region = true
					break
			if not in_region:
				break

		var node = what.instantiate()
		node.position = pos
		add_child(node, true)

		var random_dir = Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
		var random_speed = randf_range(50.0, 200.0)
		var velocity = random_dir * random_speed
		if node is RigidBody2D:
			node.linear_velocity = velocity
		elif node.has_method("set_velocity"):
			node.set_velocity(velocity)


# ===================== 🚀 玩家出生 =====================
func assign_spawn_position(team_id: int) -> Vector2:
	var t: int = team_id
	if t < 0 or t >= team_regions.size():
		t = 0
	var region: Rect2 = team_regions[t] if team_regions.size() > 0 else Rect2(Vector2.ZERO, Vector2(100, 100))
	return Vector2(
		randf_range(region.position.x, region.position.x + region.size.x),
		randf_range(region.position.y, region.position.y + region.size.y)
	)


# ===================== ⚫ 黑洞生成 =====================
func get_black_holes():
	return $BlackHoles.get_children()


func generate_black_hole(pos: Vector2):
	var black_hole_node = black_hole.instantiate()
	black_hole_node.global_position = pos
	black_hole_node.black_hole_mass = BLACK_HOLE_MASS
	$BlackHoles.add_child(black_hole_node)


# ===================== 🔧 安全区 =====================
func adjust_safe_area_instant(new_pos: Vector2, new_size: Vector2) -> void:
	if target_safe_area and target_safe_area.material:
		target_safe_area.material.set_shader_parameter("rect_global_pos", new_pos)
		target_safe_area.material.set_shader_parameter("rect_global_size", new_size)

	safe_area_pos = new_pos
	safe_area_size = new_size

	down_collision_shape_2d.position = new_pos + new_size
	right_collision_shape_2d.position = new_pos + new_size


func _process(_delta):
	if Input.is_action_just_pressed("p"):
		adjust_target_safe_area.rpc(Vector2(10, 10), Vector2(500, 500), 5)
		await get_tree().create_timer(5).timeout
		adjust_safe_area_rect.rpc(Vector2(10, 10), Vector2(500, 500), 5)
		await get_tree().create_timer(5).timeout
		print("finished")


# ===================== 🔀 Legacy RPC：仅 2 人 Host/Join 路径保留 =====================
@rpc("any_peer", "call_local", "reliable")
func peer_ready(team_id: int):
	if not multiplayer.is_server():
		return
	var sender_id = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = multiplayer.get_unique_id()
	multiplayer_spawner.spawn({"peer_id": sender_id, "team_id": team_id})


@rpc("authority", "call_local")
func adjust_target_safe_area(new_pos: Vector2, new_size: Vector2, total_time: float):
	var tween = get_tree().create_tween()
	tween.parallel().tween_property(target_safe_area.material, "shader_parameter/rect_global_pos", new_pos, total_time)
	tween.parallel().tween_property(target_safe_area.material, "shader_parameter/rect_global_size", new_size, total_time)


@rpc("authority", "call_local")
func adjust_safe_area_rect(new_pos: Vector2, new_size: Vector2, total_time: float):
	var tween = get_tree().create_tween()
	tween.parallel().tween_property(self, "safe_area_pos", new_pos, total_time)
	tween.parallel().tween_property(self, "safe_area_size", new_size, total_time)


var safe_area_pos: Vector2:
	set(pos):
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			var size = shape.extents * 2.0
			safe_area_collision_shape.position = pos + size * 0.5
		if danger_area and danger_area.material:
			danger_area.material.set("shader_parameter/rect_global_pos", pos)
	get:
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			var size = shape.extents * 2.0
			return safe_area_collision_shape.position - size * 0.5
		return Vector2.ZERO


var safe_area_size: Vector2:
	set(size):
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			shape.extents = size * 0.5
			safe_area_collision_shape.position = safe_area_pos + size * 0.5
		if danger_area and danger_area.material:
			danger_area.material.set("shader_parameter/rect_global_size", size)
	get:
		if safe_area_collision_shape.shape is RectangleShape2D:
			var shape := safe_area_collision_shape.shape as RectangleShape2D
			return shape.extents * 2.0
		return Vector2.ZERO


func _on_safe_area_body_exited(body: Node2D) -> void:
	if !is_multiplayer_authority(): return
	if body is multiplayer_plane:
		body.on_safe_area = false
		body.danger_area_hit(5)


func _on_safe_area_body_entered(body: Node2D) -> void:
	if !is_multiplayer_authority(): return
	if body is multiplayer_plane:
		body.on_safe_area = true
