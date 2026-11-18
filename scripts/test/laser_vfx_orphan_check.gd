extends SceneTree

## Headless：舰毁或停火后 LaserVfxBatch 不应残留光束条目（悬空激光根因）。
## 另验证 Ground 的 _ready 晚于船体子节点时，LaserBeam2D 首次开火必须补上合批并丢掉本地 GPUParticles。

const _Assert := preload("res://scripts/test/check_assert.gd")

const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const DEFAULT_LOADOUT: ShipLoadout = preload("res://resource/ship/default_ship_loadout.tres")
const _BatchScript: GDScript = preload("res://scripts/vfx/laser_vfx_batch.gd")


## 复现生产顺序：船体是 Ground 的场景子节点，子节点 _ready 先跑，
## Ground._ready 才创建 LaserVfxBatch，因此 LaserBeam2D._ready 时合批还不存在。
class GroundWithShip extends Ground:
	var ship: Ship
	## 船体 _ready（即 LaserBeam2D._ready）当时能否找到合批；生产顺序下应为 null。
	var beam_ready_batch

	func _ready() -> void:
		ship = SHIP_SCENE.instantiate() as Ship
		ship.loadout = DEFAULT_LOADOUT
		ship.use_player_pilot = false
		ship.npc_profile = null
		# 先加船体再走 Ground._ready：子节点 _ready 先跑，此时还没有 LaserVfxBatch。
		add_child(ship)
		beam_ready_batch = (ship.get_node("RotationNode/WeaponSlot1/Weapon/LaserBeam2D") as LaserBeam2D)._batch
		super._ready()

	func bind_player_hud() -> void:
		pass


var _ground: Node2D
var _batch
var _failures: PackedStringArray = []
var _death_beam_id: int = 0
var _lazy_ground: GroundWithShip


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
	_Assert.keep(not (_batch._beams.size() <= 0), "beam not registered in batch after fire", _failures)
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
	_Assert.keep(not (_batch._beams.size() > 0), "beam still in batch after clean stop: count=%d" % _batch._beams.size(), _failures)
	# 先清掉本 case 的 Ground：它的 LaserVfxBatch 还在组里，否则懒解析会误绑到它。
	_ground.free()
	_batch = null
	_start_lazy_batch_case()


func _start_lazy_batch_case() -> void:
	_lazy_ground = GroundWithShip.new()
	root.add_child(_lazy_ground)
	process_frame.connect(_lazy_batch_ready, CONNECT_ONE_SHOT)


func _lazy_batch_ready() -> void:
	var beam := _lazy_ground.ship.get_node_or_null("RotationNode/WeaponSlot1/Weapon/LaserBeam2D") as LaserBeam2D
	if beam == null:
		_failures.append("lazy: no LaserBeam2D")
		_finish_all()
		return
	_Assert.keep(not (_lazy_ground.beam_ready_batch != null), "lazy: beam resolved batch during _ready (test no longer reproduces production order)", _failures)
	_Assert.keep(not (beam._batch != null), "lazy: beam already batched before first fire", _failures)
	if _lazy_ground.laser_vfx_batch == null:
		_failures.append("lazy: Ground did not create LaserVfxBatch")
		_finish_all()
		return
	_Assert.keep(_lazy_ground.ship.weapon_slots[1].try_fire(Vector2.RIGHT, _lazy_ground.ship.team_id), "lazy: first W try_fire failed", _failures)
	# 光束条目由 LaserBeam2D._physics_process 写入，等一个物理帧再断言。
	physics_frame.connect(_lazy_batch_fired, CONNECT_ONE_SHOT)


func _lazy_batch_fired() -> void:
	process_frame.connect(_lazy_batch_settled, CONNECT_ONE_SHOT)


func _lazy_batch_settled() -> void:
	var beam := _lazy_ground.ship.get_node_or_null("RotationNode/WeaponSlot1/Weapon/LaserBeam2D") as LaserBeam2D
	var batch = _lazy_ground.laser_vfx_batch
	if beam._batch == null:
		_failures.append("lazy: beam never joined LaserVfxBatch on first fire")
	elif beam._batch != batch:
		_failures.append("lazy: beam joined a foreign LaserVfxBatch")
	_Assert.keep(not (batch._beams.size() <= 0), "lazy: no beam registered in batch after fire", _failures)
	_Assert.keep(not (beam.get("casting_particles") != null or beam.get("beam_particles") != null), "lazy: local GPUParticles still attached, batched beam would double-emit", _failures)
	_finish_all()


func _finish_all() -> void:
	if _failures.is_empty():
		print("laser_vfx_orphan_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("laser_vfx_orphan_check: " + line)
		quit(1)
