class_name NpcNavGrid
extends Node2D

## 运行时 AStarGrid2D：扫描障碍层（岩石 + 建筑），给编队提供路径与局部阻挡查询。

@export var bounds: Rect2 = Rect2(Vector2(-200, -200), Vector2(2400, 1400))
@export var cell_size: float = 32.0
@export var clearance: float = 40.0
@export var obstacle_mask: int = 4
@export var debug_draw: bool = false

var astar: AStarGrid2D
var last_path: PackedVector2Array = PackedVector2Array()

var _ready_done: bool = false
var _rebuild_queued: bool = false


func _ready() -> void:
	_ready_done = true
	add_to_group(&"nav_grid")
	call_deferred("rebuild")


## 从 Ship 向上找 Ground.nav_grid，或场景内 nav_grid 组。
static func find_for_ship(ship: Ship):
	if ship == null or not ship.is_inside_tree():
		return null
	var node: Node = ship
	while node != null:
		if node is Ground:
			var ground := node as Ground
			if ground.nav_grid != null:
				return ground.nav_grid
		node = node.get_parent()
	for grid_node in ship.get_tree().get_nodes_in_group(&"nav_grid"):
		if grid_node.has_method(&"has_line_of_sight"):
			return grid_node
	return null


func rebuild() -> void:
	if not is_inside_tree():
		return
	_connect_buildings()
	_build_grid()
	if debug_draw:
		queue_redraw()


func request_rebuild() -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	call_deferred("_rebuild_now")


func _rebuild_now() -> void:
	_rebuild_queued = false
	rebuild()


func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local := (world_pos - bounds.position) / cell_size
	return Vector2i(floori(local.x), floori(local.y))


func cell_center(cell: Vector2i) -> Vector2:
	return bounds.position + (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size


func is_cell_in_bounds(cell: Vector2i) -> bool:
	if astar == null:
		return false
	var region := astar.region
	return cell.x >= region.position.x and cell.y >= region.position.y \
		and cell.x < region.position.x + region.size.x \
		and cell.y < region.position.y + region.size.y


func is_blocked(world_pos: Vector2) -> bool:
	if astar == null:
		return true
	var cell := world_to_cell(world_pos)
	if not is_cell_in_bounds(cell):
		return true
	return astar.is_point_solid(cell)


func find_path(from: Vector2, to: Vector2, store: bool = true) -> PackedVector2Array:
	var empty := PackedVector2Array()
	if astar == null:
		return empty
	var start := _nearest_walkable(world_to_cell(from))
	var goal := _nearest_walkable(world_to_cell(to))
	if start == Vector2i(-99999, -99999) or goal == Vector2i(-99999, -99999):
		return empty
	var cells := astar.get_id_path(start, goal)
	if cells.is_empty():
		return empty
	var points := PackedVector2Array()
	points.append(from)
	for cell in cells:
		points.append(cell_center(cell))
	if points.size() > 0:
		points[points.size() - 1] = to
	var straight := _straighten(points)
	if store:
		last_path = straight
		if debug_draw:
			queue_redraw()
	return straight


func has_line_of_sight(from: Vector2, to: Vector2) -> bool:
	var dist := from.distance_to(to)
	var step := maxf(cell_size * 0.45, 8.0)
	var n := maxi(ceili(dist / step), 1)
	for i in n + 1:
		var p := from.lerp(to, float(i) / float(n))
		if is_blocked(p):
			return false
	return true


func _build_grid() -> void:
	var cols := maxi(ceili(bounds.size.x / cell_size), 1)
	var rows := maxi(ceili(bounds.size.y / cell_size), 1)
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, cols, rows)
	astar.cell_size = Vector2(cell_size, cell_size)
	astar.offset = bounds.position
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()

	var space := get_world_2d().direct_space_state
	var circle := CircleShape2D.new()
	circle.radius = clearance
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = circle
	params.collision_mask = obstacle_mask
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = []

	for y in rows:
		for x in cols:
			var cell := Vector2i(x, y)
			params.transform = Transform2D(0.0, cell_center(cell))
			var hits := space.intersect_shape(params, 1)
			astar.set_point_solid(cell, not hits.is_empty())


func _nearest_walkable(cell: Vector2i) -> Vector2i:
	if astar == null:
		return Vector2i(-99999, -99999)
	if is_cell_in_bounds(cell) and not astar.is_point_solid(cell):
		return cell
	var seen: Dictionary = {}
	var q: Array[Vector2i] = [cell]
	seen[cell] = true
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	var guard := 0
	while not q.is_empty() and guard < 400:
		guard += 1
		var cur: Vector2i = q.pop_front()
		for d in dirs:
			var n: Vector2i = cur + d
			if seen.has(n):
				continue
			seen[n] = true
			if not is_cell_in_bounds(n):
				continue
			if not astar.is_point_solid(n):
				return n
			q.append(n)
	return Vector2i(-99999, -99999)


func _straighten(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() <= 2:
		return points
	var out := PackedVector2Array()
	var i := 0
	while i < points.size() - 1:
		var j := points.size() - 1
		while j > i + 1:
			if has_line_of_sight(points[i], points[j]):
				break
			j -= 1
		out.append(points[i])
		i = j
	out.append(points[points.size() - 1])
	return out


func _connect_buildings() -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group("obstacle"):
		if node is Building:
			var b: Building = node
			if not b.destroyed.is_connected(_on_building_destroyed):
				b.destroyed.connect(_on_building_destroyed)


func _on_building_destroyed() -> void:
	request_rebuild()


func _draw() -> void:
	if not debug_draw or astar == null:
		return
	var region := astar.region
	for y in region.size.y:
		for x in region.size.x:
			var cell := Vector2i(region.position.x + x, region.position.y + y)
			if not astar.is_point_solid(cell):
				continue
			var p := cell_center(cell) - Vector2(cell_size, cell_size) * 0.5
			draw_rect(Rect2(p, Vector2(cell_size, cell_size)), Color(1, 0.2, 0.2, 0.18))
	if last_path.size() >= 2:
		for i in last_path.size() - 1:
			draw_line(last_path[i], last_path[i + 1], Color(0.2, 1.0, 0.45, 0.85), 3.0)
