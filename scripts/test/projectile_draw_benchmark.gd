extends SceneTree

## 绘制构建微测：包含脚本调用、参数传递与输出所有权成本，不执行模拟/GPU 提交。
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")


func _initialize() -> void:
	var backend := OS.get_environment("COMBAT_DRAW_BACKEND")
	if backend not in ["script", "native"]:
		quit(2)
		return
	var pool := _Pool.new()
	if not pool.configure_draw_backend(backend):
		quit(2)
		return
	var rows: Array[Dictionary] = []
	for count in [0, 1, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384]:
		pool._pos.resize(count)
		pool._vel.resize(count)
		pool._color.resize(count)
		for i in count:
			pool._pos[i] = Vector2(i % 200 * 8, i / 200 * 8)
			pool._vel[i] = Vector2(600, float(i % 7) * 25)
			pool._color[i] = Color(0.35, 0.65, 1.0, 1.0)
		var capacity := maxi(2048, count)
		var repeats := clampi(131072 / maxi(count, 1), 16, 1024)
		var samples: Array[float] = []
		var xf := Transform2D(0.17, Vector2(-30, 60))
		for block in 10:
			var started := Time.get_ticks_usec()
			for _i in repeats:
				if backend == "native":
					pool._mm_buffer = PackedFloat32Array()
					var result: Dictionary = pool._draw_builder.call("build", pool._pos, pool._vel, pool._color, count, xf, capacity, pool.SPRITE_OFFSET)
					if not bool(result.get("ok", false)):
						quit(1)
						return
					pool._mm_buffer = result["buffer"]
				else:
					pool.build_script_draw_data(count, xf, capacity)
			var elapsed := float(Time.get_ticks_usec() - started) / repeats
			if block > 0:
				samples.append(elapsed)
		var total := 0.0
		for value in samples:
			total += value
		samples.sort()
		rows.append({"count": count, "capacity": capacity, "mean_us": total / samples.size(), "median_us": samples[samples.size() / 2], "repeats": repeats})
	var output := OS.get_environment("CPP_DRAW_OUT")
	DirAccess.make_dir_recursive_absolute(output)
	var file := FileAccess.open(output.path_join("summary.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"backend": pool.active_draw_backend(), "rows": rows, "engine": Engine.get_version_info()}, "\t"))
	print("projectile_draw_benchmark backend=%s rows=%s" % [backend, JSON.stringify(rows)])
	pool.free()
	quit(0)
