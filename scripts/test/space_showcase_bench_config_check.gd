extends SceneTree

## Headless：未知 case/span 必须失败；合法配置打印完整解析结果。

const _Config := preload("res://scripts/test/space_showcase_bench_config.gd")


func _initialize() -> void:
	var failures: PackedStringArray = []
	var bad := _Config.parse(PackedStringArray(["not_a_real_case", "short"]))
	if bool(bad.get("ok", true)):
		failures.append("unknown case should fail")
	elif not String(bad.get("error", "")).contains("unknown case"):
		failures.append("unknown case error should mention unknown case")
	var bad_span := _Config.parse(PackedStringArray(["--case=baseline", "--span=forever"]))
	if bool(bad_span.get("ok", true)):
		failures.append("unknown span should fail")
	var missing := _Config.parse(PackedStringArray([]))
	if bool(missing.get("ok", true)):
		failures.append("missing case should fail")
	var ok := _Config.parse(PackedStringArray(["--case=baseline", "--span=long", "--probe=0", "--seed=7"]))
	if not bool(ok.get("ok", false)):
		failures.append("valid baseline/long should parse: %s" % String(ok.get("error", "")))
	else:
		if absf(float(ok["warmup"]) - 10.0) > 0.001 or absf(float(ok["sample"]) - 170.0) > 0.001:
			failures.append("long span should be 10/170")
		print("config %s" % _Config.dump_config(ok))
	var hide_npcs := _Config.find_case("hide_npc_ships")
	var stop_npcs := _Config.find_case("stop_npc_ships")
	if hide_npcs.is_empty() or stop_npcs.is_empty():
		failures.append("hide/stop npc cases missing")
	elif String((hide_npcs["opts"]["isolate"] as Dictionary).get("npcs", "")) != "hide":
		failures.append("hide_npc_ships must be hide-only")
	elif String((stop_npcs["opts"]["isolate"] as Dictionary).get("npcs", "")) != "stop_script":
		failures.append("stop_npc_ships must stop_script")
	var all_no_fire := _Config.find_case("all_no_fire")
	if all_no_fire.is_empty():
		failures.append("all_no_fire case missing")
	else:
		var iso: Dictionary = all_no_fire["opts"]["isolate"]
		if String(iso.get("npcs", "")) != "stop_fire" or String(iso.get("turrets", "")) != "stop_fire":
			failures.append("all_no_fire must stop NPC and turret fire")
	var projectiles_only := _Config.find_case("projectiles_only")
	if projectiles_only.is_empty():
		failures.append("projectiles_only case missing")
	else:
		var poi: Dictionary = projectiles_only["opts"]["isolate"]
		if String(poi.get("weapons", "")) != "projectiles_only":
			failures.append("projectiles_only must isolate weapons=projectiles_only")
	if failures.is_empty():
		print("space_showcase_bench_config_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("space_showcase_bench_config_check: " + line)
		quit(1)
