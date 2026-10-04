class_name MissileWeapon
extends Weapon

## 按住从机头拉锁定线，松开锁敌对目标，点按齐射 6 发追该目标。
## 发射方式是 MISSILE；伤害类型是 EXPLOSIVE。点防拦截本轮不做。

const MISSILE_SCENE: PackedScene = preload("res://scene/entity/ship/homing_missile.tscn")
const VOLLEY_COUNT := 6
## 相邻两枚至少差这么多度，否则从中点齐射会叠成一束。
const STEP_DEG := 30.0
## 已锁定后再按住超过这个时间，视为换锁而不是发射。
const TAP_HOLD_SEC := 0.16
## 船体层 2 + 障碍/建筑层 4。
const LOCK_MASK := 6

var display_name: String = "制导导弹"
var damage: int = 40
var missile_speed: float = 320.0
var blast_radius: float = 52.0
var max_range: float = 850.0
var lock_target: Combatant
var is_painting: bool = false
var paint_from: Vector2 = Vector2.ZERO
var paint_to: Vector2 = Vector2.ZERO

var _was_held: bool = false
var _tap_pending: bool = false
var _tap_time: float = 0.0


func configure_from_loadout(def: WeaponLoadout, fallback_bullet_scene: PackedScene = null) -> void:
	super.configure_from_loadout(def, fallback_bullet_scene)
	if def == null:
		return
	if def.damage > 0:
		damage = def.damage
	if def.bullet_speed > 0:
		missile_speed = float(def.bullet_speed)
	if def.max_range > 0.0:
		max_range = def.max_range


func has_lock() -> bool:
	return Combatant.live(lock_target) != null


func peek_hostile(owner_ship: Node, direction: Vector2, team_id: int) -> Combatant:
	return _ray_hostile(owner_ship, direction, team_id)


func lock_status_text() -> String:
	if has_lock():
		return "已锁定"
	if is_painting:
		return "瞄准中"
	return ""


func try_fire(owner_ship: Node, direction: Vector2, team_id: int) -> bool:
	_refresh_lock(owner_ship)
	if not has_lock():
		return false
	return super.try_fire(owner_ship, direction, team_id)


func tick_trigger(owner_ship: Node, direction: Vector2, team_id: int, held: bool, delta: float = -1.0) -> bool:
	if delta <= 0.0:
		delta = get_process_delta_time()
		if delta <= 0.0:
			delta = 1.0 / 60.0
	_refresh_lock(owner_ship)
	var launched := false
	if _tap_pending:
		if not held:
			_tap_pending = false
			_was_held = false
			launched = try_fire(owner_ship, direction, team_id)
			is_painting = false
			_update_paint_line(owner_ship, direction, false)
			return launched
		_tap_time += delta
		if _tap_time < TAP_HOLD_SEC:
			_was_held = true
			_update_paint_line(owner_ship, direction, false)
			return false
		_tap_pending = false
		is_painting = true
		_paint(owner_ship, direction)
		_was_held = true
		return false
	if held:
		if has_lock() and not _was_held:
			_tap_pending = true
			_tap_time = delta
			if _tap_time >= TAP_HOLD_SEC:
				_tap_pending = false
				is_painting = true
				_paint(owner_ship, direction)
			else:
				is_painting = false
				_update_paint_line(owner_ship, direction, false)
		else:
			is_painting = true
			_paint(owner_ship, direction)
	else:
		if _was_held and is_painting:
			lock_target = _ray_hostile(owner_ship, direction, team_id)
		is_painting = false
		_update_paint_line(owner_ship, direction, false)
	_was_held = held
	return launched


func _do_fire(owner_ship: Node, direction: Vector2, team_id: int) -> void:
	var origin := _origin_of(owner_ship)
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	var target := Combatant.live(lock_target)
	for i in VOLLEY_COUNT:
		_spawn_missile(origin, facing.rotated(yaw_for_index(i)), team_id, target, owner_ship)
	_clear_lock()


## 6 发时相对朝向为 -75°…+75°，保证相邻 30°。
static func yaw_for_index(index: int) -> float:
	return deg_to_rad((float(index) - float(VOLLEY_COUNT - 1) * 0.5) * STEP_DEG)


func _spawn_missile(origin: Vector2, fly_dir: Vector2, team_id: int, target: Combatant, owner_ship: Node) -> void:
	var started := _Probe.begin()
	if OS.get_environment("COMBAT_MISSILE_BACKEND").to_lower() == "batch":
		_spawn_batch(origin, fly_dir, team_id, target, owner_ship)
		_Probe.end(&"MissileWeapon.spawn", started)
		return
	var packed := _selected_missile_scene()
	if packed == null:
		if is_inside_tree():
			get_tree().quit(2)
		return
	var missile := packed.instantiate()
	var host := get_tree().current_scene if is_inside_tree() else null
	if host == null and owner_ship is Node and (owner_ship as Node).is_inside_tree():
		host = (owner_ship as Node).get_tree().current_scene
		if host == null:
			host = (owner_ship as Node).get_tree().root
	if host:
		host.add_child(missile, true)
	elif is_inside_tree():
		get_tree().root.add_child(missile, true)
	if missile.has_method("setup"):
		missile.setup(origin, fly_dir, team_id, damage, missile_speed, damage_type, blast_radius, target, owner_ship)
	_Probe.end(&"MissileWeapon.spawn", started)


func _origin_of(owner_ship: Node) -> Vector2:
	if owner_ship is Node2D:
		return (owner_ship as Node2D).global_position
	return global_position


func _refresh_lock(owner_ship: Node) -> void:
	var live := Combatant.live(lock_target)
	if live == null:
		if lock_target != null:
			_clear_lock()
		return
	if owner_ship is Node2D and (owner_ship as Node2D).global_position.distance_to(live.global_position) > max_range:
		_clear_lock()


func _clear_lock() -> void:
	lock_target = null
	_tap_pending = false


func _paint(owner_ship: Node, direction: Vector2) -> void:
	_update_paint_line(owner_ship, direction, true)


func _ray_hostile(owner_ship: Node, direction: Vector2, team_id: int) -> Combatant:
	var hit := _ray_first(owner_ship, direction)
	if hit.is_empty():
		return null
	var collider: Variant = hit.get("collider")
	if not (collider is Combatant):
		return null
	var other := collider as Combatant
	if Combatant.live(other) == null or other == owner_ship:
		return null
	if other.team_id == team_id:
		return null
	var origin := _muzzle_of(owner_ship, direction)
	if origin.distance_to(other.global_position) > max_range:
		return null
	return other


func _ray_first(owner_ship: Node, direction: Vector2) -> Dictionary:
	if owner_ship == null or not (owner_ship is Node2D) or not owner_ship.is_inside_tree():
		return {}
	var world := (owner_ship as Node2D).get_world_2d()
	if world == null:
		return {}
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	var start := _muzzle_of(owner_ship, facing)
	var query := PhysicsRayQueryParameters2D.create(start, start + facing * max_range)
	query.collision_mask = LOCK_MASK
	query.collide_with_areas = false
	if owner_ship is CollisionObject2D:
		query.exclude = [(owner_ship as CollisionObject2D).get_rid()]
	return world.direct_space_state.intersect_ray(query)


func _muzzle_of(owner_ship: Node, direction: Vector2) -> Vector2:
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	var nose := 8.0
	if owner_ship is Ship:
		nose = (owner_ship as Ship).hull_radius() + 4.0
	return _origin_of(owner_ship) + facing * nose


func _update_paint_line(owner_ship: Node, direction: Vector2, show: bool) -> void:
	# 线不挂世界节点，只留给本机操作者 HUD 画。
	if not show:
		return
	var facing := direction.normalized() if direction.length_squared() > 0.0001 else Vector2.RIGHT
	paint_from = _muzzle_of(owner_ship, facing)
	paint_to = paint_from + facing * max_range
	var hit := _ray_first(owner_ship, facing)
	if not hit.is_empty() and hit.has("position"):
		paint_to = hit["position"]


static var _native_scene: PackedScene

static func _selected_missile_scene() -> PackedScene:
	var backend := OS.get_environment("COMBAT_MISSILE_BACKEND").to_lower()
	if backend.is_empty():
		backend = "auto"
	var available := ClassDB.class_exists(&"HomingMissileBody")
	# 新平台保持脚本，显式原生拒绝缺失绑定，避免静默回退冒充验收。
	var native := backend == "native" or (backend == "auto" and OS.get_name() == "macOS" and available)
	if backend not in ["auto", "script", "native"] or (native and not available):
		push_error("missile backend unavailable/invalid: %s" % backend)
		return null
	if not native:
		return MISSILE_SCENE
	if _native_scene == null:
		_native_scene = load("res://scene/entity/ship/native_homing_missile.tscn") as PackedScene
	return _native_scene


func _spawn_batch(origin: Vector2, fly_dir: Vector2, team_id: int, target: Combatant, owner_ship: Node) -> void:
	if not ClassDB.class_exists(&"MissileSimulation"):
		push_error("missile batch class unavailable")
		get_tree().quit(2)
		return
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	var batch := host.get_node_or_null("MissileBatch")
	if batch == null:
		var script := load("res://scripts/entity/ship/missile_batch.gd") as Script
		batch = script.new()
		batch.name = "MissileBatch"
		host.add_child(batch)
	if not batch.launch(origin, fly_dir, team_id, damage, missile_speed, damage_type, blast_radius, target, owner_ship):
		get_tree().quit(2)
