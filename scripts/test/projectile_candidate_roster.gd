extends "res://scripts/ground/combat_roster.gd"

## 实验适配器，只在合同测试/接口测量中使用；不改变正式 Ground 的 CombatRoster。
## 数值快照保留原桶顺序；每次查询仍由脚本检查对象存活，伤害回调后立即刷新失效索引。
var candidate_backend: String = "native"
var profile_capture_enabled: bool = false
var last_error: String = ""
var capture_stats: Dictionary = {"queries": 0, "snapshots": 0, "snapshot_pack_us": 0,
	"snapshot_native_us": 0, "query_native_us": 0, "resolve_us": 0, "linear_queries": 0}
var _candidate_epoch: int = 0
var _snapshot_epoch: int = -1
var _candidate_query: RefCounted
var _snapshot_nodes: Dictionary = {}


func _mark_index_changed() -> void:
	_candidate_epoch += 1
	super._mark_index_changed()


func _clear_index() -> void:
	# 空场景 rebuild 没有任何 register，不能只等 _mark_index_changed 来失效旧快照。
	_candidate_epoch += 1
	super._clear_index()


func collect_near(from: Vector2, radius: float, out: Array) -> void:
	if out == null:
		return
	if candidate_backend == "script" or force_linear_queries:
		if profile_capture_enabled and force_linear_queries:
			capture_stats["linear_queries"] += 1
		super.collect_near(from, radius, out)
		return
	if candidate_backend != "native":
		_fail("unknown candidate backend")
		return
	_flush_pending()
	if _candidate_epoch != _snapshot_epoch and not _capture_snapshot():
		return
	var started := Time.get_ticks_usec() if profile_capture_enabled else 0
	var result: Dictionary = _candidate_query.call("query", from, radius)
	if profile_capture_enabled:
		capture_stats["query_native_us"] += Time.get_ticks_usec() - started
	if profile_capture_enabled:
		capture_stats["queries"] += 1
	if not bool(result.get("ok", false)):
		_fail(String(result.get("error", "candidate query failed")))
		return
	started = Time.get_ticks_usec() if profile_capture_enabled else 0
	var ids: PackedInt64Array = result["ids"]
	for id in ids:
		# 不能缓存“仍活着”的判断；自定义 hit 可能改变死亡状态而未发出通知。
		var live := Combatant.live(_snapshot_nodes.get(id))
		if live != null:
			out.append(live)
	if profile_capture_enabled:
		capture_stats["resolve_us"] += Time.get_ticks_usec() - started


func _capture_snapshot() -> bool:
	if CELL != 256.0:
		_fail("candidate protocol v1 requires CELL=256")
		return false
	if _candidate_query == null:
		if not ClassDB.class_exists(&"CombatCandidateQuery"):
			_fail("CombatCandidateQuery unavailable")
			return false
		_candidate_query = ClassDB.instantiate(&"CombatCandidateQuery") as RefCounted
	var started := Time.get_ticks_usec() if profile_capture_enabled else 0
	var ids := PackedInt64Array()
	var cells := PackedInt32Array()
	var nodes: Dictionary = {}
	# combatants 的 swap-remove 顺序与桶内顺序不同，不能用全表重建代替桶遍历。
	for key in _combat_cells:
		var bucket: Array = _combat_cells[key]
		for item in bucket:
			if not is_instance_valid(item) or not (item is Combatant):
				continue
			var id: int = item.get_instance_id()
			ids.append(id)
			cells.append(key.x)
			cells.append(key.y)
			nodes[id] = item
	if profile_capture_enabled:
		capture_stats["snapshot_pack_us"] += Time.get_ticks_usec() - started
	started = Time.get_ticks_usec() if profile_capture_enabled else 0
	var ok: bool = _candidate_query.call("replace_snapshot", ids, cells)
	if profile_capture_enabled:
		capture_stats["snapshot_native_us"] += Time.get_ticks_usec() - started
	if not ok:
		_fail("invalid candidate snapshot")
		return false
	_snapshot_nodes = nodes
	_snapshot_epoch = _candidate_epoch
	if profile_capture_enabled:
		capture_stats["snapshots"] += 1
	return true


func reset_capture_stats() -> void:
	for key in capture_stats:
		capture_stats[key] = 0


func _fail(message: String) -> void:
	last_error = message
	push_error("projectile_candidate_roster: " + message)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.quit(2)
