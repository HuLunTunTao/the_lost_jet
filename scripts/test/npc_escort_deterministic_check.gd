extends "res://scripts/test/npc_escort_check.gd"

## 自动化护航回归固定随机流，并由启动器传入 --fixed-fps 60；保留原有距离和挡弹断言。
func _initialize() -> void:
	if OS.get_environment("NPC_REQUIRE_SANITIZERS") == "1":
		var probe: RefCounted = ClassDB.instantiate(&"NpcController")
		if probe.call("inspect").get("sanitizers", "none") != "address,undefined":
			printerr("escort check requires instrumented extension")
			quit(2)
			return
	var configured_seed := OS.get_environment("NPC_CHECK_SEED")
	SimRng.lock_to(int(configured_seed) if not configured_seed.is_empty() else 1)
	super._initialize()


func _finish() -> void:
	print("escort seed=%s" % SimRng.master_seed)
	super._finish()
