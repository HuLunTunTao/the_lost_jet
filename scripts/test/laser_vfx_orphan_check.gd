extends SceneTree

## Headless：舰毁或停火后 LaserVfxBatch 不应残留光束条目（悬空激光根因）。

const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const _BatchScript: GDScript = preload("res://scripts/vfx/laser_vfx_batch.gd")

var _ground: Node2D
var _batch
var _failures: PackedStringArray = []
var _death_beam_id: int = 0


func _initialize() -> void:
	_ground = Node2D.new()
	_ground.add_to_group(&"ground")
	_batch = _BatchScript.new()
	_batch.name = "LaserVfxBatch"
	_ground.add_child(_batch)
	_ground.set("laser_vfx_batch", _batch)
	root.add_child(_ground)
	process_frame.connect(_after_ready, CONNECT_ONE_SHOT)


func _after_ready() -> void:
	var player: Ship = SHIP_SCENE.instantiate() as Ship
	player.use_player_pilot = false
	player.npc_profile = null
	_ground.add_child(player)
	process_frame.connect(_after_ship_ready, CONNECT_ONE_SHOT)


func _after_ship_ready() -> void:
	var player: Ship = _ground.get_child(1) as Ship
	var w_slot: WeaponSlot = player.weapon_slots[1]
	if not w_slot.try_fire(Vector2.RIGHT, player.team_id):
		_failures.append("try_fire failed")
		_start_clean_stop_case()
		return
	physics_frame.connect(_after_fire_physics, CONNECT_ONE_SHOT)


func _after_fire_physics() -> void:
	physics_frame.connect(_after_fire_before_death, CONNECT_ONE_SHOT)


func _after_fire_before_death() -> void:
	var player: Ship = _ground.get_child(1) as Ship
	var beam := (player.weapon_slots[1].weapon as LaserWeapon).get_node_or_null("LaserBeam2D") as LaserBeam2D
	if _batch._beams.size() <= 0:
		_failures.append("beam not registered in batch after fire")
	_death_beam_id = beam.get_instance_id() if beam else 0
	player.free()
	process_frame.connect(_after_ship_death, CONNECT_ONE_SHOT)


func _after_ship_death() -> void:
	if _batch._beams.size() > 0:
		_failures.append(
			"orphan beam after ship.free: count=%d id %d present=%s"
			% [_batch._beams.size(), _death_beam_id, _batch._beams.has(_death_beam_id)]
		)
	_start_clean_stop_case()


func _start_clean_stop_case() -> void:
	_batch._beams.clear()
	for child in _ground.get_children():
		if child != _batch:
			child.free()
	var player: Ship = SHIP_SCENE.instantiate() as Ship
	player.use_player_pilot = false
	player.npc_profile = null
	_ground.add_child(player)
	process_frame.connect(_clean_stop_ready, CONNECT_ONE_SHOT)


func _clean_stop_ready() -> void:
	var player: Ship = _ground.get_child(1) as Ship
	player.weapon_slots[1].try_fire(Vector2.RIGHT, player.team_id)
	physics_frame.connect(_clean_stop_fire, CONNECT_ONE_SHOT)


func _clean_stop_fire() -> void:
	var player: Ship = _ground.get_child(1) as Ship
	var laser: LaserWeapon = player.weapon_slots[1].weapon as LaserWeapon
	laser._set_casting(false, player.team_id)
	process_frame.connect(_finish, CONNECT_ONE_SHOT)


func _finish() -> void:
	if _batch._beams.size() > 0:
		_failures.append("beam still in batch after clean stop: count=%d" % _batch._beams.size())
	if _failures.is_empty():
		print("laser_vfx_orphan_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("laser_vfx_orphan_check: " + line)
		quit(1)
