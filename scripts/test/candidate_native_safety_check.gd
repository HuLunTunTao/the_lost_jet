extends "res://scripts/test/automated_check_tree.gd"

## 原生索引拒绝整批非法修改；合法协议外查询当次回退，非法查询绝不交给脚本。
var _failures: PackedStringArray = []

# 仅夹具选择原生 auto 路径，验证非严格失败策略，不扩大生产平台白名单。
class NativeAutoRoster extends CombatRoster:
	func active_candidate_backend() -> String:
		if candidate_backend == "auto" and not _candidate_disabled:
			return "native"
		return super.active_candidate_backend()

# 存活检查允许脚本回调；覆盖查询重入以及解析过程中后续候选被真实释放。
class ReentrantCombatant extends Combatant:
	var roster: CombatRoster
	var armed: bool = false
	var triggered: bool = false
	var observed_borrowed: bool = false
	var victim: Combatant
	var nested: Array = []
	func is_combat_dead() -> bool:
		if armed and not triggered:
			triggered = true
			observed_borrowed = roster._candidate_ids_borrowed
			roster.collect_near(Vector2(10000, 10000), 1.0, nested)
			if is_instance_valid(victim):
				victim.free()
		return false

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)

func _run() -> void:
	if not ClassDB.class_exists(&"CombatCandidateQuery"):
		printerr("candidate_native_safety_check: native class unavailable")
		quit(2)
		return
	if OS.get_environment("NPC_REQUIRE_SANITIZERS") == "1":
		var probe: RefCounted = ClassDB.instantiate(&"NpcController")
		if probe.call("inspect").get("sanitizers", "none") != "address,undefined":
			printerr("candidate check requires instrumented extension")
			quit(2)
			return
	if "--forced-candidate" in OS.get_cmdline_user_args():
		var strict_roster := CombatRoster.new()
		strict_roster.candidate_backend = "native"
		strict_roster.collect_near(Vector2(NAN, 0), 1.0, [])
		return # 严格后端的退出 2 不得被成功退出覆盖。
	var query: RefCounted = ClassDB.instantiate(&"CombatCandidateQuery")
	_expect(query.has_method("query_into"), "buffered query requires rebuilt library")
	var buffered: Array[int] = [99]
	_expect(query.call("query_into", Vector2.ZERO, 0.0, buffered) == 1 and buffered == [99], "buffer not ready retains output")
	_expect(query.call("query", Vector2.ZERO, 0.0).get("status") == "not_ready", "not ready")
	_expect(query.call("replace_snapshot", PackedInt64Array([10, 20, 30]), PackedInt32Array([0, 0, 0, 0, -1, 0])), "snapshot")
	var baseline: PackedInt64Array = query.call("query", Vector2.ZERO, 300.0)["ids"]
	_expect(baseline == PackedInt64Array([30, 10, 20]), "ordered baseline")
	_expect(query.call("query_into", Vector2.ZERO, 300.0, buffered) == 0 and buffered == [30, 10, 20], "ordered buffered baseline")
	for i in 256:
		var origin := Vector2(i * 31 - 4000, i * 7 - 800)
		var radius := float(i * 13)
		var expected: PackedInt64Array = query.call("query", origin, radius)["ids"]
		_expect(query.call("query_into", origin, radius, buffered) == 0 and PackedInt64Array(buffered) == expected, "buffered legacy parity")
	_expect(baseline == PackedInt64Array([30, 10, 20]), "legacy retained output survives buffer reuse")
	buffered.assign([99])
	for input in [[Vector2(NAN, 0), 1.0], [Vector2.ZERO, INF], [Vector2.ZERO, -1.0]]:
		_expect(query.call("query_into", input[0], input[1], buffered) == 2 and buffered == [99], "buffer invalid input retains output")
	_expect(query.call("query_into", Vector2.ZERO, 16385.0, buffered) == 3 and buffered == [99], "buffer range retains output")
	_expect(query.call("query_into", Vector2(549755813888.0, 0), 1.0, buffered) == 3 and buffered == [99], "buffer int32 boundary")
	var wrong_type: Array[String] = ["retained"]
	_expect(query.call("query_into", Vector2.ZERO, 300.0, wrong_type) == 4 and wrong_type == ["retained"], "buffer rejects wrong typed output")
	var readonly: Array[int] = [99]
	readonly.make_read_only()
	_expect(query.call("query_into", Vector2.ZERO, 300.0, readonly) == 4 and readonly == [99], "buffer rejects readonly output")
	_expect(query.call("query_into", Vector2(10000, 10000), 1.0, buffered) == 0 and buffered.is_empty(), "buffer empty success shrinks old output")
	_expect(query.call("query_into", Vector2.ZERO, 300.0, buffered) == 0 and buffered == [30, 10, 20], "buffer grows after empty output")
	for input in [
		[PackedInt64Array([10, 10]), PackedInt32Array([0, 0, 1, 0]), PackedInt32Array([0, 0])],
		[PackedInt64Array([10, 20]), PackedInt32Array([0, 0, 1, 0]), PackedInt32Array([0, 1])],
		[PackedInt64Array([10]), PackedInt32Array([1, 0]), PackedInt32Array([0])],
		[PackedInt64Array([0]), PackedInt32Array([0, 0]), PackedInt32Array([1])],
		[PackedInt64Array([10]), PackedInt32Array([0, 0]), PackedInt32Array([9])],
	]:
		_expect(not query.call("apply_updates", input[0], input[1], input[2]), "invalid update rejected")
		_expect(query.call("query", Vector2.ZERO, 300.0)["ids"] == baseline, "invalid batch retained entire index")
	_expect(not query.call("replace_snapshot", PackedInt64Array([10, 10]), PackedInt32Array([0, 0, 1, 0])), "duplicate snapshot rejected")
	_expect(query.call("query", Vector2.ZERO, 300.0)["ids"] == baseline, "snapshot atomic")
	_expect(query.call("apply_updates", PackedInt64Array([10, 10, 10]), PackedInt32Array([0, 0, 1, 0, 1, 0]), PackedInt32Array([0, 1, 0])), "remove append remove")
	_expect(query.call("query", Vector2.ZERO, 600.0)["ids"] == PackedInt64Array([30, 20]), "no ghost candidates")
	for radius in [16384.0, 16384.0 - 0.000000000003638]:
		_expect(query.call("query", Vector2(-1, -1), radius).get("status") == "ok", "radius in protocol")
	for radius in [16384.0 + 0.000000000003638, 16385.0]:
		_expect(query.call("query", Vector2.ZERO, radius).get("status") == "unsupported_range", "range classified")
	for input in [[Vector2(NAN, 0), 1.0], [Vector2.ZERO, INF], [Vector2.ZERO, -1.0]]:
		_expect(query.call("query", input[0], input[1]).get("status") == "invalid_input", "invalid classified")
	_expect(query.call("query", Vector2(549755813888.0, 0), 1.0).get("status") == "unsupported_range", "int32 cell boundary")
	# 默认平台选择单独验收，随后独立注入原生 auto 路径覆盖索引隔离。
	var platform_roster := CombatRoster.new()
	platform_roster.candidate_backend = "auto"
	var expected_auto := "native" if OS.get_name() == "macOS" else "script"
	_expect(platform_roster.active_candidate_backend() == expected_auto, "platform auto selection")
	print("candidate_native_safety_check platform_auto=%s injected_auto=native" % expected_auto)
	var roster := NativeAutoRoster.new()
	roster.candidate_backend = "auto"
	var out: Array = []
	_expect(roster._collect_native_candidates(Vector2.ZERO, 16385.0, out) == CombatRoster.CandidateResult.FALLBACK, "large valid query fallback")
	_expect(not roster._candidate_disabled, "range does not disable native")
	_expect(roster._collect_native_candidates(Vector2.ZERO, 1.0, out) == CombatRoster.CandidateResult.HANDLED, "native usable after range")
	roster.collect_near(Vector2(NAN, 0), 1.0, out)
	_expect(out.is_empty() and not roster._candidate_disabled, "invalid stops and retains native")
	roster.candidate_backend = "script"
	roster.force_linear_queries = true
	roster.collect_near(Vector2.ZERO, INF, out)
	_expect(out.is_empty() and roster.last_query_status == "invalid_input", "script linear invalid guard")
	roster.candidate_backend = "auto"
	roster.force_linear_queries = false
	var unit := Combatant.new()
	root.add_child(unit)
	unit.position = Vector2(10, 10)
	roster.register(unit)
	roster.collect_near(Vector2.ZERO, 1.0, out)
	_expect(out == [unit], "native nonempty result")
	out.clear()
	roster.collect_near(Vector2.ZERO, 16385.0, out)
	_expect(out == [unit] and not roster._candidate_disabled, "large fallback complete nonempty result")
	for input in [[Vector2.ZERO, 1.0e100], [Vector2(1.0e30, 0), 1.0e31]]:
		out.clear()
		roster.collect_near(input[0], input[1], out)
		_expect(out == [unit] and not roster._candidate_disabled, "huge legal query completes without integer overflow")
	out.clear()
	roster.collect_near(Vector2.ZERO, 1.0, out)
	_expect(out == [unit] and roster.last_query_status == "ok", "native after fallback")
	# 坏日志不触碰权威脚本桶；隔离原生后完整回退当前查询。
	roster._update_ids = PackedInt64Array([unit.get_instance_id()])
	roster._update_cells = PackedInt32Array([7, 7])
	roster._update_operations = PackedInt32Array([0])
	out.clear()
	roster.collect_near(Vector2.ZERO, 1.0, out)
	_expect(out == [unit] and roster._candidate_disabled, "index error authoritative fallback")
	roster.unregister(unit)
	unit.free()
	query = null
	_check_reentrant_resolution(false)
	_check_reentrant_resolution(true)
	if _failures.is_empty():
		print("candidate_native_safety_check: OK")
		finish_check(0)
	else:
		for failure in _failures:
			printerr(failure)
		finish_check(1)


func _check_reentrant_resolution(release_next: bool) -> void:
	var nested_roster := CombatRoster.new()
	nested_roster.candidate_backend = "native"
	var first := ReentrantCombatant.new()
	first.roster = nested_roster
	var second := Combatant.new()
	var third := Combatant.new()
	for actor: Combatant in [first, second, third]:
		root.add_child(actor)
		actor.position = Vector2(10, 10)
		nested_roster.register(actor)
	# 先构建镜像；只有随后的输出解析允许注入回调。
	nested_roster.collect_near(Vector2.ZERO, 1.0, [])
	first.armed = true
	if release_next:
		first.victim = second
	var result: Array = []
	nested_roster._collect_native_candidates(Vector2.ZERO, 1.0, result)
	_expect(first.triggered and first.observed_borrowed and first.nested.is_empty(), "nested query during active buffer borrow")
	_expect(result == ([first, third] if release_next else [first, second, third]), "outer ordered snapshot survives reentry and release")
	_expect(not nested_roster._candidate_ids_borrowed, "buffer borrow released")
	for actor: Variant in [first, second, third]:
		if is_instance_valid(actor):
			nested_roster.unregister(actor)
			actor.free()
