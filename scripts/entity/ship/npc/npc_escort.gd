class_name NpcEscort
extends Node2D

## 多船护航：槽位绕保护对象环绕；有威胁时收到迎敌弧上挡子弹。

const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")
const _Roster := preload("res://scripts/ground/combat_roster.gd")

@export var protectee_path: NodePath
@export var members: Array[NodePath] = []
## <=0 时按 guard_offset 与成员包围圆自动算。
@export var ring_radius: float = 0.0
@export var orbit_speed_deg: float = 40.0
@export var threat_arc_deg: float = 200.0
## 有威胁时整段弧小幅摆动，保持运动感。
@export var threat_sway_deg: float = 12.0
@export var engage_radius: float = 900.0
@export var arc_blend_per_sec: float = 1.6
@export var hull_packing: float = 1.35

# 驻留重力井的港区，由战场注入；离港后仍沿用原有环形编队。
var station: SpaceStation
var protectee: Node2D
var protectee_velocity: Vector2 = Vector2.ZERO
var ring_radius_px: float = 90.0
## 保护对象碰撞形外扩量；槽位落在此外扩轮廓上。
var contour_inflate: float = 90.0
## 测试用：>0 时覆盖成员数量（无需真实舰体）。
var debug_slot_count: int = 0

var _ships: Array[Ship] = []
var _orbit_phase: float = 0.0
var _threat_heading: float = 0.0
var _has_threat: bool = false
var _form_blend: float = 0.0
var _sway_phase: float = 0.0
var _assigned_count: int = -1


func _ready() -> void:
	call_deferred("_begin")


func _begin() -> void:
	if not is_inside_tree():
		return
	_resolve_protectee()
	_collect_ships()
	_refresh_radius()
	_assign_slots()


func _process(delta: float) -> void:
	_tick(delta)


func _tick(delta: float) -> void:
	_resolve_protectee()
	_prune_dead()
	_refresh_radius()
	_update_threat(delta)
	_advance_orbit(delta)
	var host := _live_protectee_ship()
	if host:
		protectee_velocity = host.velocity
	else:
		protectee_velocity = Vector2.ZERO


func slot_count() -> int:
	if debug_slot_count > 0:
		return debug_slot_count
	var live := _live_ships().size()
	if live > 0:
		return live
	return maxi(members.size(), 1)


func slot_position(index: int) -> Vector2:
	return protectee_position() + slot_offset(index)


func protectee_position() -> Vector2:
	return _protectee_pos()


func slot_offset(index: int) -> Vector2:
	var ang := slot_angle(index)
	var dir := Vector2.from_angle(ang)
	var host := _live_protectee()
	if host:
		var hit: Vector2 = _Hull.ray_surface_body(host, protectee_position(), dir, contour_inflate)
		return hit - protectee_position()
	return dir * ring_radius_px


func slot_angle(index: int) -> float:
	var ring := _ring_angle(index)
	var arc := _arc_angle(index)
	return lerp_angle(ring, arc, _form_blend)


func snap_geometry(has_threat: bool, threat_dir: Vector2 = Vector2.RIGHT) -> void:
	_has_threat = has_threat
	_form_blend = 1.0 if has_threat else 0.0
	_sway_phase = 0.0
	if ring_radius > 0.0:
		ring_radius_px = ring_radius
	_refresh_inflate()


func _ring_angle(index: int) -> float:
	var n := maxi(slot_count(), 1)
	return _orbit_phase + TAU * float(index) / float(n)


func _arc_angle(index: int) -> float:
	var n := maxi(slot_count(), 1)
	var sway := sin(_sway_phase) * deg_to_rad(threat_sway_deg)
	if n <= 1:
		return _threat_heading + sway
	var span := deg_to_rad(threat_arc_deg)
	var start := _threat_heading - span * 0.5 + sway
	return start + span * float(index) / float(n - 1)


func _protectee_pos() -> Vector2:
	var node := _live_protectee()
	if node:
		return node.global_position
	return Vector2.ZERO


func _live_protectee() -> Node2D:
	if not is_instance_valid(protectee):
		protectee = null
		return null
	if protectee is Ship and (protectee as Ship).is_dead:
		protectee = null
		return null
	return protectee


func _live_protectee_ship() -> Ship:
	var node := _live_protectee()
	if node is Ship:
		return node
	return null


func _resolve_protectee() -> void:
	if _live_protectee() != null:
		return
	if protectee_path.is_empty() or not is_inside_tree():
		return
	var node := get_node_or_null(protectee_path)
	if node is Node2D:
		protectee = node


func _update_threat(delta: float) -> void:
	var threat := _find_threat()
	var want := 1.0 if threat != null else 0.0
	if threat != null:
		var to_threat := threat.global_position - _protectee_pos()
		if to_threat.length_squared() > 0.0001:
			var th := to_threat.angle()
			if not _has_threat:
				_threat_heading = th
			else:
				var da := wrapf(th - _threat_heading, -PI, PI)
				_threat_heading += clampf(da, -2.8 * delta, 2.8 * delta)
		_has_threat = true
	else:
		_has_threat = false
	_form_blend = move_toward(_form_blend, want, arc_blend_per_sec * delta)
	if _form_blend > 0.05:
		_sway_phase += delta * 1.7


func _find_threat() -> Ship:
	var host := _live_protectee()
	if host == null or not is_inside_tree():
		return null
	var origin := host.global_position
	var team := _protectee_team()
	var found: Array = [null, engage_radius]
	var roster = _Roster.from_node(self)
	if roster:
		roster.for_each_hostile_ship(origin, team, engage_radius, func(other: Ship) -> void:
			if other == host or _ships.has(other):
				return
			var d := other.global_position.distance_to(origin)
			if d < float(found[1]):
				found[1] = d
				found[0] = other
		)
		return found[0] as Ship
	var best: Ship = null
	var best_d := engage_radius
	for node in get_tree().get_nodes_in_group("plane"):
		var other := node as Ship
		if other != null and other.is_dead:
			other = null
		if other == null or other == host:
			continue
		if other.team_id == team:
			continue
		if _ships.has(other):
			continue
		var d := other.global_position.distance_to(origin)
		if d < best_d:
			best_d = d
			best = other
	return best


func _protectee_team() -> int:
	var ship := _live_protectee_ship()
	if ship:
		return ship.team_id
	var live := _live_ships()
	if not live.is_empty():
		return live[0].team_id
	return 0


func _advance_orbit(delta: float) -> void:
	_orbit_phase = wrapf(_orbit_phase + deg_to_rad(orbit_speed_deg) * delta, 0.0, TAU)


func _refresh_radius() -> void:
	if ring_radius > 0.0:
		ring_radius_px = ring_radius
		_refresh_inflate()
		return
	var hull := 16.0
	for ship in _live_ships():
		hull = maxf(hull, NpcFormation.collision_hull_radius(ship))
	var offset := 90.0
	var profile := _first_profile()
	if profile:
		offset = profile.guard_offset
	var n := maxi(slot_count(), 2)
	var packed := (hull * 2.0 * hull_packing) / maxf(2.0 * sin(PI / float(n)), 0.01)
	ring_radius_px = maxf(offset, packed)
	_refresh_inflate()


func _refresh_inflate() -> void:
	var host := _live_protectee()
	var in_r: float = _Hull.min_half_extent_body(host) if host else 0.0
	var escort_r := 16.0
	for ship in _live_ships():
		escort_r = maxf(escort_r, NpcFormation.collision_hull_radius(ship))
	contour_inflate = maxf(escort_r * hull_packing, ring_radius_px - in_r)


func _first_profile() -> NpcProfile:
	for ship in _live_ships():
		var p = ship.get_node_or_null("Pilot")
		if p and p.get("profile") is NpcProfile:
			return p.profile
	return null


func _collect_ships() -> void:
	_ships.clear()
	for path in members:
		var node := get_node_or_null(path)
		if node is Ship and not (node as Ship).is_dead:
			_ships.append(node)


func _assign_slots() -> void:
	var live := _live_ships()
	_assigned_count = live.size()
	for i in live.size():
		var ship: Ship = live[i]
		var p := ship.get_node_or_null("Pilot")
		if p != null and p.has_method("set_escort"):
			p.set_escort(self, i)
		elif p != null and p.has_method("set_guard_target"):
			p.set_guard_target(protectee)


func _live_ships() -> Array[Ship]:
	var live: Array[Ship] = []
	for ship in _ships:
		if is_instance_valid(ship) and not ship.is_dead:
			live.append(ship)
	return live


func _prune_dead() -> void:
	var kept: Array[Ship] = []
	for ship in _ships:
		if is_instance_valid(ship) and not ship.is_dead:
			kept.append(ship)
	_ships = kept
	if _ships.size() != _assigned_count:
		_assign_slots()
