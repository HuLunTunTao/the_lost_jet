extends SceneTree

## Headless：护航槽位几何、20s 跟随半径、护卫挡弹次数。

const ESCORT_SCRIPT := preload("res://scripts/entity/ship/npc/npc_escort.gd")
const ESCORT_SCENE := preload("res://scene/test/npc_escort_test.tscn")
const SHIP_DIAMETER := 46.0
const TIME_SCALE := 5.0
const BOOST_HP := 8000
## 约 2s / 20s 游戏时间（60fps × time_scale）。
const WARMUP_FRAMES := 24
const RUN_FRAMES := 240
const MIN_SAMPLES := 80

var _failures: PackedStringArray = []
var _scene: Node
var _frames: int = 0
var _lag_sec: Dictionary = {}
var _orange_hits: int = 0
var _escort_hits: int = 0
var _sample_n: int = 0
var _min_dist: float = INF
var _max_dist: float = 0.0
var _done: bool = false


class CruisePilot extends Pilot:
	var cruise_dir: Vector2 = Vector2.RIGHT
	var cruise_speed: float = 180.0

	func poll_command(ship: Node2D) -> ShipCommand:
		command.aim_direction = cruise_dir
		if ship is Ship:
			command.thrusting = (ship as Ship).speed() < cruise_speed
		else:
			command.thrusting = true
		for i in 4:
			command.fire_slots[i] = false
		return command


func _initialize() -> void:
	_failures.append_array(_check_geometry())
	if not _failures.is_empty():
		_finish()
		return
	_scene = ESCORT_SCENE.instantiate()
	var player := _scene.get_node_or_null("PlayerShip") as Ship
	if player:
		player.use_player_pilot = false
	root.add_child(_scene)
	Engine.time_scale = TIME_SCALE
	process_frame.connect(_poll)


func _check_geometry() -> PackedStringArray:
	var failures: PackedStringArray = []
	var e = ESCORT_SCRIPT.new()
	e.ring_radius = 110.0
	e.threat_arc_deg = 200.0
	e.orbit_speed_deg = 40.0
	e.debug_slot_count = 5
	e.snap_geometry(false)
	var min_pair := INF
	for i in 5:
		for j in range(i + 1, 5):
			var d: float = e.slot_position(i).distance_to(e.slot_position(j))
			min_pair = minf(min_pair, d)
	if min_pair < SHIP_DIAMETER:
		failures.append("ring slot spacing %s < ship diameter %s" % [min_pair, SHIP_DIAMETER])
	var a0: float = e.slot_angle(0)
	e._tick(0.5)
	var a1: float = e.slot_angle(0)
	var da := wrapf(a1 - a0, -PI, PI)
	if da <= 0.0:
		failures.append("orbit angle did not advance: %s -> %s (da=%s)" % [a0, a1, da])
	e.snap_geometry(true, Vector2.RIGHT)
	var half := deg_to_rad(e.threat_arc_deg * 0.5)
	for i in 5:
		var err := absf(wrapf(e.slot_angle(i), -PI, PI))
		if err > half + 0.02:
			failures.append("threat-arc slot %s angle %s deg exceeds half-arc" % [i, rad_to_deg(err)])
	e.free()
	return failures


func _prepare_runtime() -> void:
	var player := _scene.get_node_or_null("PlayerShip") as Ship
	if player == null:
		_failures.append("PlayerShip missing")
		return
	_replace_player_pilot(player)
	player.took_hit.connect(_on_orange_hit)
	_boost_ship(player)
	var escorts := _scene.get_node_or_null("Escorts")
	if escorts:
		for child in escorts.get_children():
			if child is Ship:
				_boost_ship(child)
				(child as Ship).took_hit.connect(_on_escort_hit)
	var enemies := _scene.get_node_or_null("Enemies")
	if enemies:
		for child in enemies.get_children():
			if child is Ship:
				_boost_ship(child)


func _replace_player_pilot(player: Ship) -> void:
	var old := player.get_node_or_null("Pilot")
	var cruise := CruisePilot.new()
	cruise.name = "Pilot"
	if old:
		player.remove_child(old)
		old.queue_free()
	player.add_child(cruise)
	player._pilot = cruise


func _ensure_boosts() -> void:
	if _scene == null or not _scene.is_inside_tree():
		return
	var player := _scene.get_node_or_null("PlayerShip")
	if player is Ship:
		var p := player as Ship
		if not (p._pilot is CruisePilot):
			_replace_player_pilot(p)
		if p.hp_max < BOOST_HP:
			_boost_ship(p)
	for node in _scene.get_tree().get_nodes_in_group("plane"):
		if node is Ship and (node as Ship).hp_max < BOOST_HP:
			_boost_ship(node)


func _boost_ship(ship: Ship) -> void:
	ship.hp_max = BOOST_HP
	ship.hp = BOOST_HP


func _on_orange_hit() -> void:
	_orange_hits += 1


func _on_escort_hit() -> void:
	_escort_hits += 1


func _poll() -> void:
	if _done:
		return
	if _scene == null:
		_failures.append("escort scene missing")
		_finish()
		return
	_frames += 1
	if _frames == 3:
		_prepare_runtime()
	if _frames < WARMUP_FRAMES:
		return
	_ensure_boosts()
	var dt := minf(_scene.get_process_delta_time(), 0.08)
	_sample_follow(dt)
	if _frames >= WARMUP_FRAMES + RUN_FRAMES:
		_eval_runtime()
		_finish()


func _sample_follow(dt: float) -> void:
	var player_node := _scene.get_node_or_null("PlayerShip")
	var escort_node = _scene.get_node_or_null("Escort")
	if player_node == null or escort_node == null or not (player_node is Ship):
		return
	var player := player_node as Ship
	var radius: float = escort_node.ring_radius_px
	if radius < 1.0:
		radius = escort_node.ring_radius
	var lo := radius * 0.5
	var hi := radius * 1.8
	var escorts := _scene.get_node_or_null("Escorts")
	if escorts == null:
		return
	_sample_n += 1
	for child in escorts.get_children():
		if not (child is Ship) or (child as Ship).is_dead:
			continue
		var ship := child as Ship
		var dist := ship.global_position.distance_to(player.global_position)
		_min_dist = minf(_min_dist, dist)
		_max_dist = maxf(_max_dist, dist)
		var key := String(ship.name)
		if dist < lo or dist > hi:
			_lag_sec[key] = float(_lag_sec.get(key, 0.0)) + dt
		if player.is_dead:
			_failures.append("protectee died during escort follow")
			_finish()
			return


func _eval_runtime() -> void:
	print("npc_escort_check follow samples=%s dist=[%.1f, %.1f] orange_hits=%s escort_hits=%s lag=%s" % [
		_sample_n, _min_dist, _max_dist, _orange_hits, _escort_hits, _lag_sec
	])
	if _sample_n < MIN_SAMPLES:
		_failures.append("follow sampler only ran %s times, expected >= %s" % [_sample_n, MIN_SAMPLES])
	for key in _lag_sec:
		if float(_lag_sec[key]) > 3.0:
			_failures.append("%s left the ring for %.2fs (expected <= 3)" % [key, _lag_sec[key]])
	if _escort_hits <= 0:
		_failures.append("escorts took 0 hits, expected to block incoming fire")
	if _orange_hits >= _escort_hits:
		_failures.append("protectee hits %s >= escort hits %s" % [_orange_hits, _escort_hits])


func _finish() -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	if is_instance_valid(_scene):
		_scene.queue_free()
		_scene = null
	if _failures.is_empty():
		print("npc_escort_check: OK")
		quit(0)
	else:
		print("npc_escort_check: FAIL")
		for line in _failures:
			print("  - ", line)
		quit(1)
