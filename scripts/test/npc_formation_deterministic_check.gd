extends "res://scripts/test/npc_formation_check.gd"
## 固定 60 FPS 步进，同种子对照两个决策后端，90 秒按模拟时间计量。
var game_seconds: float = 0.0
func _start_scene_run() -> void:
	var configured_seed := OS.get_environment("NPC_CHECK_SEED")
	SimRng.lock_to(int(configured_seed) if not configured_seed.is_empty() else 1)
	super._start_scene_run()
func _poll_arrival() -> void:
	game_seconds += _nav_root.get_process_delta_time()
	if game_seconds > 90.0:
		_failures.append("did not arrive within actual 90 game seconds")
		_finish()
		return
	super._poll_arrival()
func _finish() -> void:
	print("formation clock game_seconds=%s seed=%s" % [game_seconds, OS.get_environment("NPC_CHECK_SEED")])
	print("npc_formation_deterministic_check: %s" % ("OK" if _failures.is_empty() else "FAIL"))
	super._finish()
