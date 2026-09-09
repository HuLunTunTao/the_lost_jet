extends SceneTree

## Headless：MarathonRecorder 流式写出 perf/units/events CSV（不依赖完整 Showcase/Ground）。

const _Recorder := preload("res://scripts/test/marathon_recorder.gd")
const _Spawner := preload("res://scripts/ground/fleet_spawner.gd")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")

var _failures: PackedStringArray = []


func _initialize() -> void:
	var ground := Node2D.new()
	ground.name = "MiniGround"
	var arena := Node2D.new()
	arena.name = "Arena"
	ground.add_child(arena)
	var fleet = _Spawner.new()
	fleet.name = "FleetSpawner"
	fleet.spawn_parent_path = NodePath("../Arena")
	fleet.team_count = 2
	fleet.initial_fighters = 3
	fleet.initial_cruisers = 1
	fleet.guards_per_team = 0
	fleet.fighter_hp = 200
	fleet.cruiser_hp = 400
	fleet.fighter_profile = AGGRESSIVE
	fleet.guard_profile = AGGRESSIVE
	fleet.reinforcement_mode = _Spawner.ReinforcementMode.REPLACE
	ground.add_child(fleet)
	root.add_child(ground)
	fleet.spawn_initial()
	var out_dir := ProjectSettings.globalize_path("res://.godot/marathon_recorder_check")
	var recorder := _Recorder.new()
	recorder.begin(ground, out_dir, {"span": "marathon_recorder_check"})
	recorder.register_static_units()
	for i in 120:
		recorder.tick_frame(16.0 + float(i % 3), 4.0, 2.0, 100 + i)
	var summary := recorder.finish(2.0)
	_failures.append_array(_check_outputs(out_dir, summary, fleet))
	ground.free()
	_finish()


func _check_outputs(out_dir: String, summary: Dictionary, fleet: Node) -> PackedStringArray:
	var failures: PackedStringArray = []
	for name in ["perf_frames.csv", "perf_agg.csv", "units.csv", "buckets.csv", "events.csv", "config.json"]:
		if not FileAccess.file_exists("%s/%s" % [out_dir, name]):
			failures.append("missing %s" % name)
	var counts: Dictionary = summary.get("line_counts", {})
	if int(counts.get("perf_frames", 0)) < 10:
		failures.append("perf_frames too few: %s" % counts.get("perf_frames", 0))
	if int(counts.get("perf_agg", 0)) < 1:
		failures.append("perf_agg too few")
	if int(counts.get("units", 0)) < 8:
		failures.append("units rows too few: %s" % counts.get("units", 0))
	if fleet and int(fleet.spawned_ships) < 8:
		failures.append("fleet should spawn 8 ships, got %s" % fleet.spawned_ships)
	if not bool(summary.get("marathon", false)):
		failures.append("summary should mark marathon=true")
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("marathon_recorder_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("marathon_recorder_check: " + line)
		quit(1)
