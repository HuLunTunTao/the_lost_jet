extends SceneTree

## Headless：左右各 5 座同尺寸炮台；Q/W 两槽；能打非同队舰。

const STATION_SCENE := preload("res://scene/entity/building/space_station.tscn")
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const PROJECTILE_PATH := "res://scripts/entity/ship/projectile_weapon.gd"
const LASER_PATH := "res://scripts/entity/ship/laser_weapon.gd"
const TURRET_SCALE := Vector2(0.56, 0.56)

var _station: SpaceStation
var _enemy: Ship
var _failures: PackedStringArray = []


func _initialize() -> void:
	_station = STATION_SCENE.instantiate() as SpaceStation
	if _station == null:
		_failures.append("space_station.tscn is not a SpaceStation")
		_finish()
		return
	_station.team_id = 0
	root.add_child(_station)
	# SceneTree -s 里 add_child 的 _ready 会延到第一帧，不能在这里读槽位。
	physics_frame.connect(_after_ready, CONNECT_ONE_SHOT)


func _after_ready() -> void:
	if _station.get_node_or_null("Hull") == null:
		_failures.append("missing Hull")
	var left: Array[StationTurret] = []
	var right: Array[StationTurret] = []
	var turrets: Array[StationTurret] = []
	for child in _station.get_children():
		if child is StationTurret:
			var turret := child as StationTurret
			turrets.append(turret)
			if String(turret.name).begins_with("TurretLeft"):
				left.append(turret)
			elif String(turret.name).begins_with("TurretRight"):
				right.append(turret)
	if left.size() != 5:
		_failures.append("left turrets=%d, expected 5" % left.size())
	if right.size() != left.size():
		_failures.append("right turrets=%d, expected %d" % [right.size(), left.size()])
	for turret in turrets:
		if turret.scale != TURRET_SCALE:
			_failures.append("%s scale=%s, expected %s" % [turret.name, turret.scale, TURRET_SCALE])
			break
		if turret.weapon_slots.size() != 2:
			_failures.append("%s slots=%d, expected 2" % [turret.name, turret.weapon_slots.size()])
			break
		var q: Variant = turret.weapon_slots[0].get("weapon")
		var w: Variant = turret.weapon_slots[1].get("weapon")
		if q == null or not is_instance_valid(q) or q.get_script() == null:
			_failures.append("%s missing Q" % turret.name)
			break
		if q.get_script().resource_path != PROJECTILE_PATH:
			_failures.append("%s Q is %s" % [turret.name, q.get_script().resource_path])
			break
		if w == null or not is_instance_valid(w) or w.get_script() == null:
			_failures.append("%s missing W" % turret.name)
			break
		if w.get_script().resource_path != LASER_PATH:
			_failures.append("%s W is %s" % [turret.name, w.get_script().resource_path])
			break
	if left.size() == 5 and right.size() == 5:
		var ys: Array[float] = []
		for turret in left:
			ys.append(turret.position.y)
		ys.sort()
		var step := ys[1] - ys[0]
		for i in range(2, ys.size()):
			if absf((ys[i] - ys[i - 1]) - step) > 0.5:
				_failures.append("left turret y not regular: %s" % ys)
				break
		if absf(left[0].position.x + right[0].position.x) > 0.5:
			_failures.append("left/right should be mirrored on x")
	var portal := _station.get_node_or_null("Portal") as Area2D
	if portal == null:
		_failures.append("missing Portal Area2D")
	_enemy = SHIP_SCENE.instantiate() as Ship
	_enemy.name = "ProbeHostile"
	_enemy.team_id = 1
	_enemy.global_position = Vector2(560, 0)
	root.add_child(_enemy)
	_station.notify_gate(_enemy, "enter")
	physics_frame.connect(_wait_fire.bind(90), CONNECT_ONE_SHOT)


func _wait_fire(frames_left: int) -> void:
	if _enemy == null:
		_failures.append("enemy missing")
		_finish()
		return
	if _enemy.hp < _enemy.hp_max:
		_finish()
		return
	if frames_left <= 0:
		_failures.append("turrets never damaged a hostile ship")
		_finish()
		return
	physics_frame.connect(_wait_fire.bind(frames_left - 1), CONNECT_ONE_SHOT)


func _finish() -> void:
	if _failures.is_empty():
		print("space_station_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("space_station_check: " + line)
		quit(1)
