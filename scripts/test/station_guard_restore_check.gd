extends SceneTree

## Headless：太空站被毁时守卫暂停围绕；恢复后重新生效并弹出卡住的飞船。

const STATION_SCENE: PackedScene = preload("res://scene/entity/building/space_station.tscn")
const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const _Pilot := preload("res://scripts/entity/ship/npc/npc_pilot.gd")
const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")

var _station: SpaceStation
var _guard: Ship
var _npc


func _initialize() -> void:
	_station = STATION_SCENE.instantiate() as SpaceStation
	_station.team_id = 0
	root.add_child(_station)
	_guard = SHIP_SCENE.instantiate() as Ship
	_guard.team_id = 0
	root.add_child(_guard)
	_npc = _Pilot.new()
	_npc.set_guard_target(_station)
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var failures: PackedStringArray = []
	if _npc.live_guard_target() != _station:
		failures.append("guard should track live station")
	_station.hit(_station.hp_max)
	if not _station.is_destroyed:
		failures.append("station should be destroyed")
	if _npc.live_guard_target() != null:
		failures.append("destroyed station should not be a live guard target")
	if _npc.guard_target != _station:
		failures.append("guard_target ref should remain for restore")
	_guard.global_position = _station.global_position
	_station.restore()
	if _npc.live_guard_target() != _station:
		failures.append("restored station should be live guard target again")
	var q: Dictionary = _Hull.query_body(_station, _guard.global_position, _guard.hull_radius())
	if float(q.get("sdf", 0.0)) < 0.0:
		failures.append("restore should eject overlapping guard ship")
	if failures.is_empty():
		print("station_guard_restore_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("station_guard_restore_check: " + line)
		quit(1)
