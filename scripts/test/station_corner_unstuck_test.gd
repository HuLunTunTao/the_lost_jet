extends SceneTree

## 专门验证飞船在太空站凹槽死角（Corner Trap）和炮台攻击时的脱困能力。

const STATION_SCENE: PackedScene = preload("res://scene/entity/building/space_station.tscn")
const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const PROFILE_AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")
const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")

var _station: SpaceStation
var _test_ship: Ship
var _frames: int = 0
var _initial_pos: Vector2
var _failed: bool = false
var _error_msg: String = ""


func _initialize() -> void:
	_station = STATION_SCENE.instantiate() as SpaceStation
	_station.team_id = 0
	_station.position = Vector2(1000, 1000)
	root.add_child(_station)

	# 禁用太空站所有炮台开火，专注测试 AI 避障与脱困运动
	for child in _station.get_children():
		if child is Combatant:
			child.set_meta(&"bench_block_fire", true)

	# 把飞船放置在太空站最致命的 90 度凹角口袋：
	# 太空站 scale 是 (2, 2)
	# 局部坐标 (-217.5, 41.3) 在世界坐标下为 (1000 - 435, 1000 + 82.6) = (565, 1082.6)
	_test_ship = SHIP_SCENE.instantiate() as Ship
	_test_ship.name = "TrappedAttacker"
	_test_ship.team_id = 1
	_test_ship.npc_profile = PROFILE_AGGRESSIVE
	_initial_pos = _station.position + Vector2(-217.5, 41.3) * 2.0
	_test_ship.position = _initial_pos
	root.add_child(_test_ship)

	physics_frame.connect(_on_physics_frame)


func _on_physics_frame() -> void:
	_frames += 1
	if not is_instance_valid(_test_ship) or _test_ship.is_dead:
		_failed = true
		_error_msg = "Ship died prematurely"
		_finish()
		return

	var pilot = _test_ship.get_node_or_null("Pilot") as NpcPilot
	if pilot != null and pilot.perception != null:
		var turret = _station.get_node_or_null("TurretLeft3") as Combatant
		if turret != null and is_instance_valid(turret):
			pilot.perception.primary_target = turret

	var q: Dictionary = _Hull.query_body(_station, _test_ship.global_position, _test_ship.hull_radius())
	var sdf: float = float(q.get("sdf", 100.0))
	var dist_to_center := _test_ship.global_position.distance_to(_station.global_position)
	var spd := _test_ship.velocity.length()

	# 运行 120 帧（2秒）
	if _frames >= 120:
		# 验证飞船是否成功脱离了内凹口袋：
		if sdf < 5.0 and spd < 35.0:
			_failed = true
			_error_msg = "Ship still stuck in station corner after 120 frames: sdf=%.1f spd=%.1f dist_to_center=%.1f pos=%s" % [
				sdf, spd, dist_to_center, _test_ship.global_position
			]
		elif dist_to_center < 350.0 and spd < 25.0:
			_failed = true
			_error_msg = "Ship failed to escape interior pocket: dist_to_center=%.1f spd=%.1f" % [
				dist_to_center, spd
			]
		else:
			print("station_corner_unstuck_test: PASSED (dist_to_center=%.1f sdf=%.1f spd=%.1f)" % [
				dist_to_center, sdf, spd
			])
		_finish()


func _finish() -> void:
	if _failed:
		push_error("station_corner_unstuck_test: " + _error_msg)
		quit(1)
	else:
		quit(0)
