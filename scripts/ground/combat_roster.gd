class_name CombatRoster
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Platform := preload("res://scripts/combat/combat_platform.gd")

## 由 Ground 持有的活体战斗索引。成员增量维护；查询仍基于当前变换做精确距离判断。

const GROUND_GROUP := &"ground"
const SHIP_GROUP := &"plane"
const CELL := 256.0
const MAX_CANDIDATE_UPDATES := 4096

var ships: Array[Ship] = []
var combatants: Array[Combatant] = []
var ships_by_team: Dictionary = {}
var refresh_every: int = 3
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
var _order_counter := 0
var _spatial_revision: int = 0


## 候选查询只有原生索引。类缺失或协议外范围直接失败，不扫描脚本网格。
enum CandidateResult { FALLBACK, HANDLED, REJECTED }
const NATIVE_MAX_RADIUS := 16383.0
var last_query_status: String = ""
var _candidate_invalid_reported: bool = false
## 接口诊断单独启用，正式帧率采样关闭，避免逐查询计时影响结果。
var profile_capture_enabled: bool = false
var last_error: String = ""
var capture_stats: Dictionary = {"queries": 0, "snapshots": 0, "snapshot_pack_us": 0,
	"snapshot_native_us": 0, "query_native_us": 0, "resolve_us": 0, "linear_queries": 0,
	"updates": 0, "update_operations": 0, "update_native_us": 0}
var _candidate_query: RefCounted
var _candidate_ids: Array[int] = []
var _candidate_ids_borrowed: bool = false
var _candidate_disabled: bool = false
var _update_ids := PackedInt64Array()
var _update_cells := PackedInt32Array()
var _update_operations := PackedInt32Array()
## 未查询期间累计变更的峰值；达到上限时舍弃缓存，下次从权威桶重新初始化。
var candidate_update_peak: int = 0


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
	var found := _nearest_from_native(from, team_id, max_range, true, null) as Ship
	_Probe.end(&"CombatRoster.nearest_hostile_ship", started)
	return found


func nearest_hostile_combatant(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var started := _Probe.begin()
	_flush_pending()
	if detailed_stats_enabled:
		query_stats["queries"] += 1
	var found := _nearest_from_native(from, team_id, INF, false, except) as Combatant
	_Probe.end(&"CombatRoster.nearest_hostile_combatant", started)
	return found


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
	if not from.is_finite() or not is_finite(radius) or radius < 0.0:
		_candidate_reject("non-finite or negative candidate query")
		return
	_flush_pending()
	_collect_native_candidates(from, radius, out)


func active_candidate_backend() -> String:
	if _candidate_disabled:
		return "disabled"
	if _Platform.missing_native(&"CombatCandidateQuery"):
		return "unavailable"
	return "native"


func _collect_native_candidates(from: Vector2, radius: float, out: Array) -> CandidateResult:
	var backend := active_candidate_backend()
	if backend != "native":
		return _candidate_fail("CombatCandidateQuery unavailable")
	if not is_finite(from.x) or not is_finite(from.y) or not is_finite(radius) or radius < 0.0:
		return _candidate_reject("non-finite or negative candidate query")
	var cell_radius := ceilf(radius / CELL)
	if cell_radius > 64 or absf(floor(from.x / CELL)) > 2147483647 - cell_radius or absf(floor(from.y / CELL)) > 2147483647 - cell_radius:
		last_query_status = "unsupported_range"
		last_error = "candidate query outside native range"
		return CandidateResult.REJECTED
	if not _prepare_candidate_index():
		return CandidateResult.REJECTED
	var started := Time.get_ticks_usec() if profile_capture_enabled else 0
	var ids: Variant
	var query_ok := false
	var query_error := "candidate query failed"
	# 解析存活状态会调用脚本；重入查询走独立 Packed 输出，不能覆盖外层正在遍历的缓冲区。
	var buffered := not _candidate_ids_borrowed and _candidate_query.has_method("query_into")
	if buffered:
		var status: int = _candidate_query.call("query_into", from, radius, _candidate_ids)
		query_ok = status == 0
		match status:
			0: last_query_status = "ok"
			1: last_query_status = "not_ready"
			2: last_query_status = "invalid_input"
			3: last_query_status = "unsupported_range"
			4: last_query_status = "output_failure"
			_: last_query_status = "index_error"
		ids = _candidate_ids
	else:
		# 旧库与故障夹具仍可使用原接口；不改变错误分类或重入期间的候选快照。
		var result: Dictionary = _candidate_query.call("query", from, radius)
		query_ok = bool(result.get("ok", false))
		query_error = String(result.get("error", "candidate query failed"))
		last_query_status = String(result.get("status", "index_error"))
		ids = result.get("ids", PackedInt64Array())
	if profile_capture_enabled:
		capture_stats["queries"] += 1
		capture_stats["query_native_us"] += Time.get_ticks_usec() - started
	if not query_ok:
		if last_query_status == "unsupported_range":
			last_error = "candidate query outside native range"
			return CandidateResult.REJECTED
		if last_query_status == "invalid_input":
			return _candidate_reject("invalid candidate query")
		return _candidate_fail(last_query_status + ": " + query_error)
	started = Time.get_ticks_usec() if profile_capture_enabled else 0
	if buffered:
		_candidate_ids_borrowed = true
	for id in ids:
		# 使用引擎 ObjectID 解析，不分配逐候选临时 Dictionary；仍逐次验证类型与生命状态。
		var live := Combatant.live(instance_from_id(id))
		if live != null:
			out.append(live)
	if buffered:
		_candidate_ids_borrowed = false
	if profile_capture_enabled:
		capture_stats["resolve_us"] += Time.get_ticks_usec() - started
	return CandidateResult.HANDLED


func _capture_candidate_snapshot() -> bool:
	if CELL != 256.0 or not ClassDB.class_exists(&"CombatCandidateQuery"):
		_candidate_fail("CombatCandidateQuery unavailable or incompatible CELL")
		return false
	var query := ClassDB.instantiate(&"CombatCandidateQuery") as RefCounted
	if query == null or not query.has_method("apply_updates") or not query.has_method("get_last_error"):
		_candidate_fail("CombatCandidateQuery requires rebuilding the native library")
		return false
	var started := Time.get_ticks_usec() if profile_capture_enabled else 0
	var ids := PackedInt64Array()
	var cells := PackedInt32Array()
	for key in _combat_cells:
		for item in _combat_cells[key]:
			if is_instance_valid(item) and item is Combatant:
				ids.append(item.get_instance_id())
				cells.append(key.x)
				cells.append(key.y)
	if profile_capture_enabled:
		capture_stats["snapshot_pack_us"] += Time.get_ticks_usec() - started
	started = Time.get_ticks_usec() if profile_capture_enabled else 0
	if not bool(query.call("replace_snapshot", ids, cells)):
		_candidate_fail("invalid candidate snapshot")
		return false
	_candidate_query = query
	_clear_candidate_updates()
	if profile_capture_enabled:
		capture_stats["snapshots"] += 1
		capture_stats["snapshot_native_us"] += Time.get_ticks_usec() - started
	return true


func _queue_candidate_update(id: int, cell: Vector2i, operation: int) -> void:
	_update_ids.append(id)
	_update_cells.append(cell.x)
	_update_cells.append(cell.y)
	_update_operations.append(operation)
	candidate_update_peak = maxi(candidate_update_peak, _update_ids.size())
	# 长时间没有动能弹查询时仍可能持续移动；限制缓存日志，不限制实体或命中数量。
	if _update_ids.size() >= maxi(MAX_CANDIDATE_UPDATES, _entries.size() * 4):
		_candidate_query = null
		_clear_candidate_updates()


func _clear_candidate_updates() -> void:
	_update_ids.clear()
	_update_cells.clear()
	_update_operations.clear()


func reset_capture_stats() -> void:
	for key in capture_stats:
		capture_stats[key] = 0


func _candidate_fail(message: String) -> CandidateResult:
	last_error = message
	_candidate_disabled = true
	_candidate_query = null
	_clear_candidate_updates()
	push_error("CombatRoster native candidate: " + message)
	if _Platform.missing_native(&"CombatCandidateQuery"):
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null:
			tree.quit(2)
	return CandidateResult.REJECTED


func _candidate_reject(message: String) -> CandidateResult:
	last_query_status = "invalid_input"
	last_error = message
	# 拒绝当前坏查询，不损坏索引，也不改走脚本扫描。
	if not _candidate_invalid_reported:
		_candidate_invalid_reported = true
		push_error("CombatRoster candidate rejected: " + message)
	return CandidateResult.REJECTED


## 弹体广相：回调附近活体，不按阵营过滤。radius 要盖住空间站半长，不能只按舰圆。
func for_each_near(from: Vector2, radius: float, callback: Callable) -> void:
	if callback == null or not callback.is_valid():
		return
	var found: Array = []
	collect_near(from, radius, found)
	for live in found:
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
		# 待处理列表可能保留注销后又复活、随后释放的对象；先验证，再转换类型。
		if not is_instance_valid(item):
			continue
		var combatant: Combatant = item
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
		if not is_instance_valid(item):
			continue
		var combatant: Combatant = item
		if not _entries.has(combatant.get_instance_id()):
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
	_candidate_query = null
	_clear_candidate_updates()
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
	_order_counter = 0
	index_version += 1


func _mark_index_changed() -> void:
	_spatial_revision += 1
	if detailed_stats_enabled:
		query_stats["index_updates"] += 1


func _grid_append(grid: Dictionary, cell: Vector2i, node: Combatant) -> void:
	if not grid.has(cell):
		grid[cell] = []
	(grid[cell] as Array).append(node)
	if is_same(grid, _combat_cells) and _candidate_query != null:
		_queue_candidate_update(node.get_instance_id(), cell, 1)


func _grid_remove(grid: Dictionary, cell: Vector2i, node: Combatant) -> void:
	if not grid.has(cell):
		return
	var bucket: Array = grid[cell]
	bucket.erase(node)
	if is_same(grid, _combat_cells) and _candidate_query != null:
		_queue_candidate_update(node.get_instance_id(), cell, 0)
	if bucket.is_empty():
		grid.erase(cell)


func _cell(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / CELL)), int(floor(pos.y / CELL)))


func _nearest_from_native(from: Vector2, team_id: int, max_range: float, ships_only: bool, except: Combatant):
	var radius := NATIVE_MAX_RADIUS if max_range == INF or max_range > NATIVE_MAX_RADIUS else max_range
	var found: Array = []
	if _collect_native_candidates(from, radius, found) != CandidateResult.HANDLED:
		return null
	var best = null
	var best_d := radius * radius
	var best_order := 9223372036854775807
	for item in found:
		var live := item as Combatant
		if live == null or live == except or live.team_id == team_id:
			continue
		if ships_only and not (live is Ship):
			continue
		if not ships_only and live.is_combat_dead():
			continue
		if ships_only and (live as Ship).is_dead:
			continue
		var d := from.distance_squared_to(live.global_position)
		if max_range < INF and d > max_range * max_range:
			continue
		var order := int(_entries[live.get_instance_id()]["order"]) if _entries.has(live.get_instance_id()) else 0
		if d < best_d or (best != null and d == best_d and order < best_order):
			best = live
			best_d = d
			best_order = order
	return best


## 原生弹模拟借用现有索引；名册维护仍只有这一处权威。
func prepare_projectile_query(from: Vector2, radius: float) -> Variant:
	if active_candidate_backend() != "native":
		return -1
	var cell_radius := ceilf(radius / CELL)
	if not is_finite(from.x) or not is_finite(from.y) or not is_finite(radius) or radius < 0.0:
		return -1
	if cell_radius > 64 or absf(floor(from.x / CELL)) > 2147483647 - cell_radius or absf(floor(from.y / CELL)) > 2147483647 - cell_radius:
		return -1
	_flush_pending()
	return _candidate_query if _prepare_candidate_index() else -1


func _prepare_candidate_index() -> bool:
	if _candidate_query == null and not _capture_candidate_snapshot():
		return false
	if not _update_ids.is_empty():
		var update_started := Time.get_ticks_usec() if profile_capture_enabled else 0
		var ok: bool = _candidate_query.call("apply_updates", _update_ids, _update_cells, _update_operations)
		if not ok:
			_candidate_fail(String(_candidate_query.call("get_last_error")) + ": invalid candidate updates")
			return false
		if profile_capture_enabled:
			capture_stats["updates"] += 1
			capture_stats["update_operations"] += _update_ids.size()
			capture_stats["update_native_us"] += Time.get_ticks_usec() - update_started
		_clear_candidate_updates()
	return true
