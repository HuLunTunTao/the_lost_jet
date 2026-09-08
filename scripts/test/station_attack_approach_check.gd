extends SceneTree

## 进攻意图：目标被太空站挡住时，应进入绕障接近（allow_fire=false）。

const STATION_SCENE: PackedScene = preload("res://scene/entity/building/space_station.tscn")
const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")

var _station: SpaceStation
var _enemy: Ship
var _attacker: Ship
var _frames: int = 0
var _failures: PackedStringArray = []


func _initialize() -> void:
	_station = STATION_SCENE.instantiate() as SpaceStation
	_station.team_id = 0
	_station.position = Vector2(1000, 1000)
	root.add_child(_station)

	_enemy = SHIP_SCENE.instantiate() as Ship
	_enemy.team_id = 0
	_enemy.position = _station.position + Vector2(-620.0, 0.0)
	root.add_child(_enemy)

	_attacker = SHIP_SCENE.instantiate() as Ship
	_attacker.team_id = 1
	_attacker.position = _station.position + Vector2(620.0, 0.0)
	root.add_child(_attacker)

	physics_frame.connect(_on_physics_frame)


func _on_physics_frame() -> void:
	_frames += 1
	if _frames < 3:
		return
	if NpcAttackState._blocking_building(_attacker, _enemy) == null:
		_failures.append("expected station to block horizontal segment")

	var engage := NpcAttackState._engage_goal(_attacker, _enemy, 420.0)
	var approach := NpcAttackState._approach_goal(_attacker, _enemy, engage, null)
	if NpcAttackState._has_engagement_los(_attacker, _enemy, null):
		_failures.append("expected no engagement LOS through station")
	if approach.distance_to(_station.global_position) < NpcHull.hull_extent_radius(_station) + 40.0:
		_failures.append(
			"approach goal too close to station center: dist=%.1f"
			% approach.distance_to(_station.global_position)
		)

	_attacker.global_position = _station.position + Vector2(0.0, 720.0)
	if not NpcAttackState._has_engagement_los(_attacker, _enemy, null):
		_failures.append("expected clear LOS from above-station flank")

	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("station_attack_approach_check: OK")
		quit(0)
	else:
		for f in _failures:
			push_error("station_attack_approach_check: " + f)
		quit(1)
