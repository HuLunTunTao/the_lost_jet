extends SceneTree

## 对比粒子爆炸 vs 256 烘焙精灵：同屏并发播放压力测试。

const _Probe := preload("res://scripts/debug/perf_probe.gd")
const WARMUP_FRAMES := 30
const SAMPLE_FRAMES := 240
const BURST_PER_FRAME := 12

enum Mode { PARTICLE, SPRITE }


func _initialize() -> void:
	_Probe.enabled = true
	var rows: Array[Dictionary] = []
	for mode in [Mode.PARTICLE, Mode.SPRITE]:
		var label := "PARTICLE" if mode == Mode.PARTICLE else "SPRITE_256"
		ExplosionFx.use_baked_sprites = mode != Mode.PARTICLE
		ExplosionFx.reload_baked_assets()
		var row := await _run_mode(label)
		rows.append(row)
	_print_report(rows)
	quit(0)


func _run_mode(label: String) -> Dictionary:
	_Probe.reset()
	var host := Node2D.new()
	host.name = "BenchHost"
	root.add_child(host)
	var frame_times: PackedFloat32Array = PackedFloat32Array()
	var play_avg := 0.0
	var play_p95 := 0.0
	for i in WARMUP_FRAMES + SAMPLE_FRAMES:
		var t0 := Time.get_ticks_usec()
		if i >= WARMUP_FRAMES:
			for b in BURST_PER_FRAME:
				var blue := b % 2 == 1
				var light := blue
				var scale := 0.15 if light else 1.0
				var life := 1.0 if light else 2.5
				var speed := 3.5 if light else 1.0
				var pos := Vector2(randf_range(80, 400), randf_range(80, 400))
				ExplosionFx.play_at(host, pos, scale, life, blue, speed, false)
		await process_frame
		if i >= WARMUP_FRAMES:
			frame_times.append(float(Time.get_ticks_usec() - t0))
	for s in _Probe.report_line().split(";"):
		if s.begins_with("ExplosionFx.play_at"):
			for p in s.split(","):
				if p.begins_with("avg_us="):
					play_avg = float(p.substr(7))
				elif p.begins_with("p95_us="):
					play_p95 = float(p.substr(7))
	host.queue_free()
	await process_frame
	return {
		"mode": label,
		"avg_frame_us": _avg(frame_times),
		"p95_frame_us": _p95(frame_times),
		"play_at_avg_us": play_avg,
		"play_at_p95_us": play_p95,
	}


func _avg(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var sum := 0.0
	for v in values:
		sum += v
	return sum / float(values.size())


func _p95(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var idx := clampi(int(round(float(sorted.size() - 1) * 0.95)), 0, sorted.size() - 1)
	return sorted[idx]


func _print_report(rows: Array[Dictionary]) -> void:
	print("--- explosion_sprite_bench (%d bursts/frame) ---" % BURST_PER_FRAME)
	for row in rows:
		print(
			"%s: frame avg=%.0f us p95=%.0f us | play_at avg=%.0f us p95=%.0f us"
			% [
				row["mode"],
				row["avg_frame_us"],
				row["p95_frame_us"],
				row["play_at_avg_us"],
				row["play_at_p95_us"],
			]
		)
