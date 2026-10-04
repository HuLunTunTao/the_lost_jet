class_name CombatRoster
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 由 Ground 持有的活体战斗索引。成员增量维护；查询仍基于当前变换做精确距离判断。

const GROUND_GROUP := &"ground"
const SHIP_GROUP := &"plane"
const CELL := 256.0
const MAX_BUCKET_CACHE := 256
const MAX_CANDIDATE_UPDATES := 4096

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
var _spatial_revision: int = 0


## 候选查询后端；auto 仅在已验证的 macOS 且有原生类时启用，其他平台保留脚本。
enum CandidateResult { FALLBACK, HANDLED, REJECTED }
var last_query_status: String = ""
var _candidate_invalid_reported: bool = false
var candidate_backend: String = "auto"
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
var _candidate_auto_resolved: bool = false
var _candidate_auto_native: bool = false
var _update_ids := PackedInt64Array()
var _update_cells := PackedInt32Array()
var _update_operations := PackedInt32Array()
## 未查询期间累计变更的峰值；达到上限时舍弃缓存，下次从权威桶重新初始化。
var candidate_update_peak: int = 0


func _init() -> void:
	var requested := OS.get_environment("COMBAT_CANDIDATE_BACKEND")
	if not requested.is_empty():
		candidate_backend = requested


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
	if not from.is_finite() or not is_finite(radius) or radius < 0.0:
		_candidate_reject("non-finite or negative candidate query")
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
	if _collect_native_candidates(from, radius, out) != CandidateResult.FALLBACK:
		return
	var cell_radius := ceilf(radius / CELL)
	var ox := floorf(from.x / CELL)
	var oy := floorf(from.y / CELL)
	if cell_radius > 64 or absf(ox) > 2147483647 - cell_radius or absf(oy) > 2147483647 - cell_radius:
		# 协议外只遍历已占用桶，避免超大半径的 int 转换溢出或枚举数十亿空格。
		# 按 y/x 排序与原 dy/dx 相同，仍返回整桶候选，不改成精确距离过滤。
		var keys: Array = _combat_cells.keys()
		keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
		for key: Vector2i in keys:
			if absf(float(key.x) - ox) > cell_radius or absf(float(key.y) - oy) > cell_radius:
				continue
			if _cell_lower_bound_sq(from, key) > r_sq:
				continue
			for other in _combat_cells[key]:
				var live := Combatant.live(other)
				if live != null:
					out.append(live)
		return
	var origin := _cell(from)
	var cell_r := maxi(0, int(cell_radius))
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


func active_candidate_backend() -> String:
	if candidate_backend == "script" or _candidate_disabled:
		return "script"
	if candidate_backend == "native":
		return "native"
	if candidate_backend == "auto":
		if not _candidate_auto_resolved:
			_candidate_auto_native = OS.get_name() == "macOS" and ClassDB.class_exists(&"CombatCandidateQuery")
			_candidate_auto_resolved = true
		return "native" if _candidate_auto_native else "script"
	return "invalid"


func _collect_native_candidates(from: Vector2, radius: float, out: Array) -> CandidateResult:
	var backend := active_candidate_backend()
	if backend == "script":
		return CandidateResult.FALLBACK
	if backend == "invalid":
		return _candidate_fail("unknown candidate backend")
	# 原生协议之外的合法大范围查询继续执行脚本，不把空候选当作成功。
	if not is_finite(from.x) or not is_finite(from.y) or not is_finite(radius) or radius < 0.0:
		return _candidate_reject("non-finite or negative candidate query")
	var cell_radius := ceilf(radius / CELL)
	if cell_radius > 64 or absf(floor(from.x / CELL)) > 2147483647 - cell_radius or absf(floor(from.y / CELL)) > 2147483647 - cell_radius:
		last_query_status = "unsupported_range"
		return CandidateResult.FALLBACK
	if not _prepare_candidate_index():
		return CandidateResult.REJECTED if candidate_backend == "native" else CandidateResult.FALLBACK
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
			return CandidateResult.FALLBACK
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
	if candidate_backend == "native":
		push_error("CombatRoster native candidate: " + message)
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null:
			tree.quit(2)
		return CandidateResult.REJECTED
	push_warning("CombatRoster candidate fallback: " + message)
	return CandidateResult.FALLBACK


func _candidate_reject(message: String) -> CandidateResult:
	last_query_status = "invalid_input"
	last_error = message
	# 拒绝当前坏查询，不损坏或禁用有效索引；重复坏输入按实例限频。
	if not _candidate_invalid_reported:
		_candidate_invalid_reported = true
		if candidate_backend == "native":
			push_error("CombatRoster candidate rejected: " + message)
		else:
			push_warning("CombatRoster candidate rejected: " + message)
	if candidate_backend == "native":
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null:
			tree.quit(2)
	return CandidateResult.REJECTED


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


## 导弹爆炸广相复用同一索引；未flush的变化实时包含，索引版本变化后恢复线性尾部。
func for_each_missile_hostile_ship(from: Vector2, team_id: int, max_range: float, callback: Callable) -> void:
	if OS.get_environment("COMBAT_MISSILE_BLAST_INDEX") != "1" or force_linear_queries:
		for_each_hostile_ship(from, team_id, max_range, callback)
		return
	if callback == null or not callback.is_valid():
		return
	var prepared: Variant = prepare_projectile_query(from, max_range)
	if prepared is int and prepared < 0:
		return
	if prepared == null:
		for_each_hostile_ship(from, team_id, max_range, callback)
		return
	# 输出属于本次调用，嵌套爆炸不借用全局scratch，也不执行候选的存活脚本回调。
	var ids: Array[int] = []
	if prepared.query_into(from, max_range, ids) != 0:
		_candidate_fail("missile blast candidate query failed")
		return
	var candidates: Dictionary = {}
	for id in ids:
		candidates[id] = true
	var indexed := true
	var revision := _spatial_revision
	var max_range_sq := max_range * max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		if revision != _spatial_revision:
			indexed = false
		var id := ship.get_instance_id()
		# 未flush的变换/状态变化可能把原本不在候选中的舰船带入爆炸范围。
		if indexed and not candidates.has(id) and not _pending_transforms.has(id) and not _pending_states.has(id):
			continue
		if from.distance_squared_to(ship.global_position) > max_range_sq:
			continue
		callback.call(ship)
		# 不主动flush或快照尾部，沿用旧ships数组迭代器；递归查询flush后保守恢复线性。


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
	_candidate_auto_resolved = false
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
	_bucket_cache.clear()
	_versions.clear()
	_combat_counts.clear()
	_ship_counts.clear()
	_order_counter = 0
	index_version += 1


func _mark_index_changed() -> void:
	_spatial_revision += 1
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
	if type == 0 and _candidate_query != null:
		_queue_candidate_update(node.get_instance_id(), cell, 1)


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
	if type == 0 and _candidate_query != null:
		_queue_candidate_update(node.get_instance_id(), cell, 0)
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


## 原生弹模拟借用现有索引；名册维护仍只有这一处权威。协议外由原 collect_near 处理。
func prepare_projectile_query(from: Vector2, radius: float) -> Variant:
	if force_linear_queries or active_candidate_backend() != "native":
		return null
	var cell_radius := ceilf(radius / CELL)
	if not is_finite(from.x) or not is_finite(from.y) or not is_finite(radius) or radius < 0.0:
		return null
	if cell_radius > 64 or absf(floor(from.x / CELL)) > 2147483647 - cell_radius or absf(floor(from.y / CELL)) > 2147483647 - cell_radius:
		return null
	_flush_pending()
	# -1 是明确故障，不能与合法脚本/协议外路径的 null 混淆并重跑伤害。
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
