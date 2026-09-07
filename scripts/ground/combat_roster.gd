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
var detailed_stats_enabled: bool = false
## 成员变更（注册/注销/换队/死亡），不含格子移动。弹池用它决定何时重建静态建筑列表。
var index_version: int = 0

var query_stats: Dictionary = {
	"queries": 0,
	"transform_notifications": 0,
	"duplicate_notifications": 0,
	"notification_us": 0,
	"maintenance_us": 0,
	"ordering_us": 0,
	"search_us": 0,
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
var _versions: Dictionary = {}
var _combat_counts: Dictionary = {}
var _ship_counts: Dictionary = {}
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
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	_register(combatant)
	if detailed_stats_enabled:
		query_stats["maintenance_us"] += Time.get_ticks_usec() - started


func unregister(combatant: Combatant) -> void:
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	_unregister(combatant)
	if detailed_stats_enabled:
		query_stats["maintenance_us"] += Time.get_ticks_usec() - started


func mark_transform_dirty(combatant: Combatant) -> void:
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	if combatant != null and _entries.has(combatant.get_instance_id()):
		var id := combatant.get_instance_id()
		if detailed_stats_enabled:
			query_stats["transform_notifications"] += 1
			if _pending_transforms.has(id):
				query_stats["duplicate_notifications"] += 1
		_pending_transforms[id] = combatant
	if detailed_stats_enabled:
		query_stats["notification_us"] += Time.get_ticks_usec() - started


func mark_team_dirty(combatant: Combatant) -> void:
	if combatant != null and _entries.has(combatant.get_instance_id()):
		_pending_states[combatant.get_instance_id()] = combatant


func mark_combat_state_dirty(combatant: Combatant) -> void:
	if combatant != null:
		_pending_states[combatant.get_instance_id()] = combatant


func nearest_hostile_ship(from: Vector2, team_id: int, max_range: float) -> Ship:
	var started := _Probe.begin()
	_flush_pending()
	if detailed_stats_enabled:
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
	if detailed_stats_enabled:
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


## 弹体广相：把附近活体写入 out，不按阵营过滤。radius 要盖住空间站半长，不能只按舰圆。
func collect_near(from: Vector2, radius: float, out: Array) -> void:
	if out == null:
		return
	_flush_pending()
	var r_sq := radius * radius
	if force_linear_queries:
		for other in combatants:
			var live := Combatant.live(other)
			if live == null:
				continue
			if from.distance_squared_to(live.global_position) > r_sq:
				continue
			out.append(live)
		return
	var origin := _cell(from)
	var cell_r := maxi(0, int(ceil(radius / CELL)))
	for dy in range(-cell_r, cell_r + 1):
		for dx in range(-cell_r, cell_r + 1):
			var key := origin + Vector2i(dx, dy)
			if _cell_lower_bound_sq(from, key) > r_sq:
				continue
			var bucket: Array = _combat_cells.get(key, [])
			for other in bucket:
				var live := Combatant.live(other)
				if live == null:
					continue
				out.append(live)


## 弹体广相：回调附近活体，不按阵营过滤。radius 要盖住空间站半长，不能只按舰圆。
func for_each_near(from: Vector2, radius: float, callback: Callable) -> void:
	if callback == null or not callback.is_valid():
		return
	_flush_pending()
	var r_sq := radius * radius
	# 弹体每发每帧都查；不能走全表线性（showcase 上千弹 × 上百单位会卡死）。
	if force_linear_queries:
		for other in combatants:
			var live := Combatant.live(other)
			if live == null:
				continue
			if from.distance_squared_to(live.global_position) > r_sq:
				continue
			callback.call(live)
		return
	var origin := _cell(from)
	var cell_r := maxi(0, int(ceil(radius / CELL)))
	for dy in range(-cell_r, cell_r + 1):
		for dx in range(-cell_r, cell_r + 1):
			var key := origin + Vector2i(dx, dy)
			if _cell_lower_bound_sq(from, key) > r_sq:
				continue
			var bucket: Array = _combat_cells.get(key, [])
			for other in bucket:
				var live := Combatant.live(other)
				if live == null:
					continue
				callback.call(live)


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
	index_version += 1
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
		_remove_ship_from_team(combatant, int(entry["team"]))
		_swap_remove(ships, int(entry["ship_index"]), &"ship_index")
	_swap_remove(combatants, int(entry["combat_index"]), &"combat_index")
	_entries.erase(id)
	_pending_transforms.erase(id)
	_pending_states.erase(id)
	index_version += 1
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


func _remove_ship_from_team(ship: Ship, old_team: int) -> void:
	if not ships_by_team.has(old_team):
		return
	var bucket: Array = ships_by_team[old_team]
	bucket.erase(ship)
	if bucket.is_empty():
		ships_by_team.erase(old_team)


func _flush_pending() -> void:
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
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
				_remove_ship_from_team(combatant, int(entry["team"]))
				if not ships_by_team.has(combatant.team_id):
					ships_by_team[combatant.team_id] = []
				(ships_by_team[combatant.team_id] as Array).append(combatant)
			entry["team"] = combatant.team_id
			_grid_append(_combat_cells, old_cell, combatant)
			if combatant is Ship:
				_grid_append(_ship_cells, old_cell, combatant)
			index_version += 1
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

	if detailed_stats_enabled:
		query_stats["maintenance_us"] += Time.get_ticks_usec() - started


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
	_versions.clear()
	_combat_counts.clear()
	_ship_counts.clear()
	_order_counter = 0
	index_version += 1


func _mark_index_changed() -> void:
	if detailed_stats_enabled:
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
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	var best = null
	var best_d := max_range * max_range
	var best_order := INF
	var cells: Dictionary = _ship_cells if ships_only else _combat_cells
	for row in cell_order:
		# 只有排序所用的下界才能证明后续所有桶都不可能更近。
		if float(row[1]) > best_d:
			break
		var key: Vector2i = row[0]
		if _cell_lower_bound_sq(from, key) > best_d:
			continue
		if detailed_stats_enabled:
			query_stats["bucket_visits"] += 1
		var bucket: Array = cells.get(key, [])
		for other in bucket:
			var live := Combatant.live(other)
			if live == null or live == except or live.team_id == team_id:
				continue
			if ships_only and not (live is Ship):
				continue
			if detailed_stats_enabled:
				query_stats["candidate_comparisons"] += 1
			var d := from.distance_squared_to(live.global_position)
			if d > best_d or (best == null and d == best_d):
				continue
			var entry: Dictionary = _entries.get(live.get_instance_id(), {})
			var order := int(entry.get("order", live.get_instance_id()))
			if d < best_d or (d == best_d and order < best_order):
				best_d = d
				best_order = order
				best = live
	if detailed_stats_enabled:
		query_stats["search_us"] += Time.get_ticks_usec() - started
	return best


func _get_cell_order(origin: Vector2i, team_id: int, type: int) -> Array:
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	var key := Vector4i(origin.x, origin.y, team_id, type)
	var version_key := Vector2i(team_id, type)
	if not _versions.has(version_key):
		_versions[version_key] = 0
	var version: int = _versions[version_key]
	if enable_bucket_cache and _bucket_cache.has(key) and int(_bucket_cache[key]["version"]) == version:
		if detailed_stats_enabled:
			query_stats["cache_hits"] += 1
		_bucket_cache[key]["last"] = _cache_clock
		_cache_clock += 1
		if detailed_stats_enabled:
			query_stats["ordering_us"] += Time.get_ticks_usec() - started
		return _bucket_cache[key]["cells"]
	if detailed_stats_enabled:
		query_stats["cache_misses"] += 1
	var cells: Dictionary = _ship_cells if type == 1 else _combat_cells
	var counts: Dictionary = _ship_counts if type == 1 else _combat_counts
	var result: Array = []
	for cell in cells:
		if (cells[cell] as Array).size() > int(counts[cell].get(team_id, 0)):
			result.append([cell, _cell_cell_lower_bound_sq(origin, cell)])
	result.sort_custom(func(a: Array, b: Array) -> bool:
		if a[1] == b[1]:
			if a[0].x == b[0].x:
				return a[0].y < b[0].y
			return a[0].x < b[0].x
		return a[1] < b[1]
	)
	if enable_bucket_cache:
		if not _bucket_cache.has(key) and _bucket_cache.size() >= MAX_BUCKET_CACHE:
			var oldest_key: Vector4i
			var oldest := 9223372036854775807
			for cached_key in _bucket_cache:
				var last := int(_bucket_cache[cached_key]["last"])
				if last < oldest:
					oldest = last
					oldest_key = cached_key
			_bucket_cache.erase(oldest_key)
		_bucket_cache[key] = {"cells": result, "last": _cache_clock, "version": version}
		_cache_clock += 1
	if detailed_stats_enabled:
		query_stats["ordering_us"] += Time.get_ticks_usec() - started
	return result


func _grid_append(grid: Dictionary, cell: Vector2i, node: Combatant) -> void:
	var type := 1 if is_same(grid, _ship_cells) else 0
	var counts: Dictionary = _ship_counts if type == 1 else _combat_counts
	if not grid.has(cell):
		grid[cell] = []
		counts[cell] = {}
	var teams: Dictionary = counts[cell]
	var total: int = grid[cell].size()
	var team := node.team_id
	_update_versions(type, teams, total, team, 1)
	teams[team] = int(teams.get(team, 0)) + 1
	(grid[cell] as Array).append(node)


func _grid_remove(grid: Dictionary, cell: Vector2i, node: Combatant) -> void:
	if not grid.has(cell):
		return
	var type := 1 if is_same(grid, _ship_cells) else 0
	var counts: Dictionary = _ship_counts if type == 1 else _combat_counts
	var teams: Dictionary = counts[cell]
	var bucket: Array = grid[cell]
	var team: int = _entries[node.get_instance_id()]["team"]
	_update_versions(type, teams, bucket.size(), team, -1)
	var count := int(teams[team]) - 1
	if count == 0:
		teams.erase(team)
	else:
		teams[team] = count
	bucket.erase(node)
	if bucket.is_empty():
		grid.erase(cell)
		counts.erase(cell)


func _update_versions(type: int, teams: Dictionary, total: int, changed_team: int, delta: int) -> void:
	# 缓存只依赖敌方非空桶集合，桶内成员数量变化不会改变搜索顺序。
	for key in _versions:
		if key.y != type:
			continue
		var before := total - int(teams.get(key.x, 0))
		var after := before + (delta if key.x != changed_team else 0)
		if (before == 0) != (after == 0):
			_versions[key] += 1
			if detailed_stats_enabled:
				query_stats["cache_invalidations"] += 1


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
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	var best: Ship = null
	var best_order := 9223372036854775807
	var best_d := max_range * max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		if detailed_stats_enabled:
			query_stats["candidate_comparisons"] += 1
		var d := from.distance_squared_to(ship.global_position)
		if d < best_d or (best != null and d == best_d and int(_entries[ship.get_instance_id()]["order"]) < best_order):
			best_d = d
			best = ship
			best_order = int(_entries[ship.get_instance_id()]["order"])
	if detailed_stats_enabled:
		query_stats["search_us"] += Time.get_ticks_usec() - started
	return best


func _nearest_hostile_combatant_linear(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var started := Time.get_ticks_usec() if detailed_stats_enabled else 0
	var best: Combatant = null
	var best_order := 9223372036854775807
	var best_d := INF
	for other in combatants:
		if not is_instance_valid(other) or other == except or other.team_id == team_id:
			continue
		if other.is_combat_dead():
			continue
		if detailed_stats_enabled:
			query_stats["candidate_comparisons"] += 1
		var d := from.distance_squared_to(other.global_position)
		if d < best_d or (best != null and d == best_d and int(_entries[other.get_instance_id()]["order"]) < best_order):
			best_d = d
			best = other
			best_order = int(_entries[other.get_instance_id()]["order"])
	if detailed_stats_enabled:
		query_stats["search_us"] += Time.get_ticks_usec() - started
	return best
