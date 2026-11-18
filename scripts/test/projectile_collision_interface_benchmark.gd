extends SceneTree

## 候选接口实验：包含增量维护、查询、ID→对象、实时存活检查；不含弹体推进/伤害或 GPU。
const _Assert := preload("res://scripts/test/check_assert.gd")

const _ScriptRoster := preload("res://scripts/ground/combat_roster.gd")
var _target_count: int = 150
var _rows: Array = []
var _failures: PackedStringArray = []


class Fixture extends Node2D:
	var combat_roster


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var requested := OS.get_environment("CPP_COLLISION_TARGETS")
	if not requested.is_empty():
		_target_count = int(requested)
	if _target_count < 1 or _target_count > 10000:
		push_error("invalid interface target count")
		quit(2)
		return
	for count in [128, 512, 2048]:
		for scenario in ["static", "frame_cells", "per_query_team"]:
			if scenario == "per_query_team" and count > 512:
				continue
			var pair: Dictionary = {"queries": count, "targets": _target_count, "scenario": scenario}
			var order := ["native", "script"] if OS.get_environment("CPP_COLLISION_ORDER") == "native_first" else ["script", "native"]
			for backend in order:
				pair[backend] = _measure(backend, count, scenario)
			if not _failures.is_empty():
				for failure in _failures:
					push_error(failure)
				quit(1)
				return
			if pair["script"]["checksum"] != pair["native"]["checksum"]:
				push_error("candidate benchmark workload/checksum differs")
				quit(1)
				return
			_rows.append(pair)
	var out := OS.get_environment("CPP_COLLISION_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	var file := FileAccess.open(out.path_join("summary.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"rows": _rows, "engine": Engine.get_version_info()}, "\t"))
	print("projectile_collision_interface_benchmark: OK")
	quit.call_deferred(0)


func _measure(backend: String, count: int, scenario: String) -> Dictionary:
	var fixture := Fixture.new()
	fixture.combat_roster = _ScriptRoster.new()
	root.add_child(fixture)
	fixture.add_to_group(&"ground")
	var rng := RandomNumberGenerator.new()
	rng.seed = 61003
	var targets: Array[Combatant] = []
	for i in _target_count:
		var target := Combatant.new()
		target.name = "Target%s" % i
		fixture.add_child(target)
		target.global_position = Vector2(rng.randf_range(-1200, 1200), rng.randf_range(-1200, 1200))
		fixture.combat_roster.register(target)
		targets.append(target)
	var positions := PackedVector2Array()
	for i in count:
		positions.append(Vector2(rng.randf_range(-1200, 1200), rng.randf_range(-1200, 1200)))
	var scratch: Array = []
	if backend == "native":
		fixture.combat_roster.profile_capture_enabled = true
	fixture.combat_roster.collect_near(positions[0], 98.0, scratch)
	var initial: Dictionary = {}
	if backend == "native":
		initial = fixture.combat_roster.capture_stats.duplicate()
		fixture.combat_roster.profile_capture_enabled = false
	var samples: Array[float] = []
	var checksum: int = 0
	for block in 6:
		var started := Time.get_ticks_usec()
		var total := _batch(fixture.combat_roster, targets, positions, scenario, block)
		var elapsed := float(Time.get_ticks_usec() - started)
		# 首块预热；每块均含本场景要求的失效维护，没有只测缓存命中。
		if block > 0:
			samples.append(elapsed / float(count))
			checksum += total
	samples.sort()
	var diagnostic: Dictionary = {}
	if backend == "native":
		fixture.combat_roster.profile_capture_enabled = true
		fixture.combat_roster.reset_capture_stats()
		_batch(fixture.combat_roster, targets, positions, scenario, 6)
		diagnostic = fixture.combat_roster.capture_stats.duplicate()
		_Assert.keep(fixture.combat_roster.last_error.is_empty(), "native interface failed", _failures)
		_Assert.keep(not (scenario == "frame_cells" and int(diagnostic["updates"]) != 1), "frame_cells did not update exactly once", _failures)
		_Assert.keep(not (scenario == "per_query_team" and int(diagnostic["updates"]) != count), "per_query_team did not update for every change", _failures)
		_Assert.keep(not (scenario == "static" and int(diagnostic["updates"]) != 0), "static unexpectedly updated index", _failures)
	var result := {"median_us_per_query": samples[2], "blocks_us_per_query": samples,
		"checksum": checksum, "initial_snapshot": initial, "diagnostic": diagnostic}
	fixture.free()
	return result


func _batch(roster, targets: Array[Combatant], positions: PackedVector2Array, scenario: String, block: int) -> int:
	var offset := Vector2.ZERO
	if scenario == "frame_cells":
		offset = Vector2(float((block + 1) * 256), 0)
		for target in targets:
			target.global_position += Vector2(256, 0)
			# 同步微测不会让引擎推进通知队列；显式标脏，才能测到真实的重分桶与快照成本。
			target.notify_transform_changed()
	var scratch: Array = []
	var checksum: int = 0
	for i in positions.size():
		if scenario == "per_query_team":
			var target := targets[i % targets.size()]
			target.team_id = 1 - target.team_id
		scratch.clear()
		roster.collect_near(positions[i] + offset, 98.0, scratch)
		checksum += scratch.size()
	return checksum
