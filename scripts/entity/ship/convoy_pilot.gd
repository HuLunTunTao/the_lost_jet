class_name ConvoyPilot
extends Pilot

const CRUISE_SPEED := 150.0
# 畅通时两次查询间最多巡航 15 px；绕行时更快重新检查原航线。
const CLEAR_INTERVAL := 0.1
const DETOUR_INTERVAL := 0.05
const MAX_PROBE_TRAVEL := CRUISE_SPEED * CLEAR_INTERVAL

var waypoint: Vector2
var _navigation: RefCounted
var _probe_left := 0.0
var _last_waypoint := Vector2.INF
var _last_probe_position := Vector2.INF
var _detour := Vector2.ZERO
var _touching := false


func _ready() -> void:
	_navigation = ClassDB.instantiate(&"NpcController") as RefCounted
	if _navigation == null or not _navigation.has_method(&"avoid_motion"):
		push_error("ConvoyPilot 需要带有 avoid_motion 的原生 NpcController，请重新构建战斗扩展")
		_navigation = null


func poll_command(node: Node2D) -> ShipCommand:
	command.brake_strength = 0.0
	if _navigation == null:
		command.thrusting = false
		return command
	var ship := node as Ship
	var direction := (waypoint - ship.global_position).normalized()
	# 预测沿航线的碰撞，不能拿抵消惯性的喷气方向当作航向。
	var direct := direction * CRUISE_SPEED
	var touching := ship.get_slide_collision_count() > 0
	_probe_left -= get_physics_process_delta_time() if Engine.is_in_physics_frame() else get_process_delta_time()
	var travel_sq := ship.global_position.distance_squared_to(_last_probe_position)
	var moved_far := travel_sq >= MAX_PROBE_TRAVEL * MAX_PROBE_TRAVEL
	if _probe_left <= 0.0 or moved_far or waypoint != _last_waypoint or (touching and not _touching):
		var course: Vector2 = _navigation.call(&"avoid_motion", ship, direct)
		_detour = Vector2.ZERO if course == direct else course
		_probe_left = CLEAR_INTERVAL if _detour == Vector2.ZERO else DETOUR_INTERVAL
		_last_waypoint = waypoint
		_last_probe_position = ship.global_position
	_touching = touching
	var desired := direct if _detour == Vector2.ZERO else _detour
	var correction := desired - ship.velocity
	# 只有惯性明显妨碍转向或超速时才刹车。低速松开，避免绕障时误入倒车。
	var speed := ship.velocity.length()
	if speed > CRUISE_SPEED + 8.0 or (speed > 40.0 and ship.velocity.dot(desired) < speed * CRUISE_SPEED * 0.4):
		command.brake_strength = clampf((speed - CRUISE_SPEED) / 40.0, 0.25, 1.0) if _detour == Vector2.ZERO else 1.0
		command.thrusting = false
		command.aim_direction = desired.normalized()
		return command
	command.thrusting = correction.length_squared() > 16.0
	command.aim_direction = correction.normalized() if command.thrusting else desired.normalized()
	return command
