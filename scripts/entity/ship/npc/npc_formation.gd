class_name NpcFormation
extends Node2D

## 虚拟锚点编队：锚点沿寻路路径前进，成员各追一个槽位。

signal arrived

enum Shape { WEDGE, LINE, COLUMN }

@export var nav_grid: NpcNavGrid
@export var destination_path: NodePath
@export var members: Array[NodePath] = []
@export var shape: Shape = Shape.WEDGE
## 槽位间距。<=0 时按成员碰撞外形自动算（直径 × packing）。
@export var spacing: float = 0.0
## 自动间距：包围圆直径再乘这个系数，避免贴碰。
@export var hull_packing: float = 1.35
@export var cruise_speed: float = 220.0
@export var catch_up_distance: float = 0.0
@export var arrive_radius: float = 0.0

var anchor_position: Vector2 = Vector2.ZERO
var anchor_heading: float = 0.0
var anchor_velocity: Vector2 = Vector2.ZERO
var cruising: bool = false

var _path: PackedVector2Array = PackedVector2Array()
var _path_i: int = 0
var _ships: Array[Ship] = []
var _emitted_arrived: bool = false
var _heading_smooth: float = 0.0
var _hold_for_form: float = 1.5
var _spacing_px: float = 56.0
var _catch_up_px: float = 140.0
var _arrive_px: float = 70.0
var _lateral_scale: float = 1.0
var _max_hull: float = 23.0
var _anchor_speed: float = 0.0

## 锚点加减速上限。成员无法倒车，只能靠 zeta（约 25 px/s²）滑行减速；
## 锚点减速若快于此值，成员必然冲过槽位再折返，这就是「往返摇摆」。
const ANCHOR_ACCEL := 90.0
const ANCHOR_DECEL := 38.0
## 通道收拢系数每秒最多变化量，避免槽位左右跳。
const LATERAL_SCALE_RATE := 1.2


func _ready() -> void:
	_collect_ships()
	if not _ships.is_empty():
		anchor_position = _centroid()
		global_position = anchor_position
	call_deferred("_begin")


func _begin() -> void:
	if not is_inside_tree():
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	_collect_ships()
	if _ships.is_empty():
		return
	anchor_position = _centroid()
	global_position = anchor_position
	_refresh_metrics()
	var dest := _destination_pos()
	if nav_grid:
		_path = nav_grid.find_path(anchor_position, dest)
	if _path.is_empty():
		_path = PackedVector2Array([anchor_position, dest])
	_path_i = 0
	var first_dir := dest - anchor_position
	if first_dir.length_squared() > 1.0:
		_heading_smooth = first_dir.angle()
		anchor_heading = _heading_smooth
	cruising = true
	_assign_slots()


func is_arrived() -> bool:
	if _emitted_arrived:
		return true
	if not cruising:
		return false
	var dest := _destination_pos()
	if anchor_position.distance_to(dest) > _arrive_px:
		return false
	for ship in _live_ships():
		if ship.global_position.distance_to(slot_position(_slot_of(ship))) > _arrive_px:
			return false
	return true


func slot_position(index: int) -> Vector2:
	var local := _slot_offset(index)
	var world := anchor_position + local.rotated(anchor_heading)
	if nav_grid == null:
		return world
	if _slot_clear(world):
		return world
	# 槽位仍顶墙时继续向中线收拢。
	for t in [0.75, 0.5, 0.3, 0.12, 0.0]:
		var pinched := Vector2(local.x, local.y * t)
		var candidate := anchor_position + pinched.rotated(anchor_heading)
		if _slot_clear(candidate):
			return candidate
	return anchor_position


func _process(delta: float) -> void:
	if not cruising:
		return
	_prune_dead()
	if _ships.is_empty():
		cruising = false
		return
	_update_lateral_scale(delta)
	_advance_anchor(delta)
	global_position = anchor_position
	if is_arrived() and not _emitted_arrived:
		_emitted_arrived = true
		cruising = false
		anchor_velocity = Vector2.ZERO
		arrived.emit()


func _advance_anchor(delta: float) -> void:
	var dest := _destination_pos()
	var remain := anchor_position.distance_to(dest)
	# 只把「落后 / 偏侧」算作掉队；冲到前面的船会自己滑行等锚点追上，不该让锚点停下。
	var heading_v := Vector2.from_angle(anchor_heading)
	var max_lag := 0.0
	for ship in _live_ships():
		var slot := slot_position(_slot_of(ship))
		var off := ship.global_position - slot
		var ahead := maxf(off.dot(heading_v), 0.0)
		max_lag = maxf(max_lag, (off - heading_v * ahead).length())
	var target_speed := cruise_speed
	if _hold_for_form > 0.0:
		_hold_for_form -= delta
		target_speed = 0.0
	elif max_lag > _catch_up_px:
		# 掉队即停，等归队；不要以最低速把锚点拖走。
		target_speed = 0.0
	elif max_lag > _catch_up_px * 0.6:
		# 接近掉队线时先减速，给成员一个平滑的追赶窗口。
		var t := (max_lag - _catch_up_px * 0.6) / (_catch_up_px * 0.4)
		target_speed *= clampf(1.0 - t, 0.35, 1.0)
	target_speed = minf(target_speed, _corner_speed_limit())
	# 终点前按可滑行减速度提前收油，保证成员能跟着停住而不是冲过去。
	var stop_dist := maxf(remain - _arrive_px * 0.5, 0.0)
	target_speed = minf(target_speed, sqrt(2.0 * ANCHOR_DECEL * stop_dist))
	if remain <= _arrive_px * 0.5:
		target_speed = 0.0

	if target_speed > _anchor_speed:
		_anchor_speed = minf(_anchor_speed + ANCHOR_ACCEL * delta, target_speed)
	else:
		_anchor_speed = maxf(_anchor_speed - ANCHOR_DECEL * delta, target_speed)
	var speed := _anchor_speed

	_advance_along_path(speed * delta)
	var tangent := _path_tangent()
	if tangent.length_squared() > 0.0001:
		var target_h := tangent.angle()
		var da := wrapf(target_h - _heading_smooth, -PI, PI)
		_heading_smooth += clampf(da, -2.4 * delta, 2.4 * delta)
		anchor_heading = _heading_smooth
		anchor_velocity = Vector2.from_angle(anchor_heading) * speed
	else:
		anchor_velocity = Vector2.ZERO


## 拐角前减速：成员不能横移，锚点若全速过急弯，成员会带着惯性冲出去再折返。
func _corner_speed_limit() -> float:
	if _path_i + 2 >= _path.size():
		return cruise_speed
	var a: Vector2 = _path[_path_i + 1] - _path[_path_i]
	var b: Vector2 = _path[_path_i + 2] - _path[_path_i + 1]
	if a.length_squared() < 1.0 or b.length_squared() < 1.0:
		return cruise_speed
	var turn := absf(a.angle_to(b))
	var sharp := clampf(turn / (PI * 0.6), 0.0, 1.0)
	var corner_speed := lerpf(cruise_speed, cruise_speed * 0.45, sharp)
	var dist := anchor_position.distance_to(_path[_path_i + 1])
	var slow_dist := (cruise_speed * cruise_speed - corner_speed * corner_speed) / (2.0 * ANCHOR_DECEL) + _spacing_px
	if dist > slow_dist:
		return cruise_speed
	return corner_speed


func _advance_along_path(step: float) -> void:
	if _path.is_empty() or step <= 0.0:
		return
	var left := step
	while left > 0.0 and _path_i < _path.size() - 1:
		var nxt: Vector2 = _path[_path_i + 1]
		var to_next := nxt - anchor_position
		var dist := to_next.length()
		if dist <= 0.001:
			_path_i += 1
			continue
		if dist <= left:
			anchor_position = nxt
			left -= dist
			_path_i += 1
		else:
			anchor_position += to_next * (left / dist)
			left = 0.0
	if _path_i >= _path.size() - 1 and not _path.is_empty():
		anchor_position = _path[_path.size() - 1]


func _path_tangent() -> Vector2:
	if _path.size() < 2:
		return Vector2.from_angle(anchor_heading)
	var i := mini(_path_i, _path.size() - 2)
	var d: Vector2 = _path[i + 1] - _path[i]
	if d.length_squared() < 0.0001 and i + 2 < _path.size():
		d = _path[i + 2] - _path[i]
	if d.length_squared() < 0.0001:
		return Vector2.from_angle(anchor_heading)
	return d.normalized()


func _slot_offset(index: int) -> Vector2:
	var raw := _slot_offset_unscaled(index)
	return Vector2(raw.x, raw.y * _lateral_scale)


func _slot_offset_unscaled(index: int) -> Vector2:
	var s := spacing if spacing > 0.0 else _spacing_px
	match shape:
		Shape.LINE:
			return Vector2(0.0, float(index - 1) * s)
		Shape.COLUMN:
			return Vector2(-float(index) * s, 0.0)
		_:
			if index <= 0:
				return Vector2(s * 0.2, 0.0)
			var side := -1.0 if index == 1 else 1.0
			return Vector2(-s * 0.45, side * s)


func _refresh_metrics() -> void:
	_max_hull = 16.0
	for ship in _live_ships():
		_max_hull = maxf(_max_hull, collision_hull_radius(ship))
	if spacing > 0.0:
		_spacing_px = spacing
	else:
		_spacing_px = maxf(_max_hull * 2.0 * hull_packing, 36.0)
	if catch_up_distance > 0.0:
		_catch_up_px = catch_up_distance
	else:
		_catch_up_px = maxf(_spacing_px * 2.4, 90.0)
	if arrive_radius > 0.0:
		_arrive_px = arrive_radius
	else:
		_arrive_px = maxf(_spacing_px * 1.15, 48.0)


func _update_lateral_scale(delta: float) -> void:
	var desired := 0.0
	for i in maxi(_ships.size(), 3):
		desired = maxf(desired, absf(_slot_offset_unscaled(i).y))
	var target := 1.0
	if desired >= 1.0 and nav_grid != null:
		var half := _probe_corridor_half()
		# 通道半宽再减去船体半径，给侧翼留出碰撞余量。
		var usable := maxf(half - _max_hull, 0.0)
		target = clampf(usable / desired, 0.0, 1.0)
	# 收拢可以快一点（避免撞墙），张开要慢，防止出口处槽位猛甩。
	var rate := LATERAL_SCALE_RATE * (1.6 if target < _lateral_scale else 1.0)
	_lateral_scale = move_toward(_lateral_scale, target, rate * delta)


func _probe_corridor_half() -> float:
	var heading := Vector2.from_angle(anchor_heading)
	var perp := Vector2(-heading.y, heading.x)
	var origins: Array[Vector2] = [
		anchor_position,
		anchor_position + heading * 72.0,
		anchor_position + heading * 140.0,
	]
	var min_w := 240.0
	for origin in origins:
		var w := 0.0
		var step := 8.0
		while w + step <= 220.0:
			var left := origin + perp * (w + step)
			var right := origin - perp * (w + step)
			if not _slot_clear(left) or not _slot_clear(right):
				break
			w += step
		min_w = minf(min_w, w)
	return min_w


func _slot_clear(world: Vector2) -> bool:
	if nav_grid == null:
		return true
	if nav_grid.is_blocked(world):
		return false
	# 在船体包围圆的几个点再采一次，兼容圆/矩形/胶囊等外形。
	var r := _max_hull * 0.85
	var samples: Array[Vector2] = [
		Vector2(r, 0.0), Vector2(-r, 0.0), Vector2(0.0, r), Vector2(0.0, -r),
	]
	for d in samples:
		if nav_grid.is_blocked(world + d):
			return false
	return true


## 任意 CollisionObject2D 的包围圆半径（相对节点原点最远碰撞点）。
static func collision_hull_radius(body: Node) -> float:
	if body == null:
		return 16.0
	var origin := Vector2.ZERO
	if body is Node2D:
		origin = (body as Node2D).global_position
	var best := 0.0
	best = _accum_hull(body, origin, best)
	return maxf(best, 12.0)


static func _accum_hull(n: Node, origin: Vector2, best: float) -> float:
	if n is CollisionShape2D:
		var col := n as CollisionShape2D
		if not col.disabled and col.shape != null:
			best = maxf(best, _shape_extent(col.shape, col.global_transform, origin))
	for child in n.get_children():
		best = _accum_hull(child, origin, best)
	return best


static func _shape_extent(shape: Shape2D, xf: Transform2D, origin: Vector2) -> float:
	var scl := xf.get_scale()
	var maxs := maxf(absf(scl.x), absf(scl.y))
	if shape is CircleShape2D:
		return origin.distance_to(xf.origin) + (shape as CircleShape2D).radius * maxs
	if shape is RectangleShape2D:
		var he: Vector2 = (shape as RectangleShape2D).size * 0.5
		var farthest := 0.0
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var p := xf * Vector2(he.x * sx, he.y * sy)
				farthest = maxf(farthest, origin.distance_to(p))
		return farthest
	if shape is CapsuleShape2D:
		var cap := shape as CapsuleShape2D
		var along := cap.height * 0.5
		var a := xf * Vector2(0.0, -along)
		var b := xf * Vector2(0.0, along)
		return maxf(origin.distance_to(a), origin.distance_to(b)) + cap.radius * maxs
	if shape is ConvexPolygonShape2D:
		var farthest_p := 0.0
		for v in (shape as ConvexPolygonShape2D).points:
			farthest_p = maxf(farthest_p, origin.distance_to(xf * v))
		return farthest_p
	return origin.distance_to(xf.origin) + 16.0 * maxs


func _collect_ships() -> void:
	_ships.clear()
	for path in members:
		var node := get_node_or_null(path)
		if node is Ship and not (node as Ship).is_dead:
			_ships.append(node)


## 按「谁离哪个槽位近」贪心分配，避免起步时成员交叉穿越、逆着航向去占位。
func _assign_slots() -> void:
	var remaining: Array[Ship] = _ships.duplicate()
	var ordered: Array[Ship] = []
	for i in _ships.size():
		var slot := slot_position(i)
		var best_j := 0
		var best_d := INF
		for j in remaining.size():
			var d := remaining[j].global_position.distance_squared_to(slot)
			if d < best_d:
				best_d = d
				best_j = j
		ordered.append(remaining[best_j])
		remaining.remove_at(best_j)
	_ships = ordered
	for i in _ships.size():
		var pilot := _ships[i].get_node_or_null("Pilot")
		if pilot != null and pilot.has_method("set_formation"):
			pilot.set_formation(self, i)


func _slot_of(ship: Ship) -> int:
	var i := _ships.find(ship)
	return i if i >= 0 else 0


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


func _centroid() -> Vector2:
	var acc := Vector2.ZERO
	for ship in _ships:
		acc += ship.global_position
	return acc / float(_ships.size())


func _destination_pos() -> Vector2:
	var node := get_node_or_null(destination_path)
	if node is Node2D:
		return (node as Node2D).global_position
	return Vector2(2000, 600)
