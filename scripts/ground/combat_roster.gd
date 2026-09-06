class_name CombatRoster
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 由 Ground 持有的活体战斗索引。成员增量维护；查询仍基于当前变换做精确距离判断。

const GROUND_GROUP := &"ground"
const SHIP_GROUP := &"plane"
const CELL := 256.0
const MAX_BUCKET_CACHE := 256

var ships: Array[Ship] = []
var combatants: Array[Combatant] = []
var ships_by_team: Dictionary = {}
var refresh_every: int = 3
## 此阈值只决定查询实现；索引始终维护。
var spatial_min_count: int = 140
var force_linear_queries: bool = false
var force_spatial_queries: bool = false
var enable_bucket_cache: bool = true

var query_stats: Dictionary = {
	"queries": 0,
	"bucket_visits": 0,
	"candidate_comparisons": 0,
	"cache_hits": 0,
	"cache_misses": 0,
	"cache_invalidations": 0,
	"index_updates": 0,
}

var _initialized := false
var _entries: Dictionary = {}
var _combat_cells: Dictionary = {}
var _ship_cells: Dictionary = {}
var _pending_transforms: Dictionary = {}
var _pending_states: Dictionary = {}
var _bucket_cache: Dictionary = {}
var _cache_clock := 0
var _version := 0
var _order_counter := 0


func rebuild(tree: SceneTree) -> void:
	var started := _Probe.begin()
	_clear_index()
	if tree != null:
		for node in tree.get_nodes_in_group(Combatant.GROUP):
			var live := Combatant.live(node)
			if live != null:
				_register(live)
	_initialized = true
	_Probe.end(&"CombatRoster.rebuild", started)


func register(combatant: Combatant) -> void:
	_register(combatant)


func unregister(combatant: Combatant) -> void:
	_unregister(combatant)


func mark_transform_dirty(combatant: Combatant) -> void:
	if combatant != null and _entries.has(combatant.get_instance_id()):
		_pending_transforms[combatant.get_instance_id()] = combatant


func mark_team_dirty(combatant: Combatant) -> void:
	if combatant != null and _entries.has(combatant.get_instance_id()):
		_pending_states[combatant.get_instance_id()] = combatant


func mark_combat_state_dirty(combatant: Combatant) -> void:
	if combatant != null:
		_pending_states[combatant.get_instance_id()] = combatant


func nearest_hostile_ship(from: Vector2, team_id: int, max_range: float) -> Ship:
	var started := _Probe.begin()
	_flush_pending()
	query_stats["queries"] += 1
	if not _use_spatial_queries():
		var linear := _nearest_hostile_ship_linear(from, team_id, max_range)
		_Probe.end(&"CombatRoster.nearest_hostile_ship", started)
		return linear
	var spatial: Ship = _nearest_grid(from, team_id, max_range, true) as Ship
	_Probe.end(&"CombatRoster.nearest_hostile_ship", started)
	return spatial


func nearest_hostile_combatant(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var started := _Probe.begin()
	_flush_pending()
	query_stats["queries"] += 1
	if not _use_spatial_queries():
		var linear := _nearest_hostile_combatant_linear(from, team_id, except)
		_Probe.end(&"CombatRoster.nearest_hostile_combatant", started)
		return linear
	var spatial: Combatant = _nearest_grid(from, team_id, INF, false, except) as Combatant
	_Probe.end(&"CombatRoster.nearest_hostile_combatant", started)
	return spatial


func tick(tree: SceneTree) -> void:
	if tree == null:
		return
	if not _initialized:
		rebuild(tree)
		return
	var started := _Probe.begin()
	_flush_pending()
	_Probe.end(&"CombatRoster.flush_pending", started)


## 保留线性查询，因为部分调用方可能依赖回调顺序；最近目标消费者使用上面的精确空间查询。
func for_each_hostile_ship(from: Vector2, team_id: int, max_range: float, callback: Callable) -> void:
	if callback == null or not callback.is_valid():
		return
	_flush_pending()
	var max_range_sq := max_range * max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		if from.distance_squared_to(ship.global_position) > max_range_sq:
			continue
		callback.call(ship)


func reset_query_stats() -> void:
	for key in query_stats.keys():
		query_stats[key] = 0


func get_query_stats() -> Dictionary:
	return query_stats.duplicate()


static func from_node(node: Node):
	if node == null or not node.is_inside_tree():
		return null
	var walk: Node = node
	while walk:
		if walk.is_in_group(GROUND_GROUP) and walk.get("combat_roster") != null:
			return walk.get("combat_roster")
		walk = walk.get_parent()
	var ground := node.get_tree().get_first_node_in_group(GROUND_GROUP)
	if ground != null and ground.get("combat_roster") != null:
		return ground.get("combat_roster")
	return null


func _register(combatant: Combatant) -> void:
	if not is_instance_valid(combatant) or not combatant.is_inside_tree():
		return
	var id := combatant.get_instance_id()
	if _entries.has(id):
		_pending_transforms[id] = combatant
		_pending_states[id] = combatant
		return
	if combatant.is_combat_dead():
		return
	var entry := {
		"node": combatant,
		"cell": _cell(combatant.global_position),
		"team": combatant.team_id,
		"order": _order_counter,
		"combat_index": combatants.size(),
		"ship_index": -1,
	}
	_order_counter += 1
	_entries[id] = entry
	combatants.append(combatant)
	_grid_append(_combat_cells, entry["cell"], combatant)
	if combatant is Ship:
		var ship := combatant as Ship
		entry["ship_index"] = ships.size()
		ships.append(ship)
		_grid_append(_ship_cells, entry["cell"], ship)
		if not ships_by_team.has(ship.team_id):
			ships_by_team[ship.team_id] = []
		(ships_by_team[ship.team_id] as Array).append(ship)
	_mark_index_changed()
	if combatant.has_method("_set_combat_roster"):
		combatant.call("_set_combat_roster", self)


func _unregister(combatant: Combatant) -> void:
	if combatant == null:
		return
	var id := combatant.get_instance_id()
	if not _entries.has(id):
		return
	var entry: Dictionary = _entries[id]
	var cell: Vector2i = entry["cell"]
	_grid_remove(_combat_cells, cell, combatant)
	if combatant is Ship:
		_grid_remove(_ship_cells, cell, combatant)
		_remove_ship_from_team(combatant)
		_swap_remove(ships, int(entry["ship_index"]), &"ship_index")
	_swap_remove(combatants, int(entry["combat_index"]), &"combat_index")
	_entries.erase(id)
	_pending_transforms.erase(id)
	_pending_states.erase(id)
	_mark_index_changed()
	if combatant.has_method("_set_combat_roster"):
		combatant.call("_set_combat_roster", null)


func _swap_remove(items: Array, index: int, index_key: StringName) -> void:
	if index < 0 or index >= items.size():
		return
	var last_index := items.size() - 1
	if index != last_index:
		var moved = items[last_index]
		items[index] = moved
		var moved_entry: Dictionary = _entries[moved.get_instance_id()]
		moved_entry[index_key] = index
	items.resize(last_index)


func _remove_ship_from_team(ship: Ship) -> void:
	if not ships_by_team.has(ship.team_id):
		return
	var bucket: Array = ships_by_team[ship.team_id]
	bucket.erase(ship)
	if bucket.is_empty():
		ships_by_team.erase(ship.team_id)


func _flush_pending() -> void:
	if _pending_states.is_empty() and _pending_transforms.is_empty():
		return
	var states := _pending_states.values()
	_pending_states.clear()
	for item in states:
		var combatant: Combatant = item
		if not is_instance_valid(combatant):
			continue
		if not combatant.is_inside_tree():
			_unregister(combatant)
			continue
		var id := combatant.get_instance_id()
		if combatant.is_combat_dead():
			_unregister(combatant)
			continue
		if not _entries.has(id):
			_register(combatant)
			continue
		var entry: Dictionary = _entries[id]
		if int(entry["team"]) != combatant.team_id:
			var old_cell: Vector2i = entry["cell"]
			_grid_remove(_combat_cells, old_cell, combatant)
			if combatant is Ship:
				_grid_remove(_ship_cells, old_cell, combatant)
				_remove_ship_from_team(combatant)
				if not ships_by_team.has(combatant.team_id):
					ships_by_team[combatant.team_id] = []
				(ships_by_team[combatant.team_id] as Array).append(combatant)
			entry["team"] = combatant.team_id
			_grid_append(_combat_cells, old_cell, combatant)
			if combatant is Ship:
				_grid_append(_ship_cells, old_cell, combatant)
			_mark_index_changed()
	var transforms := _pending_transforms.values()
	_pending_transforms.clear()
	for item in transforms:
		var combatant: Combatant = item
		if not is_instance_valid(combatant) or not _entries.has(combatant.get_instance_id()):
			continue
		var entry: Dictionary = _entries[combatant.get_instance_id()]
		var new_cell := _cell(combatant.global_position)
		if new_cell == entry["cell"]:
			continue
		var old_cell: Vector2i = entry["cell"]
		_grid_remove(_combat_cells, old_cell, combatant)
		_grid_append(_combat_cells, new_cell, combatant)
		if combatant is Ship:
			_grid_remove(_ship_cells, old_cell, combatant)
			_grid_append(_ship_cells, new_cell, combatant)
		entry["cell"] = new_cell
		_mark_index_changed()


func _clear_index() -> void:
	for entry in _entries.values():
		var node: Combatant = entry["node"]
		if is_instance_valid(node) and node.has_method("_set_combat_roster"):
			node.call("_set_combat_roster", null)
	_entries.clear()
	_combat_cells.clear()
	_ship_cells.clear()
	ships.clear()
	combatants.clear()
	ships_by_team.clear()
	_pending_transforms.clear()
	_pending_states.clear()
	_bucket_cache.clear()
	_version += 1
	_order_counter = 0


func _mark_index_changed() -> void:
	_version += 1
	_bucket_cache.clear()
	query_stats["cache_invalidations"] += 1
	query_stats["index_updates"] += 1


func _use_spatial_queries() -> bool:
	if force_linear_queries:
		return false
	if force_spatial_queries:
		return true
	return combatants.size() >= spatial_min_count


func _nearest_grid(from: Vector2, team_id: int, max_range: float, ships_only: bool, except: Combatant = null):
	var origin := _cell(from)
	var type := 1 if ships_only else 0
	var cell_order := _get_cell_order(origin, team_id, type)
	var best = null
	var best_d := max_range * max_range
	var best_order := INF
	var cells: Dictionary = _ship_cells if ships_only else _combat_cells
	for key in cell_order:
		var lower_bound := _cell_lower_bound_sq(from, key)
		if lower_bound > best_d:
			break
		query_stats["bucket_visits"] += 1
		var bucket: Array = cells.get(key, [])
		for other in bucket:
			var live := Combatant.live(other)
			if live == null or live == except or live.team_id == team_id:
				continue
			if ships_only and not (live is Ship):
				continue
			query_stats["candidate_comparisons"] += 1
			var d := from.distance_squared_to(live.global_position)
			if d > best_d:
				continue
			var entry: Dictionary = _entries.get(live.get_instance_id(), {})
			var order := int(entry.get("order", live.get_instance_id()))
			if d < best_d or (is_equal_approx(d, best_d) and order < best_order):
				best_d = d
				best_order = order
				best = live
	return best


func _get_cell_order(origin: Vector2i, team_id: int, type: int) -> Array:
	var key := Vector4i(origin.x, origin.y, team_id, type)
	if enable_bucket_cache and _bucket_cache.has(key):
		query_stats["cache_hits"] += 1
		_bucket_cache[key]["last"] = _cache_clock
		_cache_clock += 1
		return _bucket_cache[key]["cells"]
	query_stats["cache_misses"] += 1
	var cells: Dictionary = _ship_cells if type == 1 else _combat_cells
	var result: Array = []
	for cell in cells.keys():
		var bucket: Array = cells[cell]
		var hostile := false
		for item in bucket:
			var live := Combatant.live(item)
			if live != null and live.team_id != team_id:
				hostile = true
				break
		if hostile:
			result.append(cell)
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			var da := _cell_cell_lower_bound_sq(origin, a)
			var db := _cell_cell_lower_bound_sq(origin, b)
			if da == db:
				if a.x == b.x:
					return a.y < b.y
				return a.x < b.x
			return da < db
	)
	if not enable_bucket_cache:
		return result
	if _bucket_cache.size() >= MAX_BUCKET_CACHE:
		var oldest_key = null
		var oldest := INF
		for cached_key in _bucket_cache.keys():
			var last := int(_bucket_cache[cached_key]["last"])
			if last < oldest:
				oldest = last
				oldest_key = cached_key
		if oldest_key != null:
			_bucket_cache.erase(oldest_key)
	_bucket_cache[key] = {"cells": result, "last": _cache_clock, "version": _version}
	_cache_clock += 1
	return result


func _grid_append(grid: Dictionary, cell: Vector2i, node: Object) -> void:
	if not grid.has(cell):
		grid[cell] = []
	(grid[cell] as Array).append(node)


func _grid_remove(grid: Dictionary, cell: Vector2i, node: Object) -> void:
	if not grid.has(cell):
		return
	var bucket: Array = grid[cell]
	bucket.erase(node)
	if bucket.is_empty():
		grid.erase(cell)


func _cell(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / CELL)), int(floor(pos.y / CELL)))


func _cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(Vector2(cell) * CELL, Vector2.ONE * CELL)


func _cell_lower_bound_sq(point: Vector2, cell: Vector2i) -> float:
	var rect := _cell_rect(cell)
	var dx := maxf(maxf(rect.position.x - point.x, 0.0), point.x - rect.end.x)
	var dy := maxf(maxf(rect.position.y - point.y, 0.0), point.y - rect.end.y)
	return dx * dx + dy * dy


func _cell_cell_lower_bound_sq(a: Vector2i, b: Vector2i) -> float:
	var dx := maxf((absf(float(a.x - b.x)) - 1.0) * CELL, 0.0)
	var dy := maxf((absf(float(a.y - b.y)) - 1.0) * CELL, 0.0)
	return dx * dx + dy * dy


func _nearest_hostile_ship_linear(from: Vector2, team_id: int, max_range: float) -> Ship:
	var best: Ship = null
	var best_d := max_range * max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		var d := from.distance_squared_to(ship.global_position)
		if d < best_d:
			best_d = d
			best = ship
	return best


func _nearest_hostile_combatant_linear(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var best: Combatant = null
	var best_d := INF
	for other in combatants:
		if not is_instance_valid(other) or other == except or other.team_id == team_id:
			continue
		if other.is_combat_dead():
			continue
		var d := from.distance_squared_to(other.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best
