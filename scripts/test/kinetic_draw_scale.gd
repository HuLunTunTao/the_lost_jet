extends Ground

## 专用诊断战场：只放动能弹，无舰船/激光/导弹；不代表正式 Showcase 成绩。
## full 模式保留原弹体推进/广相路径；draw 模式只测绘制构建和真实 GL 提交。
var _bullet_count: int = 512
var _mode: String = "full"
var _warmup: float = 2.0
var _sample: float = 6.0
var _started: int = 0
var _sample_started: int = 0
var _frames: Array[float] = []
var _last_frame: int = 0
var _unfocused: int = 0
var _zero_draw: int = 0
var _output: String = ""


func _ready() -> void:
	# 独立规模场景不经过 SceneTree 测试入口，同样仅响应自动化静音标记。
	if OS.get_environment("AUTOMATED_TEST_MUTE_AUDIO") == "1":
		AudioServer.set_bus_mute(AudioServer.get_bus_index(&"Master"), true)
	super._ready()
	var count_value := OS.get_environment("CPP_DRAW_COUNT")
	if not count_value.is_empty():
		_bullet_count = int(count_value)
	var selected_mode := OS.get_environment("CPP_DRAW_MODE")
	if not selected_mode.is_empty():
		_mode = selected_mode
	if _bullet_count <= 0 or _mode not in ["full", "draw"]:
		get_tree().quit(2)
		return
	var backend := OS.get_environment("COMBAT_DRAW_BACKEND")
	if backend.is_empty():
		backend = "auto"
	if not projectile_pool.configure_draw_backend(backend):
		get_tree().quit(2)
		return
	_output = OS.get_environment("CPP_DRAW_OUT")
	if _output.is_empty():
		_output = ProjectSettings.globalize_path("res://.godot/perf_runs/cpp_draw/manual_scale")
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_title("Kinetic scale %s / %s / %s" % [_bullet_count, _mode, backend])
	for i in _bullet_count:
		var pos := Vector2(50 + (i % 100) * 15, 60 + (i / 100 % 100) * 10)
		projectile_pool.spawn_kinetic(pos, Vector2.RIGHT, i % 3, 30, Color(0.35, 0.65, 1), 30, int(CombatDamage.Type.KINETIC), null)
		# 固定负载、无寿命退役，不减少正式场景压力；仅供独立规模诊断。
		projectile_pool._life[i] = 1000000.0
	_started = Time.get_ticks_usec()
	_last_frame = _started
	set_process(true)


func _process(delta: float) -> void:
	if _mode == "full":
		super._process(delta)
	else:
		projectile_pool._upload_sprites()
	var now := Time.get_ticks_usec()
	if _sample_started == 0:
		if float(now - _started) / 1000000.0 >= _warmup:
			_sample_started = now
			_last_frame = now
		return
	_frames.append(float(now - _last_frame) / 1000.0)
	_last_frame = now
	if not DisplayServer.window_is_focused():
		_unfocused += 1
	if Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME) <= 0:
		_zero_draw += 1
	if float(now - _sample_started) / 1000000.0 >= _sample:
		_finish(now)


func _finish(now: int) -> void:
	set_process(false)
	var wall := float(now - _sample_started) / 1000000.0
	_frames.sort()
	var row := {"count": _bullet_count, "mode": _mode, "backend": projectile_pool.active_draw_backend(),
		"capacity": projectile_pool.MAX_SPRITES, "visible": projectile_pool._multimesh.visible_instance_count,
		"live": projectile_pool.kinetic_count(), "mean_fps": _frames.size() / wall,
		"p95_frame_ms": _frames[int((_frames.size() - 1) * 0.95)], "wall_s": wall, "sample_count": _frames.size(),
		"unfocused_frames": _unfocused, "zero_draw_frames": _zero_draw,
		"window_run_valid": DisplayServer.get_name() != "headless" and _unfocused == 0 and _zero_draw == 0,
		"audio_driver": AudioServer.get_driver_name(), "audio_master_muted": AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master")), "engine": Engine.get_version_info()}
	DirAccess.make_dir_recursive_absolute(_output)
	var file := FileAccess.open(_output.path_join("summary.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(row, "\t"))
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(_output.path_join("end.png"))
	print("kinetic_draw_scale %s" % JSON.stringify(row))
	get_tree().quit()
