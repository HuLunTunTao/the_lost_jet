extends SceneTree

## 可重复的性能基准。每个 case 应独立进程运行，避免资源缓存污染。
## 用法：
##   godot --headless --path . -s res://scripts/test/space_showcase_benchmark.gd -- 0
##   godot --path . --resolution 1280x720 -s res://scripts/test/space_showcase_benchmark.gd -- 0
## 第二个参数 `short` 用 2s 预热 / 8s 采样（默认）；`long` 用 10s / 170s。

const _Probe := preload("res://scripts/debug/perf_probe.gd")

const SHOWCASE_SCENE := "res://scene/test/space_showcase_test.tscn"
const TIMELINE_BUCKET_SECONDS := 15.0

var _warmup_seconds := 2.0
var _sample_seconds := 8.0

var _cases: Array[Dictionary] = [
	{"name": "baseline", "opts": {}},
	{"name": "no_background_shader", "opts": {"no_background": true}},
	{"name": "no_celestial_shaders", "opts": {"no_celestial": true}},
	{"name": "no_portal", "opts": {"no_portal": true}},
	{"name": "no_station_turrets", "opts": {"no_station": true}},
	{"name": "no_npc_ships", "opts": {"no_npcs": true}},
	{"name": "no_hud", "opts": {"no_hud": true}},
	{"name": "turrets_0", "opts": {"turret_count": 0}},
	{"name": "turrets_12", "opts": {"turret_count": 12}},
	{"name": "turrets_24", "opts": {"turret_count": 24}},
	{"name": "turrets_48", "opts": {"turret_count": 48}},
	{"name": "npcs_24", "opts": {"npc_count": 24}},
	{"name": "combat_idle", "opts": {"combat_idle": true}},
	{"name": "combat_fire", "opts": {}},
]
var _rows: Array[Dictionary] = []
var _single_case := false


func _initialize() -> void:
	_Probe.enabled = true
	_Probe.reset()
	var args := OS.get_cmdline_user_args()
	var index := 0
	if args.size() >= 2:
		var span := String(args[1])
		if span == "long":
			_warmup_seconds = 10.0
			_sample_seconds = 170.0
		elif span == "medium":
			_warmup_seconds = 8.0
			_sample_seconds = 20.0
	if not args.is_empty():
		_single_case = true
		index = _resolve_case(String(args[0]))
	_run_case(index)


func _resolve_case(token: String) -> int:
	if token.is_valid_int():
		return clampi(int(token), 0, _cases.size() - 1)
	for i in _cases.size():
		if String(_cases[i]["name"]) == token:
			return i
	return 0


func _run_case(index: int) -> void:
	if index >= _cases.size():
		_print_report()
		quit(0)
		return
	_Probe.reset()
	var packed := load(SHOWCASE_SCENE) as PackedScene
	var root := packed.instantiate()
	root.process_mode = Node.PROCESS_MODE_DISABLED
	get_root().add_child(root)
	await process_frame
	await physics_frame
	root.process_mode = Node.PROCESS_MODE_INHERIT
	if root.has_method("configure_benchmark"):
		root.call("configure_benchmark", _cases[index]["opts"])
	var warmup_started_usec := Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - warmup_started_usec) / 1000000.0 < _warmup_seconds:
		await process_frame

	_Probe.reset()
	var sums := {
		"fps": 0.0,
		"frame_ms": 0.0,
		"process_ms": 0.0,
		"physics_ms": 0.0,
		"navigation_ms": 0.0,
		"draw_calls": 0.0,
		"render_objects": 0.0,
		"primitives": 0.0,
		"objects": 0.0,
		"nodes": 0.0,
		"physics_objects": 0.0,
	}
	var frame_samples: Array[float] = []
	var process_samples: Array[float] = []
	var physics_samples: Array[float] = []
	var draw_call_samples: Array[float] = []
	var timeline: Array[Dictionary] = []
	var previous_usec := Time.get_ticks_usec()
	var sample_started_usec := previous_usec
	while float(Time.get_ticks_usec() - sample_started_usec) / 1000000.0 < _sample_seconds:
		await process_frame
		var now_usec := Time.get_ticks_usec()
		var frame_ms: float = float(now_usec - previous_usec) / 1000.0
		previous_usec = now_usec
		var elapsed_s := float(now_usec - sample_started_usec) / 1000000.0
		var bucket_index := int(floor(elapsed_s / TIMELINE_BUCKET_SECONDS))
		while timeline.size() <= bucket_index:
			timeline.append({
				"frames": [], "draw_calls": [], "process_ms": [], "physics_ms": [], "snapshot": {}
			})
		sums["frame_ms"] += frame_ms
		var process_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		var navigation_ms := Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0
		var draw_calls := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		var bucket: Dictionary = timeline[bucket_index]
		(bucket["frames"] as Array).append(frame_ms)
		(bucket["draw_calls"] as Array).append(draw_calls)
		(bucket["process_ms"] as Array).append(process_ms)
		(bucket["physics_ms"] as Array).append(physics_ms)
		if (bucket["snapshot"] as Dictionary).is_empty() and root.has_method("benchmark_snapshot"):
			bucket["snapshot"] = root.call("benchmark_snapshot")
		sums["process_ms"] += process_ms
		sums["physics_ms"] += physics_ms
		sums["navigation_ms"] += navigation_ms
		sums["draw_calls"] += draw_calls
		frame_samples.append(frame_ms)
		process_samples.append(process_ms)
		physics_samples.append(physics_ms)
		draw_call_samples.append(draw_calls)
		sums["render_objects"] += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		sums["primitives"] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		sums["objects"] += Performance.get_monitor(Performance.OBJECT_COUNT)
		sums["nodes"] += Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		sums["physics_objects"] += Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS)
	var probe := _Probe.report_line()
	root.free()
	var row: Dictionary = {"case": _cases[index]["name"], "probe": probe}
	var sample_count := frame_samples.size()
	for key in sums:
		row[key] = float(sums[key]) / maxi(sample_count, 1)
	# 不平均逐帧 FPS（那会被少量快帧高估）；从平均帧时倒推真实有效吞吐。
	row["fps"] = 1000.0 / maxf(float(row["frame_ms"]), 0.001)
	row["p95_frame_ms"] = _p95(frame_samples)
	row["p95_process_ms"] = _p95(process_samples)
	row["p95_physics_ms"] = _p95(physics_samples)
	row["p95_draw_calls"] = _p95(draw_call_samples)
	row["sample_count"] = frame_samples.size()
	row["timeline"] = timeline
	_rows.append(row)
	if _single_case:
		_print_report()
		quit(0)
		return
	_run_case(index + 1)


func _print_report() -> void:
	print("space_showcase_benchmark_v2")
	print("warmup_s=%.1f,sample_s=%.1f" % [_warmup_seconds, _sample_seconds])
	print("case,avg_fps,avg_frame_ms,p95_frame_ms,process_ms,p95_process_ms,physics_ms,p95_physics_ms,navigation_ms,draw_calls,p95_draw_calls,render_objects,primitives,objects,nodes,physics_objects,sample_count")
	for row in _rows:
		print("%s,%.2f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%d" % [
			row["case"], row["fps"], row["frame_ms"], row["p95_frame_ms"], row["process_ms"],
			row["p95_process_ms"], row["physics_ms"], row["p95_physics_ms"], row["navigation_ms"],
			row["draw_calls"], row["p95_draw_calls"], row["render_objects"], row["primitives"],
			row["objects"], row["nodes"], row["physics_objects"], row["sample_count"]
		])
		print("probe,%s,%s" % [row["case"], row["probe"]])
		_print_timeline(String(row["case"]), row["timeline"] as Array)


func _print_timeline(case_name: String, timeline: Array) -> void:
	print("timeline,case,bucket_start_s,avg_frame_ms,p95_frame_ms,avg_process_ms,avg_physics_ms,avg_draw_calls,ships,turrets,stations,spawned_ships,dead_ships,wave_ships")
	for i in timeline.size():
		var bucket: Dictionary = timeline[i]
		var frames := bucket["frames"] as Array
		var draws := bucket["draw_calls"] as Array
		var process := bucket["process_ms"] as Array
		var physics := bucket["physics_ms"] as Array
		var snapshot := bucket["snapshot"] as Dictionary
		print("timeline,%s,%d,%.3f,%.3f,%.3f,%.3f,%.2f,%d,%d,%d,%d,%d,%d" % [
			case_name, int(float(i) * TIMELINE_BUCKET_SECONDS), _average(frames), _p95_untyped(frames),
			_average(process), _average(physics), _average(draws), int(snapshot.get("ships", 0)),
			int(snapshot.get("turrets", 0)), int(snapshot.get("stations", 0)),
			int(snapshot.get("spawned_ships", 0)), int(snapshot.get("dead_ships", 0)),
			int(snapshot.get("wave_ships", 0))
		])


func _p95(samples: Array[float]) -> float:
	if samples.is_empty():
		return 0.0
	var sorted := samples.duplicate()
	sorted.sort()
	var index := clampi(int(floor(float(sorted.size() - 1) * 0.95)), 0, sorted.size() - 1)
	return sorted[index]


func _p95_untyped(samples: Array) -> float:
	var typed: Array[float] = []
	for sample in samples:
		typed.append(float(sample))
	return _p95(typed)


func _average(samples: Array) -> float:
	if samples.is_empty():
		return 0.0
	var total := 0.0
	for sample in samples:
		total += float(sample)
	return total / float(samples.size())
